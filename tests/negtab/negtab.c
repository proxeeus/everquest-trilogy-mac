/* A switch whose index is negated after its guard, as in the memcpy and memmove of Microsoft's C library: the last
   0 to 7 dwords of a backward copy go through cmp ecx, 8; jb; neg ecx; jmp [ecx*4 + t], where t is the table's LAST
   entry and the other seven lie below it. EverQuest's eqgame.exe has two (0x521cd2 and 0x5260b2). Linked without
   relocations, as eqgame.exe is, so only the translator's reading of the jump can find the seven cases: before the
   fix it found the one at t, and a copy of 1 to 7 dwords stopped the program with exit code 73.
   The routine here is written for this test; it is not taken from the game or the library. */
#include <windows.h>
#include <stdio.h>
#include <string.h>

/* copy n (0..7) dwords from src to dst, last dword first, the way the library's tail does */
void __cdecl copydown(unsigned *dst, const unsigned *src, unsigned n);
__asm__(
    ".text\n"
    ".globl _copydown\n"
    "_copydown:\n"
    "  push %esi\n"
    "  push %edi\n"
    "  mov 12(%esp), %edi\n"
    "  mov 16(%esp), %esi\n"
    "  mov 20(%esp), %ecx\n"
    "  lea -4(%esi,%ecx,4), %esi\n"     /* both point at the last dword */
    "  lea -4(%edi,%ecx,4), %edi\n"
    "  cmp $8, %ecx\n"
    "  jb 1f\n"
    "  jmp 9f\n"
    "1:\n"
    "  neg %ecx\n"
    "  jmp *nt_end(,%ecx,4)\n"
    "  .p2align 2\n"
    "  .long nt7, nt6, nt5, nt4, nt3, nt2, nt1\n"
    "nt_end:\n"
    "  .long nt0\n"
    "nt7: mov 28(%esi,%ecx,4), %eax\n mov %eax, 28(%edi,%ecx,4)\n"
    "nt6: mov 24(%esi,%ecx,4), %eax\n mov %eax, 24(%edi,%ecx,4)\n"
    "nt5: mov 20(%esi,%ecx,4), %eax\n mov %eax, 20(%edi,%ecx,4)\n"
    "nt4: mov 16(%esi,%ecx,4), %eax\n mov %eax, 16(%edi,%ecx,4)\n"
    "nt3: mov 12(%esi,%ecx,4), %eax\n mov %eax, 12(%edi,%ecx,4)\n"
    "nt2: mov 8(%esi,%ecx,4), %eax\n mov %eax, 8(%edi,%ecx,4)\n"
    "nt1: mov 4(%esi,%ecx,4), %eax\n mov %eax, 4(%edi,%ecx,4)\n"
    "nt0:\n"
    "9:\n"
    "  pop %edi\n"
    "  pop %esi\n"
    "  ret\n");

int WINAPI WinMain(HINSTANCE a, HINSTANCE b, LPSTR c, int d) {
    int bad = 0;
    for (unsigned n = 0; n < 8; n++) {
        unsigned buf[12], want[12];
        for (unsigned i = 0; i < 12; i++) buf[i] = want[i] = 0x1000 + i;
        /* overlapping, destination above the source: what makes memmove copy backwards */
        for (unsigned i = n; i-- > 0;) want[2 + i] = want[1 + i];
        copydown(buf + 2, buf + 1, n);
        int ok = !memcmp(buf, want, sizeof buf);
        fprintf(stderr, "negtab: %u dwords %s\n", n, ok ? "ok" : "WRONG");
        bad += !ok;
    }
    fprintf(stderr, bad ? "negtab: FAIL\n" : "negtab: PASS\n");
    fflush(stderr);
    ExitProcess(bad != 0);
}
