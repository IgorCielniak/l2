# Of l2s.sl, the compiler, which imports this file in its place: running machine code,
# memory, output, errors.

# ---- Running machine code ---------------------------------------------------------

# The machine code at code run with sp as its data stack
# (r12) and rp as its return stack (r13); the data stack it leaves.
[*, code:any, sp:any | rp:any] -> [* | sp:any]
:asm native-run {
    mov rax, [r12]
    mov rdx, [r12 + 8]
    mov rcx, [r12 + 16]
    add r12, 24
    push r12
    push r13
    push r14
    push r15
    push rbp
    push rbx
    mov r12, rdx
    mov r13, rax
    call rcx
    mov rax, r12
    pop rbx
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    sub r12, 8
    mov [r12], rax
} ;

# A fault's handler (SIGSEGV, SIGBUS): the word in fault-word runs, on
# the signal's stack (it does not return)
[*] -> [*]
:asm fault-entry {
    and rsp, -16
    mov rax, [rsi + 16]
    mov [rel l2s_vars + 0x37f0], rax
    mov rax, [rel l2s_vars + 0x568]
    call rax
} ;

# SIGPROF's handler (--ct-time-limit), each 0.1 s of l2s's CPU time: one
# tick more when compile-time code runs (ct-calls above ct-tbase); at the
# limit's ticks (ct-tmax), the word in l2s_vars + 0x3508 runs, on the
# signal's stack (it does not return); else back to the code it stopped.
[*] -> [*]
:asm prof-entry {
    mov rax, [rel l2s_vars + 0x4e8]
    cmp rax, [rel l2s_vars + 0x4710]
    jle .out
    mov rax, [rel l2s_vars + 0x4708]
    inc rax
    mov [rel l2s_vars + 0x4708], rax
    cmp rax, [rel l2s_vars + 0x4718]
    jl .out
    and rsp, -16
    mov rax, [rel l2s_vars + 0x3508]
    call rax
.out:
} ;

# Where prof-entry returns to: the code the signal stopped (rt_sigreturn).
[*] -> [*]
:asm prof-restorer {
    mov eax, 15
    syscall
} ;


# l2s's variables: a cell each, in its bss, and the globals of its files
# (libl2s keeps all of them for each of its contexts: from l2s_vars to
# l2s_vars_end, and from l2s-globals to l2s-globals-end)
[*] -> [*]
word l2s-vars-decl "alignb 16\nl2s_vars: resb 0x4ba0" ct-output-append-bss end
compile-only
compile-time l2s-vars-decl
# (not of a session: a finished context's mapping, for the next of any, 0:
# none; see ct-native-stub)
global ctx-spare

global l2s-globals

# ---- Memory ----------------------------------------------------------------
#
# l2s's tables and buffers are one region of 0x39f800000 bytes, at the
# address the kernel gives it (kept in l2s-base: 0x20000000 asked for, free
# in l2s and in the helper calling C functions, which maps the region at
# the same address and has its libraries high), given pages as they are
# used.  Each table has a slot of its own there (8 times what it once had,
# 64 MiB at least), its word the slot's address (set by tables-place); the
# slot's next to last page is a guard, so that a table that fills its slot stops
# l2s with its name (on-fault) rather than writing over the next one.  After
# the tables, at 0x34f800000: the code compile-time :asm words run, then
# their data.  After it, at 0x39f800000, 16 GiB: the memory compile-time
# code maps (an anonymous private mmap, served from there: see cth-mmap),
# which C functions the helper runs see too.  l2s's variables are in its
# own bss (l2s_vars).

# the region's address (a cell of l2s's own, not in it)
[*] -> [* | p:ptr:rax]
inline :asm l2s-base { lea rax, [rel l2s_vars + 0x3ff8] } ;

# where the last fault was (fault-entry's)
[*] -> [* | p:ptr:rax]
inline :asm fault-addr { lea rax, [rel l2s_vars + 0x37f0] } ;

# Each table's word set to its slot in the region (l2s-base's).
[*] -> [*]
:asm tables-place {
    mov rax, [rel l2s_vars + 0x3ff8]
    mov rcx, 0x0
    add rcx, rax
    mov [rel l2s_vars + 0x3000], rcx
    mov rcx, 0x4000000
    add rcx, rax
    mov [rel l2s_vars + 0x3008], rcx
    mov rcx, 0x8000000
    add rcx, rax
    mov [rel l2s_vars + 0x3010], rcx
    mov rcx, 0xc000000
    add rcx, rax
    mov [rel l2s_vars + 0x3018], rcx
    mov rcx, 0x10000000
    add rcx, rax
    mov [rel l2s_vars + 0x3020], rcx
    mov rcx, 0x16000000
    add rcx, rax
    mov [rel l2s_vars + 0x3028], rcx
    mov rcx, 0x26000000
    add rcx, rax
    mov [rel l2s_vars + 0x3030], rcx
    mov rcx, 0x66000000
    add rcx, rax
    mov [rel l2s_vars + 0x3038], rcx
    mov rcx, 0xe6000000
    add rcx, rax
    mov [rel l2s_vars + 0x3040], rcx
    mov rcx, 0xea000000
    add rcx, rax
    mov [rel l2s_vars + 0x3048], rcx
    mov rcx, 0xee000000
    add rcx, rax
    mov [rel l2s_vars + 0x3050], rcx
    mov rcx, 0xf2000000
    add rcx, rax
    mov [rel l2s_vars + 0x3058], rcx
    mov rcx, 0xf6000000
    add rcx, rax
    mov [rel l2s_vars + 0x3060], rcx
    mov rcx, 0xfa000000
    add rcx, rax
    mov [rel l2s_vars + 0x3068], rcx
    mov rcx, 0xfe000000
    add rcx, rax
    mov [rel l2s_vars + 0x3070], rcx
    mov rcx, 0x102000000
    add rcx, rax
    mov [rel l2s_vars + 0x3078], rcx
    mov rcx, 0x106000000
    add rcx, rax
    mov [rel l2s_vars + 0x3080], rcx
    mov rcx, 0x10a000000
    add rcx, rax
    mov [rel l2s_vars + 0x3088], rcx
    mov rcx, 0x10e000000
    add rcx, rax
    mov [rel l2s_vars + 0x3090], rcx
    mov rcx, 0x112000000
    add rcx, rax
    mov [rel l2s_vars + 0x3098], rcx
    mov rcx, 0x116000000
    add rcx, rax
    mov [rel l2s_vars + 0x30a0], rcx
    mov rcx, 0x122000000
    add rcx, rax
    mov [rel l2s_vars + 0x30b8], rcx
    mov rcx, 0x132000000
    add rcx, rax
    mov [rel l2s_vars + 0x30c0], rcx
    mov rcx, 0x136000000
    add rcx, rax
    mov [rel l2s_vars + 0x30c8], rcx
    mov rcx, 0x13a000000
    add rcx, rax
    mov [rel l2s_vars + 0x30d0], rcx
    mov rcx, 0x13e000000
    add rcx, rax
    mov [rel l2s_vars + 0x30d8], rcx
    mov rcx, 0x142000000
    add rcx, rax
    mov [rel l2s_vars + 0x30e0], rcx
    mov rcx, 0x146000000
    add rcx, rax
    mov [rel l2s_vars + 0x30e8], rcx
    mov rcx, 0x14a000000
    add rcx, rax
    mov [rel l2s_vars + 0x30f0], rcx
    mov rcx, 0x14e000000
    add rcx, rax
    mov [rel l2s_vars + 0x30f8], rcx
    mov rcx, 0x152000000
    add rcx, rax
    mov [rel l2s_vars + 0x3100], rcx
    mov rcx, 0x156000000
    add rcx, rax
    mov [rel l2s_vars + 0x3108], rcx
    mov rcx, 0x15a000000
    add rcx, rax
    mov [rel l2s_vars + 0x3110], rcx
    mov rcx, 0x15e000000
    add rcx, rax
    mov [rel l2s_vars + 0x3118], rcx
    mov rcx, 0x1de000000
    add rcx, rax
    mov [rel l2s_vars + 0x3120], rcx
    mov rcx, 0x1e2000000
    add rcx, rax
    mov [rel l2s_vars + 0x3128], rcx
    mov rcx, 0x1e6000000
    add rcx, rax
    mov [rel l2s_vars + 0x3130], rcx
    mov rcx, 0x1ea000000
    add rcx, rax
    mov [rel l2s_vars + 0x3138], rcx
    mov rcx, 0x1ee000000
    add rcx, rax
    mov [rel l2s_vars + 0x3140], rcx
    mov rcx, 0x1f2000000
    add rcx, rax
    mov [rel l2s_vars + 0x3148], rcx
    mov rcx, 0x1f6000000
    add rcx, rax
    mov [rel l2s_vars + 0x3150], rcx
    mov rcx, 0x1fa000000
    add rcx, rax
    mov [rel l2s_vars + 0x3158], rcx
    mov rcx, 0x1fe000000
    add rcx, rax
    mov [rel l2s_vars + 0x3160], rcx
    mov rcx, 0x202000000
    add rcx, rax
    mov [rel l2s_vars + 0x3168], rcx
    mov rcx, 0x206000000
    add rcx, rax
    mov [rel l2s_vars + 0x3170], rcx
    mov rcx, 0x20b000000
    add rcx, rax
    mov [rel l2s_vars + 0x3178], rcx
    mov rcx, 0x213000000
    add rcx, rax
    mov [rel l2s_vars + 0x3180], rcx
    mov rcx, 0x21b000000
    add rcx, rax
    mov [rel l2s_vars + 0x3188], rcx
    mov rcx, 0x223000000
    add rcx, rax
    mov [rel l2s_vars + 0x3190], rcx
    mov rcx, 0x22b000000
    add rcx, rax
    mov [rel l2s_vars + 0x3198], rcx
    mov rcx, 0x22f000000
    add rcx, rax
    mov [rel l2s_vars + 0x31a0], rcx
    mov rcx, 0x233000000
    add rcx, rax
    mov [rel l2s_vars + 0x31a8], rcx
    mov rcx, 0x237000000
    add rcx, rax
    mov [rel l2s_vars + 0x31b0], rcx
    mov rcx, 0x23b000000
    add rcx, rax
    mov [rel l2s_vars + 0x31b8], rcx
    mov rcx, 0x23f000000
    add rcx, rax
    mov [rel l2s_vars + 0x31c0], rcx
    mov rcx, 0x243000000
    add rcx, rax
    mov [rel l2s_vars + 0x31c8], rcx
    mov rcx, 0x247000000
    add rcx, rax
    mov [rel l2s_vars + 0x31d0], rcx
    mov rcx, 0x24b000000
    add rcx, rax
    mov [rel l2s_vars + 0x31d8], rcx
    mov rcx, 0x24f000000
    add rcx, rax
    mov [rel l2s_vars + 0x31e0], rcx
    mov rcx, 0x253000000
    add rcx, rax
    mov [rel l2s_vars + 0x31e8], rcx
    mov rcx, 0x257000000
    add rcx, rax
    mov [rel l2s_vars + 0x31f0], rcx
    mov rcx, 0x25b000000
    add rcx, rax
    mov [rel l2s_vars + 0x31f8], rcx
    mov rcx, 0x25f000000
    add rcx, rax
    mov [rel l2s_vars + 0x3200], rcx
    mov rcx, 0x263000000
    add rcx, rax
    mov [rel l2s_vars + 0x3208], rcx
    mov rcx, 0x267000000
    add rcx, rax
    mov [rel l2s_vars + 0x3210], rcx
    mov rcx, 0x26b000000
    add rcx, rax
    mov [rel l2s_vars + 0x3218], rcx
    mov rcx, 0x26f000000
    add rcx, rax
    mov [rel l2s_vars + 0x3220], rcx
    mov rcx, 0x273000000
    add rcx, rax
    mov [rel l2s_vars + 0x3228], rcx
    mov rcx, 0x277000000
    add rcx, rax
    mov [rel l2s_vars + 0x3230], rcx
    mov rcx, 0x27b000000
    add rcx, rax
    mov [rel l2s_vars + 0x3238], rcx
    mov rcx, 0x27f000000
    add rcx, rax
    mov [rel l2s_vars + 0x3240], rcx
    mov rcx, 0x283000000
    add rcx, rax
    mov [rel l2s_vars + 0x3248], rcx
    mov rcx, 0x287000000
    add rcx, rax
    mov [rel l2s_vars + 0x3250], rcx
    mov rcx, 0x28b000000
    add rcx, rax
    mov [rel l2s_vars + 0x3258], rcx
    mov rcx, 0x28f000000
    add rcx, rax
    mov [rel l2s_vars + 0x3260], rcx
    mov rcx, 0x293000000
    add rcx, rax
    mov [rel l2s_vars + 0x3268], rcx
    mov rcx, 0x297000000
    add rcx, rax
    mov [rel l2s_vars + 0x3270], rcx
    mov rcx, 0x29b000000
    add rcx, rax
    mov [rel l2s_vars + 0x3278], rcx
    mov rcx, 0x29f000000
    add rcx, rax
    mov [rel l2s_vars + 0x3280], rcx
    mov rcx, 0x2a3000000
    add rcx, rax
    mov [rel l2s_vars + 0x3288], rcx
    mov rcx, 0x2a7000000
    add rcx, rax
    mov [rel l2s_vars + 0x3290], rcx
    mov rcx, 0x2af000000
    add rcx, rax
    mov [rel l2s_vars + 0x32a0], rcx
    mov rcx, 0x2c7000000
    add rcx, rax
    mov [rel l2s_vars + 0x32a8], rcx
    mov rcx, 0x2d7000000
    add rcx, rax
    mov [rel l2s_vars + 0x32b0], rcx
    mov rcx, 0x2df000000
    add rcx, rax
    mov [rel l2s_vars + 0x32b8], rcx
    mov rcx, 0x2e3000000
    add rcx, rax
    mov [rel l2s_vars + 0x32c0], rcx
    mov rcx, 0x2e7000000
    add rcx, rax
    mov [rel l2s_vars + 0x32c8], rcx
    mov rcx, 0x2eb000000
    add rcx, rax
    mov [rel l2s_vars + 0x32d0], rcx
    mov rcx, 0x2ef000000
    add rcx, rax
    mov [rel l2s_vars + 0x32d8], rcx
    mov rcx, 0x2f7000000
    add rcx, rax
    mov [rel l2s_vars + 0x32e8], rcx
    mov rcx, 0x2fb000000
    add rcx, rax
    mov [rel l2s_vars + 0x32f0], rcx
    mov rcx, 0x2ff000000
    add rcx, rax
    mov [rel l2s_vars + 0x32f8], rcx
    mov rcx, 0x303000000
    add rcx, rax
    mov [rel l2s_vars + 0x3300], rcx
    mov rcx, 0x307000000
    add rcx, rax
    mov [rel l2s_vars + 0x3308], rcx
    mov rcx, 0x30b000000
    add rcx, rax
    mov [rel l2s_vars + 0x3310], rcx
    mov rcx, 0x30f000000
    add rcx, rax
    mov [rel l2s_vars + 0x3318], rcx
    mov rcx, 0x313000000
    add rcx, rax
    mov [rel l2s_vars + 0x3320], rcx
    mov rcx, 0x317000000
    add rcx, rax
    mov [rel l2s_vars + 0x3328], rcx
    mov rcx, 0x31b000000
    add rcx, rax
    mov [rel l2s_vars + 0x3330], rcx
    mov rcx, 0x31f000000
    add rcx, rax
    mov [rel l2s_vars + 0x3338], rcx
    mov rcx, 0x323000000
    add rcx, rax
    mov [rel l2s_vars + 0x3340], rcx
    mov rcx, 0x327000000
    add rcx, rax
    mov [rel l2s_vars + 0x3348], rcx
    mov rcx, 0x32b800000
    add rcx, rax
    mov [rel l2s_vars + 0x3350], rcx
    mov rcx, 0x32f800000
    add rcx, rax
    mov [rel l2s_vars + 0x3358], rcx
    mov rcx, 0x333800000
    add rcx, rax
    mov [rel l2s_vars + 0x3360], rcx
    mov rcx, 0x337800000
    add rcx, rax
    mov [rel l2s_vars + 0x3368], rcx
    mov rcx, 0x33b800000
    add rcx, rax
    mov [rel l2s_vars + 0x3370], rcx
    mov rcx, 0x33f800000
    add rcx, rax
    mov [rel l2s_vars + 0x3378], rcx
    mov rcx, 0x343800000
    add rcx, rax
    mov [rel l2s_vars + 0x3380], rcx
    mov rcx, 0x347800000
    add rcx, rax
    mov [rel l2s_vars + 0x3388], rcx
    mov rcx, 0x34b800000
    add rcx, rax
    mov [rel l2s_vars + 0x3390], rcx
    mov rcx, 0x34f800000
    add rcx, rax
    mov [rel l2s_vars + 0x3398], rcx
    mov rcx, 0x35f800000
    add rcx, rax
    mov [rel l2s_vars + 0x33a0], rcx
} ;
# The next to last page of each table's slot not usable: a table
# that fills its slot faults there (see on-fault); the last stays zeros,
# which a scan back from the next table's first byte stops at.
[*] -> [*]
word tables-guard
    l2s-base @ 0x3ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x7ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0xbffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0xfffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x15ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x25ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x65ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0xe5ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0xe9ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0xedffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0xf1ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0xf5ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0xf9ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0xfdffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x101ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x105ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x109ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x10dffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x111ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x115ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x119ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x131ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x135ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x139ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x13dffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x141ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x145ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x149ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x14dffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x151ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x155ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x159ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x15dffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x1ddffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x1e1ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x1e5ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x1e9ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x1edffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x1f1ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x1f5ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x1f9ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x1fdffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x201ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x205ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x20affe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x212ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x21affe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x222ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x22affe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x22effe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x232ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x236ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x23affe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x23effe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x242ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x246ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x24affe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x24effe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x252ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x256ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x25affe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x25effe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x262ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x266ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x26affe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x26effe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x272ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x276ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x27affe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x27effe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x282ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x286ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x28affe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x28effe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x292ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x296ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x29affe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x29effe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x2a2ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x2a6ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x2aaffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x2c6ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x2d6ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x2deffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x2e2ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x2e6ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x2eaffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x2eeffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x2f2ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x2faffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x2feffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x302ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x306ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x30affe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x30effe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x312ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x316ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x31affe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x31effe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x322ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x326ffe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x32b7fe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x32f7fe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x3337fe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x3377fe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x33b7fe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x33f7fe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x3437fe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x3477fe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x34b7fe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x34f7fe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x35f7fe000 + 4096 0 syscall.mprotect drop
    l2s-base @ 0x39f7fe000 + 4096 0 syscall.mprotect drop
end
# The table whose guard page is at that offset in the region
# (0 0: none).
[* | off:int] -> [*, addr:ptr | n:int]
word guard-table
    dup 0x3ffe000 >= over 0x3fff000 < and if drop "dict" ret end
    dup 0x7ffe000 >= over 0x7fff000 < and if drop "refs" ret end
    dup 0xbffe000 >= over 0xbfff000 < and if drop "locals" ret end
    dup 0xfffe000 >= over 0xffff000 < and if drop "strings" ret end
    dup 0x15ffe000 >= over 0x15fff000 < and if drop "files" ret end
    dup 0x25ffe000 >= over 0x25fff000 < and if drop "pool" ret end
    dup 0x65ffe000 >= over 0x65fff000 < and if drop "srcbuf" ret end
    dup 0xe5ffe000 >= over 0xe5fff000 < and if drop "code" ret end
    dup 0xe9ffe000 >= over 0xe9fff000 < and if drop "errbuf" ret end
    dup 0xedffe000 >= over 0xedfff000 < and if drop "statbuf" ret end
    dup 0xf1ffe000 >= over 0xf1fff000 < and if drop "mstack" ret end
    dup 0xf5ffe000 >= over 0xf5fff000 < and if drop "buckets" ret end
    dup 0xf9ffe000 >= over 0xf9fff000 < and if drop "xargs" ret end
    dup 0xfdffe000 >= over 0xfdfff000 < and if drop "incs" ret end
    dup 0x101ffe000 >= over 0x101fff000 < and if drop "ctypes" ret end
    dup 0x105ffe000 >= over 0x105fff000 < and if drop "bss" ret end
    dup 0x109ffe000 >= over 0x109fff000 < and if drop "defs" ret end
    dup 0x10dffe000 >= over 0x10dfff000 < and if drop "conds" ret end
    dup 0x111ffe000 >= over 0x111fff000 < and if drop "ctl" ret end
    dup 0x115ffe000 >= over 0x115fff000 < and if drop "marks" ret end
    dup 0x119ffe000 >= over 0x119fff000 < and if drop "anames" ret end
    dup 0x131ffe000 >= over 0x131fff000 < and if drop "cs-base" ret end
    dup 0x135ffe000 >= over 0x135fff000 < and if drop "co-base" ret end
    dup 0x139ffe000 >= over 0x139fff000 < and if drop "tdefs" ret end
    dup 0x13dffe000 >= over 0x13dfff000 < and if drop "cenv" ret end
    dup 0x141ffe000 >= over 0x141fff000 < and if drop "cknown" ret end
    dup 0x145ffe000 >= over 0x145fff000 < and if drop "cemitted" ret end
    dup 0x149ffe000 >= over 0x149fff000 < and if drop "dnames" ret end
    dup 0x14dffe000 >= over 0x14dfff000 < and if drop "ctoks" ret end
    dup 0x151ffe000 >= over 0x151fff000 < and if drop "cwords" ret end
    dup 0x155ffe000 >= over 0x155fff000 < and if drop "cparts" ret end
    dup 0x159ffe000 >= over 0x159fff000 < and if drop "cdecls" ret end
    dup 0x15dffe000 >= over 0x15dfff000 < and if drop "cdecls2" ret end
    dup 0x1ddffe000 >= over 0x1ddfff000 < and if drop "ct-heap" ret end
    dup 0x1e1ffe000 >= over 0x1e1fff000 < and if drop "ct-stack" ret end
    dup 0x1e5ffe000 >= over 0x1e5fff000 < and if drop "ct-rstack" ret end
    dup 0x1e9ffe000 >= over 0x1e9fff000 < and if drop "ct-lstack" ret end
    dup 0x1edffe000 >= over 0x1edfff000 < and if drop "cg-tmp" ret end
    dup 0x1f1ffe000 >= over 0x1f1fff000 < and if drop "cg-locs" ret end
    dup 0x1f5ffe000 >= over 0x1f5fff000 < and if drop "cg-fixes" ret end
    dup 0x1f9ffe000 >= over 0x1f9fff000 < and if drop "cg-segs" ret end
    dup 0x1fdffe000 >= over 0x1fdfff000 < and if drop "ct-binds" ret end
    dup 0x201ffe000 >= over 0x201fff000 < and if drop "ct-saves" ret end
    dup 0x205ffe000 >= over 0x205fff000 < and if drop "ct-mi" ret end
    dup 0x20affe000 >= over 0x20afff000 < and if drop "cg-pat" ret end
    dup 0x212ffe000 >= over 0x212fff000 < and if drop "ct-eb" ret end
    dup 0x21affe000 >= over 0x21afff000 < and if drop "ct-tb" ret end
    dup 0x222ffe000 >= over 0x222fff000 < and if drop "ct-data" ret end
    dup 0x22affe000 >= over 0x22afff000 < and if drop "ct-bss" ret end
    dup 0x22effe000 >= over 0x22efff000 < and if drop "ct-pend" ret end
    dup 0x232ffe000 >= over 0x232fff000 < and if drop "ctl-fr" ret end
    dup 0x236ffe000 >= over 0x236fff000 < and if drop "cgf" ret end
    dup 0x23affe000 >= over 0x23afff000 < and if drop "cg-labs" ret end
    dup 0x23effe000 >= over 0x23efff000 < and if drop "cg-lfix" ret end
    dup 0x242ffe000 >= over 0x242fff000 < and if drop "rw-rules" ret end
    dup 0x246ffe000 >= over 0x246fff000 < and if drop "rw-caps" ret end
    dup 0x24affe000 >= over 0x24afff000 < and if drop "lp-tab" ret end
    dup 0x24effe000 >= over 0x24efff000 < and if drop "hk-tab" ret end
    dup 0x252ffe000 >= over 0x252fff000 < and if drop "hk-run" ret end
    dup 0x256ffe000 >= over 0x256fff000 < and if drop "own-tab" ret end
    dup 0x25affe000 >= over 0x25afff000 < and if drop "labs" ret end
    dup 0x25effe000 >= over 0x25efff000 < and if drop "lsts" ret end
    dup 0x262ffe000 >= over 0x262fff000 < and if drop "ct-pre" ret end
    dup 0x266ffe000 >= over 0x266fff000 < and if drop "asm-syms" ret end
    dup 0x26affe000 >= over 0x26afff000 < and if drop "asm-jit" ret end
    dup 0x26effe000 >= over 0x26efff000 < and if drop "asm-scr" ret end
    dup 0x272ffe000 >= over 0x272fff000 < and if drop "asm-cmd" ret end
    dup 0x276ffe000 >= over 0x276fff000 < and if drop "fault-stack" ret end
    dup 0x27affe000 >= over 0x27afff000 < and if drop "subs" ret end
    dup 0x27effe000 >= over 0x27efff000 < and if drop "tail" ret end
    dup 0x282ffe000 >= over 0x282fff000 < and if drop "mt-state" ret end
    dup 0x286ffe000 >= over 0x286fff000 < and if drop "aliases" ret end
    dup 0x28affe000 >= over 0x28afff000 < and if drop "cap-buf" ret end
    dup 0x28effe000 >= over 0x28efff000 < and if drop "helper-io" ret end
    dup 0x292ffe000 >= over 0x292fff000 < and if drop "rpoints" ret end
    dup 0x296ffe000 >= over 0x296fff000 < and if drop "effs" ret end
    dup 0x29affe000 >= over 0x29afff000 < and if drop "poss" ret end
    dup 0x29effe000 >= over 0x29efff000 < and if drop "macro-ctx" ret end
    dup 0x2a2ffe000 >= over 0x2a2fff000 < and if drop "sessions" ret end
    dup 0x2a6ffe000 >= over 0x2a6fff000 < and if drop "seps" ret end
    dup 0x2aaffe000 >= over 0x2aafff000 < and if drop "sep-order" ret end
    dup 0x2c6ffe000 >= over 0x2c6fff000 < and if drop "tw" ret end
    dup 0x2d6ffe000 >= over 0x2d6fff000 < and if drop "lg-buf" ret end
    dup 0x2deffe000 >= over 0x2defff000 < and if drop "dg-buf" ret end
    dup 0x2e2ffe000 >= over 0x2e2fff000 < and if drop "nt-buf" ret end
    dup 0x2e6ffe000 >= over 0x2e6fff000 < and if drop "hp-buf" ret end
    dup 0x2eaffe000 >= over 0x2eafff000 < and if drop "pend-buf" ret end
    dup 0x2eeffe000 >= over 0x2eefff000 < and if drop "own-c" ret end
    dup 0x2f2ffe000 >= over 0x2f2fff000 < and if drop "edges" ret end
    dup 0x2faffe000 >= over 0x2fafff000 < and if drop "gen-at" ret end
    dup 0x2feffe000 >= over 0x2fefff000 < and if drop "shadows" ret end
    dup 0x306ffe000 >= over 0x306fff000 < and if drop "closure" ret end
    dup 0x30affe000 >= over 0x30afff000 < and if drop "lg-mt" ret end
    dup 0x30effe000 >= over 0x30efff000 < and if drop "lg-pend" ret end
    dup 0x312ffe000 >= over 0x312fff000 < and if drop "fx-taint" ret end
    dup 0x316ffe000 >= over 0x316fff000 < and if drop "fx-line-buf" ret end
    dup 0x31affe000 >= over 0x31afff000 < and if drop "fx-buf" ret end
    dup 0x31effe000 >= over 0x31efff000 < and if drop "lw-tab" ret end
    dup 0x322ffe000 >= over 0x322fff000 < and if drop "fx-tab" ret end
    dup 0x326ffe000 >= over 0x326fff000 < and if drop "fx-scr" ret end
    dup 0x32b7fe000 >= over 0x32b7ff000 < and if drop "src-scr" ret end
    dup 0x32f7fe000 >= over 0x32f7ff000 < and if drop "osa-rows" ret end
    dup 0x3337fe000 >= over 0x3337ff000 < and if drop "cl-tab" ret end
    dup 0x3377fe000 >= over 0x3377ff000 < and if drop "reached" ret end
    dup 0x33b7fe000 >= over 0x33b7ff000 < and if drop "taints" ret end
    dup 0x33f7fe000 >= over 0x33f7ff000 < and if drop "ct-cstack" ret end
    dup 0x3437fe000 >= over 0x3437ff000 < and if drop "ct-locs" ret end
    dup 0x3477fe000 >= over 0x3477ff000 < and if drop "irecs" ret end
    dup 0x34b7fe000 >= over 0x34b7ff000 < and if drop "mb-blocks" ret end
    dup 0x34f7fe000 >= over 0x34f7ff000 < and if drop "lstp" ret end
    dup 0x35f7fe000 >= over 0x35f7ff000 < and if drop "asm-code-base" ret end
    dup 0x39f7fe000 >= over 0x39f7ff000 < and if drop "asm-data-base" ret end
    drop 0 0
end

# The argument count argc gives.
[* | n:int] -> [*]
:asm set-argc {
    extern sys_argc
    mov rax, [r12]
    add r12, 8
    mov [rel sys_argc], rax
} ;

# Only the first n arguments kept: they move up in place, to where argv's
# end stays, as the environment (envp) is found after it.
[* | n:int] -> [*]
:asm keep-args {
    extern sys_argc
    extern sys_argv
    mov rax, [r12]
    add r12, 8
    mov rcx, [rel sys_argc]
    mov [rel sys_argc], rax
    sub rcx, rax
    mov rdx, [rel sys_argv]
    lea r8, [rdx + rcx*8]
    mov [rel sys_argv], r8
.move:
    dec rax
    js .done
    mov r9, [rdx + rax*8]
    mov [r8 + rax*8], r9
    jmp .move
.done:
} ;

# An option that takes the next argument as its value.
[*, addr:ptr | n:int] -> [* | bool]
word value-option-c?
    let a n in
        a n "-o" s= a n "-D" s= or a n "-W" s= or a n "-I" s= or
        a n "--include" s= or a n "-l" s= or a n "-L" s= or
        a n "--artifact" s= or a n "--temp-dir" s= or
        a n "--backend" s= or a n "--stack-size" s= or a n "--rstack-size" s= or
        a n "--hot-words" s= or a n "--ct-break" s= or a n "--ct-control" s= or a n "--ct-time-limit" s= or
        a n "--profile-use" s= or
        a n "--ct-memory-limit" s= or a n "--max-expansions" s= or
        a n "--ct-max-depth" s= or a n "--explain" s= or
        a n "--diagnostics-format" s= or a n "--error-limit" s= or
        a n "--docs-query" s= or a n "--macro-expansion-limit" s= or
        a n "--ct-argv" s= or a n "--events-stream" s= or a n "--events-filter" s= or
        a n "--linker" s= or a n "--emit-model" s= or a n "--emit-header-prefix" s= or
        a n "-p" s= or a n "--plugin" s= or a n "--metaprogram" s= or
    end
end

# Whether the text is a number (digits, a - before them allowed).
[*, addr:ptr | n:int] -> [* | bool]
word num-text?
    let a n in
        n 0 > if a u8@ '-' == if 1 a+! -1 n+! end end
        n 0 > n for a n r@ - + u8@ is? ['0'..'9'] and end
    end
end

# The commented-out argument takes next (a C string) as the value it would
# take without its /: "-/o FILE", "--/temp-dir DIR"; an optional value
# (--dump-cfg, --macro-profile, --ct-profile) as the option reads it.
[*, addr:ptr, n:int | next:ptr] -> [* | bool]
word comment-takes-value?
    let a n nx in
        a n "-o" arg_comments_out? a n "-D" arg_comments_out? or
        a n "-W" arg_comments_out? or a n "-I" arg_comments_out? or
        a n "--include" arg_comments_out? or a n "-l" arg_comments_out? or
        a n "-L" arg_comments_out? or a n "--artifact" arg_comments_out? or
        a n "--temp-dir" arg_comments_out? or a n "--backend" arg_comments_out? or
        a n "--stack-size" arg_comments_out? or a n "--rstack-size" arg_comments_out? or
        a n "--profile-use" arg_comments_out? or
        a n "--hot-words" arg_comments_out? or a n "--ct-break" arg_comments_out? or a n "--ct-control" arg_comments_out? or
        a n "--ct-time-limit" arg_comments_out? or
        a n "--ct-memory-limit" arg_comments_out? or
        a n "--max-expansions" arg_comments_out? or
        a n "--ct-max-depth" arg_comments_out? or a n "--explain" arg_comments_out? or
        a n "--diagnostics-format" arg_comments_out? or
        a n "--error-limit" arg_comments_out? or a n "--docs-query" arg_comments_out? or
        a n "--macro-expansion-limit" arg_comments_out? or
        a n "--ct-argv" arg_comments_out? or a n "--events-stream" arg_comments_out? or
        a n "--events-filter" arg_comments_out? or a n "--emit-model" arg_comments_out? or
        a n "--emit-header-prefix" arg_comments_out? or
        a n "-p" arg_comments_out? or a n "--plugin" arg_comments_out? or
        a n "--metaprogram" arg_comments_out? or if 1 ret end
        a n "--dump-cfg" arg_comments_out? a n "--macro-profile" arg_comments_out? or if
            nx u8@ '-' != ret
        end
        # (-v's level: the next argument when it is a number)
        a n "-v" arg_comments_out? a n "--verbose" arg_comments_out? or if
            nx dup strlen num-text? ret
        end
        a n "--ct-profile" arg_comments_out? a n "--time-report" arg_comments_out? or if
            nx u8@ '-' != nx dup strlen ".sl" has-text? not and ret
        end
        0
    end
end

# The arguments before `--` without those commented out (a / after their
# dashes: --/help is not --help) and the values they would take, in place.
[*] -> [*]
word drop-commented-args
    1 1
    let o i in
        while i argc < do
            argv i 8 * + @ dup strlen
            let a n in
                a n "--" s= if
                    # (the program's arguments as they are)
                    while i argc < do
                        argv o 8 * + argv i 8 * + @ ! 1 o+! 1 i+!
                    end
                elif a n arg_commented? if
                    i 1 + argc < if
                        a n argv i 1 + 8 * + @ comment-takes-value? if 1 i+! end
                    end
                    1 i+!
                else
                    # (an option's value as it is: --ct-argv --/x gives main "--/x")
                    i 1 + argc < and-if a n value-option-c? end if
                        argv o 8 * + a ! 1 o+! 1 i+!
                    end
                    argv o 8 * + argv i 8 * + @ ! 1 o+! 1 i+!
                end
            end
        end
        o keep-args
    end
end

# What mem-move reads: the region, the memfd it goes to, and PAGEMAP_SCAN's
# request (struct pm_scan_arg) with the runs of pages it found.
struct MemMove
    field base ptr
    field fd int
    field pagemap int
    field size int
    field flags int
    field start ptr
    field end ptr
    field walk_end ptr
    field vec ptr
    field vec_len int
    field max_pages int
    field inverted int
    field mask int
    field anyof int
    field returned int
    field runs 8 12288      # (start, end, what they are), 4096 of them
end

# The region's pages in use written to the memfd, then the memfd mapped
# in the region's place (0: nothing done, the memfd cannot take them; 2: it
# could not be mapped).  In one piece of assembly that writes no memory of
# the region: the stacks of what runs may be there.  (The offsets are
# MemMove's.)
[* | m:MemMove:rdi] -> [* | ok:bool:rax]
:asm mem-move {
    push rbx
    push rbp
    push r14
    push r15
    mov rbx, rdi
.scan:
    mov eax, 16                 ; ioctl(pagemap, PAGEMAP_SCAN, &size)
    mov rdi, [rbx + 16]
    mov esi, 0xC0606610
    lea rdx, [rbx + 24]
    syscall
    test rax, rax
    js .no
    mov r14, rax
    lea r15, [rbx + 120]
.run:
    test r14, r14
    jz .scanned
    mov rbp, [r15]
.write:
    mov rdx, [r15 + 8]
    sub rdx, rbp
    jbe .written
    mov eax, 18                 ; pwrite64
    mov rdi, [rbx + 8]
    mov rsi, rbp
    mov r10, rbp
    sub r10, [rbx]
    syscall
    test rax, rax
    jle .no
    add rbp, rax
    jmp .write
.written:
    add r15, 24
    dec r14
    jmp .run
.scanned:
    mov rax, [rbx + 56]         ; (as far as the runs had room for)
    cmp rax, [rbx + 48]
    jae .map
    cmp rax, [rbx + 40]
    jbe .no
    mov [rbx + 40], rax
    jmp .scan
.map:
    xor ebp, ebp                ; (four views, one after the other: see heap-init)
    xor r9d, r9d
    mov r14, 0x34f800000
    mov edx, 3
.view:
    mov eax, 9                  ; mmap(MAP_SHARED | MAP_FIXED)
    mov rdi, [rbx]
    add rdi, r9
    mov rsi, r14
    mov r10d, 0x11
    mov r8, [rbx + 8]
    syscall
    test rax, rax
    js .lost
    inc ebp
    mov edx, 3
    cmp ebp, 2
    je .data
    ja .heap
    mov r9, 0x34f800000
    mov r14d, 0x10000000
    mov edx, 7
    jmp .view
.data:
    mov r9, 0x35f800000
    mov r14d, 0x40000000
    jmp .view
.heap:
    cmp ebp, 3
    ja .done
    mov r9, 0x39f800000
    mov r14, 0x400000000
    jmp .view
.done:
    mov eax, 1
    jmp .out
.lost:
    mov eax, 2
    jmp .out
.no:
    xor eax, eax
.out:
    pop r15
    pop r14
    pop rbp
    pop rbx
}
;

# The memfd made as large as the region.  Not tried over the limit for files
# (ulimit -f): the kernel would end the process (SIGXFSZ).
[* | fd:int] -> [* | ok:bool]
word mem-sized?
    0 4096 3 0x22 -1 0 syscall.mmap
    dup 0 < if 2drop 0 ret end
    let fd lim in
        1 lim syscall.getrlimit drop                    # RLIMIT_FSIZE
        lim @ dup 0 < swap 0x79f800000 >= or            # (-1: none)
        lim 4096 syscall.munmap drop
        and-if fd 0x79f800000 syscall.ftruncate 0 == end
    end
end

# The region, private so far (mem-fd -2: pages of its own cost less than a
# memfd's, and large tables have large ones), shared through a memfd: for
# the helper calling C functions at compile time, and before compile-time
# code maps memory or starts a thread.
[*] -> [*]
word mem-share
    mem-fd @ -2 != if ret end
    pi-form @ pi-shared!
    pi-touch
    mem-fd -1 !
    0 MemMove.size 3 0x22 -1 0 syscall.mmap
    dup 0 < if drop ret end
    "l2s\0" drop 1 syscall.memfd_create
    mem-pagemap
    let m:MemMove fd pm in
        fd 0 >= pm 0 >= and and-if fd mem-sized? end if
            l2s-base @ m.base! fd m.fd! pm m.pagemap!
            96 m.size! l2s-base @ m.start! l2s-base @ 0x79f800000 + m.end!
            m MemMove.runs.offset + m.vec! 4096 m.vec_len!
            # (PAGE_IS_PRESENT and PAGE_IS_SWAPPED)
            0x18 m.anyof! 0x18 m.returned!
            m mem-move
            dup 2 == if 2 "l2s: cannot map memory\n" syscall.write drop 1 exit end
            if mem-fd fd ! tables-guard end
        end
        pm 0 >= if pm syscall.close drop end
        fd 0 >= mem-fd @ 0 < and if fd syscall.close drop end
        m MemMove.size syscall.munmap drop
    end
end

# This process's page map (below 0: none).
[*] -> [* | fd:int]
word mem-pagemap "/proc/self/pagemap\0" drop 0x80000 0 syscall.open end

# mem-share can find the pages in use: the kernel has PAGEMAP_SCAN (Linux
# 6.7) and /proc is there.
[*] -> [* | bool]
word mem-shareable?
    mem-pagemap
    dup 0 < if drop 0 ret end
    14 8 * alloc
    let pm q in
        q 112 0 fill-bytes
        q 96 ! q 16 + 0x400000 ! q 24 + 0x401000 ! q 80 + 0x18 !
        pm 0xC0606610 q syscall.ioctl 0 >=
        q 112 free
        pm syscall.close drop
    end
end

[*] -> [*]
word heap-init
    # (private when it can be shared later: see mem-share; else shared
    # through a memfd, for the helper calling C functions at compile time;
    # private when it cannot be)
    # (--repl: private, each input's process a copy of the prompt's)
    0
    argc for argv argc r@ - 8 * + @ dup strlen "--repl" s= or end
    dup if 0 else mem-shareable? end
    dup if -1 else argv @ 1 syscall.memfd_create end
    let repl later fd in
        fd 0 >= repl and if fd syscall.close drop -1 fd! end
        fd 0 >= if
            fd mem-sized? not if fd syscall.close drop -1 fd! end
        end
        # (reserved, nothing usable in it yet)
        0x20000000 0x79f800000 0 0x4022 -1 0 syscall.mmap
        dup 0 < if
            2 "l2s: cannot map memory\n" syscall.write drop
            1 exit
        end
        let r in
            l2s-base r !
            tables-place
            bk-mask 2047 !
            0
            fd 0 >= if
                # (the memfd's views, in place of the reservation)
                r 0x34f800000 3 0x11 fd 0 syscall.mmap r ==
                r 0x34f800000 + 0x10000000 7 0x11 fd 0x34f800000 syscall.mmap r 0x34f800000 + == and
                r 0x35f800000 + 0x40000000 3 0x11 fd 0x35f800000 syscall.mmap r 0x35f800000 + == and
                r 0x39f800000 + 0x400000000 3 0x11 fd 0x39f800000 syscall.mmap r 0x39f800000 + == and
                if mem-fd fd ! drop 1 else fd syscall.close drop end
            end
            not if
                r 0x34f800000 3 0x4032 -1 0 syscall.mmap r ==
                r 0x34f800000 + 0x10000000 7 0x4032 -1 0 syscall.mmap r 0x34f800000 + == and
                r 0x35f800000 + 0x40000000 3 0x4032 -1 0 syscall.mmap r 0x35f800000 + == and
                not if
                    2 "l2s: cannot map memory\n" syscall.write drop
                    1 exit
                end
                mem-fd later if -2 else -1 end !
                later if tables-huge end
            end
            tables-guard
        end
        # (an image keeps them, not the native stack)
        repl if argc argc argv argv argc 1 + 8 * + im-args im-set-args end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm heap-start { lea rax, [rel hma_static_region] } ;

# The pages of the tables every program that imports the standard library
# fills, given at once (half the cost of a fault for each).
[*] -> [*]
word tables-warm
    mem-fd @ -2 != if ret end
    # (the static heap, and the cells after it)
    heap-start -4096 band 0x100000 23 syscall.madvise drop
    srcbuf 184320 23 syscall.madvise drop
    ct-heap 184320 23 syscall.madvise drop
    dict -4096 band 180224 23 syscall.madvise drop
    lw-tab 90112 23 syscall.madvise drop
    fx-tab 90112 23 syscall.madvise drop
    taints 81920 23 syscall.madvise drop
    irecs 69632 23 syscall.madvise drop
end

# The tables a big program fills in large pages past their first 4 MiB
# (a page costs as much as ten small ones, of its 512).
[*] -> [*]
word tables-huge
    ct-heap 0x400000 + 0x7f800000 14 syscall.madvise drop
    code 0x400000 + 0x7f800000 14 syscall.madvise drop
    srcbuf 0x400000 + 0x3f800000 14 syscall.madvise drop
    cl-tab 0x400000 + 0x3800000 14 syscall.madvise drop
end

[*] -> [* | p:ptr:rax]
inline :asm cur { lea rax, [rel l2s_vars + 0x0] } ;          # the next byte of the source
[*] -> [* | p:ptr:rax]
inline :asm src-end { lea rax, [rel l2s_vars + 0x8] } ;      # the end of the current file's text
[*] -> [* | p:ptr:rax]
inline :asm lineno { lea rax, [rel l2s_vars + 0x10] } ;       # the line cur is on
[*] -> [* | p:ptr:rax]
inline :asm file { lea rax, [rel l2s_vars + 0x18] } ;         # the current file's entry
[*] -> [* | p:ptr:rax]
inline :asm tok { lea rax, [rel l2s_vars + 0x20] } ;          # the token: its address and length
[*] -> [* | p:ptr:rax]
inline :asm tok-len { lea rax, [rel l2s_vars + 0x28] } ;
[*] -> [* | p:ptr:rax]
inline :asm tok-line { lea rax, [rel l2s_vars + 0x30] } ;
[*] -> [* | p:ptr:rax]
inline :asm labels { lea rax, [rel l2s_vars + 0x38] } ;       # labels made so far
[*] -> [* | p:ptr:rax]
inline :asm nwords { lea rax, [rel l2s_vars + 0x40] } ;       # the counts of the tables' entries
[*] -> [* | p:ptr:rax]
inline :asm nrefs { lea rax, [rel l2s_vars + 0x48] } ;
[*] -> [* | p:ptr:rax]
inline :asm nlocals { lea rax, [rel l2s_vars + 0x50] } ;
[*] -> [* | p:ptr:rax]
inline :asm nstrings { lea rax, [rel l2s_vars + 0x58] } ;
[*] -> [* | p:ptr:rax]
inline :asm nfiles { lea rax, [rel l2s_vars + 0x60] } ;
[*] -> [* | p:ptr:rax]
inline :asm wdepth { lea rax, [rel l2s_vars + 0x68] } ;       # the let frames open in the word
[*] -> [* | p:ptr:rax]
inline :asm brk { lea rax, [rel l2s_vars + 0x70] } ;          # the innermost loop's labels (-1: none)
[*] -> [* | p:ptr:rax]
inline :asm cont { lea rax, [rel l2s_vars + 0x78] } ;
[*] -> [* | p:ptr:rax]
inline :asm loop-depth { lea rax, [rel l2s_vars + 0x80] } ;   # wdepth at the innermost loop
[*] -> [* | p:ptr:rax]
inline :asm src-free { lea rax, [rel l2s_vars + 0x88] } ;     # where the next file's text goes
[*] -> [* | p:ptr:rax]
inline :asm pool-free { lea rax, [rel l2s_vars + 0x90] } ;    # where the next string's bytes go
[*] -> [* | p:ptr:rax]
inline :asm obuf { lea rax, [rel l2s_vars + 0x98] } ;         # the output: its buffer and length
[*] -> [* | p:ptr:rax]
inline :asm on { lea rax, [rel l2s_vars + 0xa0] } ;
[*] -> [* | p:ptr:rax]
inline :asm pushed { lea rax, [rel l2s_vars + 0xa8] } ;       # the output's length after the last push
[*] -> [* | p:ptr:rax]
inline :asm push-at { lea rax, [rel l2s_vars + 0xb0] } ;      # and before it
[*] -> [* | p:ptr:rax]
inline :asm floor { lea rax, [rel l2s_vars + 0xb8] } ;        # the first local the code sees
[*] -> [* | p:ptr:rax]
inline :asm wordno { lea rax, [rel l2s_vars + 0xc0] } ;       # the word being compiled
[*] -> [* | p:ptr:rax]
inline :asm mdepth { lea rax, [rel l2s_vars + 0xc8] } ;       # macro expansions being read
[*] -> [* | p:ptr:rax]
inline :asm mfloor { lea rax, [rel l2s_vars + 0xd0] } ;       # the first of them the file reads
[*] -> [* | p:ptr:rax]
inline :asm last-on { lea rax, [rel l2s_vars + 0xd8] } ;      # the output's length before the last
                                        # word, its refs and its entry (0: the
                                        # last definition was no word)
[*] -> [* | p:ptr:rax]
inline :asm last-nrefs { lea rax, [rel l2s_vars + 0xe0] } ;
[*] -> [* | p:ptr:rax]
inline :asm last-entry { lea rax, [rel l2s_vars + 0xe8] } ;
[*] -> [* | p:ptr:rax]
inline :asm last-def { lea rax, [rel l2s_vars + 0x4428] } ;      # the entry of the last word or :asm definition (noreturn's)
[*] -> [* | p:ptr:rax]
inline :asm force-inline { lea rax, [rel l2s_vars + 0xf0] } ; # an inline :asm being read
[*] -> [* | p:ptr:rax]
inline :asm chain-line { lea rax, [rel l2s_vars + 0xf8] } ;   # the line of the else whose block is
                                        # compiled (-1: in no else's block,
                                        # -2: an elif's, waiting for its if)
[*] -> [* | p:ptr:rax]
inline :asm chain-close { lea rax, [rel l2s_vars + 0x100] } ;  # an if of an elif chain just ended
[*] -> [* | p:ptr:rax]
inline :asm own-start { lea rax, [rel l2s_vars + 0x108] } ;    # the program has its own :asm _start
[*] -> [* | p:ptr:rax]
inline :asm prio { lea rax, [rel l2s_vars + 0x110] } ;         # the priority given to the next
[*] -> [* | p:ptr:rax]
inline :asm prio-set { lea rax, [rel l2s_vars + 0x118] } ;     # definition, and whether one was
[*] -> [* | p:ptr:rax]
inline :asm lit-at { lea rax, [rel l2s_vars + 0x120] } ;       # the last integer pushed: the output's
[*] -> [* | p:ptr:rax]
inline :asm lit-end { lea rax, [rel l2s_vars + 0x128] } ;      # length before and after it, and its
[*] -> [* | p:ptr:rax]
inline :asm lit-val { lea rax, [rel l2s_vars + 0x130] } ;      # value
[*] -> [* | p:ptr:rax]
inline :asm nincs { lea rax, [rel l2s_vars + 0x138] } ;        # the -I directories given by flags
[*] -> [* | p:ptr:rax]
inline :asm nctypes { lea rax, [rel l2s_vars + 0x140] } ;      # the cstructs and cunions
[*] -> [* | p:ptr:rax]
inline :asm struct-name { lea rax, [rel l2s_vars + 0x148] } ;  # the struct being read: its name
[*] -> [* | p:ptr:rax]
inline :asm nbss { lea rax, [rel l2s_vars + 0x158] } ;         # the { } lists
[*] -> [* | p:ptr:rax]
inline :asm ndefs { lea rax, [rel l2s_vars + 0x160] } ;        # the names define gave
[*] -> [* | p:ptr:rax]
inline :asm defining { lea rax, [rel l2s_vars + 0x168] } ;     # the inline word being defined (0: none)
[*] -> [* | p:ptr:rax]
inline :asm ctl-n { lea rax, [rel l2s_vars + 0x170] } ;        # the blocks open (see Blocks)
[*] -> [* | p:ptr:rax]
inline :asm ctl-base { lea rax, [rel l2s_vars + 0x178] } ;     # the first of them the code sees
[*] -> [* | p:ptr:rax]
inline :asm elif-hint { lea rax, [rel l2s_vars + 0x180] } ;    # an if on the line of an else in the definition (its line; 0: none)
[*] -> [* | p:ptr:rax]
inline :asm ct-target { lea rax, [rel l2s_vars + 0x380] } ;    # where compile-time code's operations
                                        # go (0 the program, 1 the code being
                                        # compiled; see Control frames)
[*] -> [* | p:ptr:rax]
inline :asm cgf-n { lea rax, [rel l2s_vars + 0x388] } ;        # its frames in the code being compiled,
[*] -> [* | p:ptr:rax]
inline :asm cgf-floor { lea rax, [rel l2s_vars + 0x390] } ;    # the first of the body's,
[*] -> [* | p:ptr:rax]
inline :asm cg-loopf { lea rax, [rel l2s_vars + 0x398] } ;     # the first inside its innermost loop
[*] -> [* | p:ptr:rax]
inline :asm loop-ctl { lea rax, [rel l2s_vars + 0x3a0] } ;     # the block of the innermost loop
[*] -> [* | p:ptr:rax]
inline :asm blk-type { lea rax, [rel l2s_vars + 0x3a8] } ;     # the next block's type (see ctl-type-name)
[*] -> [* | p:ptr:rax]
inline :asm cg-nlab { lea rax, [rel l2s_vars + 0x3b0] } ;      # labels of compile-time code being
[*] -> [* | p:ptr:rax]
inline :asm cg-labfloor { lea rax, [rel l2s_vars + 0x3b8] } ;  # compiled, and the operations going
[*] -> [* | p:ptr:rax]
inline :asm cg-nlfix { lea rax, [rel l2s_vars + 0x3c0] } ;     # to them
[*] -> [* | p:ptr:rax]
inline :asm cg-lfixfloor { lea rax, [rel l2s_vars + 0x3c8] } ;
[*] -> [* | p:ptr:rax]
inline :asm rw-epoch { lea rax, [rel l2s_vars + 0x3d0] } ;     # rewrites (see Rewrites): the rules'
[*] -> [* | p:ptr:rax]
inline :asm rw-nrules { lea rax, [rel l2s_vars + 0x3d8] } ;    # changes, each stage's rules (2 cells),
[*] -> [* | p:ptr:rax]
inline :asm rw-next { lea rax, [rel l2s_vars + 0x3e8] } ;      # the last id, the names made,
[*] -> [* | p:ptr:rax]
inline :asm rw-gen { lea rax, [rel l2s_vars + 0x3f0] } ;
[*] -> [* | p:ptr:rax]
inline :asm rw-pipes { lea rax, [rel l2s_vars + 0x3f8] } ;     # each stage's active pipelines (2 cells),
[*] -> [* | p:ptr:rax]
inline :asm rw-max { lea rax, [rel l2s_vars + 0x408] } ;       # the step budget,
[*] -> [* | p:ptr:rax]
inline :asm rw-loopdet { lea rax, [rel l2s_vars + 0x410] } ;   # loop detection on,
[*] -> [* | p:ptr:rax]
inline :asm rw-ready { lea rax, [rel l2s_vars + 0x418] } ;     # set up,
[*] -> [* | p:ptr:rax]
inline :asm rw-count { lea rax, [rel l2s_vars + 0x420] } ;     # the steps taken,
[*] -> [* | p:ptr:rax]
inline :asm rw-ncap { lea rax, [rel l2s_vars + 0x428] } ;      # the captures of a match,
[*] -> [* | p:ptr:rax]
inline :asm tw-n { lea rax, [rel l2s_vars + 0x430] } ;         # the tokens read ahead, whether the
[*] -> [* | p:ptr:rax]
inline :asm tw-eof { lea rax, [rel l2s_vars + 0x438] } ;       # input ended,
[*] -> [* | p:ptr:rax]
inline :asm rw-off { lea rax, [rel l2s_vars + 0x440] } ;       # a body read without rewrites,
[*] -> [* | p:ptr:rax]
inline :asm rw-scope { lea rax, [rel l2s_vars + 0x448] } ;     # the pipelines saved,
[*] -> [* | p:ptr:rax]
inline :asm rw-total { lea rax, [rel l2s_vars + 0x450] } ;     # the rules,
[*] -> [* | p:ptr:rax]
inline :asm rw-scanning { lea rax, [rel l2s_vars + 0x458] } ;  # a body searched for a match,
[*] -> [* | p:ptr:rax]
inline :asm cp-var { lea rax, [rel l2s_vars + 0x460] } ;       # a capture's parts,
[*] -> [* | p:ptr:rax]
inline :asm cp-name { lea rax, [rel l2s_vars + 0x468] } ;
[*] -> [* | p:ptr:rax]
inline :asm cp-cons { lea rax, [rel l2s_vars + 0x470] } ;
[*] -> [* | p:ptr:rax]
inline :asm rw-sim { lea rax, [rel l2s_vars + 0x478] } ;       # rewrites run on a list: the list,
[*] -> [* | p:ptr:rax]
inline :asm rw-slist { lea rax, [rel l2s_vars + 0x480] } ;     # the place, the steps, their budget,
[*] -> [* | p:ptr:rax]
inline :asm rw-spos { lea rax, [rel l2s_vars + 0x488] } ;      # the patches
[*] -> [* | p:ptr:rax]
inline :asm rw-scount { lea rax, [rel l2s_vars + 0x490] } ;
[*] -> [* | p:ptr:rax]
inline :asm rw-slimit { lea rax, [rel l2s_vars + 0x498] } ;
[*] -> [* | p:ptr:rax]
inline :asm rw-spatches { lea rax, [rel l2s_vars + 0x4a0] } ;
[*] -> [* | p:ptr:rax]
inline :asm emit-direct { lea rax, [rel l2s_vars + 0x4a8] } ;  # compile-time code runs for compile-time
[*] -> [* | p:ptr:rax]
inline :asm next-direct { lea rax, [rel l2s_vars + 0x4b0] } ;  # (see flush-direct)
[*] -> [* | p:ptr:rax]
inline :asm exp-limit { lea rax, [rel l2s_vars + 0x4b8] } ;    # ct-expansion-set-depth-limit's (0: 256)
[*] -> [* | p:ptr:rax]
inline :asm lp-n { lea rax, [rel l2s_vars + 0x4c0] } ;         # language packs (see Language packs),
[*] -> [* | p:ptr:rax]
inline :asm hk-n { lea rax, [rel l2s_vars + 0x4c8] } ;         # token hooks, the last hook's id,
[*] -> [* | p:ptr:rax]
inline :asm hk-next { lea rax, [rel l2s_vars + 0x4d0] } ;
[*] -> [* | p:ptr:rax]
inline :asm hk-sp { lea rax, [rel l2s_vars + 0x4d8] } ;        # the hooks being run,
[*] -> [* | p:ptr:rax]
inline :asm tok-hook { lea rax, [rel l2s_vars + 0x4e0] } ;     # ct-parser-set-token-hook's word (0: none)
[*] -> [* | p:ptr:rax]
inline :asm ct-calls { lea rax, [rel l2s_vars + 0x4e8] } ;     # compile-time words running, nested
[*] -> [* | p:ptr:rax]
inline :asm lab-n { lea rax, [rel l2s_vars + 0x4f0] } ;        # the definition's labels and gotos
[*] -> [* | p:ptr:rax]
inline :asm lab-floor { lea rax, [rel l2s_vars + 0x4f8] } ;    # (from lab-floor on), and an inline
[*] -> [* | p:ptr:rax]
inline :asm lab-x { lea rax, [rel l2s_vars + 0x500] } ;        # word's expansion's number (0: none)
[*] -> [* | p:ptr:rax]
inline :asm lst-n { lea rax, [rel l2s_vars + 0x508] } ;        # list literals open: their blocks' depth
[*] -> [* | p:ptr:rax]
inline :asm ct-pre-n { lea rax, [rel l2s_vars + 0x510] } ;     # the text preamble compile-time code made
[*] -> [* | p:ptr:rax]
inline :asm bss-set { lea rax, [rel l2s_vars + 0x518] } ;      # its bss replaces the runtime's
[*] -> [* | p:ptr:rax]
inline :asm asm-ready { lea rax, [rel l2s_vars + 0x520] } ;    # :asm words at compile time: the
[*] -> [* | p:ptr:rax]
inline :asm code-next { lea rax, [rel l2s_vars + 0x528] } ;    # memory mapped, the next byte of
[*] -> [* | p:ptr:rax]
inline :asm data-next { lea rax, [rel l2s_vars + 0x530] } ;    # their code and of their data, the
[*] -> [* | p:ptr:rax]
inline :asm data-done { lea rax, [rel l2s_vars + 0x538] } ;    # output's data and bss placed there,
[*] -> [* | p:ptr:rax]
inline :asm bss-done { lea rax, [rel l2s_vars + 0x540] } ;     # the output's replacements made and
[*] -> [* | p:ptr:rax]
inline :asm out-gen { lea rax, [rel l2s_vars + 0x548] } ;      # their count when it was placed, the
[*] -> [* | p:ptr:rax]
inline :asm placed-gen { lea rax, [rel l2s_vars + 0x550] } ;   # labels placed (name, address) and
[*] -> [* | p:ptr:rax]
inline :asm nsyms { lea rax, [rel l2s_vars + 0x558] } ;        # the code made (entry, address)
[*] -> [* | p:ptr:rax]
inline :asm njit { lea rax, [rel l2s_vars + 0x560] } ;
[*] -> [* | p:ptr:rax]
inline :asm fault-word { lea rax, [rel l2s_vars + 0x568] } ;   # the word a fault runs (fault-entry)
[*] -> [* | p:ptr:rax]
inline :asm nsubs { lea rax, [rel l2s_vars + 0x570] } ;        # events: the subscriptions, the last
[*] -> [* | p:ptr:rax]
inline :asm sub-id { lea rax, [rel l2s_vars + 0x578] } ;       # one's number, events turned off
[*] -> [* | p:ptr:rax]
inline :asm events-off { lea rax, [rel l2s_vars + 0x580] } ;
[*] -> [* | p:ptr:rax]
inline :asm out-fd { lea rax, [rel l2s_vars + 0x588] } ;       # where the assembly is written
[*] -> [* | p:ptr:rax]
inline :asm tok-count { lea rax, [rel l2s_vars + 0x590] } ;    # the tokens read (the parser's
[*] -> [* | p:ptr:rax]
inline :asm at-end { lea rax, [rel l2s_vars + 0x598] } ;       # position), injecting at the input's
[*] -> [* | p:ptr:rax]
inline :asm tail-n { lea rax, [rel l2s_vars + 0x5a0] } ;       # end, and the text injected there
[*] -> [* | p:ptr:rax]
inline :asm rng-index { lea rax, [rel l2s_vars + 0x5a8] } ;    # ct-rng-*: the state's next number,
[*] -> [* | p:ptr:rax]
inline :asm rng-ready { lea rax, [rel l2s_vars + 0x5b0] } ;    # seeded
[*] -> [* | p:ptr:rax]
inline :asm nalias { lea rax, [rel l2s_vars + 0x5b8] } ;       # names given to definitions' labels
[*] -> [* | p:ptr:rax]
inline :asm mem-fd { lea rax, [rel l2s_vars + 0x5c0] } ;       # the memfd of l2s's memory (-1:
[*] -> [* | p:ptr:rax]
inline :asm helper-in { lea rax, [rel l2s_vars + 0x5c8] } ;    # private), the helper's replies and
[*] -> [* | p:ptr:rax]
inline :asm helper-out { lea rax, [rel l2s_vars + 0x5d0] } ;   # requests (see extern-run)
[*] -> [* | p:ptr:rax]
inline :asm rec-limit { lea rax, [rel l2s_vars + 0x5d8] } ;    # the retry limit of error recovery
[*] -> [* | p:ptr:rax]
inline :asm rec-chain { lea rax, [rel l2s_vars + 0x5e0] } ;    # the stage of a chain of attempts
[*] -> [* | p:ptr:rax]
inline :asm rec-attempt { lea rax, [rel l2s_vars + 0x5e8] } ;  # (0: none), its attempt and limit
[*] -> [* | p:ptr:rax]
inline :asm rec-chain-limit { lea rax, [rel l2s_vars + 0x5f0] } ;
[*] -> [* | p:ptr:rax]
inline :asm rec-active { lea rax, [rel l2s_vars + 0x5f8] } ;   # the stage of the error being
[*] -> [* | p:ptr:rax]
inline :asm rec-resume { lea rax, [rel l2s_vars + 0x600] } ;   # dispatched (0: none), whether a
[*] -> [* | p:ptr:rax]
inline :asm rec-point { lea rax, [rel l2s_vars + 0x608] } ;    # handler resumed, the point chosen
[*] -> [* | p:ptr:rax]
inline :asm npoints { lea rax, [rel l2s_vars + 0x610] } ;      # restore points made, the last id
[*] -> [* | p:ptr:rax]
inline :asm rec-next { lea rax, [rel l2s_vars + 0x618] } ;
[*] -> [* | p:ptr:rax]
inline :asm diag-list { lea rax, [rel l2s_vars + 0x620] } ;    # the warnings and notes raised
[*] -> [* | p:ptr:rax]
inline :asm neffs { lea rax, [rel l2s_vars + 0x628] } ;        # stack effects declared (see effs)
[*] -> [* | p:ptr:rax]
inline :asm nctx { lea rax, [rel l2s_vars + 0x638] } ;         # macros running (see macro-ctx)
[*] -> [* | p:ptr:rax]
inline :asm nsess { lea rax, [rel l2s_vars + 0x640] } ;        # parser sessions open, and the last
[*] -> [* | p:ptr:rax]
inline :asm sess-counter { lea rax, [rel l2s_vars + 0x648] } ; # id given
[*] -> [* | p:ptr:rax]
inline :asm nseps { lea rax, [rel l2s_vars + 0x650] } ;        # separators set (-1: the default)
[*] -> [* | p:ptr:rax]
inline :asm opt-rs { lea rax, [rel l2s_vars + 0x658] } ;       # --check-rstack, --check-dstack,
[*] -> [* | p:ptr:rax]
inline :asm opt-ds { lea rax, [rel l2s_vars + 0x660] } ;       # --stack-guard, --crash-handler,
[*] -> [* | p:ptr:rax]
inline :asm opt-sg { lea rax, [rel l2s_vars + 0x668] } ;       # --source-embed, --word-table
[*] -> [* | p:ptr:rax]
inline :asm opt-ch { lea rax, [rel l2s_vars + 0x670] } ;
[*] -> [* | p:ptr:rax]
inline :asm opt-se { lea rax, [rel l2s_vars + 0x678] } ;
[*] -> [* | p:ptr:rax]
inline :asm opt-wt { lea rax, [rel l2s_vars + 0x680] } ;
[*] -> [* | p:ptr:rax]
inline :asm rs-on { lea rax, [rel l2s_vars + 0x688] } ;        # the word being compiled checks its
[*] -> [* | p:ptr:rax]
inline :asm ds-on { lea rax, [rel l2s_vars + 0x690] } ;        # return stack, its data stack (and
[*] -> [* | p:ptr:rax]
inline :asm rs-lab { lea rax, [rel l2s_vars + 0x698] } ;       # the labels of the failures)
[*] -> [* | p:ptr:rax]
inline :asm ds-lab { lea rax, [rel l2s_vars + 0x6a0] } ;
[*] -> [* | p:ptr:rax]
inline :asm rs-used { lea rax, [rel l2s_vars + 0x6a8] } ;      # a return stack check written
[*] -> [* | p:ptr:rax]
inline :asm kw-addr { lea rax, [rel l2s_vars + 0x6b0] } ;      # where the word's name is
[*] -> [* | p:ptr:rax]
inline :asm opt-lib { lea rax, [rel l2s_vars + 0x6b8] } ;      # a library (--artifact), --c-abi,
[*] -> [* | p:ptr:rax]
inline :asm opt-cabi { lea rax, [rel l2s_vars + 0x6c0] } ;     # -o's path
[*] -> [* | p:ptr:rax]
inline :asm out-path { lea rax, [rel l2s_vars + 0x6c8] } ;
[*] -> [* | p:ptr:rax]
inline :asm hdr-names { lea rax, [rel l2s_vars + 0x6d0] } ;    # the C wrappers' names (address,
[*] -> [* | p:ptr:rax]
inline :asm hdr-n { lea rax, [rel l2s_vars + 0x6d8] } ;        # length), for the header
[*] -> [* | p:ptr:rax]
inline :asm pres { lea rax, [rel l2s_vars + 0x6e0] } ;         # inline preserve read
[*] -> [* | p:ptr:rax]
inline :asm opt-noart { lea rax, [rel l2s_vars + 0x6e8] } ;    # --no-artifact: no output
[*] -> [* | p:ptr:rax]
inline :asm opt-script { lea rax, [rel l2s_vars + 0x17c0] } ;   # --script (no [info] line for it)
[*] -> [* | p:ptr:rax]
inline :asm helper-bin { lea rax, [rel l2s_vars + 0x17e0] } ;   # the helper's executable (a C string)
[*] -> [* | p:ptr:rax]
inline :asm helper-tmp { lea rax, [rel l2s_vars + 0x17e8] } ;   # it is a temporary file (not cached)
[*] -> [* | p:ptr:rax]
inline :asm ct-ran-entry { lea rax, [rel l2s_vars + 0x17d8] } ; # the definition a compile-time
                                        # directive ran last
[*] -> [* | p:ptr:rax]
inline :asm info-built { lea rax, [rel l2s_vars + 0x17c8] } ;   # the [info] built line waits for
                                        # the program --ct-run-main runs
[*] -> [* | p:ptr:rax]
inline :asm opt-ctdepth { lea rax, [rel l2s_vars + 0xa00] } ;  # --ct-max-depth (0: 1000)
[*] -> [* | p:ptr:rax]
inline :asm opt-dsz { lea rax, [rel l2s_vars + 0xa08] } ;      # --stack-size, --rstack-size (0: 64 KiB)
[*] -> [* | p:ptr:rax]
inline :asm opt-rsz { lea rax, [rel l2s_vars + 0xa10] } ;
[*] -> [* | p:ptr:rax]
inline :asm opt-strip { lea rax, [rel l2s_vars + 0xa18] } ;    # --strip, --small: ld -s
[*] -> [* | p:ptr:rax]
inline :asm opt-tokens { lea rax, [rel l2s_vars + 0xa30] } ;   # --emit-tokens
[*] -> [* | p:ptr:rax]
inline :asm opt-dfmt { lea rax, [rel l2s_vars + 0xa48] } ;     # --diagnostics-format: 0 text, 1 json, 2 sarif
[*] -> [* | p:ptr:rax]
inline :asm take-a { lea rax, [rel l2s_vars + 0xa20] } ;       # an option waiting for its value
[*] -> [* | p:ptr:rax]
inline :asm take-n { lea rax, [rel l2s_vars + 0xa28] } ;
[*] -> [* | p:ptr:rax]
inline :asm opt-ctmain { lea rax, [rel l2s_vars + 0x6f0] } ;   # --ct-run-main
[*] -> [* | p:ptr:rax]
inline :asm opt-leak { lea rax, [rel l2s_vars + 0x6f8] } ;      # --leak-check, and its ledgers
[*] -> [* | p:ptr:rax]
inline :asm lk-issues { lea rax, [rel l2s_vars + 0x17d0] } ;    # the leak check found leaks
[*] -> [* | p:ptr:rax]
inline :asm lk-mem { lea rax, [rel l2s_vars + 0x700] } ;        # (see lk-run)
[*] -> [* | p:ptr:rax]
inline :asm lk-regs { lea rax, [rel l2s_vars + 0x708] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-scan { lea rax, [rel l2s_vars + 0x710] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-rng { lea rax, [rel l2s_vars + 0x718] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-nrng { lea rax, [rel l2s_vars + 0x720] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-file { lea rax, [rel l2s_vars + 0x728] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-mreg { lea rax, [rel l2s_vars + 0x730] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-nmreg { lea rax, [rel l2s_vars + 0x738] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-fds { lea rax, [rel l2s_vars + 0x740] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-nfds { lea rax, [rel l2s_vars + 0x748] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-inh { lea rax, [rel l2s_vars + 0x750] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-ninh { lea rax, [rel l2s_vars + 0x758] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-man { lea rax, [rel l2s_vars + 0x760] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-nman { lea rax, [rel l2s_vars + 0x768] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-fan { lea rax, [rel l2s_vars + 0x770] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-nfan { lea rax, [rel l2s_vars + 0x778] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-cnt { lea rax, [rel l2s_vars + 0x780] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-fn { lea rax, [rel l2s_vars + 0x788] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-fnn { lea rax, [rel l2s_vars + 0x790] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-grp { lea rax, [rel l2s_vars + 0x798] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-ngrp { lea rax, [rel l2s_vars + 0x7a0] } ;
[*] -> [* | p:ptr:rax]
inline :asm lk-fdmode { lea rax, [rel l2s_vars + 0x7a8] } ;
[*] -> [* | p:ptr:rax]
inline :asm opt-asm { lea rax, [rel l2s_vars + 0x7b0] } ;      # --emit-asm: the assembly written
[*] -> [* | p:ptr:rax]
inline :asm opt-run { lea rax, [rel l2s_vars + 0x7b8] } ;      # --run: the program run once built
[*] -> [* | p:ptr:rax]
inline :asm opt-build { lea rax, [rel l2s_vars + 0x4a80] } ;    # --build: the source is a build script, run once built
[*] -> [* | p:ptr:rax]
inline :asm art-kind { lea rax, [rel l2s_vars + 0x7c0] } ;     # 0 exe, 1 shared, 2 static, 3 obj
[*] -> [* | p:ptr:rax]
inline :asm run-from { lea rax, [rel l2s_vars + 0x7c8] } ;     # the argument after --, or 0
[*] -> [* | p:ptr:rax]
inline :asm in-path { lea rax, [rel l2s_vars + 0x7d0] } ;      # the input file's path, or 0
[*] -> [* | p:ptr:rax]
inline :asm asm-out { lea rax, [rel l2s_vars + 0x7d8] } ;      # the assembly goes to stdout
[*] -> [* | p:ptr:rax]
inline :asm last-merged { lea rax, [rel l2s_vars + 0x188] } ;  # the last block closed was an if
                                        # merged into an elif chain
[*] -> [* | p:ptr:rax]
inline :asm elif-hint-col { lea rax, [rel l2s_vars + 0x190] } ;
[*] -> [* | p:ptr:rax]
inline :asm def-cur { lea rax, [rel l2s_vars + 0x198] } ;      # where the definition's body starts:
[*] -> [* | p:ptr:rax]
inline :asm def-end { lea rax, [rel l2s_vars + 0x1a0] } ;      # the input, its end, line and depth
[*] -> [* | p:ptr:rax]
inline :asm def-line { lea rax, [rel l2s_vars + 0x1a8] } ;
[*] -> [* | p:ptr:rax]
inline :asm def-depth { lea rax, [rel l2s_vars + 0x1b0] } ;
[*] -> [* | p:ptr:rax]
inline :asm alias { lea rax, [rel l2s_vars + 0x1b8] } ;        # the prefix of the import being read
[*] -> [* | p:ptr:rax]
inline :asm alias-len { lea rax, [rel l2s_vars + 0x1c0] } ;    # (0: none)
[*] -> [* | p:ptr:rax]
inline :asm nanames { lea rax, [rel l2s_vars + 0x1c8] } ;      # the names an aliased file defines
[*] -> [* | p:ptr:rax]
inline :asm cs-free { lea rax, [rel l2s_vars + 0x1d0] } ;      # cimport: the scratch's next byte,
[*] -> [* | p:ptr:rax]
inline :asm co-free { lea rax, [rel l2s_vars + 0x1d8] } ;      # the declarations' next byte,
[*] -> [* | p:ptr:rax]
inline :asm ntdefs { lea rax, [rel l2s_vars + 0x1e0] } ;       # the counts of its maps and tables
[*] -> [* | p:ptr:rax]
inline :asm ncenv { lea rax, [rel l2s_vars + 0x1e8] } ;
[*] -> [* | p:ptr:rax]
inline :asm ncknown { lea rax, [rel l2s_vars + 0x1f0] } ;
[*] -> [* | p:ptr:rax]
inline :asm ncemitted { lea rax, [rel l2s_vars + 0x1f8] } ;
[*] -> [* | p:ptr:rax]
inline :asm ndnames { lea rax, [rel l2s_vars + 0x200] } ;
[*] -> [* | p:ptr:rax]
inline :asm nctoks { lea rax, [rel l2s_vars + 0x208] } ;
[*] -> [* | p:ptr:rax]
inline :asm cpos { lea rax, [rel l2s_vars + 0x210] } ;         # a constant expression's next token
[*] -> [* | p:ptr:rax]
inline :asm cfail { lea rax, [rel l2s_vars + 0x218] } ;        # and whether it failed
[*] -> [* | p:ptr:rax]
inline :asm cunit-size { lea rax, [rel l2s_vars + 0x220] } ;   # a struct's run of bit-fields: the
[*] -> [* | p:ptr:rax]
inline :asm cunit-bits { lea rax, [rel l2s_vars + 0x228] } ;   # unit's size and bits taken, and
[*] -> [* | p:ptr:rax]
inline :asm cbits-no { lea rax, [rel l2s_vars + 0x230] } ;     # the number of the next _bitsN
[*] -> [* | p:ptr:rax]
inline :asm struct-name-len { lea rax, [rel l2s_vars + 0x150] } ;

# The dictionary, of 128-byte entries (see Words), and tables of 64-byte
# entries.
[*] -> [* | p:ptr:rax]
inline :asm dict { mov rax, [rel l2s_vars + 0x3000] } ;
[*] -> [* | p:ptr:rax]
inline :asm buckets { mov rax, [rel l2s_vars + 0x3058] } ;      # the dictionary's hash chains
[*] -> [* | p:ptr:rax]
inline :asm refs { mov rax, [rel l2s_vars + 0x3008] } ;         # name, length, file, line: a word used before
                                        # its definition
[*] -> [* | p:ptr:rax]
inline :asm locals { mov rax, [rel l2s_vars + 0x3010] } ;       # name, length, depth, slot
[*] -> [* | p:ptr:rax]
inline :asm strings { mov rax, [rel l2s_vars + 0x3018] } ;      # address, length
[*] -> [* | p:ptr:rax]
inline :asm files { mov rax, [rel l2s_vars + 0x3020] } ;        # path, length, device, inode, the text's
                                        # end and start, the alias (address,
                                        # length)
[*] -> [* | p:ptr:rax]
inline :asm pool { mov rax, [rel l2s_vars + 0x3028] } ;         # strings' bytes and paths
[*] -> [* | p:ptr:rax]
inline :asm srcbuf { mov rax, [rel l2s_vars + 0x3030] } ;       # the files' text
[*] -> [* | p:ptr:rax]
inline :asm code { mov rax, [rel l2s_vars + 0x3038] } ;         # the output
[*] -> [* | p:ptr:rax]
inline :asm errbuf { mov rax, [rel l2s_vars + 0x3040] } ;       # an error message
[*] -> [* | p:Stat:rax]
inline :asm statbuf { mov rax, [rel l2s_vars + 0x3048] } ;      # a file's stat
[*] -> [* | p:ptr:rax]
inline :asm ctypes { mov rax, [rel l2s_vars + 0x3070] } ;       # cstructs: name, length, size, alignment,
                                        # their C classes (see eightbytes)
[*] -> [* | p:ptr:rax]
inline :asm defs { mov rax, [rel l2s_vars + 0x3080] } ;         # names given by define: name, length
[*] -> [* | p:ptr:rax]
inline :asm conds { mov rax, [rel l2s_vars + 0x3088] } ;        # the open ifdefs: whether each is active
[*] -> [* | p:ptr:rax]
inline :asm ctl { mov rax, [rel l2s_vars + 0x3090] } ;          # the blocks open (Block)
[*] -> [* | p:ptr:rax]
inline :asm ctl-fr { mov rax, [rel l2s_vars + 0x31a0] } ;       # and of each (BlockFrame)
[*] -> [* | p:ptr:rax]
inline :asm cgf { mov rax, [rel l2s_vars + 0x31a8] } ;          # frames in compile-time code: map, matches
[*] -> [* | p:ptr:rax]
inline :asm cg-labs { mov rax, [rel l2s_vars + 0x31b0] } ;      # labels: name, operation (-1: not placed)
[*] -> [* | p:ptr:rax]
inline :asm cg-lfix { mov rax, [rel l2s_vars + 0x31b8] } ;      # operations going to labels: index, label
[*] -> [* | p:ptr:rax]
inline :asm rw-rules { mov rax, [rel l2s_vars + 0x31c0] } ;     # rewrite rules, each stage's
[*] -> [* | p:ptr:rax]
inline :asm rw-caps { mov rax, [rel l2s_vars + 0x31c8] } ;      # a match's captures: name, sequence?, start, count
[*] -> [* | p:ptr:rax]
inline :asm tw { mov rax, [rel l2s_vars + 0x32a0] } ;           # tokens read ahead for rewrites
[*] -> [* | p:ptr:rax]
inline :asm lp-tab { mov rax, [rel l2s_vars + 0x31d0] } ;       # language packs (Pack)
[*] -> [* | p:ptr:rax]
inline :asm hk-tab { mov rax, [rel l2s_vars + 0x31d8] } ;       # token hooks (Hook)
[*] -> [* | p:ptr:rax]
inline :asm hk-run { mov rax, [rel l2s_vars + 0x31e0] } ;       # the hooks being run, in order
[*] -> [* | p:ptr:rax]
inline :asm own-tab { mov rax, [rel l2s_vars + 0x31e8] } ;      # each definition's pack, 0 or -1
[*] -> [* | p:ptr:rax]
inline :asm labs { mov rax, [rel l2s_vars + 0x31f0] } ;         # label or goto, name, length, line
[*] -> [* | p:ptr:rax]
inline :asm lsts { mov rax, [rel l2s_vars + 0x31f8] } ;         # (see lst-n)
[*] -> [* | p:ptr:rax]
inline :asm ct-pre { mov rax, [rel l2s_vars + 0x3200] } ;       # (see ct-pre-n)
[*] -> [* | p:ptr:rax]
inline :asm asm-syms { mov rax, [rel l2s_vars + 0x3208] } ;     # (see nsyms)
[*] -> [* | p:ptr:rax]
inline :asm asm-jit { mov rax, [rel l2s_vars + 0x3210] } ;      # (see njit)
[*] -> [* | p:ptr:rax]
inline :asm asm-scr { mov rax, [rel l2s_vars + 0x3218] } ;      # a batch's labels, a time
[*] -> [* | p:ptr:rax]
inline :asm asm-cmd { mov rax, [rel l2s_vars + 0x3220] } ;      # a command and its arguments
[*] -> [* | p:ptr:rax]
inline :asm fault-stack { mov rax, [rel l2s_vars + 0x3228] } ;  # the stack a fault is handled on
[*] -> [* | p:ptr:rax]
inline :asm tail { mov rax, [rel l2s_vars + 0x3238] } ;         # (see tail-n)
[*] -> [* | p:ptr:rax]
inline :asm mt-state { mov rax, [rel l2s_vars + 0x3240] } ;     # (see rng-index)
[*] -> [* | p:ptr:rax]
inline :asm aliases { mov rax, [rel l2s_vars + 0x3248] } ;      # (see nalias): name, entry
[*] -> [* | p:ptr:rax]
inline :asm cap-buf { mov rax, [rel l2s_vars + 0x3250] } ;      # an extern's call, as text
[*] -> [* | p:ptr:rax]
inline :asm helper-io { mov rax, [rel l2s_vars + 0x3258] } ;    # a request to the helper
[*] -> [* | p:ptr:rax]
inline :asm rpoints { mov rax, [rel l2s_vars + 0x3260] } ;      # the last 64 restore points
[*] -> [* | p:ptr:rax]
inline :asm effs { mov rax, [rel l2s_vars + 0x3268] } ;         # stack effects declared
[*] -> [* | p:ptr:rax]
inline :asm macro-ctx { mov rax, [rel l2s_vars + 0x3278] } ;    # the macros running (maps)
[*] -> [* | p:ptr:rax]
inline :asm sessions { mov rax, [rel l2s_vars + 0x3280] } ;     # the parser sessions open
[*] -> [* | p:ptr:rax]
inline :asm seps { mov rax, [rel l2s_vars + 0x3288] } ;         # the separators, as set, and
[*] -> [* | p:ptr:rax]
inline :asm sep-order { mov rax, [rel l2s_vars + 0x3290] } ;    # longest first
[*] -> [* | p:ptr:rax]
inline :asm subs { mov rax, [rel l2s_vars + 0x3230] } ;         # (see nsubs): number, pattern,
                                        # handler, removed (1) or its owner
                                        # (a definition; 0 none)
[*] -> [* | p:ptr:rax]
inline :asm anames { mov rax, [rel l2s_vars + 0x30a0] } ;       # name, length, whether a struct's
[*] -> [* | p:ptr:rax]
inline :asm cs-base { mov rax, [rel l2s_vars + 0x30b8] } ;      # cimport: the scratch,
[*] -> [* | p:ptr:rax]
inline :asm co-base { mov rax, [rel l2s_vars + 0x30c0] } ;      # the declarations,
[*] -> [* | p:ptr:rax]
inline :asm tdefs { mov rax, [rel l2s_vars + 0x30c8] } ;        # the typedefs (name, type),
[*] -> [* | p:ptr:rax]
inline :asm cenv { mov rax, [rel l2s_vars + 0x30d0] } ;         # the constants' values,
[*] -> [* | p:ptr:rax]
inline :asm cknown { mov rax, [rel l2s_vars + 0x30d8] } ;       # the structs by tag and name,
[*] -> [* | p:ptr:rax]
inline :asm cemitted { mov rax, [rel l2s_vars + 0x30e0] } ;     # the consts written,
[*] -> [* | p:ptr:rax]
inline :asm dnames { mov rax, [rel l2s_vars + 0x30e8] } ;       # the #defines in order,
[*] -> [* | p:ptr:rax]
inline :asm ctoks { mov rax, [rel l2s_vars + 0x30f0] } ;        # an expression's tokens,
[*] -> [* | p:ptr:rax]
inline :asm cwords { mov rax, [rel l2s_vars + 0x30f8] } ;       # a string's words,
[*] -> [* | p:ptr:rax]
inline :asm cparts { mov rax, [rel l2s_vars + 0x3100] } ;       # a list's parts,
[*] -> [* | p:ptr:rax]
inline :asm cdecls { mov rax, [rel l2s_vars + 0x3108] } ;       # a declaration's declarators
[*] -> [* | p:ptr:rax]
inline :asm cdecls2 { mov rax, [rel l2s_vars + 0x3110] } ;
[*] -> [* | p:ptr:rax]
inline :asm bss { mov rax, [rel l2s_vars + 0x3078] } ;          # { } lists: their number of cells
[*] -> [* | p:ptr:rax]
inline :asm incs { mov rax, [rel l2s_vars + 0x3068] } ;         # -I directories: path (a / after it), length
[*] -> [* | p:ptr:rax]
inline :asm xargs { mov rax, [rel l2s_vars + 0x3060] } ;        # an extern's parameters as they are read

# The address of entry i.
[*, i:int | table:ptr] -> [* | addr:ptr]
inline word entry swap 64 * + end

# ---- Output ----------------------------------------------------------------

[* | int] -> [*]
inline word emit
    obuf @ on @ + swap u8!
    on on @ 1 + !
end

[*, a:ptr | n:int] -> [*]
word put
    let a n in
        obuf @ on @ + a n memmove
        on on @ n + !
    end
end

[*] -> [*]
word nl '\n' emit end

[*, ptr | int] -> [*]
word say put nl end

# (n >= 0, in decimal).
[* | n:int] -> [*]
word put-dec
    dup 9 > if
        dup 10 / put-dec
    end
    10 % '0' + emit
end

# (all 64 bits, in hex).
[* | n:int] -> [*]
word put-hex
    "0x" put
    let v in
        16 for
            v r@ 1 - 4 * shr 15 band hex_char emit
        end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm ecap-on { lea rax, [rel l2s_vars + 0x1f00] } ;     # stderr held back (from the parse's end
[*] -> [* | p:ptr:rax]
inline :asm ecap-buf { lea rax, [rel l2s_vars + 0x1f08] } ;    # to the emission's: stdout first), what it holds,
[*] -> [* | p:ptr:rax]
inline :asm ecap-n { lea rax, [rel l2s_vars + 0x1f10] } ;      # its length
[*] -> [* | p:ptr:rax]
inline :asm ecap-cap { lea rax, [rel l2s_vars + 0x1f18] } ;    # and room

# (not inlined: a call on one way of its `if` makes the SSA form build
# each word inlining it again for each copy, l2s 25% slower to compile)
# Stderr written as it comes again, what was held back written.
[*] -> [*]
word ecap-end
    ecap-on @ if
        ecap-on 0 !
        2 ecap-buf @ ecap-n @ write-all
        ecap-n 0 !
    end
end noinline

# What a compile that may be cached told on stderr (bc-on): the cache keeps it
# (bc-save) and it is told again with its result; in an image too.  A warning's
# colours are in it as a 0 in place of the escape byte, for the terminal of then.
global told
global told-n
global told-cap

[*, addr:ptr | n:int] -> [*]
word told-add
    let a n in
        told-n @ n + told-cap @ > if
            told-cap @ 2 * told-n @ n + max 4096 max
            let nc in
                told @ if told @ nc hrealloc else nc halloc end told!
                nc told-cap!
            end
        end
        told @ told-n @ + a n memmove
        told-n n +!
    end
end noinline

# Told text on stderr: with its colours when stderr takes them now.
[*, addr:ptr | n:int] -> [*]
word told-out
    let a n in
        n 0 <= if ret end
        a n 0 index_of_byte 0 < if 2 a n write-plain ret end
        n halloc 2 color-on? 0 0
        let b hued i k in
            while i n < do
                a i + u8@
                let x in
                    x 0 != if b k + x u8! 1 k+! 1 i+!
                    elif hued if b k + 27 u8! 1 k+! 1 i+!
                    else while i n < and-if a i + u8@ 'm' != end do 1 i+! end 1 i+! end
                end
            end
            2 b k write-plain
            b hfree
        end
    end
end noinline

# Text for stderr: noted when it is the compile's.
[*, addr:ptr | n:int] -> [*]
word write-told
    let a n in
        # (-v's lines are not a cached compile's: the first level's are
        # nothing to note, with another's it is not kept)
        n 4 > and-if a 2 "[v" s= a 3 + u8@ ']' == and end if
            a 2 + u8@ '1' != if bc-notes 1 +! end
        elif bc-on @ if
            told-again
            a n told-add
        else
            bc-notes 1 +!
        end
        a n told-out
    end
end noinline

# All of it.
[*, fd:int, addr:ptr | n:int] -> [*]
word write-all
    let fd a n in
        fd 2 == ecap-on @ and if
            ecap-n @ n + ecap-cap @ > if
                ecap-cap @ 2 * ecap-n @ n + max 4096 max
                let nc in
                    ecap-buf @ 0 == if nc halloc else ecap-buf @ nc hrealloc end
                    ecap-buf swap !
                    ecap-cap nc !
                end
            end
            ecap-buf @ ecap-n @ + a n memmove
            ecap-n ecap-n @ n + !
            ret
        end
        fd 2 == n 0 > and if a n write-told ret end
        fd a n write-plain
    end
end

[*, fd:int, addr:ptr | n:int] -> [*]
word write-plain
    let fd a n in
        while n 0 > do
            fd a n syscall.write
            dup 1 < if
                drop 1 exit
            end
            dup a+!
            n swap - n!
        end
    end
end

# ---- Errors ----------------------------------------------------------------
#
# Errors are reported as "error[CODE]: MESSAGE", the place with its source
# line and a caret under the token, notes and helps, all of them at the end
# with their count.  A message may begin with "[CODE] " to name its code;
# otherwise the code is found from the message, with the table below.  An
# error of the parser (of the categories parser_error, macro_error,
# definition_error, import_error and preprocessor_error) does not end the
# compile: the input is skipped to the next definition and parsing goes on, up
# to 20 errors.

[*] -> [* | p:ptr:rax]
inline :asm dg-buf { mov rax, [rel l2s_vars + 0x32b0] } ;       # the diagnostics, as printed
[*] -> [* | p:ptr:rax]
inline :asm nt-buf { mov rax, [rel l2s_vars + 0x32b8] } ;       # the notes of the one being made,
[*] -> [* | p:ptr:rax]
inline :asm hp-buf { mov rax, [rel l2s_vars + 0x32c0] } ;       # and its helps (lines)
[*] -> [* | p:ptr:rax]
inline :asm src-scr { mov rax, [rel l2s_vars + 0x3348] } ;      # a file read for its source line
[*] -> [* | p:ptr:rax]
inline :asm dg-n { lea rax, [rel l2s_vars + 0x7e0] } ;         # bytes in dg-buf
[*] -> [* | p:ptr:rax]
inline :asm dg-errs { lea rax, [rel l2s_vars + 0x7e8] } ;      # the errors and warnings reported
[*] -> [* | p:ptr:rax]
inline :asm dg-warns { lea rax, [rel l2s_vars + 0x7f0] } ;
[*] -> [* | p:ptr:rax]
inline :asm jb { lea rax, [rel l2s_vars + 0x800] } ;           # the parser's place to go on from: its
                                        # return address, rsp, r12, r13, rbp
[*] -> [* | p:ptr:rax]
inline :asm jb-on { lea rax, [rel l2s_vars + 0x828] } ;        # whether one is set
[*] -> [* | p:ptr:rax]
inline :asm nt-n { lea rax, [rel l2s_vars + 0x830] } ;
[*] -> [* | p:ptr:rax]
inline :asm hp-n { lea rax, [rel l2s_vars + 0x838] } ;
[*] -> [* | p:ptr:rax]
inline :asm cur-def { lea rax, [rel l2s_vars + 0x840] } ;      # the definition being parsed (entry)
[*] -> [* | p:ptr:rax]
inline :asm cur-mac { lea rax, [rel l2s_vars + 0x848] } ;      # the macro being read: name, length
[*] -> [* | p:ptr:rax]
inline :asm cur-mac-n { lea rax, [rel l2s_vars + 0x850] } ;
[*] -> [* | p:ptr:rax]
inline :asm dg-emit { lea rax, [rel l2s_vars + 0x858] } ;      # the word being emitted (entry)
[*] -> [* | p:ptr:rax]
inline :asm dg-col { lea rax, [rel l2s_vars + 0x860] } ;       # a place given: column (0: none),
[*] -> [* | p:ptr:rax]
inline :asm dg-len { lea rax, [rel l2s_vars + 0x868] } ;       # caret length and line
[*] -> [* | p:ptr:rax]
inline :asm dg-line { lea rax, [rel l2s_vars + 0x870] } ;
[*] -> [* | p:ptr:rax]
inline :asm dg-noctx { lea rax, [rel l2s_vars + 0x878] } ;     # no parser notes for the next error
[*] -> [* | p:ptr:rax]
inline :asm dg-max { lea rax, [rel l2s_vars + 0x880] } ;       # the errors after which the compile stops
[*] -> [* | p:ptr:rax]
inline :asm open-line { lea rax, [rel l2s_vars + 0x888] } ;    # the place of the next block's opener,
[*] -> [* | p:ptr:rax]
inline :asm open-col { lea rax, [rel l2s_vars + 0x890] } ;     # when not the token's (0: the token's)
[*] -> [* | p:ptr:rax]
inline :asm ltok { lea rax, [rel l2s_vars + 0x898] } ;         # the token before the token: address,
[*] -> [* | p:ptr:rax]
inline :asm ltok-len { lea rax, [rel l2s_vars + 0x8a0] } ;     # length, line, file
[*] -> [* | p:ptr:rax]
inline :asm ltok-line { lea rax, [rel l2s_vars + 0x8a8] } ;
[*] -> [* | p:ptr:rax]
inline :asm ltok-file { lea rax, [rel l2s_vars + 0x8b0] } ;
[*] -> [* | p:ptr:rax]
inline :asm tl-tok { lea rax, [rel l2s_vars + 0x8b8] } ;       # the first token outside a definition
[*] -> [* | p:ptr:rax]
inline :asm tl-len { lea rax, [rel l2s_vars + 0x8c0] } ;       # that is no form: address, length,
[*] -> [* | p:ptr:rax]
inline :asm tl-line { lea rax, [rel l2s_vars + 0x8c8] } ;      # line, file and column
[*] -> [* | p:ptr:rax]
inline :asm tl-file { lea rax, [rel l2s_vars + 0x8d0] } ;
[*] -> [* | p:ptr:rax]
inline :asm tl-col { lea rax, [rel l2s_vars + 0x8d8] } ;
[*] -> [* | p:ptr:rax]
inline :asm ncalls { lea rax, [rel l2s_vars + 0x8e0] } ;       # calls (cl-tab): caller entry, name, length
[*] -> [* | p:ptr:rax]
inline :asm cl-tab { mov rax, [rel l2s_vars + 0x3358] } ;
[* | a:any:rax] -> [*]
inline :asm cl-tab! { mov [rel l2s_vars + 0x3358], rax } ;      # (the calls moved to a bigger table, see call-add)
[*] -> [* | p:ptr:rax]
inline :asm no-dce { lea rax, [rel l2s_vars + 0x8e8] } ;       # --no-dce: every word emitted
[*] -> [* | p:ptr:rax]
inline :asm dsp { lea rax, [rel l2s_vars + 0x8f0] } ;          # the token the parser dispatched last
[*] -> [* | p:ptr:rax]
inline :asm dsp-len { lea rax, [rel l2s_vars + 0x8f8] } ;      # (where an error with no place
[*] -> [* | p:ptr:rax]
inline :asm dsp-line { lea rax, [rel l2s_vars + 0x900] } ;     # of its own is): address, length, line,
[*] -> [* | p:ptr:rax]
inline :asm dsp-file { lea rax, [rel l2s_vars + 0x908] } ;     # file
[*] -> [* | p:ptr:rax]
inline :asm reached { mov rax, [rel l2s_vars + 0x3360] } ;      # the words main reaches (a byte each: 1 named
                                        # once, 2 more often or not counted)

# As jb-set, for an event dispatch: 0, and 1 when ev-jb-throw comes back
# to it (a handler's error resumed).
[*] -> [* | bool]
:asm ev-jb-set {
    lea rcx, [rel l2s_vars + 0x37a8]
    mov rax, [rsp]
    mov [rcx], rax
    lea rax, [rsp + 8]
    mov [rcx + 8], rax
    mov [rcx + 16], r12
    mov [rcx + 24], r13
    mov [rcx + 32], rbp
    sub r12, 8
    mov qword [r12], 0
} ;
returns-twice

# Goes back to where ev-jb was set, with 1.
[*] -> [*]
:asm ev-jb-throw {
    lea rcx, [rel l2s_vars + 0x37a8]
    mov r12, [rcx + 16]
    mov r13, [rcx + 24]
    mov rbp, [rcx + 32]
    mov rsp, [rcx + 8]
    sub r12, 8
    mov qword [r12], 1
    jmp [rcx]
} ; noreturn

[*] -> [* | p:ptr:rax]
inline :asm ev-jb { lea rax, [rel l2s_vars + 0x37a8] } ;        # an event dispatch's catch point (5 cells)
[*] -> [* | p:ptr:rax]
inline :asm ev-jb-on { lea rax, [rel l2s_vars + 0x37d0] } ;     # the catch point is set
[*] -> [* | p:ptr:rax]
inline :asm ev-resumed { lea rax, [rel l2s_vars + 0x37d8] } ;   # a handler's error was resumed

# 0, and 1 when jb-throw comes back to it.
[*] -> [* | bool]
:asm jb-set {
    lea rcx, [rel l2s_vars + 0x800]
    mov rax, [rsp]
    mov [rcx], rax
    lea rax, [rsp + 8]
    mov [rcx + 8], rax
    mov [rcx + 16], r12
    mov [rcx + 24], r13
    mov [rcx + 32], rbp
    sub r12, 8
    mov qword [r12], 0
} ;
returns-twice

# Goes back to where jb-set was called, with 1.
[*] -> [*]
:asm jb-throw {
    lea rcx, [rel l2s_vars + 0x800]
    mov r12, [rcx + 16]
    mov r13, [rcx + 24]
    mov rbp, [rcx + 32]
    mov rsp, [rcx + 8]
    sub r12, 8
    mov qword [r12], 1
    jmp [rcx]
} ; noreturn

# BEGIN DIAGNOSTIC EXPLAIN
# --explain's text of each code, after a line "~~~ CODE".
[*] -> [*, addr:ptr | n:int]
word dg-explain
    "~~~ c-header-effect\nc-header-effect\ncategory: compilation_error, phase: compile\n\nWith `--emit-header` a word's effect gives its C function's parameters and result, and the stack check found that the word takes or leaves other cells than the comment says. Correct the comment, or the word.\n~~~ c-header-name\nc-header-name\ncategory: compilation_error, phase: compile\n\n`--emit-header` gives a word's C function the word's own name, and this one is C's: a keyword, a function or type of the C library, a C function the program calls, or a name the assembly uses. A library with a function of such a name would take the place of C's own. Rename the word (or the struct, enum or kind), or give `--emit-header-prefix P`, which is put before every name.\n~~~ cimport-unreadable\ncimport-unreadable\ncategory: import_error, phase: import\n\nAn `import` or `cimport` could not be resolved or read. Imports are searched relative to the importing file, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ compilation-aborted\ncompilation-aborted\ncategory: compilation_error, phase: compile\n\nThe compilation stopped (too many errors, or a failure without a more precise code).\n~~~ compilation-failed\ncompilation-failed\ncategory: compilation_error, phase: compile\n\nThe compilation stopped (too many errors, or a failure without a more precise code).\n~~~ ct-argument-invalid\nct-argument-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-argument-type\nct-argument-type\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-asm-failed\nct-asm-failed\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-collection-empty\nct-collection-empty\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-control-flow-invalid\nct-control-flow-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-diagnostic-raised\nct-diagnostic-raised\ncategory: ct_diagnostic, phase: ct-diagnostic\n\nCompile-time code raised this error on purpose (ct-diagnostic-error and friends).\n~~~ ct-event-handler-invalid\nct-event-handler-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-extern-unavailable\nct-extern-unavailable\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-index-out-of-range\nct-index-out-of-range\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-jit-failed\nct-jit-failed\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-loop-index-unavailable\nct-loop-index-unavailable\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n\nnote: `i` is only valid while executing an active `for ... end` loop body\nhelp: move `i` into the body of a `for ... end` loop\nhelp: if you need a manual counter, track it in a variable\n~~~ ct-map-immutable\nct-map-immutable\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-map-key-invalid\nct-map-key-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-memory-fault\nct-memory-fault\ncategory: ct_execution_error, phase: ct-execution\n\nCompile-time code read or wrote memory it may not use: a bad address (a number used as a pointer, memory already freed) or a native stack overflow (deep recursion in :asm code). It is reported at the op of compile-time code that faulted, with the compile-time words running.\n~~~ ct-memory-limit\nct-memory-limit\ncategory: ct_execution_error, phase: ct-execution\n\nParsing and the compile-time code it runs needed more memory than --ct-memory-limit allows (8192 MB by default), or compile-time code could not map the memory it asked for.\n~~~ ct-note-raised\nct-note-raised\nkind: warning\n\n~~~ ct-parser-error-raised\nct-parser-error-raised\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ ct-recursion-limit\nct-recursion-limit\ncategory: ct_execution_error, phase: ct-execution\n\nCompile-time code called itself, directly or not, more deeply than --ct-max-depth allows (1000 nested calls by default): usually a recursive word or macro without a base case.\n~~~ ct-rstack-unbalanced\nct-rstack-unbalanced\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-runtime-call-invalid\nct-runtime-call-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-runtime-only-target\nct-runtime-only-target\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-stack-overflow\nct-stack-overflow\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-stack-underflow\nct-stack-underflow\ncategory: ct_execution_error, phase: ct-execution\n\nA word run at compile time took more values than the compile-time stack held.\n\nnote: a compile-time word popped more values than were available\nhelp: check the stack effect of preceding words\nhelp: add missing literals/values before this operation\n~~~ ct-time-limit\nct-time-limit\ncategory: ct_execution_error, phase: ct-execution\n\nCompile-time code took more CPU time than --ct-time-limit allows (60 s unless given): usually a compile-time loop that does not end.  It is reported at the op of compile-time code that ran at the limit, with the compile-time words running.\n~~~ ct-uncaught-throw\nct-uncaught-throw\ncategory: ct_execution_error, phase: ct-execution\n\nCompile-time code threw an error (except.sl's `throw`) that no `try` around it catches.  It is reported at the call that threw it, with the error's message and code.\n~~~ ct-warning-raised\nct-warning-raised\nkind: warning\n\n~~~ ct-word-failed\nct-word-failed\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-word-unavailable\nct-word-unavailable\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ definition-argument-invalid\ndefinition-argument-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-definition-* word, or a definition owned by someone else.\n~~~ definition-argument-type\ndefinition-argument-type\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-definition-* word, or a definition owned by someone else.\n~~~ definition-const-invalid\ndefinition-const-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-definition-* word, or a definition owned by someone else.\n~~~ definition-flags-conflict\ndefinition-flags-conflict\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-definition-* word, or a definition owned by someone else.\n~~~ definition-kind-invalid\ndefinition-kind-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-definition-* word, or a definition owned by someone else.\n~~~ definition-modifier-error\ndefinition-modifier-error\ncategory: definition_error, phase: definition\n\nA modifier defined with ct-modifier-define refused the definition it was written with: its handler called ct-modifier-error. The message is the handler's, and the error is at the modifier:\n\n    word leaf-h drop \"leaf words call no other word\" ct-modifier-error end\n    compile-only\n\nSee the reference's user-defined modifiers.\n~~~ definition-modifier-invalid\ndefinition-modifier-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-definition-* word, or a definition owned by someone else.\n~~~ definition-owned\ndefinition-owned\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-definition-* word, or a definition owned by someone else.\n~~~ definition-pure-error\ndefinition-pure-error\ncategory: definition_error, phase: definition\n\nA word marked pure does something a pure word may not: it reads or writes memory other than its own locals' cells (`@`, `!` on an address it was given), makes a list, or calls a word that is not marked pure (I/O, syscalls, allocation). The error is at that op and names it:\n\n    [* | addr:ptr] -> [* | any]\n    word peek @ end\n    pure                 # 'peek' is pure, but it reads memory with '@'\n\nThe stdlib's integer and stack words are pure; an :asm word's pure is taken as written. Remove pure, or the op.\n~~~ definition-source-invalid\ndefinition-source-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-definition-* word, or a definition owned by someone else.\n~~~ effect-invalid\neffect-invalid\ncategory: definition_error, phase: definition\n\nWhat stands in the brackets above a word is no effect. It has the types of the cells the word takes, `->`, and the types of those it leaves: `[*, int | int] -> [* | int]`. A name goes before its type (`n:int`), code is `(int -> int)`, the return stack's effect comes behind it as `R:[* | int] -> [*]`. An effect stands above a word, not above an import, a const or a struct.\n~~~ effect-wrong\neffect-wrong\ncategory: definition_error, phase: definition\n\nThe word takes or leaves another number of cells than the effect above it says, or a cell of another type, or the effect names a type there is none of. Correct the effect, or the word.  A word that leaves as many cells as a loop has rounds says so with `...`: `[* | n:int] -> [*, ...]`.\n~~~ embed-unresolved\nembed-unresolved\ncategory: import_error, phase: import\n\nThe file of an `embed NAME \"path\"` was not found or cannot be read. Its path is searched as an import's: relative to the file with the `embed`, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ emission-bss-list-invalid\nemission-bss-list-invalid\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-compile-only-word\nemission-compile-only-word\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n\nnote: compile-time-only words cannot be emitted into runtime code\nhelp: replace with a runtime word, or run the caller at compile time\nhelp: remove `compile-only` if runtime use is intended\n~~~ emission-early-return-depth\nemission-early-return-depth\ncategory: emission_error, phase: emit\n\nA `?ret` returns with the stack at another depth than the word's returns: its declared `[...] -> [...]` effect (or, without one, its return at its end). `?ret` returns its value as `ret` would, so the stack must hold the word's outputs then, the value on top.\n~~~ emission-entry-mode-invalid\nemission-entry-mode-invalid\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-extern-signature\nemission-extern-signature\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n\nnote: extern signature metadata does not match declared stack arity\nhelp: align extern type list length with declared input count\n~~~ emission-extern-variadic-count\nemission-extern-variadic-count\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n\nnote: variadic extern lowering requires an explicit literal variadic arg count\nhelp: push a literal count before the variadic extern word\nhelp: example: `2 printf` means two extra variadic arguments\n~~~ emission-inline-invalid\nemission-inline-invalid\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-main-missing\nemission-main-missing\ncategory: emission_error, phase: emit\n\nA program (the default `--artifact exe`) needs a word named `main`.\n~~~ emission-op-unsupported\nemission-op-unsupported\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-symbol-collision\nemission-symbol-collision\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-top-level-form\nemission-top-level-form\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-unknown-word\nemission-unknown-word\ncategory: emission_error, phase: emit\n\nA definition that is compiled into the program uses a word that is not defined. A close name is suggested when there is one. Words are resolved when a definition is emitted, so a forward reference to a word defined later works.\n\nhelp: check spelling and ensure the word is defined/imported before use\nhelp: if this word is compile-time only, avoid calling it from runtime code\n~~~ emit-no-input\nemit-no-input\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ eval-sandboxed\neval-sandboxed\ncategory: ct_execution_error, phase: ct-execution\n\nA sandboxed eval (libl2's l2_ctx_set_sandbox) refused code outside the stdlib that would reach past L2: an :asm definition, extern or cimport, a call of a C function, or syscall, call or jmp.  The stdlib's own words still work.\n~~~ event-bus-disabled\nevent-bus-disabled\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ event-handler-failed\nevent-handler-failed\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ event-stream-output-failed\nevent-stream-output-failed\ncategory: event_stream_error, phase: event-stream\n\nThe --events-stream output could not be written.\n~~~ extern-type-invalid\nextern-type-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ format-kind-unknown\nformat-kind-unknown\ncategory: compilation_error, phase: compile\n\nA %v in a literal format (`x \"%v\\n\" printf`) prints its value by the value's\nkind, and here the kind is not known: the value came from memory or from a\nword whose effect does not say it, the definition's stack cannot be\nfollowed to the call (a runtime `match`, a varying effect), or the code runs\nat compile time, where values have no kinds.\n\nSay it with `as KIND` after the value, with a let name's or an input's kind\n(`let p:Point in`, `#f [* | p:Point] -> [*]`), put the call in a word of its\nown, or use the letter that fits (%d, %s, %p, %f).\n~~~ format-show-missing\nformat-show-missing\ncategory: compilation_error, phase: compile\n\nA %v's value is of a type that has no word to print it.  `derive show` after\nthe type (derive.sl), or `derive show for NAME` on a line of its own, makes\nNAME.show; or write it:\n\n  [*, sb:ptr | p:Point] -> [* | sb:ptr]\n  word Point.show let p:Point in p.x@ p.y@ \"(%d, %d)\" strbuf_printf end end\n~~~ frontend-entry-failed\nfrontend-entry-failed\ncategory: frontend_error, phase: frontend-entry\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ frontend-entry-unavailable\nfrontend-entry-unavailable\ncategory: frontend_error, phase: frontend-entry\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ frontend-header-invalid\nfrontend-header-invalid\ncategory: frontend_error, phase: frontend-header\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ frontend-implementation-unavailable\nfrontend-implementation-unavailable\ncategory: frontend_error, phase: frontend-load\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ frontend-invalid-result\nfrontend-invalid-result\ncategory: frontend_error, phase: frontend-entry\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ import-malformed\nimport-malformed\ncategory: import_error, phase: import\n\nAn `import` or `cimport` could not be resolved or read. Imports are searched relative to the importing file, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ import-unreadable\nimport-unreadable\ncategory: import_error, phase: import\n\nAn `import` or `cimport` could not be resolved or read. Imports are searched relative to the importing file, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ import-unresolved\nimport-unresolved\ncategory: import_error, phase: import\n\nAn `import` or `cimport` could not be resolved or read. Imports are searched relative to the importing file, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ integrity-check-failed\nintegrity-check-failed\ncategory: tooling_error, phase: tooling\n\nA tool the compiler needs (nasm, a linker, a C compiler) is missing, or --check-integrity found a problem.\n~~~ internal-ct-exception\ninternal-ct-exception\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n\nnote: unexpected exception while executing compile-time code\nhelp: re-run with a reduced repro and report this as a compiler bug\n~~~ internal-ct-vm\ninternal-ct-vm\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-emitter\ninternal-emitter\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n\nnote: the emitter encountered an IR node it cannot lower\nhelp: check preceding macro/rewrite output for malformed ops\n~~~ internal-frontend-marker\ninternal-frontend-marker\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-import-directive\ninternal-import-directive\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-no-preloaded-source\ninternal-no-preloaded-source\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-optimizer\ninternal-optimizer\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-parser\ninternal-parser\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n\nnote: the parser raised an unexpected internal exception\nhelp: re-run with a minimal reproduction and report this as a compiler bug\n~~~ kind-float-late\nkind-float-late\ncategory: compilation_error, phase: compile\n\n`+`, `-`, `*`, `/` or a comparison was compiled as the integer operator, and the stack check found that both of its sides are floats. The float word (`f+`) is chosen where the operator is read, from what is known there: a literal, a `let` name's or an input's kind, a word defined before. Write the float word, or say the kind before the operator:\n\n    word main area 2.0 * fputln 0 end    # area is defined after it\n    [*] -> [* | a:float]\n    word area 1.5 end\n~~~ kind-float-word\nkind-float-word\ncategory: compilation_error, phase: compile\n\nAn operator on two floats is the float word of its name (`f+` for `+`), which float.sl defines: `import float.sl`.\n~~~ language-pack-handle-invalid\nlanguage-pack-handle-invalid\ncategory: language_pack_error, phase: language-pack\n\nA language pack could not be registered, found or used.\n~~~ language-pack-invalid\nlanguage-pack-invalid\ncategory: language_pack_error, phase: language-pack\n\nA language pack could not be registered, found or used.\n~~~ language-pack-metadata-invalid\nlanguage-pack-metadata-invalid\ncategory: language_pack_error, phase: language-pack-metadata\n\nA language pack could not be registered, found or used.\n~~~ language-pack-unknown\nlanguage-pack-unknown\ncategory: language_pack_error, phase: language-pack\n\nA language pack could not be registered, found or used.\n~~~ let-field-unknown\nlet-field-unknown\ncategory: parser_error, phase: parse\n\nThe name after a dot of a `let` name with a struct's kind (`let p:Point in ... p.x@`) is no word of the struct: it has no such field, or the field has not that form (an array's elements are `p.tags@[]`, a struct in a struct has `p.pos.x@`).\n~~~ lexer-integer-out-of-range\nlexer-integer-out-of-range\ncategory: lexer_error, phase: parse\n\nAn integer literal does not fit 64 bits. Literals from -2^63 to 2^64-1 are accepted; 2^63 and above wrap to negative values (0xffffffffffffffff is -1).\n~~~ lexer-invalid-char-literal\nlexer-invalid-char-literal\ncategory: lexer_error, phase: tokenize\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ lexer-invalid-escape\nlexer-invalid-escape\ncategory: lexer_error, phase: tokenize\n\nA backslash in a string or character literal is followed by something that is no escape. They are \\n \\t \\r \\0 \\e \\a \\b \\f \\v \\\\ \\\" (\\' in a character literal), \\xHH, the byte of two hexadecimal digits, and \\u{H...}, the character of one to six. A backslash itself is written \\\\, as in the regex \"\\\\d+\".\n~~~ lexer-unterminated-char\nlexer-unterminated-char\ncategory: lexer_error, phase: tokenize\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ lexer-unterminated-string\nlexer-unterminated-string\ncategory: lexer_error, phase: tokenize\n\nThe source could not be split into tokens: a string, character or number is malformed.\n\nnote: string literal started but was never closed\nhelp: add a closing double quote (\")\nhelp: escape embedded quotes inside strings\n~~~ macro-body-invalid\nmacro-body-invalid\ncategory: macro_error, phase: macro-definition\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ macro-context-unavailable\nmacro-context-unavailable\ncategory: macro_error, phase: macro-definition\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ macro-expansion-limit\nmacro-expansion-limit\ncategory: macro_error, phase: macro-expansion\n\nMacro expansion did not end: a macro expands, directly or not, into itself (the nesting limit, --macro-expansion-limit), or a compile did more expansions than its budget allows (--max-expansions, a million by default), as a macro that expands into two copies of another, and so on, does.\n~~~ macro-insufficient-arguments\nmacro-insufficient-arguments\ncategory: macro_error, phase: macro-arguments\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ macro-signature-invalid\nmacro-signature-invalid\ncategory: macro_error, phase: macro-expansion\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ match-duplicate-pattern\nmatch-duplicate-pattern\nkind: warning\n\n~~~ match-no-clause\nmatch-no-clause\ncategory: macro_error, phase: match\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ match-pattern-invalid\nmatch-pattern-invalid\ncategory: macro_error, phase: match\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ match-runtime\nmatch-runtime\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ parser-asm-invalid\nparser-asm-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-asm-operand-clash\nparser-asm-operand-clash\ncategory: parser_error, phase: parse\n\nTwo operands of an `:asm` word that declares its operands are in one register: two inputs, or two outputs that the compiler stores (one value left twice, as `dup`'s, is not a clash), or two inputs of one name. Give each its own register; an output that is an input's value unchanged is written by the input's name alone, without a register (the body must then leave the input's register alone: `NAME:REG` is the register's value after the body):\n\n    [*, a:rax | b:rcx] -> [*, a, b | a]\n    :asm over2 { } ;\n~~~ parser-asm-operand-count\nparser-asm-operand-count\ncategory: parser_error, phase: parse\n\nAn `:asm` word declares its operands, `:asm NAME [*, a:REG | b:REG] -> [* | c:REG] { ... } ;`, and the effect above it takes or leaves another number of cells, or the declaration has more than 16 inputs or outputs. Make the two agree, or drop one of them: the registers may stand in the effect above the word.\n~~~ parser-asm-operand-register\nparser-asm-operand-register\ncategory: parser_error, phase: parse\n\nAn operand of an `:asm` word that declares its operands names a register that is not one, or one the compiler keeps (rsp the native stack, rbp the frames of `let`, r12 the data stack, r13 the return stack), or an output has no register: one that is not an input's value left in its cell is written `name:REG`. The registers are rax rbx rcx rdx rsi rdi r8 r9 r10 r11 r14 r15 and xmm0-xmm15:\n\n    [*, a:any:xmm1 | b:any:xmm0] -> [* | c:any:xmm1]\n    :asm f+ { addsd xmm1, xmm0 } ;\n~~~ parser-bss-list-invalid\nparser-bss-list-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-control-frame-invalid\nparser-control-frame-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-control-mismatch\nparser-control-mismatch\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: a control keyword tried to close a different control frame\nhelp: verify proper control flow order: `while ... do ... end`, `if ... else ... end`, `for ... end`\nhelp: check source location notes for where the block was opened\n~~~ parser-control-unclosed\nparser-control-unclosed\ncategory: parser_error, phase: parse\n\nThe file ended with an `if`, `for`, `while`, `begin` or `let` block still open.\n\nnote: control-flow blocks must be explicitly closed\nhelp: add missing `end` tokens for open `if`/`else`/`for`/`while`/`begin` blocks\n~~~ parser-control-underflow\nparser-control-underflow\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: a control keyword appeared without a matching opener\nhelp: ensure `else` follows an `if`, and `do` follows `while`\nhelp: check that every control block starts before it is closed\n~~~ parser-defer-effect\nparser-defer-effect\ncategory: parser_error, phase: parse\n\nA `defer BODY end`'s body changes the data stack, or takes values from below it: it runs where its scope is left, with whatever is on the stack there, so it must be `[*] -> [*]` (leave the stack as it found it). Keep what it needs in a `let` local of the scope and drop what it makes.\n~~~ parser-defer-invalid\nparser-defer-invalid\ncategory: parser_error, phase: parse\n\nA `defer BODY end` is malformed or misplaced: its body has no `ret`, `?ret`, `?fail`, `break`, `continue` or `defer` (it runs where its scope is left) and closes with `end`; it is inside a definition (not in compile-time code, not in a macro's expansion); a scope has 64 defers at most. An `arena-scope BODY end` is too inside a definition and needs arena.sl imported.\n~~~ parser-definition-name-missing\nparser-definition-name-missing\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-definition-scan-failed\nparser-definition-scan-failed\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-definition-terminator\nparser-definition-terminator\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-definition-unclosed\nparser-definition-unclosed\ncategory: parser_error, phase: parse\n\nThe file ended inside a definition: an `end` (or `;` for `:asm`) is missing.\n\nnote: a definition was opened but not closed before end-of-file\nhelp: add a matching `end` for the current definition\n~~~ parser-directive-invalid\nparser-directive-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-early-return-invalid\nparser-early-return-invalid\ncategory: parser_error, phase: parse\n\n`?ret` or `?fail` cannot be compiled: `?fail` takes its message, a string literal after it, and throws with except.sl's `err_new` and `throw`; both test the value on top with the stdlib's `dup` and `<`.\n~~~ parser-effect-clause-invalid\nparser-effect-clause-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-extern-invalid\nparser-extern-invalid\ncategory: parser_error, phase: parse\n\nThe declaration of a C function is not in one of the forms `extern RET NAME(TYPE name, ...)`, `extern NAME INPUTS OUTPUTS` and `extern RET (*NAME)(TYPE name, ...)`, or that of a callback not in the form `callback RET NAME(TYPE name, ...)`. The third form is a function pointer's: the word NAME takes the arguments and, on top of them, the address of the C function to call. A parameter that is itself a function pointer is written `void*`.\n~~~ parser-kind-invalid\nparser-kind-invalid\ncategory: parser_error, phase: parse\n\nA `kind` is not one of its two forms, `type NAME BASE` and `type NAME (K1 K2 ...)`, names a kind already defined as another, or a kind's name after `as`, in `let NAME:KIND` or in a `kind` is not defined there. The kinds are int, ptr, flag, float, byte, str, any, the structs' names and those `kind` defines, each before its use.\n~~~ parser-label-invalid\nparser-label-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-let-invalid\nparser-let-invalid\ncategory: parser_error, phase: parse\n\nA `let a b in ... end` block is malformed: its names end at `in`, each an identifier, none twice, a name's kind after a `:` (`n:int`, `s:str`) not missing; the block closes with `end`.\n~~~ parser-literal-invalid\nparser-literal-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-loop-control-outside-loop\nparser-loop-control-outside-loop\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-loop-index-invalid\nparser-loop-index-invalid\ncategory: parser_error, phase: parse\n\nA for loop's index cannot be read: `K loop-index` takes K, a literal right before it, smaller than the number of the definition's for loops around it (0 the innermost); a loop's name (`N for NAME in`) is an identifier; and a read needs the return stack's depth from its loop known (no word between with an R: effect that varies, or :asm code that sets r13).\n~~~ parser-macro-unterminated\nparser-macro-unterminated\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: macro declarations must end with ';'\nhelp: add ';' at the end of the macro body\n~~~ parser-nested-definition\nparser-nested-definition\ncategory: parser_error, phase: parse\n\nA definition starts inside another one. Definitions cannot nest; usually the `end` of the previous definition is missing.\n~~~ parser-priority-invalid\nparser-priority-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: priority directives must be immediately followed by a definition\nhelp: place `word`, `:asm`, `:py`, or `extern` right after `priority`\n~~~ parser-py-invalid\nparser-py-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-struct-invalid\nparser-struct-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-unexpected-end\nparser-unexpected-end\ncategory: parser_error, phase: parse\n\nAn `end` closes nothing: there is no open definition or block.\n\nnote: `end` must close an active definition or control block\nhelp: remove this `end` or add its matching opener earlier\nhelp: check nesting around `if`/`else`/`for`/`while`/`begin`/`word`\n~~~ parser-unexpected-eof\nparser-unexpected-eof\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: the parser reached end-of-file before closing the current construct\nhelp: add the missing closing token such as `end`, `;`, `}`, `)`, or `]`\n~~~ parser-form-removed\nparser-form-removed\ncategory: parser_error, phase: parse\n\nThe form is of an older L2, another took its place.\n- `with a b in ... end` is `let a b in ... end`: `a` is the value (`a @` before), `V a!` sets it (`a V !` before), and `&a` is its address.\n- `N upto NAME in ... end` is `N for NAME in ... end`; `N upto ... end` is `N for i in i ... end`.\n- `LIST foreachwith x ... end` is `LIST foreach let x in ... end end`.\n\n`l2 migrate --write FILES` rewrites files.\n~~~ parser-word-pointer-invalid\nparser-word-pointer-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ plugin-invalid\nplugin-invalid\ncategory: preprocessor_error, phase: import\n\nA plugin (`-p NAME[=ARG]`) cannot be loaded as asked: it has no name, two plugins have the same name, or `-p` stands in a `flags` line (a plugin is loaded before the files are read: give it on the command line).\n~~~ plugin-not-found\nplugin-not-found\ncategory: import_error, phase: import\n\nNo file of the plugin named by `-p NAME[=ARG]` was found. A NAME with a `/` or ending in `.sl` is a path; another is `plugins/NAME.sl`, looked for next to where l2s runs, in `./stdlib`, in the include directories (-I) and in the compiler's stdlib.\n~~~ preprocessor-directive-invalid\npreprocessor-directive-invalid\ncategory: preprocessor_error, phase: preprocess\n\nA preprocessor directive (`#if`, `#ifdef`, `#else`, `#endif`, `flags`) is malformed or a conditional is not closed.\n~~~ preprocessor-flags-invalid\npreprocessor-flags-invalid\ncategory: preprocessor_error, phase: preprocess\n\nA preprocessor directive (`#if`, `#ifdef`, `#else`, `#endif`, `flags`) is malformed or a conditional is not closed.\n~~~ preprocessor-unterminated-conditional\npreprocessor-unterminated-conditional\ncategory: preprocessor_error, phase: preprocess\n\nA preprocessor directive (`#if`, `#ifdef`, `#else`, `#endif`, `flags`) is malformed or a conditional is not closed.\n~~~ program-rounds-exceeded\nprogram-rounds-exceeded\ncategory: compilation_error, phase: compile\n\nThe handlers of a program event still change the program after the most rounds it is published for (100 of program.parsed, 20 of program.checked): a handler runs again after each round that added source or replaced a body, so it must do that once (test `ct-definition-exists?`, or look at the event's `round` or `added`; give a word a new body only when it differs).\n~~~ py-definition-failed\npy-definition-failed\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ recovery-module-removed\nrecovery-module-removed\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ recovery-operation-unavailable\nrecovery-operation-unavailable\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ recovery-restore-point-invalid\nrecovery-restore-point-invalid\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ recovery-retry-limit-exceeded\nrecovery-retry-limit-exceeded\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ reference-unknown\nreference-unknown\ncategory: reference_error, phase: lint\n\n--check-references found a call or `&name` of a word that does not exist, in a definition or macro body. Without the flag this is reported only if the definition is emitted or run.\n~~~ rewrite-control-invalid\nrewrite-control-invalid\ncategory: rewrite_error, phase: rewrite-control\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-expansion-limit\nrewrite-expansion-limit\ncategory: rewrite_error, phase: rewrite-application\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-guard-failed\nrewrite-guard-failed\ncategory: rewrite_error, phase: rewrite-guard\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-handle-invalid\nrewrite-handle-invalid\ncategory: rewrite_error, phase: rewrite-mutation\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-input-invalid\nrewrite-input-invalid\ncategory: rewrite_error, phase: rewrite-input\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-loop-detected\nrewrite-loop-detected\ncategory: rewrite_error, phase: rewrite-loop\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-max-steps\nrewrite-max-steps\ncategory: rewrite_error, phase: rewrite-max-steps\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-mutation-invalid\nrewrite-mutation-invalid\ncategory: rewrite_error, phase: rewrite-mutation\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-name-invalid\nrewrite-name-invalid\ncategory: rewrite_error, phase: rewrite-registration\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-pattern-invalid\nrewrite-pattern-invalid\ncategory: rewrite_error, phase: rewrite-registration\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-query-ambiguous\nrewrite-query-ambiguous\ncategory: rewrite_error, phase: rewrite-query\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-query-invalid\nrewrite-query-invalid\ncategory: rewrite_error, phase: rewrite-query\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ source-cursor-eof\nsource-cursor-eof\ncategory: reader_error, phase: frontend-source\n\nA frontend read past the end of its source cursor.\n~~~ source-cursor-invalid-argument\nsource-cursor-invalid-argument\ncategory: frontend_error, phase: frontend-source\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ static-assertion-failed\nstatic-assertion-failed\ncategory: ct_execution_error, phase: ct-execution\n\nA compile-time check's condition is false: `static-assert CODE \"message\" end` at the top level (the message is the error's), or `condition static-assert` in compile-time code.\n~~~ syntax-binding-unbound\nsyntax-binding-unbound\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ syntax-escape-invalid\nsyntax-escape-invalid\ncategory: lexer_error, phase: quotation\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ syntax-quotation-runtime\nsyntax-quotation-runtime\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ syntax-splice-invalid\nsyntax-splice-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ syntax-unterminated-quotation\nsyntax-unterminated-quotation\ncategory: lexer_error, phase: quotation\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ token-hook-failed\ntoken-hook-failed\ncategory: lexer_error, phase: token-hook\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ token-hook-handler-invalid\ntoken-hook-handler-invalid\ncategory: lexer_error, phase: token-hook\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ tokenizer-config-invalid\ntokenizer-config-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ tool-unavailable\ntool-unavailable\ncategory: tooling_error, phase: tooling\n\nA tool the compiler needs (nasm, a linker, a C compiler) is missing, or --check-integrity found a problem.\n~~~ warning-address-zero\nwarning-address-zero\nkind: warning, on by default (off with -W no-kinds, --no-stack-check); an error under --check\n\nA word reads or writes at the address 0, where nothing is: the program stops there with a segmentation fault. The 0 is a literal, a const or a local that nothing else is stored in, and the word one that surely goes there: `@`, `!`, `u8@`, `u8!` and the like, `+!`, `cell@`, `memcpy`, `memset`, a struct's field:\n\n    0 @                          # the address is 0\n    0 let p:Point in p.x@ end    # so it is here\n\nA 0 that is only passed on is not told: `0 free`, `p 0 ==`, a pointer that may be none. Where the address 0 is meant (a machine without an operating system), `0 as ptr @` is not checked.\n\n`!` takes [addr value]. When the value is an address and the address a number, the two are swapped, which is told as warning-kinds, with what to write: `0 total !` is `total 0 !` or `0 total!`.\n~~~ warning-bare-types\nwarning-bare-types\nkind: warning, off by default (-W bare-types; not in -W all)\n\nTypes in the effects of a file do not say what they hold or point to: `List`, `Map` or `ptr` without a type in brackets. One warning for the file, with their number and the first. What is put in and taken out is not checked there. Write `List(Person)`, `Map(str int)`, `ptr(float)`; `List(any)` and `ptr(any)` say that nothing more is known.\n~~~ warning-divide-by-zero\nwarning-divide-by-zero\nkind: warning, on by default (off with -W no-kinds, --no-stack-check); an error under --check\n\n`/`, `%`, `u/`, `u%` or `*/` divides by a 0 that is a literal, a const or a local that nothing else is stored in: the program stops there with an arithmetic fault. Floats are left out: `f/` by 0.0 is an infinity. Where it is meant, `0 as int /` is not checked.\n~~~ warning-effect-missing\nwarning-effect-missing\nkind: warning, on by default (off with --no-effects, -W no-effect-missing)\n\nWords of a file of the program have no effect above them; one warning for the file, with their number and the first. Write it: `[*, int | int] -> [* | int]` on the line above the word, `[*] -> [*]` for a word that takes and leaves nothing. `main` needs none. --no-effects, or the line `no-effects` in the file, turns the warning off.\n~~~ warning-elif-condition\nwarning-elif-condition\nkind: lint, off by default (-W elif-condition, -W all or --lint)\n\nAn `if` that was meant to be in an elif's condition (-W elif-condition).  The first `if` after an `elif` is the elif's own:\n\n    n 7 == if 1\n    elif n 0 > if a u8@ '#' == else 0 end if 2      # wrong\n    else 3 end\n\nHere `n 0 >` is the elif's whole condition, the `end` closes the chain, and `if 2` tests what the chain left.  Give the condition a word of its own:\n\n    [*, a:ptr | n:int] -> [* | bool]\n    word starts-hash? 0 > if u8@ '#' == else drop 0 end end\n\n    n 7 == if 1\n    elif a n starts-hash? if 2\n    else 3 end\n\nor, where both sides may always run, join them with `and`.\n\nAlso told is a chain that ends with an elif's empty `if end`: everything after the `elif` is its condition then, the body too.\n~~~ warning-exit-code\nwarning-exit-code\nkind: lint, off by default (-W exit-code, -W all or --lint)\n\nThe program exits with a constant outside 0..255 (-W exit-code). The kernel keeps only the low 8 bits of an exit status, so `300` exits with 44 and `256` with 0.\n~~~ warning-extern-type-check\nwarning-extern-type-check\nkind: warning\n\nA call of an extern C function has fewer values on the stack than the function's arguments. --no-extern-type-check turns it off.\n~~~ warning-idiom\nwarning-idiom\nkind: lint, off by default (-W idiom, -W all or --lint)\n\nA sequence that does nothing or never changes (-W idiom): `0 if` (the body never runs), `1 if` or `while 1 do` (always true; an endless loop is `begin ... again`), `dup drop`, `swap swap`, and a `for` loop with an empty body.\n~~~ warning-implicit-compile-only\nwarning-implicit-compile-only\nkind: warning, on by default (-W no-implicit-compile-only turns it off)\n\nA word is compile-only only because it calls a compile-only word (a word marked `compile-only`, one made compile-only so, or a compile-time built-in such as `list-new`), and it is not marked `compile-only` or `immediate` itself. The program does not reach it (where it does, the call is the error emission-compile-only-word), so nothing else says the word cannot run in the program. The warning is at the call; mark the word `compile-only`, or remove the call:\n\n    word ctw 1 end\n    compile-only\n    word twice-ctw ctw 2 * end    # compile-only only because of ctw\n\nUsing an immediate word does not count: it runs while the word is read, and only the code it emits is the word's. A call of a compile-only word that an immediate word emits is reported at the immediate word, with a note naming it.\n~~~ warning-kinds\nwarning-kinds\nkind: an error where a word is given what it cannot take, else a warning (an error under --check); off with -W no-kinds, --no-stack-check\n\nA value of one kind is where another is asked. Kinds come from effects (`fd:Fd`), `let` names (`let p:Point in`), `as`, struct fields and literals; a value whose kind is not known fits everywhere, and kinds make no code:\n\n    type Fd int\n    [* | fd:Fd] -> [*]\n    word fd_close close drop end\n    word f let n:int in n fd_close end end    # an int where an Fd is asked\n\nA number literal fits any kind made over an integer, `ptr` and a struct's pointer fit each other, and the literal 0 fits a pointer. `n as Fd` says that the value is one. The arithmetic of integers warns on a float (`f+` adds floats) and on two addresses, and `if` on a float.\n\nThe effect of a word that takes a quotation or a word's address says what it calls it with, `cmp:(int int -> int)`: the kinds in the code given are checked against that. See `kind` in docs/reference/kinds.md.\n~~~ warning-local-address\nwarning-local-address\nkind: warning, on by default (off with -W no-kinds, --no-stack-check); an error under --check\n\nThe address of a local (`&x` of a `let` name) is still on the stack where its block ends or the word returns. The local's cell is then free for the next block or call, so a read through the address gives something else:\n\n    word f 1 let x in &x end @ puti cr end    # x's cell is gone at `end`\n\nUse the address inside the block, or return the value. For memory that lives longer, use `alloc` or a global.\n~~~ warning-local-hides-word\nwarning-local-hides-word\nkind: warning, on by default (-W no-local-hides-word turns it off)\n\nIn a `let` block NAME! sets the local NAME and NAME+! adds to it, also where a word of that name exists, of a library, of the program or of a global NAME. The local is what is meant most of the time, but not always, and the word is out of reach there:\n\n    [* | n:int] -> [*]\n    word tally! ... end\n    word f let tally in 1 tally! end end    # sets the local, tally! is not called\n\nGive the local another name. The word can then be called, and a reader sees which of the two it is. A library's locals are not reported for the words of the program.\n~~~ warning-main-effect\nwarning-main-effect\nkind: lint, off by default (-W main-effect, -W all or --lint)\n\n`main`'s effect says it leaves something other than one item (-W main-effect). The program's exit code is the top cell `main` leaves, and 0 when it leaves nothing.\n~~~ warning-maybe\nwarning-maybe\nkind: warning, off by default (-W maybe; not in -W all)\n\nA result that may be 0 (nothing found) or an error (a negative number), as the word's effect says with `T|0` or `T|Errno`, is used before anything asked which it is: as an address, in arithmetic, or given to a word that wants what is there.\n\n    [* | int] -> [* | ptr|0]\n    word find-price 3 == if price else 0 end end\n\n    word show 3 find-price @ puti end              # reads address 0 when there is none\n    word show 3 find-price dup if @ puti else drop end end\n\nA comparison with a number, an `if`, `while`, `not`, `match`, `is?`, `and-if` and an `assert-...` are tests. A word that returns the value says so itself: `[* | int] -> [* | ptr|0]`. Where you know that it is there, write `as`: `3 find-price as ptr @`. -W maybe=all looks at the library's words too. The check is silent where it is not certain: see \"A result that may be missing\" in docs/reference/compilation.md.\n~~~ warning-memory\nwarning-memory\nkind: warning, off by default (-W memory; not in -W all)\n\nMemory that is used after it was freed, freed twice, or never freed: on one way through a word that frees it on another, or in each round of a loop (-W memory). Also a string literal that is freed, or a word's own buffer: the result of a word with `tmp` in its effect, such as int>str. With -W memory=all also memory that a word makes, does not return, store or give away, and never frees. What a called word does with its inputs is found from its code, or said by `own` in its effect. What a word leaves that runs a limited number of times (main, and what only main calls) is not told, as the memory goes with the program, but what is lost in each round of a loop is, unless a number in the code says that there are fewer than 16. -W memory=all ends with how many words could not be followed (with -v: which, and why):\n\n    word greet\n        let n in\n            n int>str \" times\" str_cat let a k in\n                n 0 < if ret end             # a is not freed here\n                a k puts a k str_free\n            end\n        end\n    end\n\nFree it on each way (`defer a k str_free end` does), or return it with `own` in the effect.\n~~~ warning-memory-marks\nwarning-memory-marks\nkind: warning, off by default (-W memory=marks)\n\nAn effect without `own` where the word returns new memory or frees an input, or with it where it does not. See \"Who frees it\" in docs/reference/definitions.md.\n~~~ warning-modifier\nwarning-modifier\nkind: warning\n\nA modifier defined with ct-modifier-define warned about the definition it was written with (its handler called ct-modifier-warning). The message is the handler's, and the warning is at the modifier. --Werror makes it an error.\n~~~ warning-must-use\nwarning-must-use\nkind: warning, on by default (-W no-must-use turns it off; an error under --check)\n\nThe result of a word marked must-use (the stdlib's I/O, file, network and process words that return a negative errno on failure, and words that allocate what they return), or of a word whose effect says that it may be an error (`Fd|Errno`), is dropped right after the call. Handle the result, or drop it on purpose with `ignore`, which is `drop` with no warning:\n\n    \"out.txt\" O_RDONLY 0 open_file      # fd, or a negative errno\n    dup 0 < if ... end\n    close ignore                         # the close's result not wanted\n\nThe warning is at the drop. --check makes it an error.\n~~~ warning-null-read\nwarning-null-read\nkind: warning, on by default (-W no-null-read turns it off)\n\nOne side of an `and` or `or` tests whether a pointer is 0 and the other reads through it. Both sides always run, so it is read when it is 0 too:\n\n    n 0 != n.value@ 2 == and                 # crashes when n is 0\n    n 0 != and-if n.value@ 2 == end          # reads n only when it is not 0\n    n 0 == or-if n.value@ 2 == end           # the same for an `or`\n\n`and-if` and `or-if` are of short_circuit.sl.\n~~~ warning-redefine\nwarning-redefine\nkind: warning, off by default (-W redefine or -W all)\n\nA word is defined again (-W redefine). The later definition replaces the earlier one for code compiled after it, unless the earlier one has a higher `priority`.\n~~~ warning-return-stack\nwarning-return-stack\nkind: warning\n\n--check-rstack's static check: a word's paths leave the return stack unbalanced (a >r without its r>).\n~~~ warning-self-recursion\nwarning-self-recursion\nkind: lint, off by default (-W self-recursion, -W all or --lint)\n\nA word calls itself before any branch or `ret` (-W self-recursion). The call is compiled as a tail jump, so the word loops forever instead of overflowing the return stack:\n\n    word f f end\n\nGuard the recursive call with a condition.\n~~~ warning-skipped-else\nwarning-skipped-else\nkind: warning, on by default (-W no-skipped-else turns it off)\n\nAn `else` stands alone on a line of the text an `ifdef` or `ifndef` leaves out, and belongs to no `if`. The other branch of an ifdef begins with `elsedef`; an `else` is a part of the text left out, so neither branch is compiled:\n\n    ifdef FAST\n    word step 8 end\n    elsedef\n    word step 1 end\n    endif\n~~~ warning-stack-check\nwarning-stack-check\nkind: warning\n\nA call takes more values than the calling word has on its stack at that point (main starts empty, a word with an effect with its inputs), or a word with a declared effect leaves another number of values. --no-stack-check turns it off.\n~~~ warning-stack-checkpoint\nwarning-stack-checkpoint\nkind: warning, on by default (off with --no-stack-check); an error under --check\n\nThe stack is not what a checkpoint says. A comment `#: [*, a | b:KIND]` in a word lists the word's own cells at that place (its inputs too), the top one last; an item with a kind is checked against the cell's and gives it to a cell whose kind is not known:\n\n    [*, w:int | h:int] -> [* | a:int]\n    word area\n        over over    #: [*, w, h, w | h]\n        * nip nip    #: [* | a:int]\n    end\n\nAfter `...` only the cells on top are listed (`#: [*, ... | s:str]`). A word the stack check does not follow (one with a runtime `match`, one whose effect varies) has no checkpoints: the depth is not known there.\n~~~ warning-stack-effect\nwarning-stack-effect\nkind: warning\n\nThe stack-effect check: a word's paths leave different depths, its net effect is not what the effect above it (or a declared one) says, or it reaches deeper than the inputs it lists. A loop whose body takes or leaves cells, a number of times nobody knows, is told too, when the effect gives fixed numbers or a round takes the caller's cells; a word that takes or leaves as many cells as a count says has `...` in its effect.\n\nCode given to a word (`q( ... )`, `&WORD`) is told when it takes or leaves another number of cells than the word's effect says it is called with, `cmp:(int int -> int)`, or the type of a struct's field, `field done ptr(int -> )`. --no-stack-check turns the check off.\n~~~ warning-unreachable\nwarning-unreachable\nkind: lint, off by default (-W unreachable, -W all or --lint)\n\nCode follows `ret`, or a call of `exit`, `die`, `abort` or `abort_msg`, in the same block (-W unreachable). It never runs:\n\n    word f 1 ret 2 end\n~~~ warning-unused\nwarning-unused\nkind: lint, off by default (-W unused, -W all or --lint)\n\nA word defined in the program's own files is never used (-W unused): no definition calls it and its name appears nowhere else in those files.  Words that a macro or compile-time code made and named are left out (a struct is named as one), and so are words tagged \"used\" (ct-def-tag), as those with test.sl's `test` after their end.\n~~~ warning-unused-import\nwarning-unused-import\nkind: lint, off by default (-W unused-import, -W all or --lint)\n\nNo word, macro or constant defined by an imported file (or the files it imports) is named in the file that imports it (-W unused-import).\n"
end
# END DIAGNOSTIC EXPLAIN

# --explain CODE: the code's text printed (exit 0), or an error
# naming the closest code (exit 2).
[*, addr:ptr | n:int] -> [*]
word explain
    dg-explain 0 0 99
    let ca cn ta tn best bn bd in
        cn 3 / 1 max 3 min
        let lim in
            0
            let i in
                while i tn < do
                    # (a line "~~~ CODE", the text up to the next)
                    ta i + 4 + 0
                    let na nl in
                        while na nl + u8@ '\n' != do 1 nl+! end
                        na nl + 1 + 0
                        let xa xl in
                            while xa xl + ta tn + < and-if xa xl + 3 "~~~" s= not end do
                                1 xl+!
                            end
                            na nl ca cn s= if
                                1 xa xl write-all 0 exit
                            end
                            ca cn na nl lim osa
                            let d in
                                d bd < or-if
                                    d bd == bn 0 > and and-if na nl best bn strcmp 0 < end
                                end
                                if na best! nl bn! d bd! end
                            end
                            xa xl + ta - i!
                        end
                    end
                end
            end
            ct-tb-n @
            let s in
                "error: unknown diagnostic code '" tb-append ca cn tb-append "'" tb-append
                bd lim <= if
                    "; did you mean '" tb-append best bn tb-append "'?" tb-append
                end
                "\n" tb-append
                2 ct-tb s + ct-tb-n @ s - write-all
            end
            2 exit
        end
    end
end

# The tables of errors: a message's code (the first code whose text it
# contains), a code's category, and a code's note and helps.
[*] -> [*, ptr | int]
word dg-needles
    "unterminated string literal\tlexer-unterminated-string\ninteger division overflow or division by zero\tct-argument-invalid\nunclosed definition at EOF\tparser-definition-unclosed\n' without a matching '\tparser-control-underflow\n' outside a loop\tparser-loop-control-outside-loop\ndefinition name missing after\tparser-definition-name-missing\nunterminated macro definition\tparser-macro-unterminated\nduring emission\temission-unknown-word\ncompile-time only and cannot be used at runtime\temission-compile-only-word\nunknown word '\tct-word-unavailable\nhas no compile-time definition\tct-word-unavailable\nstack underflow\tct-stack-underflow\nis compile-time only and cannot be used at runtime\temission-compile-only-word\nstatic assertion failed\tstatic-assertion-failed\nused outside of a for loop\tct-loop-index-unavailable\nis runtime-only\tct-runtime-only-target\ncould not be run at compile time\tct-asm-failed\nexpected integer on compile-time stack\tct-argument-type\nexpected string on compile-time stack\tct-argument-type\n expects \tct-argument-type\nunexpected 'end'\tparser-unexpected-end\nparser-control-mismatch\tparser-control-mismatch\nparser-definition-name-missing\tparser-definition-name-missing\nparser-loop-control-outside-loop\tparser-loop-control-outside-loop\nparser-control-underflow\tparser-control-underflow\nparser-unexpected-end\tparser-unexpected-end\nmacro-signature-invalid\tmacro-signature-invalid\nlexer-unterminated-string\tlexer-unterminated-string\nparser-py-invalid\tparser-py-invalid\nmatch-pattern-invalid\tmatch-pattern-invalid\ndefinition-source-invalid\tdefinition-source-invalid\nct-runtime-only-target\tct-runtime-only-target\ndefinition-owned\tdefinition-owned\nevent-handler-failed\tevent-handler-failed\nevent-stream-output-failed\tevent-stream-output-failed\nmacro-expansion-limit\tmacro-expansion-limit\nemission-main-missing\temission-main-missing\nct-rstack-unbalanced\tct-rstack-unbalanced\nrewrite-expansion-limit\trewrite-expansion-limit\nreference-unknown\treference-unknown\nevent-bus-disabled\tevent-bus-disabled\nemission-op-unsupported\temission-op-unsupported\ntoken-hook-handler-invalid\ttoken-hook-handler-invalid\nexpects a RewriteHandle\trewrite-handle-invalid\nexpects a TokenHookHandle\tlanguage-pack-handle-invalid\nsyntax-escape-invalid\tsyntax-escape-invalid\nsyntax-binding-unbound\tsyntax-binding-unbound\nloops close with 'again'\tparser-control-mismatch\nparser-directive-invalid\tparser-directive-invalid\nemission-top-level-form\temission-top-level-form\nnested definitions are not supported\tparser-nested-definition\nunclosed control structure\tparser-control-unclosed\nnot enough macro parameters\tmacro-insufficient-arguments\n[frontend-header-invalid]\tfrontend-header-invalid\n[frontend-implementation-unavailable]\tfrontend-implementation-unavailable\n[frontend-entry-unavailable]\tfrontend-entry-unavailable\n[frontend-entry-failed]\tfrontend-entry-failed\n[frontend-invalid-result]\tfrontend-invalid-result\n[import-malformed]\timport-malformed\n[import-unresolved]\timport-unresolved\n"
end

[*] -> [*, ptr | int]
word dg-cats
    "c-header-effect\tcompilation_error\tcompile\nc-header-name\tcompilation_error\tcompile\ncimport-unreadable\timport_error\timport\ncompilation-aborted\tcompilation_error\tcompile\ncompilation-failed\tcompilation_error\tcompile\nct-argument-invalid\tct_execution_error\tct-execution\nct-argument-type\tct_execution_error\tct-execution\nct-asm-failed\tct_execution_error\tct-execution\nct-collection-empty\tct_execution_error\tct-execution\nct-control-flow-invalid\tct_execution_error\tct-execution\nct-diagnostic-raised\tct_diagnostic\tct-diagnostic\nct-event-handler-invalid\tct_execution_error\tct-execution\nct-extern-unavailable\tct_execution_error\tct-execution\nct-index-out-of-range\tct_execution_error\tct-execution\nct-jit-failed\tct_execution_error\tct-execution\nct-loop-index-unavailable\tct_execution_error\tct-execution\nct-map-immutable\tct_execution_error\tct-execution\nct-map-key-invalid\tct_execution_error\tct-execution\nct-memory-fault\tct_execution_error\tct-execution\nct-memory-limit\tct_execution_error\tct-execution\nct-parser-error-raised\tparser_error\tparse\nct-recursion-limit\tct_execution_error\tct-execution\nct-rstack-unbalanced\tct_execution_error\tct-execution\nct-runtime-call-invalid\tct_execution_error\tct-execution\nct-runtime-only-target\tct_execution_error\tct-execution\nct-stack-overflow\tct_execution_error\tct-execution\nct-stack-underflow\tct_execution_error\tct-execution\nct-time-limit\tct_execution_error\tct-execution\nct-uncaught-throw\tct_execution_error\tct-execution\nct-word-failed\tct_execution_error\tct-execution\nct-word-unavailable\tct_execution_error\tct-execution\ndefinition-argument-invalid\tdefinition_error\tdefinition\ndefinition-argument-type\tdefinition_error\tdefinition\ndefinition-const-invalid\tdefinition_error\tdefinition\ndefinition-flags-conflict\tdefinition_error\tdefinition\ndefinition-kind-invalid\tdefinition_error\tdefinition\ndefinition-modifier-error\tdefinition_error\tdefinition\ndefinition-modifier-invalid\tdefinition_error\tdefinition\ndefinition-owned\tdefinition_error\tdefinition\ndefinition-pure-error\tdefinition_error\tdefinition\ndefinition-source-invalid\tdefinition_error\tdefinition\neffect-invalid\tdefinition_error\tdefinition\neffect-wrong\tdefinition_error\tdefinition\nembed-unresolved\timport_error\timport\nemission-bss-list-invalid\temission_error\temit\nemission-compile-only-word\temission_error\temit\nemission-early-return-depth\temission_error\temit\nemission-entry-mode-invalid\temission_error\temit\nemission-extern-signature\temission_error\temit\nemission-extern-variadic-count\temission_error\temit\nemission-inline-invalid\temission_error\temit\nemission-main-missing\temission_error\temit\nemission-op-unsupported\temission_error\temit\nemission-symbol-collision\temission_error\temit\nemission-top-level-form\temission_error\temit\nemission-unknown-word\temission_error\temit\nemit-no-input\tct_execution_error\tct-execution\neval-sandboxed\tct_execution_error\tct-execution\nevent-bus-disabled\tct_execution_error\tct-execution\nevent-handler-failed\trecovery_error\trecovery\nevent-stream-output-failed\tevent_stream_error\tevent-stream\nextern-type-invalid\tct_execution_error\tct-execution\nformat-kind-unknown\tcompilation_error\tcompile\nformat-show-missing\tcompilation_error\tcompile\nfrontend-entry-failed\tfrontend_error\tfrontend-entry\nfrontend-entry-unavailable\tfrontend_error\tfrontend-entry\nfrontend-header-invalid\tfrontend_error\tfrontend-header\nfrontend-implementation-unavailable\tfrontend_error\tfrontend-load\nfrontend-invalid-result\tfrontend_error\tfrontend-entry\nimport-malformed\timport_error\timport\nimport-unreadable\timport_error\timport\nimport-unresolved\timport_error\timport\nintegrity-check-failed\ttooling_error\ttooling\ninternal-ct-exception\tinternal_error\tinternal\ninternal-ct-vm\tinternal_error\tinternal\ninternal-emitter\tinternal_error\tinternal\ninternal-frontend-marker\tinternal_error\tinternal\ninternal-import-directive\tinternal_error\tinternal\ninternal-no-preloaded-source\tinternal_error\tinternal\ninternal-optimizer\tinternal_error\tinternal\ninternal-parser\tinternal_error\tinternal\nkind-float-late\tcompilation_error\tcompile\nkind-float-word\tcompilation_error\tcompile\nlanguage-pack-handle-invalid\tlanguage_pack_error\tlanguage-pack\nlanguage-pack-invalid\tlanguage_pack_error\tlanguage-pack\nlanguage-pack-metadata-invalid\tlanguage_pack_error\tlanguage-pack-metadata\nlanguage-pack-unknown\tlanguage_pack_error\tlanguage-pack\nlexer-integer-out-of-range\tlexer_error\tparse\nlexer-invalid-char-literal\tlexer_error\ttokenize\nlexer-invalid-escape\tlexer_error\ttokenize\nlexer-unterminated-char\tlexer_error\ttokenize\nlexer-unterminated-string\tlexer_error\ttokenize\nmacro-body-invalid\tmacro_error\tmacro-definition\nmacro-context-unavailable\tmacro_error\tmacro-definition\nmacro-expansion-limit\tmacro_error\tmacro-expansion\nmacro-insufficient-arguments\tmacro_error\tmacro-arguments\nmacro-signature-invalid\tmacro_error\tmacro-expansion\nmatch-no-clause\tmacro_error\tmatch\nmatch-pattern-invalid\tmacro_error\tmatch\nmatch-runtime\temission_error\temit\nparser-asm-invalid\tparser_error\tparse\nparser-asm-operand-clash\tparser_error\tparse\nparser-asm-operand-count\tparser_error\tparse\nparser-asm-operand-register\tparser_error\tparse\nparser-bss-list-invalid\tparser_error\tparse\nparser-control-frame-invalid\tparser_error\tparse\nparser-control-mismatch\tparser_error\tparse\nparser-control-unclosed\tparser_error\tparse\nparser-control-underflow\tparser_error\tparse\nparser-defer-effect\tparser_error\tparse\nparser-defer-invalid\tparser_error\tparse\nparser-definition-name-missing\tparser_error\tparse\nparser-definition-scan-failed\tparser_error\tparse\nparser-definition-terminator\tparser_error\tparse\nparser-definition-unclosed\tparser_error\tparse\nparser-directive-invalid\tparser_error\tparse\nparser-early-return-invalid\tparser_error\tparse\nparser-effect-clause-invalid\tparser_error\tparse\nparser-extern-invalid\tparser_error\tparse\nparser-form-removed\tparser_error\tparse\nparser-kind-invalid\tparser_error\tparse\nparser-label-invalid\tparser_error\tparse\nparser-let-invalid\tparser_error\tparse\nparser-literal-invalid\tparser_error\tparse\nparser-loop-control-outside-loop\tparser_error\tparse\nparser-loop-index-invalid\tparser_error\tparse\nparser-macro-unterminated\tparser_error\tparse\nparser-nested-definition\tparser_error\tparse\nparser-priority-invalid\tparser_error\tparse\nparser-py-invalid\tparser_error\tparse\nparser-struct-invalid\tparser_error\tparse\nparser-unexpected-end\tparser_error\tparse\nparser-unexpected-eof\tparser_error\tparse\nparser-word-pointer-invalid\tparser_error\tparse\nplugin-invalid\tpreprocessor_error\timport\nplugin-not-found\timport_error\timport\npreprocessor-directive-invalid\tpreprocessor_error\tpreprocess\npreprocessor-flags-invalid\tpreprocessor_error\tpreprocess\npreprocessor-unterminated-conditional\tpreprocessor_error\tpreprocess\nprogram-rounds-exceeded\tcompilation_error\tcompile\npy-definition-failed\tct_execution_error\tct-execution\nrecovery-module-removed\trecovery_error\trecovery\nrecovery-operation-unavailable\trecovery_error\trecovery\nrecovery-restore-point-invalid\trecovery_error\trecovery\nrecovery-retry-limit-exceeded\trecovery_error\trecovery\nreference-unknown\treference_error\tlint\nrewrite-control-invalid\trewrite_error\trewrite-control\nrewrite-expansion-limit\trewrite_error\trewrite-application\nrewrite-guard-failed\trewrite_error\trewrite-guard\nrewrite-handle-invalid\trewrite_error\trewrite-mutation\nrewrite-input-invalid\trewrite_error\trewrite-input\nrewrite-loop-detected\trewrite_error\trewrite-loop\nrewrite-max-steps\trewrite_error\trewrite-max-steps\nrewrite-mutation-invalid\trewrite_error\trewrite-mutation\nrewrite-name-invalid\trewrite_error\trewrite-registration\nrewrite-pattern-invalid\trewrite_error\trewrite-registration\nrewrite-query-ambiguous\trewrite_error\trewrite-query\nrewrite-query-invalid\trewrite_error\trewrite-query\nsource-cursor-eof\treader_error\tfrontend-source\nsource-cursor-invalid-argument\tfrontend_error\tfrontend-source\nstatic-assertion-failed\tct_execution_error\tct-execution\nsyntax-binding-unbound\tct_execution_error\tct-execution\nsyntax-escape-invalid\tlexer_error\tquotation\nsyntax-quotation-runtime\temission_error\temit\nsyntax-splice-invalid\tct_execution_error\tct-execution\nsyntax-unterminated-quotation\tlexer_error\tquotation\ntoken-hook-failed\tlexer_error\ttoken-hook\ntoken-hook-handler-invalid\tlexer_error\ttoken-hook\ntokenizer-config-invalid\tct_execution_error\tct-execution\ntool-unavailable\ttooling_error\ttooling\nwarning-address-zero\tpromoted_warning\twarning\nwarning-bare-types\tpromoted_warning\twarning\nwarning-divide-by-zero\tpromoted_warning\twarning\nwarning-effect-missing\tpromoted_warning\twarning\nwarning-elif-condition\tpromoted_warning\twarning\nwarning-exit-code\tpromoted_warning\twarning\nwarning-idiom\tpromoted_warning\twarning\nwarning-implicit-compile-only\tpromoted_warning\twarning\nwarning-kinds\tpromoted_warning\twarning\nwarning-local-address\tpromoted_warning\twarning\nwarning-local-hides-word\tpromoted_warning\twarning\nwarning-main-effect\tpromoted_warning\twarning\nwarning-maybe\tpromoted_warning\twarning\nwarning-memory\tpromoted_warning\twarning\nwarning-memory-marks\tpromoted_warning\twarning\nwarning-modifier\tpromoted_warning\twarning\nwarning-must-use\tpromoted_warning\twarning\nwarning-null-read\tpromoted_warning\twarning\nwarning-redefine\tpromoted_warning\twarning\nwarning-self-recursion\tpromoted_warning\twarning\nwarning-skipped-else\tpromoted_warning\twarning\nwarning-stack-checkpoint\tpromoted_warning\twarning\nwarning-unreachable\tpromoted_warning\twarning\nwarning-unused\tpromoted_warning\twarning\nwarning-unused-import\tpromoted_warning\twarning\n"
end

[*] -> [*, ptr | int]
word dg-helps
    "parser-unexpected-eof\tthe parser reached end-of-file before closing the current construct\tadd the missing closing token such as `end`, `;`, `}`, `)`, or `]`\t\nlexer-unterminated-string\tstring literal started but was never closed\tadd a closing double quote (\")\tescape embedded quotes inside strings\nlexer-invalid-escape\t\tthe escapes are \\n \\t \\r \\0 \\e \\a \\b \\f \\v \\\\ \\\", \\xHH (a byte) and \\u{H...} (a character)\tfor a backslash itself (a regex) write two: `\\\\d`\nparser-unexpected-end\t`end` must close an active definition or control block\tremove this `end` or add its matching opener earlier\tcheck nesting around `if`/`else`/`for`/`while`/`begin`/`word`\nparser-control-underflow\ta control keyword appeared without a matching opener\tensure `else` follows an `if`, and `do` follows `while`\tcheck that every control block starts before it is closed\nparser-control-mismatch\ta control keyword tried to close a different control frame\tverify proper control flow order: `while ... do ... end`, `if ... else ... end`, `for ... end`\tcheck source location notes for where the block was opened\nparser-macro-unterminated\tmacro declarations must end with ';'\tadd ';' at the end of the macro body\t\nparser-definition-unclosed\ta definition was opened but not closed before end-of-file\tadd a matching `end` for the current definition\t\nparser-control-unclosed\tcontrol-flow blocks must be explicitly closed\tadd missing `end` tokens for open `if`/`else`/`for`/`while`/`begin` blocks\t\nparser-priority-invalid\tpriority directives must be immediately followed by a definition\tplace `word`, `:asm`, `:py`, or `extern` right after `priority`\t\nct-loop-index-unavailable\t`i` is only valid while executing an active `for ... end` loop body\tmove `i` into the body of a `for ... end` loop\tif you need a manual counter, track it in a variable\nct-stack-underflow\ta compile-time word popped more values than were available\tcheck the stack effect of preceding words\tadd missing literals/values before this operation\nemission-unknown-word\t\tcheck spelling and ensure the word is defined/imported before use\tif this word is compile-time only, avoid calling it from runtime code\nemission-compile-only-word\tcompile-time-only words cannot be emitted into runtime code\treplace with a runtime word, or run the caller at compile time\tremove `compile-only` if runtime use is intended\nemission-extern-variadic-count\tvariadic extern lowering requires an explicit literal variadic arg count\tpush a literal count before the variadic extern word\texample: `2 printf` means two extra variadic arguments\nemission-extern-signature\textern signature metadata does not match declared stack arity\talign extern type list length with declared input count\t\ninternal-emitter\tthe emitter encountered an IR node it cannot lower\tcheck preceding macro/rewrite output for malformed ops\t\ninternal-parser\tthe parser raised an unexpected internal exception\tre-run with a minimal reproduction and report this as a compiler bug\t\ninternal-ct-exception\tunexpected exception while executing compile-time code\tre-run with a reduced repro and report this as a compiler bug\t\nprogram-rounds-exceeded\ta program.parsed or program.checked handler runs again after each round that added source or replaced a body\tdo that once: test `ct-definition-exists?`, or look at the event's `round` or `added`, and replace a body only when it changes\t\n"
end

# Field i (from 0) of the line at tab-a (fields
# separated by tabs).
[*, tab-a:ptr, tab-n:int | i:int] -> [*, addr:ptr | n:int]
word tab-field
    let a n i in
        begin
            i 0 == if
                0
                let k in
                    while k n < and-if a k + u8@ dup '\t' != swap '\n' != and end do
                        1 k+!
                    end
                    a k ret
                end
            end
            while n 0 > and-if a u8@ '\t' != end do
                1 a+! -1 n+!
            end
            1 a+! -1 n+!
            -1 i+!
        again
    end
end

# The line whose first
# field is the key.
[*, tab-a:ptr, tab-n:int, key-a:ptr | key-n:int] -> [*, line-a:any, line-n:any | bool]
word tab-find
    let ta tn ka kn in
        begin
            tn 0 <= if
                0 0 0 ret
            end
            0
            let k in
                while k tn < and-if ta k + u8@ '\n' != end do
                    1 k+!
                end
                ta k 0 tab-field ka kn s= if
                    ta k 1 ret
                end
                k 1 + ta+!
                tn k - 1 - tn!
            end
        again
    end
end

# --check-integrity: l2s's own tables hold what its code relies on
# (each diagnostic code registered once, --explain knows each).
[*] -> [*]
word check-integrity
    0 dg-cats
    let bad ta tn in
        begin
            tn 0 <= if break end
            0
            let k in
                while k tn < and-if ta k + u8@ '\n' != end do 1 k+! end
                ta k 0 tab-field
                let ca cn in
                    # (registered again further on?)
                    ta k + tn k -
                    let ra rn in
                        while rn 0 > do
                            1 ra+! -1 rn+!
                            0
                            let j in
                                while j rn < and-if ra j + u8@ '\n' != end do 1 j+! end
                                ra j 0 tab-field ca cn s= if
                                    ct-tb-n @
                                    let s in
                                        "[integrity] code '" tb-append ca cn tb-append "' is registered twice\n" tb-append
                                        2 ct-tb s + ct-tb-n @ s - write-all ct-tb-n s !
                                    end
                                    1 bad+!
                                end
                                j ra+! rn j - rn!
                            end
                        end
                    end
                    ct-tb-n @
                    let s in
                        "~~~ " tb-append ca cn tb-append '\n' tb-byte
                        dg-explain ct-tb s + ct-tb-n @ s - has-text? not if
                            ct-tb-n s !
                            "[integrity] --explain does not know '" tb-append ca cn tb-append "'\n" tb-append
                            2 ct-tb s + ct-tb-n @ s - write-all
                            1 bad+!
                        end
                        ct-tb-n s !
                    end
                end
                k 1 + ta+! tn k - 1 - tn!
            end
        again
        bad if 1 exit end
        1 "ok\n" syscall.write drop 0 exit
    end
end

# The system's text of an error.
[* | errno:int] -> [*, addr:ptr | n:int]
word errno-text
    match
        [2] => "No such file or directory" [13] => "Permission denied" [20] => "Not a directory"
        [21] => "Is a directory" [30] => "Read-only file system" [16] => "Device or resource busy"
        [39] => "Directory not empty" [1] => "Operation not permitted"
        [_] => "Input/output error"
    end
end
