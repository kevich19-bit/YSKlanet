// All external reads are replaced before including the actual C adapter.
#include <assert.h>
#include <ifaddrs.h>
#include <libproc.h>
#include <net/if.h>
#include <netinet/in.h>
#include <stdio.h>
#include <string.h>
#include <sys/proc_info.h>
#include <sys/socket.h>
#include <unistd.h>

static int fakeInfo(int pid, int flavor, uint64_t arg, void *data, int size);
static int fakeFD(int pid, int fd, int flavor, void *data, int size);
static int fakeLinks(struct ifaddrs **list);
static void releaseLinks(struct ifaddrs *list);
static uid_t fakeUID, fakeEUID;
#define proc_pidinfo fakeInfo
#define proc_pidfdinfo fakeFD
#define getifaddrs fakeLinks
#define freeifaddrs releaseLinks
#define getuid() fakeUID
#define geteuid() fakeEUID
#include "../Windows/LocalPorts.h"

static struct {
    int startChecks, reads, length, faultFD, changed, owner, badList, lists, frees;
    struct socket_info sockets[257];
    struct ifaddrs links[3];
    struct sockaddr_in local4;
    struct sockaddr_in6 local6;
} test;

static void reset(void) {
    memset(&test, 0, sizeof(test));
    fakeUID = fakeEUID = test.owner = 501;
    test.faultFD = -1;
    test.length = 1;
    test.local4.sin_len = sizeof(test.local4);
    test.local4.sin_family = AF_INET;
    test.local4.sin_addr.s_addr = htonl(0xc0000201u);
    test.local6.sin6_len = sizeof(test.local6);
    test.local6.sin6_family = AF_INET6;
    test.local6.sin6_addr.s6_addr[15] = 1;
    test.links[0].ifa_addr = (struct sockaddr *)&test.local4;
    test.links[0].ifa_flags = test.links[1].ifa_flags = IFF_UP;
    test.links[0].ifa_name = "en0";
    test.links[0].ifa_next = &test.links[1];
    test.links[1].ifa_name = "lo0";
    test.links[1].ifa_addr = (struct sockaddr *)&test.local6;
}

static int fakeInfo(int pid, int flavor, uint64_t arg, void *data, int size) {
    assert(pid == 42 && !arg);
    if (flavor == PROC_PIDTBSDINFO) {
        assert(size == sizeof(struct proc_bsdinfo));
        struct proc_bsdinfo *item = data;
        item->pbi_pid = (uint32_t)pid;
        item->pbi_uid = item->pbi_ruid = (uid_t)test.owner;
        item->pbi_start_tvsec = 100;
        item->pbi_start_tvusec = (++test.startChecks > 1 && test.changed);
        return size;
    }
    assert(flavor == PROC_PIDLISTFDS && size == 2048 * sizeof(struct proc_fdinfo));
    memset(data, 0, (size_t)size);
    struct proc_fdinfo *files = data;
    for (int i = 0; i < test.length && i < 257; i++) {
        files[i].proc_fd = i;
        files[i].proc_fdtype = PROX_FDTYPE_SOCKET;
    }
    return test.badList ? test.badList : (int)(test.length * sizeof(*files));
}

static int fakeFD(int pid, int fd, int flavor, void *data, int size) {
    assert(pid == 42 && fd >= 0 && fd < 257 && flavor == PROC_PIDFDSOCKETINFO);
    assert(size == sizeof(struct socket_fdinfo));
    ++test.reads;
    if (fd == test.faultFD) return size-1;
    ((struct socket_fdinfo *)data)->psi = test.sockets[fd];
    return size;
}

static int fakeLinks(struct ifaddrs **list) {
    *list = test.links;
    ++test.lists;
    return 0;
}
static void releaseLinks(struct ifaddrs *list) {
    assert(list == test.links);
    ++test.frees;
}

static struct socket_info *add(int index, int tcp, int v4) {
    struct socket_info *s = &test.sockets[index];
    test.length = index + 1;
    s->soi_kind = tcp ? SOCKINFO_TCP : SOCKINFO_IN;
    s->soi_protocol = tcp ? IPPROTO_TCP : IPPROTO_UDP;
    s->soi_type = tcp ? SOCK_STREAM : SOCK_DGRAM;
    s->soi_state = SOI_S_ISCONNECTED;
    s->soi_family = v4 ? AF_INET : AF_INET6;
    struct in_sockinfo *ip = &s->soi_proto.pri_in;
    if (tcp) {
        s->soi_proto.pri_tcp.tcpsi_state = TSI_S_ESTABLISHED;
        ip = &s->soi_proto.pri_tcp.tcpsi_ini;
    }
    ip->insi_gencnt = (uint64_t)index + 10;
    ip->insi_vflag = v4 ? INI_IPV4 : INI_IPV6;
    if (v4) ip->insi_laddr.ina_46.i46a_addr4 = test.local4.sin_addr;
    else ip->insi_laddr.ina_6 = test.local6.sin6_addr;
    return s;
}

static YSKConnectionCounts check(int expected) {
    YSKConnectionCounts value;
    memset(&value, 0xff, sizeof(value));
    struct YSKTrafficMap *links = planetBeginLinks();
    assert(planetConnectionCounts(42, links, &value) == expected);
    planetEndLinks(links);
    assert(test.lists == test.frees);
    if (!expected) {
        assert(!value.tcp4 && !value.tcp6 && !value.udp4 && !value.udp6);
        assert(!value.links.first[0] && !value.links.second[0] && !value.partial);
    }
    return value;
}

int main(void) {
    reset();
    YSKConnectionCounts empty;
    assert(!planetConnectionCounts(0, NULL, &empty));
    assert(!planetConnectionCounts(1, NULL, &empty));
    assert(!planetConnectionCounts(42, NULL, NULL));
    assert(!test.startChecks);
    fakeEUID = fakeUID = 0;
    check(0);
    assert(!test.startChecks);
    reset(); fakeEUID = 0; check(0); assert(!test.startChecks);
    reset(); test.owner = 502; check(0); assert(!test.reads);
    reset(); add(0, 1, 0); test.changed = 1; check(0); assert(test.reads == 1);
    reset(); test.badList = -1; check(0);
    reset(); test.badList = 3; check(0);
    reset(); test.badList = 2049 * sizeof(struct proc_fdinfo); check(0);
    reset(); test.length = 0; check(0);

    reset();
    add(0, 1, 1);
    add(1, 1, 0);
    add(2, 0, 1);
    add(3, 0, 0);
    add(4, 1, 1)->soi_proto.pri_tcp.tcpsi_state = TSI_S_LISTEN;
    add(5, 1, 0)->soi_proto.pri_tcp.tcpsi_state = TSI_S_SYN_SENT;
    add(6, 0, 1)->soi_state = 0;
    add(7, 0, 0)->soi_state |= SOI_S_ISDISCONNECTING;
    add(8, 1, 1)->soi_family = AF_UNIX;
    add(9, 0, 0)->soi_type = SOCK_RAW;
    add(10, 0, 0)->soi_protocol = IPPROTO_ICMPV6;
    add(11, 0, 1)->soi_proto.pri_in.insi_gencnt = 12; // duplicate UDP descriptor
    add(12, 1, 0)->soi_proto.pri_tcp.tcpsi_ini.insi_gencnt = 11;
    YSKConnectionCounts value = check(1);
    assert(value.tcp4 == 1 && value.tcp6 == 1 && value.udp4 == 1 && value.udp6 == 1 && !value.partial);
    assert(!strcmp(value.links.first,"en0") && !strcmp(value.links.second,"lo0") && !value.links.unknown);

    reset(); add(0, 1, 1); add(1, 0, 0); test.faultFD = 0;
    value = check(1); assert(value.partial && !value.tcp4 && value.udp6 == 1);
    reset(); add(0, 0, 1)->soi_proto.pri_in.insi_vflag = 3;
    value = check(1); assert(value.partial && !value.udp4);
    reset(); add(0, 0, 1)->soi_proto.pri_in.insi_gencnt = 0;
    assert(check(1).partial);
    reset(); for (int i = 0; i < 257; ++i) add(i, 1, 1);
    value = check(1); assert(value.partial && value.tcp4 == 256 && test.reads == 256);
    reset(); test.length = 2048; assert(check(1).partial);

    reset(); add(0, 1, 1); test.links[0].ifa_flags = 0;
    assert(check(1).links.unknown);
    reset(); add(0, 0, 0); test.links[1].ifa_name = "sensitive-host";
    assert(check(1).links.unknown);
    reset(); add(0, 1, 0); test.links[1].ifa_name = "utun12";
    assert(!strcmp(check(1).links.first,"utun12"));
    reset(); add(0, 0, 1); test.links[1].ifa_addr = test.links[0].ifa_addr;
    assert(check(1).links.unknown);
    reset(); test.local4.sin_addr.s_addr = INADDR_ANY; add(0, 0, 1);
    assert(check(1).links.unknown);
    reset(); test.local6.sin6_addr.s6_addr[15] = 0; add(0, 0, 0);
    assert(check(1).links.unknown);
    reset(); add(0, 0, 1); test.links[1].ifa_next = test.links;
    assert(check(1).links.unknown);
    reset(); add(0, 0, 1);
    assert(planetConnectionCounts(42, NULL, &value) && value.links.unknown && value.udp4 == 1);
    puts("PASS · traffic adapter · fixture-only identity, limits, protocol, deduplication and interface tests");
}
