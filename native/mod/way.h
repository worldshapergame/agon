// native/mod/way.h (WS2): the way back out of code that made a mistake, for unit.c (code of mods) and inside.c (their compiler).
// Include it once in a file. REMEMBER(way_back) is 0 at first; GO_BACK(way_back) comes out there again, with 1.
#pragma once
#include <setjmp.h>
#include <stdint.h>

#ifdef _WIN32
// Windows' own longjmp walks through tables of every function on the way, and TinyCC's code has none. clang's built-in one keeps a wrong frame on
// Win64 (zig 0.17.1). So this is a plain one: the registers a function has to keep, the stack, and the way back.
static struct { uint64_t whole[10]; uint8_t decimal[160]; } way_back;
__attribute__((naked, noinline, returns_twice)) static int remember(void *b) {        // b is in rcx
    __asm__("movq %rbx, (%rcx); movq %rbp, 8(%rcx); movq %rdi, 16(%rcx); movq %rsi, 24(%rcx)\n"
            "movq %r12, 32(%rcx); movq %r13, 40(%rcx); movq %r14, 48(%rcx); movq %r15, 56(%rcx)\n"
            "leaq 8(%rsp), %rax; movq %rax, 64(%rcx); movq (%rsp), %rax; movq %rax, 72(%rcx)\n"
            "movups %xmm6, 80(%rcx); movups %xmm7, 96(%rcx); movups %xmm8, 112(%rcx); movups %xmm9, 128(%rcx); movups %xmm10, 144(%rcx)\n"
            "movups %xmm11, 160(%rcx); movups %xmm12, 176(%rcx); movups %xmm13, 192(%rcx); movups %xmm14, 208(%rcx); movups %xmm15, 224(%rcx)\n"
            "xorl %eax, %eax; ret\n");
}
__attribute__((naked, noinline, noreturn)) static void go_back(void *b) {
    __asm__("movq (%rcx), %rbx; movq 8(%rcx), %rbp; movq 16(%rcx), %rdi; movq 24(%rcx), %rsi\n"
            "movq 32(%rcx), %r12; movq 40(%rcx), %r13; movq 48(%rcx), %r14; movq 56(%rcx), %r15; movq 64(%rcx), %rsp\n"
            "movups 80(%rcx), %xmm6; movups 96(%rcx), %xmm7; movups 112(%rcx), %xmm8; movups 128(%rcx), %xmm9; movups 144(%rcx), %xmm10\n"
            "movups 160(%rcx), %xmm11; movups 176(%rcx), %xmm12; movups 192(%rcx), %xmm13; movups 208(%rcx), %xmm14; movups 224(%rcx), %xmm15\n"
            "movl $1, %eax; jmp *72(%rcx)\n");
}
#define REMEMBER(b) remember(&(b))
#define GO_BACK(b) go_back(&(b))
#else
static jmp_buf way_back;
#define REMEMBER(b) _setjmp(b)
#define GO_BACK(b) _longjmp((b), 1)
#endif
