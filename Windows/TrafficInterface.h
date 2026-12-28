#pragma once
#include <sys/socket.h>
#include <sys/proc_info.h>
#include <net/if.h>
#include <netinet/in.h>
#include <ifaddrs.h>
#include <string.h>

// Keep the address list inside this C adapter. Only interface names reach the UI.
struct YSKTrafficMap;
static inline struct YSKTrafficMap *planetBeginLinks(void) {
    struct ifaddrs *list = NULL;
    return getifaddrs(&list) == 0 ? (struct YSKTrafficMap *)list : NULL;
}

static inline void planetEndLinks(struct YSKTrafficMap *map) {
    if (map) freeifaddrs((struct ifaddrs *)map);
}

typedef struct {
    char first[IFNAMSIZ], second[IFNAMSIZ];
    uint8_t more, unknown;
} YSKTrafficLinks;

// A local address can indicate its owning interface, not the egress route or Wi-Fi name.
// Ignore wildcard addresses, ambiguous mappings and arbitrary user-defined names.
static inline const char *planetMatchLink(const struct YSKTrafficMap *map, const struct in_sockinfo *ip, int ipv4) {
    const char *match = NULL;
    unsigned int examined = 0;
    for (const struct ifaddrs *entry = (const struct ifaddrs *)map; entry; entry = entry->ifa_next) {
        if (++examined > 512) return NULL;
        const struct sockaddr *addr = entry->ifa_addr;
        if (!addr || !(entry->ifa_flags & IFF_UP)) continue;
        if (ipv4) {
            if (addr->sa_family != AF_INET || addr->sa_len < sizeof(struct sockaddr_in)) continue;
            const struct in_addr local = ((const struct sockaddr_in *)addr)->sin_addr;
            if (local.s_addr == INADDR_ANY || local.s_addr != ip->insi_laddr.ina_46.i46a_addr4.s_addr) continue;
        } else {
            if (addr->sa_family != AF_INET6 || addr->sa_len < sizeof(struct sockaddr_in6)) continue;
            const struct in6_addr *local = &((const struct sockaddr_in6 *)addr)->sin6_addr;
            if (IN6_IS_ADDR_UNSPECIFIED(local) || !IN6_ARE_ADDR_EQUAL(local, &ip->insi_laddr.ina_6)) continue;
        }
        const char *name = entry->ifa_name;
        if (!name || strnlen(name, IFNAMSIZ) >= IFNAMSIZ || (match && strcmp(match, name))) return NULL;
        static const char *const types[] = {"en", "lo", "utun", "bridge", "awdl", "llw", "pdp_ip", "ipsec", "gif"};
        int allowed = 0;
        for (size_t i = 0; i < sizeof(types)/sizeof(*types); ++i) {
            size_t prefix = strlen(types[i]);
            if (strncmp(name, types[i], prefix)) continue;
            const char *digits = name + prefix;
            size_t count = strspn(digits, "0123456789");
            if (count && count <= 5 && !digits[count]) allowed = 1;
        }
        if (!allowed) return NULL;
        match = name;
    }
    return match;
}

static inline void planetAddLink(YSKTrafficLinks *links, const char *name) {
    if (!name) { links->unknown = 1; return; }
    if (!strcmp(links->first, name) || !strcmp(links->second, name)) return;
    if (!links->first[0]) strlcpy(links->first, name, IFNAMSIZ);
    else if (!links->second[0]) strlcpy(links->second, name, IFNAMSIZ);
    else links->more = 1;
}
