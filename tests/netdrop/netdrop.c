/* What a UDP send says while the network is away. EverQuest's client ends the session when one sendto fails with
   anything but WSAEWOULDBLOCK (004f7760, 004f4280), so a short outage must look like lost packets.
   drop.c, loaded into the program, makes a send fail when its data is "F<errno>", and brings what goes to 10.9.8.7
   (the server here) to 127.0.0.1. The client also wakes its own threads through 127.0.0.1, which works all along. */
#include <winsock.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int bad;
static void ok(const char *what, int good) { fprintf(stderr, "netdrop: %s %s\n", good ? "ok  " : "FAIL", what); if (!good) bad = 1; }
static SOCKET u, r; static struct sockaddr_in to, self;
static int put(const char *s) { WSASetLastError(0); return sendto(u, s, strlen(s), 0, (struct sockaddr *)&to, sizeof to); }
static int got(const char *want) {      /* the next datagram to arrive is this one */
    char b[64]; fd_set f; struct timeval t = {2, 0}; FD_ZERO(&f); FD_SET(r, &f);
    if (select(0, &f, 0, 0, &t) != 1) return 0;
    int n = recvfrom(r, b, sizeof b - 1, 0, 0, 0); if (n < 0) return 0; b[n] = 0; return !strcmp(b, want);
}

static int wake(void) { return sendto(u, "wake", 4, 0, (struct sockaddr *)&self, sizeof self) == 4 && got("wake"); }

int WINAPI WinMain(HINSTANCE a, HINSTANCE b, LPSTR c, int d) {
    static const struct { int e; const char *name; } away[] = {{49, "EADDRNOTAVAIL"}, {50, "ENETDOWN"}, {51, "ENETUNREACH"}, {55, "ENOBUFS"}, {64, "EHOSTDOWN"}, {65, "EHOSTUNREACH"}};
    WSADATA w; int l = sizeof to, i; char s[16], what[80];
    WSAStartup(0x101, &w);
    u = socket(AF_INET, SOCK_DGRAM, 0); r = socket(AF_INET, SOCK_DGRAM, 0);
    memset(&to, 0, sizeof to); to.sin_family = AF_INET; to.sin_addr.s_addr = inet_addr("127.0.0.1");
    bind(r, (struct sockaddr *)&to, sizeof to); getsockname(r, (struct sockaddr *)&to, &l);
    self = to; to.sin_addr.s_addr = inet_addr("10.9.8.7");

    ok("no network from the start is an error", wake() && put("F51") == -1 && WSAGetLastError() == WSAENETUNREACH);
    ok("a datagram arrives", put("one") == 3 && got("one"));
    for (i = 0; i < 6; i++) {
        sprintf(s, "F%d", away[i].e); sprintf(what, "%s after that counts as a lost packet", away[i].name);
        ok(what, put(s) == (int)strlen(s));
    }
    ok("the next datagram arrives, and none of the lost ones", put("two") == 3 && got("two"));
    ok("a full socket still says so", put("F35") == -1 && WSAGetLastError() == WSAEWOULDBLOCK);
    ok("a fault of the caller is still an error", put("F22") == -1 && WSAGetLastError() == WSAEINVAL);
    {   /* a TCP socket: nothing resends what a stream loses */
        SOCKET t = socket(AF_INET, SOCK_STREAM, 0);
        WSASetLastError(0); ok("a stream still reports it", sendto(t, "F51", 3, 0, 0, 0) == -1 && WSAGetLastError() == WSAENETUNREACH);
        closesocket(t);
    }
    put("three"); got("three"); 
    for (i = 0; i < 31; i++) { if (i == 5) ok("5 seconds away is still a lost packet", put("F51") == 3); wake(); Sleep(1000); }
    ok("away for over 30 seconds is an error", put("F51") == -1 && WSAGetLastError() == WSAENETUNREACH);
    ok("and it works again afterwards", put("four") == 4 && got("four") && put("F51") == 3);
    fprintf(stderr, "netdrop: %s\n", bad ? "FAIL" : "PASS");
    ExitProcess(bad); return bad;
}
