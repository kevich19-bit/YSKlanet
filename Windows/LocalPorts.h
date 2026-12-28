#pragma once
#include <libproc.h>
#include <sys/proc_info.h>
#include <sys/socket.h>
#include <arpa/inet.h>
#include <unistd.h>

// Query one regular GUI process belonging to the current user. No process discovery.
static inline int planetOwnedInstance(int pid, struct proc_bsdinfo *snapshot) {
    struct proc_bsdinfo info = {0};
    int ok = pid > 1 && getuid() != 0 && geteuid() == getuid() &&
      proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, sizeof(info)) == sizeof(info) &&
      info.pbi_pid == (uint32_t)pid && info.pbi_uid == getuid() && info.pbi_ruid == getuid();
    if (ok && snapshot) *snapshot = info;
    return ok;
}

static inline int planetOwnedApp(int pid) {
    return planetOwnedInstance(pid, NULL);
}

typedef struct {
    uint16_t number;
    uint16_t family;
} YSKBoundPort;

static inline int planetListeningPorts(int pid, YSKBoundPort *ports, unsigned int capacity) {
    if (!planetOwnedApp(pid) || !ports || !capacity || capacity>128) return -1;
    struct proc_fdinfo files[2048];
    int bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, files, sizeof(files));
    if (bytes <= 0 || bytes >= (int)sizeof(files) || bytes % sizeof(*files)) return -1;
    int count = 0;
    for (int i=0; i<bytes/(int)sizeof(*files); ++i) {
        if (files[i].proc_fdtype != PROX_FDTYPE_SOCKET) continue;
        struct socket_fdinfo result = {0};
        if (proc_pidfdinfo(pid, files[i].proc_fd, PROC_PIDFDSOCKETINFO, &result, sizeof(result)) != sizeof(result)) return -1;
        if (result.psi.soi_kind != SOCKINFO_TCP || result.psi.soi_protocol != IPPROTO_TCP) continue;
        const struct tcp_sockinfo *tcp = &result.psi.soi_proto.pri_tcp;
        if (tcp->tcpsi_state != TSI_S_LISTEN) continue;
        if ((unsigned int)count >= capacity) return -1;
        uint16_t local = ntohs((uint16_t)tcp->tcpsi_ini.insi_lport);
        uint16_t family = result.psi.soi_family == AF_INET ? 4 : result.psi.soi_family == AF_INET6 ? 6 : 0;
        if (!local || !family) return -1;
        ports[count++] = (YSKBoundPort){ local, family };
    }
    return planetOwnedApp(pid) ? count : -1;
}

static inline int planetAppUsage(int pid, uint64_t *resident, int32_t *threads) {
    if (!planetOwnedApp(pid) || !resident || !threads) return 0;
    struct proc_taskinfo task = {0};
    if (proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, sizeof(task)) != sizeof(task)) return 0;
    *resident = task.pti_resident_size;
    *threads = task.pti_threadnum;
    return 1;
}

#include "TrafficInterface.h"

typedef struct {
    uint16_t tcp4, tcp6, udp4, udp6;
    uint8_t partial;
    YSKTrafficLinks links;
} YSKConnectionCounts;

// Socket queues are not byte counters. Only count established TCP and connected UDP.
// Do not return individual descriptors, addresses, generation IDs or ports to Swift.
static inline int planetConnectionCounts(int pid, const struct YSKTrafficMap *map, YSKConnectionCounts *out) {
    if (!out) return 0;
    *out = (YSKConnectionCounts){0};
    struct proc_bsdinfo begin, end;
    if (!planetOwnedInstance(pid, &begin) || !begin.pbi_start_tvsec) return 0;
    struct proc_fdinfo files[2048];
    int bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, files, sizeof(files));
    if (bytes <= 0 || bytes > (int)sizeof(files) || bytes % sizeof(*files)) return 0;
    YSKConnectionCounts counts = {0};
    counts.partial = bytes == (int)sizeof(files);
    enum { maxSockets = 256 };
    struct { uint64_t generation; int protocol; } seen[maxSockets];
    int inspected = 0, used = 0;
    for (int i = 0; i < bytes/(int)sizeof(*files); ++i) {
        if (files[i].proc_fdtype != PROX_FDTYPE_SOCKET) continue;
        if (++inspected > maxSockets) { counts.partial = 1; break; }
        struct socket_fdinfo result = {0};
        if (files[i].proc_fd < 0 ||
            proc_pidfdinfo(pid, files[i].proc_fd, PROC_PIDFDSOCKETINFO, &result, sizeof(result)) != sizeof(result)) {
            counts.partial = 1;
            continue;
        }
        const struct socket_info *s = &result.psi;
        if (s->soi_family != AF_INET && s->soi_family != AF_INET6) continue;
        if (s->soi_state & (SOI_S_NOFDREF | SOI_S_ISDISCONNECTING | SOI_S_ISDISCONNECTED | SOI_S_DRAINING)) continue;
        const struct in_sockinfo *ip;
        if (s->soi_kind == SOCKINFO_TCP && s->soi_protocol == IPPROTO_TCP && s->soi_type == SOCK_STREAM &&
            s->soi_proto.pri_tcp.tcpsi_state == TSI_S_ESTABLISHED) {
            ip = &s->soi_proto.pri_tcp.tcpsi_ini;
        } else if (s->soi_kind == SOCKINFO_IN && s->soi_protocol == IPPROTO_UDP && s->soi_type == SOCK_DGRAM &&
                   (s->soi_state & SOI_S_ISCONNECTED)) {
            ip = &s->soi_proto.pri_in;
        } else continue;
        int version = ip->insi_vflag & (INI_IPV4 | INI_IPV6);
        if (!ip->insi_gencnt || (version != INI_IPV4 && version != INI_IPV6)) { counts.partial = 1; continue; }
        // A duplicated descriptor must not inflate the number of sockets.
        int j = 0;
        while (j < used && (seen[j].generation != ip->insi_gencnt || seen[j].protocol != s->soi_protocol)) ++j;
        if (j < used) continue;
        seen[used].generation = ip->insi_gencnt;
        seen[used++].protocol = s->soi_protocol;
        int ipv4 = version == INI_IPV4;
        if (s->soi_protocol == IPPROTO_TCP) { if (ipv4) ++counts.tcp4; else ++counts.tcp6; }
        else { if (ipv4) ++counts.udp4; else ++counts.udp6; }
        planetAddLink(&counts.links, planetMatchLink(map, ip, ipv4));
    }
    if (!planetOwnedInstance(pid, &end) || begin.pbi_start_tvsec != end.pbi_start_tvsec ||
        begin.pbi_start_tvusec != end.pbi_start_tvusec) return 0;
    *out = counts;
    return 1;
}

#include "MixCore.h"
#include "PointerMode.h"
#include "FanReadings.h"
#include "../Sources/DeviceVitalsNVMe.h"
