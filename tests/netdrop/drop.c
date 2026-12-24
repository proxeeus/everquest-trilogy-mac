/* Loaded into the test program: a send whose data is "F<errno>" fails with that error, as the kernel would fail it, and
   what goes to 10.9.8.7 goes to 127.0.0.1. */
#include <arpa/inet.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
static ssize_t drop(int fd, const void *p, size_t n, int fl, const struct sockaddr *a, socklen_t l) {
    if (n > 1 && n < 8 && *(const char *)p == 'F') { char b[8] = {0}; memcpy(b, (const char *)p + 1, n - 1); errno = atoi(b); return -1; }
    struct sockaddr_in i;
    if (a && l == sizeof i && a->sa_family == AF_INET) { memcpy(&i, a, l); if (i.sin_addr.s_addr == inet_addr("10.9.8.7")) { i.sin_addr.s_addr = htonl(INADDR_LOOPBACK); a = (void *)&i; } return sendto(fd, p, n, fl, a, l); }
    return sendto(fd, p, n, fl, a, l);
}
__attribute__((used, section("__DATA,__interpose"))) static const struct { const void *with, *what; } g_i = {(const void *)drop, (const void *)sendto};
