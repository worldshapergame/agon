// native/net/socket.c (WS8): UDP sockets for Linux, Android and Windows. Nothing here blocks; names are looked up in a thread.
#include "../abi.h"
#include <SDL3/SDL.h>
#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>
#include <mswsock.h>
typedef SOCKET Socket;
#define NONE INVALID_SOCKET
#define close_socket closesocket
typedef int Size;
#else
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netdb.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>
#ifdef __linux__
#include <linux/errqueue.h>
#endif
typedef int Socket;
#define NONE (-1)
#define close_socket close
typedef socklen_t Size;
#endif

enum { MOST = 32, PACKET = 2048 };
static struct { Socket socket; bool used, six; int refused; } sockets[MOST];

static bool start(void) {
#ifdef _WIN32
    static bool started;
    if (!started) { WSADATA data; started = WSAStartup(MAKEWORD(2, 2), &data) == 0; }
    return started;
#else
    return true;
#endif
}
static bool good(int32_t n) { return n >= 0 && n < MOST && sockets[n].used; }
static void set(Socket s, int level, int what, int value) { setsockopt(s, level, what, (const char *)&value, sizeof value); }

// ── Addresses ───────────────────────────────────────────────────────────────────────────

static const uint8_t FOUR[12] = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff };       // IPv4 inside IPv6
static NetAddress address_of(const struct sockaddr *a) {
    NetAddress out;
    memset(&out, 0, sizeof out);
    if (a->sa_family == AF_INET) {
        const struct sockaddr_in *four = (const struct sockaddr_in *)a;
        memcpy(out.ip, FOUR, 12);
        memcpy(out.ip + 12, &four->sin_addr, 4);
        out.port = ntohs(four->sin_port);
    } else if (a->sa_family == AF_INET6) {
        const struct sockaddr_in6 *six = (const struct sockaddr_in6 *)a;
        memcpy(out.ip, &six->sin6_addr, 16);
        out.port = ntohs(six->sin6_port);
    }
    return out;
}
static Size address_to(const NetAddress *from, bool six, struct sockaddr_storage *out) {       // 0: this socket cannot reach it
    memset(out, 0, sizeof *out);
    if (six) {
        struct sockaddr_in6 *a = (struct sockaddr_in6 *)out;
        a->sin6_family = AF_INET6;
        a->sin6_port = htons(from->port);
        memcpy(&a->sin6_addr, from->ip, 16);
        return sizeof *a;
    }
    if (memcmp(from->ip, FOUR, 12) != 0) return 0;
    struct sockaddr_in *a = (struct sockaddr_in *)out;
    a->sin_family = AF_INET;
    a->sin_port = htons(from->port);
    memcpy(&a->sin_addr, from->ip + 12, 4);
    return sizeof *a;
}

// ── Sockets ─────────────────────────────────────────────────────────────────────────────

static Socket try_open(bool six, int32_t port, bool beacon) {
    Socket s = socket(six ? AF_INET6 : AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (s == NONE) return NONE;
    if (six) set(s, IPPROTO_IPV6, IPV6_V6ONLY, 0);
    if (beacon) {
        set(s, SOL_SOCKET, SO_REUSEADDR, 1);
#ifdef SO_REUSEPORT
        set(s, SOL_SOCKET, SO_REUSEPORT, 1);
#endif
        set(s, SOL_SOCKET, SO_BROADCAST, 1);
    } else {
        set(s, SOL_SOCKET, SO_RCVBUF, 4 << 20);                        // a download goes on while the game compiles a shader
        set(s, SOL_SOCKET, SO_SNDBUF, 1 << 20);
    }
    NetAddress any;
    memset(&any, 0, sizeof any);
    if (!six) memcpy(any.ip, FOUR, 12);
    any.port = (uint16_t)port;
    struct sockaddr_storage a;
    Size size = address_to(&any, six, &a);
#ifdef _WIN32
    u_long one = 1;
    DWORD bytes = 0;
    BOOL off = FALSE;
    WSAIoctl(s, SIO_UDP_CONNRESET, &off, sizeof off, NULL, 0, &bytes, NULL, NULL);       // a guest that is gone must not close the host's socket
    bool ready = ioctlsocket(s, FIONBIO, &one) == 0;
#else
    bool ready = fcntl(s, F_SETFL, fcntl(s, F_GETFL, 0) | O_NONBLOCK) == 0 && fcntl(s, F_SETFD, FD_CLOEXEC) == 0;
#endif
    if (ready && bind(s, (struct sockaddr *)&a, size) == 0) return s;
    close_socket(s);
    return NONE;
}
int32_t net_open(int32_t port, bool beacon) {
    if (!start() || port < 0 || port > 65535) return -1;
    for (int32_t n = 0; n < MOST; n++) {
        if (sockets[n].used) continue;
        bool six = !beacon;
        Socket s = six ? try_open(true, port, beacon) : NONE;
        if (s == NONE) { six = false; s = try_open(false, port, beacon); }
        if (s == NONE) return -1;
        sockets[n].socket = s;
        sockets[n].six = six;
        sockets[n].used = true;
        sockets[n].refused = 0;
        return n;
    }
    return -1;
}
int32_t net_port(int32_t n) {
    struct sockaddr_storage a;
    Size size = sizeof a;
    if (!good(n) || getsockname(sockets[n].socket, (struct sockaddr *)&a, &size) != 0) return 0;
    return address_of((struct sockaddr *)&a).port;
}
void net_close(int32_t n) {
    if (!good(n)) return;
    close_socket(sockets[n].socket);
    sockets[n].used = false;
}
bool net_send(int32_t n, const NetAddress *to, Bytes bytes) {
    struct sockaddr_storage a;
    if (!good(n) || bytes.len <= 0 || bytes.len > PACKET) return false;
    Size size = address_to(to, sockets[n].six, &a);
    return size > 0 && sendto(sockets[n].socket, (const char *)bytes.data, (size_t)bytes.len, 0, (struct sockaddr *)&a, size) == bytes.len;
}
int32_t net_receive(int32_t n, NetAddress *from, Out out) {
    if (!good(n)) return -1;
    char packet[PACKET];
    for (int tries = 0; tries < 64; tries++) {
        struct sockaddr_storage a;
        Size size = sizeof a;
        long got = (long)recvfrom(sockets[n].socket, packet, sizeof packet, 0, (struct sockaddr *)&a, &size);
        if (got > 0) {
            *from = address_of((struct sockaddr *)&a);
            out_bytes(out, packet, got);
            return (int32_t)got;
        }
#ifdef _WIN32
        int why = WSAGetLastError();
        if (got < 0 && why == WSAECONNRESET) sockets[n].refused++;
        if (got < 0 && why != WSAECONNRESET && why != WSAEMSGSIZE && why != WSAENETRESET) return -1;
#else
        if (got < 0 && errno != EINTR && errno != ECONNREFUSED && errno != EHOSTUNREACH && errno != ENETUNREACH) return -1;       // an answer to an older packet: look for the next one
#endif
    }
    return -1;
}

// The program at the other end has died, but its device is still there: then that device answers our packets with "nobody listens at this port" (ICMP).
// Some firewalls keep this answer back. So it proves that a program is gone, and its absence proves nothing.
void net_hear_refusals(int32_t n, bool on) {
    if (!good(n)) return;
    sockets[n].refused = 0;
#if defined(_WIN32)
    BOOL yes = on;
    DWORD bytes = 0;
    WSAIoctl(sockets[n].socket, SIO_UDP_CONNRESET, &yes, sizeof yes, NULL, 0, &bytes, NULL, NULL);
#elif defined(__linux__)
    set(sockets[n].socket, IPPROTO_IP, IP_RECVERR, on);                // also for a socket of IPv6: its packets to IPv4 are answered in IPv4
    if (sockets[n].six) set(sockets[n].socket, IPPROTO_IPV6, IPV6_RECVERR, on);
#endif
}
int32_t net_refusals(int32_t n, const NetAddress *of) {
    if (!good(n)) return 0;
    int many = sockets[n].refused;                                     // Windows: counted in net_receive. It does not say who answered
    sockets[n].refused = 0;
#if defined(__linux__)
    for (int tries = 0; tries < 64; tries++) {
        struct sockaddr_storage a;
        char packet[64], notes[512];
        struct iovec part = {packet, sizeof packet};
        struct msghdr m = {.msg_name = &a, .msg_namelen = sizeof a, .msg_iov = &part, .msg_iovlen = 1, .msg_control = notes, .msg_controllen = sizeof notes};
        if (recvmsg(sockets[n].socket, &m, MSG_ERRQUEUE | MSG_DONTWAIT) < 0) break;
        NetAddress to = address_of((struct sockaddr *)&a);             // where our packet was going
        if (memcmp(&to, of, sizeof to) != 0) continue;
        for (struct cmsghdr *c = CMSG_FIRSTHDR(&m); c; c = CMSG_NXTHDR(&m, c)) {
            if (!(c->cmsg_level == IPPROTO_IP && c->cmsg_type == IP_RECVERR) && !(c->cmsg_level == IPPROTO_IPV6 && c->cmsg_type == IPV6_RECVERR)) continue;
            struct sock_extended_err e;
            memcpy(&e, CMSG_DATA(c), sizeof e);
            if (e.ee_errno == ECONNREFUSED && (e.ee_origin == SO_EE_ORIGIN_ICMP || e.ee_origin == SO_EE_ORIGIN_ICMP6)) many++;
        }
    }
#else
    (void)of;
#endif
    return many;
}

// ── The networks this device is in ──────────────────────────────────────────────────────

typedef void (*Each)(void *data, const struct sockaddr *own, uint32_t everybody);      // everybody: the IPv4 address that reaches all, 0: none
static void each_network(Each each, void *data) {
#ifdef _WIN32
    ULONG bytes = 65536;
    IP_ADAPTER_ADDRESSES *all = SDL_malloc(bytes);
    if (!all) return;
    if (GetAdaptersAddresses(AF_UNSPEC, GAA_FLAG_SKIP_DNS_SERVER | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_ANYCAST, NULL, all, &bytes) == NO_ERROR) {
        for (IP_ADAPTER_ADDRESSES *a = all; a; a = a->Next) {
            if (a->OperStatus != IfOperStatusUp || a->IfType == IF_TYPE_SOFTWARE_LOOPBACK) continue;
            for (IP_ADAPTER_UNICAST_ADDRESS *u = a->FirstUnicastAddress; u; u = u->Next) {
                uint32_t everybody = 0;
                if (u->Address.lpSockaddr->sa_family == AF_INET && u->OnLinkPrefixLength > 0 && u->OnLinkPrefixLength < 31) {
                    uint32_t own = ntohl(((struct sockaddr_in *)u->Address.lpSockaddr)->sin_addr.s_addr);
                    everybody = htonl(own | (0xffffffffu >> u->OnLinkPrefixLength));
                }
                each(data, u->Address.lpSockaddr, everybody);
            }
        }
    }
    SDL_free(all);
#else
    struct ifaddrs *all = NULL;
    if (getifaddrs(&all) != 0) return;
    for (struct ifaddrs *a = all; a; a = a->ifa_next) {
        if (!a->ifa_addr || !(a->ifa_flags & IFF_UP) || (a->ifa_flags & IFF_LOOPBACK)) continue;
        uint32_t everybody = 0;
        if (a->ifa_addr->sa_family == AF_INET && (a->ifa_flags & IFF_BROADCAST) && a->ifa_netmask) {
            uint32_t mask = ((struct sockaddr_in *)a->ifa_netmask)->sin_addr.s_addr;
            everybody = ((struct sockaddr_in *)a->ifa_addr)->sin_addr.s_addr | ~mask;
        }
        if (a->ifa_addr->sa_family == AF_INET || a->ifa_addr->sa_family == AF_INET6) each(data, a->ifa_addr, everybody);
    }
    freeifaddrs(all);
#endif
}
static void add_own(void *data, const struct sockaddr *own, uint32_t everybody) {
    (void)everybody;
    NetAddress a = address_of(own);
    a.port = 0;
    if (a.ip[0] == 0xfe && (a.ip[1] & 0xc0) == 0x80) return;             // only good on one cable, and only with its name
    out_add(*(Out *)data, &a, 1, sizeof a);
}
void net_own_addresses(Out addresses) { if (start()) each_network(add_own, &addresses); }

typedef struct { int32_t socket, port; Bytes bytes; int sent; } Shout;
static void shout_to(Shout *s, uint32_t everybody) {
    NetAddress to;
    memcpy(to.ip, FOUR, 12);
    memcpy(to.ip + 12, &everybody, 4);
    to.port = (uint16_t)s->port;
    s->sent += net_send(s->socket, &to, s->bytes);
}
static void shout_network(void *data, const struct sockaddr *own, uint32_t everybody) { (void)own; if (everybody) shout_to(data, everybody); }
bool net_shout(int32_t socket, int32_t port, Bytes bytes) {
    Shout s = { socket, port, bytes, 0 };
    each_network(shout_network, &s);
    if (s.sent == 0) shout_to(&s, 0xffffffffu);                          // no list of networks: whatever the system thinks is everybody
    shout_to(&s, htonl(0x7fffffffu));                                    // other programs on this device
    return s.sent > 0;
}

// ── Names ───────────────────────────────────────────────────────────────────────────────

enum { QUESTIONS = 4, ANSWERS = 8 };
typedef struct { char name[256], port[8]; int32_t number; } Question;
static struct { SDL_AtomicInt number, count; NetAddress found[ANSWERS]; } answers[QUESTIONS];     // count 0: still looking
static int32_t asked;

static int resolve(const char *name, const char *port, int flags, NetAddress *out) {     // how many, -1: none
    struct addrinfo want, *all = NULL;
    memset(&want, 0, sizeof want);
    want.ai_family = AF_UNSPEC;
    want.ai_socktype = SOCK_DGRAM;
    want.ai_flags = flags;
    if (getaddrinfo(name, port, &want, &all) != 0) return -1;
    int n = 0;
    for (struct addrinfo *a = all; a && n < ANSWERS; a = a->ai_next) {
        if (a->ai_family == AF_INET || a->ai_family == AF_INET6) out[n++] = address_of(a->ai_addr);
    }
    freeaddrinfo(all);
    return n ? n : -1;
}
static int SDLCALL look(void *data) {
    Question *q = data;
    NetAddress found[ANSWERS];
    int n = resolve(q->name, q->port, 0, found);
    int at = q->number % QUESTIONS;
    if (SDL_GetAtomicInt(&answers[at].number) == q->number) {              // nobody asked something newer in the meantime
        if (n > 0) memcpy(answers[at].found, found, (size_t)n * sizeof found[0]);
        SDL_SetAtomicInt(&answers[at].count, n);
    }
    SDL_free(q);
    return 0;
}
int32_t net_look_up(Bytes name, int32_t port) {
    int32_t number = ++asked;
    int at = number % QUESTIONS;
    SDL_SetAtomicInt(&answers[at].number, number);
    SDL_SetAtomicInt(&answers[at].count, 0);
    Question *q = start() && name.len > 0 && name.len < 256 ? SDL_calloc(1, sizeof *q) : NULL;
    if (!q) { SDL_SetAtomicInt(&answers[at].count, -1); return number; }
    memcpy(q->name, name.data, (size_t)name.len);
    SDL_snprintf(q->port, sizeof q->port, "%d", (int)port);
    q->number = number;
    NetAddress found[ANSWERS];
    int n = resolve(q->name, q->port, AI_NUMERICHOST, found);              // numbers need nobody else
    if (n > 0) {
        memcpy(answers[at].found, found, (size_t)n * sizeof found[0]);
        SDL_SetAtomicInt(&answers[at].count, n);
        SDL_free(q);
        return number;
    }
    SDL_Thread *thread = SDL_CreateThread(look, "agon-names", q);
    if (thread) SDL_DetachThread(thread);
    else { SDL_free(q); SDL_SetAtomicInt(&answers[at].count, -1); }
    return number;
}
int32_t net_found(int32_t question, Out addresses) {
    int at = question % QUESTIONS;
    if (question <= 0 || SDL_GetAtomicInt(&answers[at].number) != question) return -1;
    int n = SDL_GetAtomicInt(&answers[at].count);
    out_add(addresses, answers[at].found, n > 0 ? n : 0, sizeof(NetAddress));
    return n;
}
