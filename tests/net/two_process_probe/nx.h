/* Throwaway socket layer for the WS8 probe: loopback UDP, never blocks except in nx_wait. */
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>
static int64_t nx_open(int64_t port) {
    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    if (fd < 0) return -1;
    struct sockaddr_in a; memset(&a, 0, sizeof a);
    a.sin_family = AF_INET; a.sin_port = htons((uint16_t)port); a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(fd, (struct sockaddr *)&a, sizeof a) || fcntl(fd, F_SETFL, O_NONBLOCK)) { close(fd); return -1; }
    return fd;
}
static void nx_close(int64_t s) { close((int)s); }
static int64_t nx_send(int64_t s, int64_t addr, sl_u8 d) {
    struct sockaddr_in a; memset(&a, 0, sizeof a);
    a.sin_family = AF_INET; a.sin_port = htons((uint16_t)(addr & 0xFFFF)); a.sin_addr.s_addr = htonl((uint32_t)(addr >> 16));
    return sendto((int)s, d.data, (size_t)d.len, 0, (struct sockaddr *)&a, sizeof a);
}
static int64_t nx_recv(int64_t s, gs_rref out) {
    char b[2048]; struct sockaddr_in a; socklen_t n = sizeof a;
    ssize_t k = recvfrom((int)s, b, sizeof b, 0, (struct sockaddr *)&a, &n);
    if (k < 0) return -1;
    gs_bld_append(out, b, (int64_t)k);
    return ((int64_t)ntohl(a.sin_addr.s_addr) << 16) | ntohs(a.sin_port);
}
static void nx_wait(int64_t s, int64_t ms) { struct pollfd p = { (int)s, POLLIN, 0 }; poll(&p, 1, (int)ms); }
