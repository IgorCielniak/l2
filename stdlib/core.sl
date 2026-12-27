#get_addr [*] -> [* | addr:ptr]
# The address of the instruction after it (a later `jmp` to it goes back there).
:asm get_addr [*] -> [* | addr:ptr:rax] { mov rax, [rsp] };
returns-twice

# Jumps to addr, the word there deciding the effect (R: ?: past it, unknown).
# Always inlined: the word that uses it ends there, a tail jump, at any -O.
#jmp [*, args ... | addr:WordAddr] -> [*, results ... | r]  R: ?
inline :asm jmp {
    mov rax, [r12]
    add r12, 8
    jmp rax
};

#call [*, args ... | addr:WordAddr] -> [*, results ...]
# Calls the word at addr: its effect is the call's.
:asm call {
    mov rax, [r12]
    add r12, 8
    call rax
};

# ---- Per-thread state -----------------------------------------------------
#
# What the stdlib keeps for the code running (the innermost try, the async
# scheduler and generator running, rand's state, the buffers int>str,
# uint>str, utc_string and the file and float words fill, ...) is in a
# block of the thread's own, TLS_SIZE bytes: `tls` gives it.  Until
# threads.sl starts a thread there is one block, __tls_main (the compiler
# reserves it, TLS_SIZE bytes, with the stacks), and `tls` is a
# lea and a test; after it (l2_tls_on, a cell the compiler emits, set) the
# GS segment's base is the running thread's header:
#   [gs:0]  the header itself      [gs:8]  its block, 128 bytes after it
#   [gs:16] its list literals' capture block (list_capture_sp's layout:
#           the count, then 1024 cells)
#   [gs:24] its data stack's top   [gs:32] its data stack's lowest cell
#   [gs:40] the address of its C calls' record: two cells, the data and
#           return stack a callback C calls on it runs from (the compiler
#           writes them around a C call where the program declares a
#           callback, 0 after it)
#   [gs:48] a record of its own (two cells), for [gs:40] to name
#   [gs:64] the thread pointer ([fs:0], the C library's) of the threads
#           it belongs to; 0 without a C library
# (the main thread's: __tls_main, list_capture_sp, dstack_top, dstack,
# the compiler's l2_c_stacks).  The TLS_HDR_ constants name the cells;
# code that starts threads of its own (not threads.sl's) gives each such
# a header, its block after it, and sets GS to it (arch_prctl) before L2
# code.  A callback C calls on a thread whose thread pointer is not its
# header's (one C started: pthread_create's) gets a header, a block and
# stacks of its own first, which it keeps until the program ends.  The
# headers are on from the start in a program that declares a callback
# (with the C library; one with a _start of its own: from threads.sl's
# first thread_spawn); a thread C started before they came on has no
# header, and its callbacks share the main thread's record.
# A crash on a thread is reported with its stacks (the overflows named,
# the backtrace bounded) when its alternate signal stack (sigaltstack)
# begins with 7 cells: its data stack's top and lowest address, the
# start and end of its data stack's guard page, then of its return
# stack's, and its native stack's top (threads.sl's threads' do).
# The block's cells (asm finds the block as `tls` does: see rand):
#   0 the async scheduler running   8 rand's state   16 the innermost try
#   24 the chain of scopes with defers (except.sl's throw runs them)   32 the
#   innermost arena-scope (arena.sl's; alloc, free and realloc read it)
#   40 getc's byte   48 catch_runtime_error's wait status   56 the generator
#   running; the buffers from 64 (the TLS_ constants); at TLS_DSTACK the
#   bounds of the data stack the code runs on (lowest address, top), 0 0
#   for the thread's own: see stack_bounds_set.  49440: threadcheck.sl's, 49448: metrics.sl's, 49456: clock_read's, 49464: async_uring.sl's.
# The shared state (hma.sl's heap, slab.sl's) is under a lock once threads
# run: _tls_lock and _tls_unlock, which do nothing before.
const TLS_SIZE 65536
const TLS_UINT_BUF 64
const TLS_NUM_BUF 96
const TLS_UTC_BUF 176
const TLS_PROC 208
const TLS_STAT 272
const TLS_SHA 416
const TLS_JSON_ERR 560
const TLS_F_STATE 608
const TLS_F_TEXT 656
const TLS_F_LIMBS 1056
const TLS_F_M 1440
const TLS_F_D 2472
const TLS_REGEX 3584
const TLS_PATH 4096
const TLS_EXC 12288
const TLS_PTY_BUF 49664
const TLS_SIGINFO 44032
const TLS_SIGINFO2 44160
const TLS_SLEEP 44288
const TLS_FORMAT 44544
const TLS_BW_STDOUT 45056
const TLS_DSTACK 49408
const TLS_HDR_SELF 0
const TLS_HDR_BLOCK 8
const TLS_HDR_CAPTURE 16
const TLS_HDR_DSTACK_TOP 24
const TLS_HDR_DSTACK_LOW 32
const TLS_HDR_C_RECORD 40
const TLS_HDR_C_STACKS 48
const TLS_HDR_FS 64
const TLS_HDR_SIZE 72

#_threads_on? [*] -> [* | flag:flag]
# Nonzero once threads run (l2_tls_on): a word with a lock calls its body
# without one before that.
inline :asm _threads_on? [*] -> [* | flag:flag:rax] { mov rax, [rel l2_tls_on] }
;

#_tls_lock [* | cell:ptr] -> [*]
# Takes the lock in the cell (0 free) once threads run (l2_tls_on); before
# that, does nothing.  A futex lock, as threads.sl's mutex_lock: one locked
# instruction when it is free.  The lock is the aligned 32-bit word in the
# cell, which may be at any address (a global's is at a multiple of 8): the
# kernel refuses to wait on a word that is not aligned (a spinning wait).
:asm _tls_lock [* | cell:ptr:rdi] -> [*] {
    add rdi, 3
    and rdi, -4
    cmp qword [rel l2_tls_on], 0
    je .done
    mov ecx, 1
    xor eax, eax
    lock cmpxchg [rdi], ecx     ; 0 -> 1: taken at once
    jz .done
.wait:
    mov ecx, 2
    xchg [rdi], ecx             ; marked as waited for
    test ecx, ecx
    jz .done                    ; it was free: taken (as 2)
    mov esi, 128                ; FUTEX_WAIT_PRIVATE while it is 2
    mov edx, 2
    xor r10d, r10d
    mov eax, 202
    syscall
    jmp .wait
.done:
}
;

#_tls_unlock [* | cell:ptr] -> [*]
# Releases the lock _tls_lock took (nothing before threads run).
:asm _tls_unlock [* | cell:ptr:rdi] -> [*] {
    add rdi, 3                  ; (the aligned word, as _tls_lock)
    and rdi, -4
    cmp qword [rel l2_tls_on], 0
    je .done
    xor ecx, ecx
    xchg [rdi], ecx
    cmp ecx, 2
    jne .done                   ; nobody waits
    mov esi, 129                ; FUTEX_WAKE_PRIVATE one
    mov edx, 1
    mov eax, 202
    syscall
.done:
}
;

#tls [*] -> [* | block:ptr]
# The running thread's block of state (see above).
:asm tls [*] -> [* | block:ptr:rax] {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rax, [gs:8]
.tls1:
}
;

#tls_header [*] -> [* | header:ptr]
# The running thread's header (see above), or 0 before threads run.
:asm tls_header [*] -> [* | header:ptr:rax] {
    xor eax, eax
    cmp qword [rel l2_tls_on], 0
    je .none
    mov rax, [gs:0]
.none:
}
;


#argc [*] -> [* | n:int]
# The number of command-line arguments, the program's name included.
:asm argc [*] -> [* | n:int:rax] {
    extern sys_argc
    mov rax, [rel sys_argc]
}
;

#argv [*] -> [* | ptr:ptr]
# The address of the argument pointer array (argv[0] is the program's name).
:asm argv [*] -> [* | ptr:ptr:rax] {
    extern sys_argv
    mov rax, [rel sys_argv]
}
;

#envp [*] -> [* | ptr:ptr]
# The environment: a NULL-terminated array of "NAME=value" C strings, which
# Linux places right after argv's terminating NULL.
:asm envp [*] -> [* | ptr:ptr:rax] {
    extern sys_argc
    extern sys_argv
    mov rax, [rel sys_argc]
    mov rcx, [rel sys_argv]
    lea rax, [rcx + rax*8 + 8]
}
;

#argv@ [* | n:int] -> [* | ptr:ptr]
# The n-th argument's address, a NUL-terminated string (use strlen for its length).
:asm argv@ [* | n:int:rcx] -> [* | ptr:ptr:rax] {
    extern sys_argv
    mov rax, [rel sys_argv]
    mov rax, [rax + rcx*8]
}
;

ifdef __L2_CHECK_MEMORY_FULL
# (--check-memory=full: the guards' and freed blocks' pages, a map of
# 65536 bytes by the pages' numbers' low 16 bits, and memcheck.sl's word
# @, !, u8@, u8! and +! call on an access to a marked page when its thread
# runs no memcheck code: the cell at TLS_DSTACK + 16 of its block, set
# while the word runs)
#__mc_reserve [*] -> [*]
word __mc_reserve
    "alignb 16" ct-output-append-bss
    "__l2_mc_hook: resq 1" ct-output-append-bss
    "__l2_mc_map: resb 65536" ct-output-append-bss
end
immediate compile-only
__mc_reserve

#u8@ [* | addr:ptr] -> [* | byte:byte]
# The byte at addr, zero-extended.
# (--check-memory=full: as @)
:asm u8@ {
    mov rax, [r12]
    mov rcx, [rel __l2_mc_hook]
    test rcx, rcx
    jz .go
    lea rsi, [rel __l2_mc_map]
    mov rdx, rax
    shr rdx, 12
    and edx, 0xffff
    cmp byte [rsi + rdx], 0
    jne .marked
    lea rdx, [rax + 0]
    shr rdx, 12
    and edx, 0xffff
    cmp byte [rsi + rdx], 0
    je .go
.marked:
    lea rdx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .block
    mov rdx, [gs:8]
.block:
    cmp qword [rdx + 49424], 0
    jne .go
    sub r12, 16
    mov [r12 + 8], rax
    mov qword [r12], 1
    mov qword [rdx + 49424], 1
    push rdx
    call rcx
    pop rdx
    mov qword [rdx + 49424], 0
.go:
    mov rax, [r12]
    movzx rax, byte [rax]
    mov [r12], rax
}
;

#c@ [* | addr:ptr] -> [* | byte:byte]
# u8@, by its older name.
:asm c@ {
    mov rax, [r12]
    mov rcx, [rel __l2_mc_hook]
    test rcx, rcx
    jz .go
    lea rsi, [rel __l2_mc_map]
    mov rdx, rax
    shr rdx, 12
    and edx, 0xffff
    cmp byte [rsi + rdx], 0
    jne .marked
    lea rdx, [rax + 0]
    shr rdx, 12
    and edx, 0xffff
    cmp byte [rsi + rdx], 0
    je .go
.marked:
    lea rdx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .block
    mov rdx, [gs:8]
.block:
    cmp qword [rdx + 49424], 0
    jne .go
    sub r12, 16
    mov [r12 + 8], rax
    mov qword [r12], 1
    mov qword [rdx + 49424], 1
    push rdx
    call rcx
    pop rdx
    mov qword [rdx + 49424], 0
.go:
    mov rax, [r12]
    movzx rax, byte [rax]
    mov [r12], rax
}
;

#u8! [*, addr:ptr | byte:byte] -> [*]
# Stores the low byte of byte at addr.
# (--check-memory=full: as @)
:asm u8! {
    mov rax, [r12 + 8]
    mov rcx, [rel __l2_mc_hook]
    test rcx, rcx
    jz .go
    lea rsi, [rel __l2_mc_map]
    mov rdx, rax
    shr rdx, 12
    and edx, 0xffff
    cmp byte [rsi + rdx], 0
    jne .marked
    lea rdx, [rax + 0]
    shr rdx, 12
    and edx, 0xffff
    cmp byte [rsi + rdx], 0
    je .go
.marked:
    lea rdx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .block
    mov rdx, [gs:8]
.block:
    cmp qword [rdx + 49424], 0
    jne .go
    sub r12, 16
    mov [r12 + 8], rax
    mov qword [r12], 257
    mov qword [rdx + 49424], 1
    push rdx
    call rcx
    pop rdx
    mov qword [rdx + 49424], 0
.go:
    mov rax, [r12]
    mov rbx, [r12 + 8]
    add r12, 16
    mov [rbx], al
}
;

#c! [*, addr:ptr | byte:byte] -> [*]
# u8!, by its older name.
:asm c! {
    mov rax, [r12 + 8]
    mov rcx, [rel __l2_mc_hook]
    test rcx, rcx
    jz .go
    lea rsi, [rel __l2_mc_map]
    mov rdx, rax
    shr rdx, 12
    and edx, 0xffff
    cmp byte [rsi + rdx], 0
    jne .marked
    lea rdx, [rax + 0]
    shr rdx, 12
    and edx, 0xffff
    cmp byte [rsi + rdx], 0
    je .go
.marked:
    lea rdx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .block
    mov rdx, [gs:8]
.block:
    cmp qword [rdx + 49424], 0
    jne .go
    sub r12, 16
    mov [r12 + 8], rax
    mov qword [r12], 257
    mov qword [rdx + 49424], 1
    push rdx
    call rcx
    pop rdx
    mov qword [rdx + 49424], 0
.go:
    mov rax, [r12]
    mov rbx, [r12 + 8]
    add r12, 16
    mov [rbx], al
}
;
elsedef
#u8@ [* | addr:ptr] -> [* | byte:byte]
# The byte at addr, zero-extended.
:asm u8@ [* | addr:ptr:rax] -> [* | byte:byte:rax] {
    movzx rax, byte [rax]  ; load byte at address, zero-extend to rax
}
;

#c@ [* | addr:ptr] -> [* | byte:byte]
# u8@, by its older name.
:asm c@ [* | addr:ptr:rax] -> [* | byte:byte:rax] {
    movzx rax, byte [rax]  ; load byte at address, zero-extend to rax
}
;

#u8! [*, addr:ptr | byte:byte] -> [*]
# Stores the low byte of byte at addr.
:asm u8! {
    mov rax, [r12]         ; get byte value (TOS)
    add r12, 8             ; pop byte
    mov rbx, [r12]         ; get address (NOS)
    add r12, 8             ; pop address
    mov [rbx], al          ; store low byte at address
    ret
}
;

#c! [*, addr:ptr | byte:byte] -> [*]
# u8!, by its older name.
:asm c! {
    mov rax, [r12]         ; get byte value (TOS)
    add r12, 8             ; pop byte
    mov rbx, [r12]         ; get address (NOS)
    add r12, 8             ; pop address
    mov [rbx], al          ; store low byte at address
    ret
}
;
endif

#r@ [*] -> [* | x]  R: [* | x] -> [* | x]
# A copy of the top of the return stack (a `for` loop's counter, or what >r pushed).
:asm r@ [*] -> [* | x:rax] {
    mov rax, [r13]         ; get value from return stack
}
;
pure

#dup [* | x] -> [*, x | x]
# Copies the top value.
:asm dup [* | x:rax] -> [*, x | x] { }
;
pure

#drop [* | x] -> [*]
# Discards the top value.
:asm drop [* | x] -> [*] { }
;
pure

#ignore [* | x] -> [*]
# Discards the top value on purpose: the result of a must-use word (its
# drop is the must-use lint's), as `drop` does.
:asm ignore [* | x] -> [*] { }
;
pure

#depth [*] -> [* | n:int]
# The number of values on the data stack (before this one): the stack the
# code runs on (stack_bounds).
:asm depth {
    extern dstack
    extern dstack_top
    lea rsi, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .blk
    mov rsi, [gs:8]
.blk:
    mov rcx, [rsi + 49408]      ; a stack of a coroutine's (TLS_DSTACK)
    mov rdx, [rsi + 49416]
    test rdx, rdx
    jnz .have
    lea rcx, [rel dstack]       ; else the thread's
    lea rdx, [rel dstack_top]
    cmp qword [rel l2_tls_on], 0
    je .have
    mov rcx, [gs:32]
    mov rdx, [gs:24]
.have:
    mov rax, rdx
    sub rax, r12
    sar rax, 3              ; below 0 after an underflow
    sub r12, 8
    mov [r12], rax
}
;

#over [*, x1 | x2] -> [*, x1, x2 | x1]
# Copies the second value to the top.
:asm over [*, x1:rax | x2] -> [*, x1, x2 | x1] { }
;
pure

#swap [*, x1 | x2] -> [*, x2 | x1]
# Exchanges the top two values.
:asm swap [*, x1:rbx | x2:rax] -> [*, x2 | x1] { }
;
pure

#rot [*, x1, x2 | x3] -> [*, x2, x3 | x1]
# Brings the third value to the top.
:asm rot [*, x1:rcx, x2:rbx | x3:rax] -> [*, x2, x3 | x1] { }
;
pure

#-rot [*, x1, x2 | x3] -> [*, x3, x1 | x2]
# Moves the top value under the next two (rot's inverse).
:asm -rot [*, x1:rcx, x2:rbx | x3:rax] -> [*, x3, x1 | x2] { }
;
pure

#nip [*, x1 | x2] -> [* | x2]
# Discards the second value.
:asm nip [*, x1 | x2:rax] -> [* | x2] { }
;
pure

#tuck [*, x1 | x2] -> [*, x2, x1 | x2]
# Copies the top value under the second.
:asm tuck [*, x1:rbx | x2:rax] -> [*, x2, x1 | x2] { }
;
pure

#2dup [*, x1 | x2] -> [*, x1, x2, x1 | x2]
# Copies the top two values.
:asm 2dup {
    mov rax, [r12]         ; b (top)
    mov rbx, [r12 + 8]     ; a
    sub r12, 8             ; make room
    mov [r12], rbx         ; push a
    sub r12, 8             ; make room
    mov [r12], rax         ; push b
}
;
pure

#3dup [*, x1, x2 | x3] -> [*, x1, x2, x3, x1, x2 | x3]
# Copies the top three values.
:asm 3dup [*, a:rcx, b:rsi | c:rax] -> [*, a, b, c, a, b | c] { }
;
pure

#4dup [*, x1, x2, x3 | x4] -> [*, x1, x2, x3, x4, x1, x2, x3 | x4]
# Copies the top four values.
:asm 4dup {
    mov rax, [r12]         ; d
    mov rbx, [r12 + 8]     ; c
    mov rcx, [r12 + 16]    ; b
    mov rdx, [r12 + 24]    ; a
    sub r12, 8             ; make room
    mov [r12], rdx         ; push a
    sub r12, 8             ; make room
    mov [r12], rcx         ; push b
    sub r12, 8             ; make room
    mov [r12], rbx         ; push c
    sub r12, 8             ; make room
    mov [r12], rax         ; push d
}
;
pure

#2drop [*, x1 | x2] -> [*]
# Discards the top two values.
:asm 2drop [*, x1 | x2] -> [*] { }
;
pure

#2swap [*, x1, x2, x3 | x4] -> [*, x3, x4, x1 | x2]
# Exchanges the top two pairs.
:asm 2swap [*, x1:rdx, x2:rcx, x3:rbx | x4:rax] -> [*, x3, x4, x1 | x2] { }
;
pure

#2over [*, x1, x2, x3 | x4] -> [*, x1, x2, x3, x4, x1 | x2]
# Copies the second pair to the top.
:asm 2over {
    mov rax, [r12 + 16]    ; b
    mov rbx, [r12 + 24]    ; a
    sub r12, 8             ; make room
    mov [r12], rbx         ; push a
    sub r12, 8             ; make room
    mov [r12], rax         ; push b
}
;
pure

#+ [*, x1 | x2] -> [* | x3]
# x1 + x2, wrapping at 64 bits.
:asm + {
    mov rax, [r12]         ; get top
    add r12, 8             ; pop
    add qword [r12], rax   ; add to next
}
;
pure

#- [*, x1 | x2] -> [* | x3]
# x1 - x2, wrapping at 64 bits.
:asm - {
    mov rax, [r12]         ; get top
    add r12, 8             ; pop
    sub qword [r12], rax   ; subtract from next
}
;
pure

#* [*, x1 | x2] -> [* | x3]
# x1 * x2, wrapping at 64 bits.
:asm * {
    mov rax, [r12]         ; get top
    add r12, 8             ; pop
    imul qword [r12]       ; multiply
    mov [r12], rax         ; store result
}
;
pure

#/ [*, x1 | x2] -> [* | x3]
# x1 / x2 (signed), truncated toward zero; dividing by 0 traps (SIGFPE).
:asm / [*, dividend:rax | divisor:rbx] -> [* | x3:rax] {
    cqo                    ; sign-extend
    idiv rbx               ; divide
}
;
pure

#% [*, x1 | x2] -> [* | x3]
# The remainder of x1 / x2 (signed), with x1's sign; by 0 it traps (SIGFPE).
:asm % [*, dividend:rax | divisor:rbx] -> [* | x3:rdx] {
    cqo                    ; sign-extend
    idiv rbx               ; divide
}
;
pure

#== [*, x1 | x2] -> [* | flag:flag]
# 1 if x1 equals x2, else 0.
:asm == [*, x1:rbx | x2:rax] -> [* | flag:flag:rbx] {
    cmp rbx, rax           ; compare
    mov rbx, 0
    sete bl                ; set if equal
}
;
pure

#!= [*, x1 | x2] -> [* | flag:flag]
# 1 if x1 differs from x2, else 0.
:asm != [*, x1:rbx | x2:rax] -> [* | flag:flag:rbx] {
    cmp rbx, rax           ; compare
    mov rbx, 0
    setne bl               ; set if not equal
}
;
pure

#< [*, x1 | x2] -> [* | flag:flag]
# 1 if x1 < x2 (signed), else 0.
:asm < [*, x1:rbx | x2:rax] -> [* | flag:flag:rbx] {
    cmp rbx, rax           ; compare
    mov rbx, 0
    setl bl                ; set if less
}
;
pure

#> [*, x1 | x2] -> [* | flag:flag]
# 1 if x1 > x2 (signed), else 0.
:asm > [*, x1:rbx | x2:rax] -> [* | flag:flag:rbx] {
    cmp rbx, rax           ; compare
    mov rbx, 0
    setg bl                ; set if greater
}
;
pure

#<= [*, x1 | x2] -> [* | flag:flag]
# 1 if x1 <= x2 (signed), else 0.
:asm <= [*, x1:rbx | x2:rax] -> [* | flag:flag:rbx] {
    cmp rbx, rax           ; compare
    mov rbx, 0
    setle bl               ; set if less or equal
}
;
pure

#>= [*, x1 | x2] -> [* | flag:flag]
# 1 if x1 >= x2 (signed), else 0.
:asm >= [*, x1:rbx | x2:rax] -> [* | flag:flag:rbx] {
    cmp rbx, rax           ; compare
    mov rbx, 0
    setge bl               ; set if greater or equal
}
;
pure

ifdef __L2_CHECK_MEMORY_FULL
#@ [* | addr:ptr] -> [* | x]
# The 64-bit cell at addr.
# (--check-memory=full: an access to a page of a block's guards or of a
# freed block calls memcheck.sl's hook, which looks it up: see u8@)
:asm @ {
    mov rax, [r12]
    mov rcx, [rel __l2_mc_hook]
    test rcx, rcx
    jz .go
    lea rsi, [rel __l2_mc_map]
    mov rdx, rax
    shr rdx, 12
    and edx, 0xffff
    cmp byte [rsi + rdx], 0
    jne .marked
    lea rdx, [rax + 7]
    shr rdx, 12
    and edx, 0xffff
    cmp byte [rsi + rdx], 0
    je .go
.marked:
    lea rdx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .block
    mov rdx, [gs:8]
.block:
    cmp qword [rdx + 49424], 0
    jne .go
    sub r12, 16
    mov [r12 + 8], rax
    mov qword [r12], 8
    mov qword [rdx + 49424], 1
    push rdx
    call rcx
    pop rdx
    mov qword [rdx + 49424], 0
.go:
    mov rax, [r12]
    mov rax, [rax]
    mov [r12], rax
}
;
elsedef
#@ [* | addr:ptr] -> [* | x]
# The 64-bit cell at addr.
:asm @ [* | addr:ptr:rax] -> [* | x:rax] {
    mov rax, [rax]         ; load value
}
;
endif

ifdef __L2_CHECK_MEMORY_FULL
#! [*, addr:ptr | x] -> [*]
# Stores the 64-bit cell x at addr.
:asm ! {
    mov rax, [r12 + 8]
    mov rcx, [rel __l2_mc_hook]
    test rcx, rcx
    jz .go
    lea rsi, [rel __l2_mc_map]
    mov rdx, rax
    shr rdx, 12
    and edx, 0xffff
    cmp byte [rsi + rdx], 0
    jne .marked
    lea rdx, [rax + 7]
    shr rdx, 12
    and edx, 0xffff
    cmp byte [rsi + rdx], 0
    je .go
.marked:
    lea rdx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .block
    mov rdx, [gs:8]
.block:
    cmp qword [rdx + 49424], 0
    jne .go
    sub r12, 16
    mov [r12 + 8], rax
    mov qword [r12], 264
    mov qword [rdx + 49424], 1
    push rdx
    call rcx
    pop rdx
    mov qword [rdx + 49424], 0
.go:
    mov rax, [r12]
    mov rbx, [r12 + 8]
    add r12, 16
    mov [rbx], rax
}
;
elsedef
#! [*, addr:ptr | x] -> [*]
# Stores the 64-bit cell x at addr.
:asm ! {
    mov rax, [r12]         ; get value (TOS)
    add r12, 8             ; pop value
    mov rbx, [r12]         ; get addr (NOS)
    add r12, 8             ; pop addr
    mov [rbx], rax         ; store value at address
}
;
endif

ifdef __L2_CHECK_MEMORY_FULL
#+! [*, addr:ptr | n:int] -> [*]
# Adds n to the cell at addr.
:asm +! {
    mov rax, [r12 + 8]
    mov rcx, [rel __l2_mc_hook]
    test rcx, rcx
    jz .go
    lea rsi, [rel __l2_mc_map]
    mov rdx, rax
    shr rdx, 12
    and edx, 0xffff
    cmp byte [rsi + rdx], 0
    jne .marked
    lea rdx, [rax + 7]
    shr rdx, 12
    and edx, 0xffff
    cmp byte [rsi + rdx], 0
    je .go
.marked:
    lea rdx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .block
    mov rdx, [gs:8]
.block:
    cmp qword [rdx + 49424], 0
    jne .go
    sub r12, 16
    mov [r12 + 8], rax
    mov qword [r12], 264
    mov qword [rdx + 49424], 1
    push rdx
    call rcx
    pop rdx
    mov qword [rdx + 49424], 0
.go:
    mov rax, [r12]
    mov rdx, [r12 + 8]
    add r12, 16
    add [rdx], rax
}
;
elsedef
#+! [*, addr:ptr | n:int] -> [*]
# Adds n to the cell at addr.
:asm +! [*, addr:ptr:rdx | n:int:rax] -> [*] { add [rdx], rax }
;
endif

#cells [* | n:int] -> [* | bytes:int]
# The size of n cells: n * 8.
:asm cells [* | n:int:rax] -> [* | bytes:int:rax] { shl rax, 3 }
;

#cell@ [*, addr:ptr | i:int] -> [* | x]
# The cell at index i of the cells at addr: addr + i * 8, loaded.
:asm cell@ {
    mov rax, [r12]         ; i
    mov rdx, [r12 + 8]     ; addr
    add r12, 8
    mov rax, [rdx + rax * 8]
    mov [r12], rax
}
;

#cell! [*, addr:ptr, i:int | x] -> [*]
# Stores x at index i of the cells at addr.
:asm cell! [*, addr:ptr:rdx, i:int:rcx | x:rax] -> [*] { mov [rdx + rcx * 8], rax }
;

#mmap [*, addr:ptr, len:int, prot:int, flags:int, fd | offset:int] -> [* | result]
# The mmap system call: the mapping's address, or a negative errno.
:asm mmap [*, addr:ptr:rdi, len:int:rsi, prot:int:rdx, flags:int:r10, fd:r8 | offset:int:r9] -> [* | res:rax] {
    mov rax, 9             ; syscall: mmap
    syscall
}
;

#munmap [*, addr:ptr | len:int] -> [* | res:int]
# The munmap system call: 0, or a negative errno.
:asm munmap [*, addr:ptr:rdi | len:int:rsi] -> [* | res:int:rax] {
    mov rax, 11            ; syscall: munmap
    syscall
}
;

ifdef __L2_CHECK_MEMORY
#exit [* | code:int] -> [*]
# Ends the process with code (the exit system call).
# (--check-memory: through its last checks, which the compiler writes)
:asm exit [* | code:int:rdi] -> [*] { jmp __l2_mc_exit }
;
elsedef
#exit [* | code:int] -> [*]
# Ends the process with code (the exit system call).
:asm exit [* | code:int:rdi] -> [*] {
    mov rax, 60            ; syscall: exit
    syscall
}
;
endif
noreturn

#_exit_uncaught [* | code:int] -> [*]
# exit, for an error nothing caught, except.sl's (libl2's
# session has one of its own, with which the eval fails).
word _exit_uncaught exit end
noreturn

#and [*, x1 | x2] -> [* | flag:flag]
# Logical and: 1 if both are nonzero, else 0.
:asm and [*, x1:rbx | x2:rax] -> [* | flag:flag:rcx] {
    test rax, rax
    setnz cl               ; 1 if nonzero
    test rbx, rbx
    setnz dl
    movzx rcx, cl
    movzx rdx, dl
    and rcx, rdx           ; logical and
}
;
pure

#or [*, x1 | x2] -> [* | flag:flag]
# Logical or: 1 if either is nonzero, else 0.
:asm or [*, x1:rbx | x2:rax] -> [* | flag:flag:rcx] {
    test rax, rax
    setnz cl               ; 1 if nonzero
    test rbx, rbx
    setnz dl
    movzx rcx, cl
    movzx rdx, dl
    or rcx, rdx            ; logical or
}
;
pure

#not [* | x] -> [* | flag:flag]
# Logical not: 1 if x is 0, else 0.
:asm not [* | x:rax] -> [* | flag:flag:rax] {
    test rax, rax
    setz al                ; set if zero
    movzx rax, al
}
;
pure

#>r [* | x] -> [*]  R: [*] -> [* | x]
# Moves the top value to the return stack.
:asm >r [* | x:rax] -> [*] {
    sub r13, 8             ; make room on return stack
    mov [r13], rax         ; push to return stack
}
;
pure

#r> [*] -> [* | x]  R: [* | x] -> [*]
# Moves the top of the return stack to the data stack.
:asm r> [*] -> [* | x:rax] {
    mov rax, [r13]         ; get value from return stack
    add r13, 8             ; pop return stack
}
;
pure

#rdrop [*] -> [*]  R: [* | x] -> [*]
# Discards the top of the return stack.
:asm rdrop [*] -> [*] {
    add r13, 8             ; pop return stack
}
;
pure

#rswap [*] -> [*]  R: [*, a | b] -> [*, b | a]
# Swaps the top two return stack cells.
:asm rswap [*] -> [*] {
    mov rax, [r13]         ; get top
    mov rbx, [r13 + 8]     ; get second
    mov [r13], rbx         ; swap
    mov [r13 + 8], rax
}
;

#pick [* | n:int] -> [* | x]
# A copy of the value n cells down (0 pick is dup, 1 pick is over).
:asm pick {
    mov rcx, [r12]         ; get index
    add r12, 8             ; pop
    mov rax, [r12 + rcx * 8] ; get value at index
    sub r12, 8             ; make room
    mov [r12], rax         ; push value
}
;

#rpick [* | n:int] -> [* | x]  R: [*, n ... | x] -> [*, n ... | x]
# A copy of the return stack's value n cells down (0 rpick is r@): n + 1
# cells of its caller's reached, which the return stack check knows when n
# is a literal (`2 rpick`).
:asm rpick {
    mov rcx, [r12]         ; get index
    add r12, 8             ; pop
    mov rax, [r13 + rcx * 8] ; get value from return stack
    sub r12, 8             ; make room
    mov [r12], rax         ; push value
}
;

#neg [* | x] -> [* | -x]
# -x, wrapping (the most negative value stays itself).
:asm neg [* | x:rax] -> [* | -x:rax] {
    neg rax          ; arithmetic negation
}
;
pure

#abs [* | x] -> [* | |x|]
# |x| (the most negative value stays itself).
:asm abs [* | x:rax] -> [* | y:rax] {
    test rax, rax    ; check sign
    jge .done        ; keep if non-negative
    neg rax          ; flip sign when negative
.done:
}
;
pure

#bitnot [* | bool:flag] -> [* | bool:flag]
# Flips a flag: 0 becomes 1, 1 becomes 0 (xor 1).
:asm bitnot [* | bool:flag:rax] -> [* | bool:flag:rax] {
    xor rax, 1       ; flip lowest bit
}
;
pure

#band [*, x1 | x2] -> [* | x3]
# Bitwise and.
:asm band {
    mov rax, [r12]         ; get top
    add r12, 8             ; pop
    and qword [r12], rax   ; bitwise and
}
;
pure

#bor [*, x1 | x2] -> [* | x3]
# Bitwise or.
:asm bor {
    mov rax, [r12]         ; get top
    add r12, 8             ; pop
    or qword [r12], rax    ; bitwise or
}
;
pure

#bxor [*, x1 | x2] -> [* | x3]
# Bitwise exclusive or.
:asm bxor {
    mov rax, [r12]         ; get top
    add r12, 8             ; pop
    xor qword [r12], rax   ; bitwise xor
}
;
pure

#bnot [* | x] -> [* | y]
# Bitwise complement.
:asm bnot {
    not qword [r12]        ; bitwise not
}
;
pure

#shl [*, x1 | x2] -> [* | x3]
# x1 shifted left by x2 bits.  Only the count's low 6 bits are used, as by
# the CPU's shl: `1 64 shl` is 1 and `1 65 shl` is 2 (constant folding agrees).
:asm shl {
    mov rcx, [r12]         ; shift count
    add r12, 8             ; pop
    shl qword [r12], cl    ; logical left shift
}
;
pure

#sal [*, x1 | x2] -> [* | x3]
# The same as shl.
:asm sal {
    mov rcx, [r12]         ; shift count
    add r12, 8             ; pop
    sal qword [r12], cl    ; arithmetic left shift (same as shl)
}
;
pure

#shr [*, x1 | x2] -> [* | x3]
# x1 shifted right by x2 bits, zeros shifted in (x1 as unsigned); the count
# is taken mod 64, as for shl.
:asm shr {
    mov rcx, [r12]         ; shift count
    add r12, 8             ; pop
    shr qword [r12], cl    ; logical right shift
}
;
pure

#sar [*, x1 | x2] -> [* | x3]
# x1 shifted right by x2 bits, copies of the sign bit shifted in; the count
# is taken mod 64, as for shl.
:asm sar {
    mov rcx, [r12]         ; shift count
    add r12, 8             ; pop
    sar qword [r12], cl    ; arithmetic right shift
}
;
pure

#rol [*, x1 | x2] -> [* | x3]
# x1 rotated left by x2 bits (mod 64): the bits shifted out at the top come
# back in at the bottom.
# 0xf000000000000001 4 rol is 0x1f.
:asm rol [*, x1:int:rax | x2:int:rcx] -> [* | x3:int:rax] {
    rol rax, cl
}
;
pure

#ror [*, x1 | x2] -> [* | x3]
# x1 rotated right by x2 bits (mod 64): the bits shifted out at the bottom
# come back in at the top.
# 0x1f 4 ror is 0xf000000000000001.
:asm ror [*, x1:int:rax | x2:int:rcx] -> [* | x3:int:rax] {
    ror rax, cl
}
;
pure

#inc [* | x] -> [* | x+1]
# x + 1.
:asm inc {
    inc qword [r12]
}
;
pure

#dec [* | x] -> [* | x-1]
# x - 1.
:asm dec {
    dec qword [r12]
}
;
pure

#min [*, x1 | x2] -> [* | x3]
# The smaller of x1 and x2 (signed).
:asm min [*, x1:rbx | x2:rax] -> [* | x3:rbx] {
    cmp rbx, rax
    cmovg rbx, rax         ; if x1 > x2, pick x2
}
;
pure

#max [*, x1 | x2] -> [* | x3]
# The larger of x1 and x2 (signed).
:asm max [*, x1:rbx | x2:rax] -> [* | x3:rbx] {
    cmp rbx, rax
    cmovl rbx, rax         ; if x1 < x2, pick x2
}
;
pure

# Unsigned arithmetic: the cells read as 0 .. 2^64-1 (-1 is the largest).
# The compiler folds u< u> u<= u>= u/ u% umin umax on constants.

#u< [*, x1 | x2] -> [* | flag:flag]
# 1 if x1 < x2 as unsigned numbers, else 0.
:asm u< [*, x1:rbx | x2:rax] -> [* | flag:flag:rbx] {
    cmp rbx, rax           ; compare
    mov rbx, 0
    setb bl                ; set if below
}
;
pure

#u> [*, x1 | x2] -> [* | flag:flag]
# 1 if x1 > x2 as unsigned numbers, else 0.
:asm u> [*, x1:rbx | x2:rax] -> [* | flag:flag:rbx] {
    cmp rbx, rax           ; compare
    mov rbx, 0
    seta bl                ; set if above
}
;
pure

#u<= [*, x1 | x2] -> [* | flag:flag]
# 1 if x1 <= x2 as unsigned numbers, else 0.
:asm u<= [*, x1:rbx | x2:rax] -> [* | flag:flag:rbx] {
    cmp rbx, rax           ; compare
    mov rbx, 0
    setbe bl               ; set if below or equal
}
;
pure

#u>= [*, x1 | x2] -> [* | flag:flag]
# 1 if x1 >= x2 as unsigned numbers, else 0.
:asm u>= [*, x1:rbx | x2:rax] -> [* | flag:flag:rbx] {
    cmp rbx, rax           ; compare
    mov rbx, 0
    setae bl               ; set if above or equal
}
;
pure

#u/ [*, x1 | x2] -> [* | x3]
# x1 / x2 as unsigned numbers; dividing by 0 traps (SIGFPE).
:asm u/ [*, dividend:rax | divisor:rbx] -> [* | x3:rax] {
    xor edx, edx           ; zero-extend
    div rbx                ; divide
}
;
pure

#u% [*, x1 | x2] -> [* | x3]
# The remainder of x1 / x2 as unsigned numbers; by 0 it traps (SIGFPE).
:asm u% [*, dividend:rax | divisor:rbx] -> [* | x3:rdx] {
    xor edx, edx           ; zero-extend
    div rbx                ; divide
}
;
pure

#u/mod [*, x1 | x2] -> [*, rem:int | quot:int]
# The remainder and the quotient of x1 / x2 as unsigned numbers.
:asm u/mod [*, a:rax | b:rcx] -> [*, r:int:rdx | q:int:rax] {
    xor edx, edx           ; zero-extend
    div rcx                ; divide
}
;
pure

#um* [*, x1 | x2] -> [*, lo:int | hi:int]
# The full 128-bit product: the low cell, then the high cell on top.
:asm um* [*, a:rcx | b:rax] -> [*, low:int:rax | high:int:rdx] { mul rcx }
;
pure

#umin [*, x1 | x2] -> [* | x3]
# The smaller of x1 and x2 as unsigned numbers.
:asm umin [*, x1:rbx | x2:rax] -> [* | x3:rbx] {
    cmp rbx, rax
    cmova rbx, rax         ; if x1 > x2 (unsigned), pick x2
}
;
pure

#umax [*, x1 | x2] -> [* | x3]
# The larger of x1 and x2 as unsigned numbers.
:asm umax [*, x1:rbx | x2:rax] -> [* | x3:rbx] {
    cmp rbx, rax
    cmovb rbx, rax         ; if x1 < x2 (unsigned), pick x2
}
;
pure

#clamp [*, x:int, lo:int | hi:int] -> [* | y:int]
# x limited to lo..hi (lo when x < lo, hi when x > hi; hi wins if lo > hi).
:asm clamp {
    mov rax, [r12]         ; hi
    mov rbx, [r12 + 8]     ; lo
    mov rcx, [r12 + 16]    ; x
    cmp rcx, rbx
    cmovl rcx, rbx         ; if x < lo -> lo
    cmp rcx, rax
    cmovg rcx, rax         ; if x > hi -> hi
    mov [r12 + 16], rcx
    add r12, 16            ; drop lo, hi
}
;
pure

#time [*] -> [* | t:int]
# Seconds since the Unix epoch.
word time
    # (CLOCK_REALTIME; the word that
    # reads it is at the end of this
    # file)
    0 clock_read drop
end

#rand [*] -> [* | n:int]
# A pseudo-random number in 0..32767 (a linear congruential generator seeded from the time,
# or by srand).
:asm rand [*] -> [* | n:int:rax] {
    lea r8, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls3
    mov r8, [gs:8]
.tls3:
    add r8, 8             ; its state: the thread block's second cell
    mov rax, [r8]         ; state
    test rax, rax
    jne .seeded
    ; seed with time()
    mov rax, 201           ; syscall: time
    xor rdi, rdi
    syscall
    mov [r8], rax
.seeded:
    mov rax, [r8]
    mov rcx, 1103515245
    imul rax, rcx
    add rax, 12345
    mov [r8], rax
    shr rax, 16
    and rax, 0x7fff
}
;

#srand [* | seed:int] -> [*]
# Sets rand's state: the same seed gives the same numbers (0: the next rand seeds it from the time).
word srand tls 8 + swap ! end

# Reverses the order of the N cells below N.
#nrot [*, x1 ... xN-1, xN | N] -> [*, xN, xN-1 ... x2 | x1]
word nrot
    dup 1 + 1 swap for
        dup pick swap 2 +
    end
    1 - 2 / pick
    dup for
        swap >r rswap
    end
    1 + for
        nip
    end
    for
        rswap r>
    end
end

# _effect-count [* | what] -> [* | n]
# The next token as a cell count for stack-effect and rstack-effect: an integer, else an error
# at the token.
word _effect-count
    ct-parser-eof? if " needs a number" string-append ct-parser-error end
    ct-parser-consume token-lexeme try-string>int not if
        drop " needs a number" string-append ct-parser-error
    end
    nip
end
compile-only

# stack-effect NAME INPUTS OUTPUTS
# Declares a definition's stack effect in cells, for code that has no effect
# comment (definitions generated by macros and DSLs such as fn).  The stack
# checker then verifies calls to it and that its body leaves OUTPUTS cells.
#stack-effect [*] -> [*]
word stack-effect
    ct-parser-consume token-lexeme
    "stack-effect" _effect-count
    "stack-effect" _effect-count
    ct-definition-set-effect drop
end
immediate
compile-only

# rstack-effect NAME INPUTS OUTPUTS
# Declares a definition's return stack effect in cells, as an `R:` comment
# does (the cells of its caller's return stack it reads or takes, those it
# leaves in their place), for generated code that has no comment.
# --check-rstack checks the word against it.
#rstack-effect [*] -> [*]
word rstack-effect
    ct-parser-consume token-lexeme
    "rstack-effect" _effect-count
    "rstack-effect" _effect-count
    ct-definition-set-rstack-effect drop
end
immediate
compile-only

#_fail_code [* | err] -> [* | err]
# What fail-ret returns: an error number (ENOENT) negated, a negative one as it is, and
# for 0, which is none, EINVAL's.
inline word _fail_code dup 0 > if neg end dup 0 == if drop -22 end end

# After fail-ret's `?ret`, which always returns.
#_fail-ret [*] -> [*]
:asm _fail-ret [*] -> [*] { ud2 } ;
noreturn

# `ENOENT fail-ret`, [* | err] -> [*], leaves the word with the error -ENOENT: a `?ret` that
# always returns, so the scopes left fail (on_failure.sl's `defer on-failure` runs), and
# the stack check knows that no code follows.  `res fail-ret` returns a negative res as
# it is.  As at a `?ret`, the stack holds what the word returns, the error on top.
#fail-ret [*] -> [*]
word fail-ret
    # (without `let`: core.sl under a name has none)
    ct-parser-current list-new
    over "_fail_code" token-with-lexeme list-append
    over "?ret" token-with-lexeme list-append
    swap "_fail-ret" token-with-lexeme list-append
    ct-parser-inject
end
immediate
compile-only

# The chain of scopes with defers (thread block cell 24; except.sl's throw
# runs it): a linked scope's frame (rbp) has the scope before it at
# rbp - 8, the code running its defers at rbp - 16.

#_dfr_link [* | code:ptr] -> [*]
# A scope with defers (its frame rbp's, see above) put on the thread's
# chain with the code that runs them on a throw ([* | frame] -> [*]).  (Returns twice for the
# compiler's -O3: a word calling it keeps its frames in memory.  l2s writes
# both out in a definition, where they are the log's ops.)
:asm _dfr_link [* | code:ptr:rax] -> [*] {
    mov [rbp - 16], rax
    lea rcx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rcx, [gs:8]
.tls1:
    mov rax, [rcx + 24]
    mov [rbp - 8], rax
    mov [rcx + 24], rbp
}
;
returns-twice

#_dfr_head! [* | scope:ptr] -> [*]
# The thread's chain of defers' scopes set (a scope left: the one before
# it).
:asm _dfr_head! [* | scope:ptr:rax] -> [*] {
    lea rcx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rcx, [gs:8]
.tls1:
    mov [rcx + 24], rax
}
;

#clock_read [* | clock:int] -> [*, seconds:int | nanoseconds:int]
# The time of a clock: 0 the real time (since 1970), 1 the monotonic one, or
# another of clock_gettime(2)'s (2 this process' CPU time, 3 this thread's).
# A negative errno and 0 for one there is not.
#
# The kernel puts a clock_gettime that needs no system call into every
# program's memory (the vDSO, a small ELF file whose address is in the
# auxiliary vector, after the environment).  The first call looks for it:
# the cell at 49456 of the main thread's block (all threads') is then its
# address, or 1 when there is none (compile-time code; a program whose
# start kept no argv): then it is the system call.  For a clock it does not
# serve itself the vDSO makes the call.
:asm clock_read [* | clock:int:rdi] -> [*, seconds:int:rax | nanoseconds:int:rcx] {
    extern sys_argc
    extern sys_argv
    push rbp
    mov rbp, rsp
    sub rsp, 32
    and rsp, -16                ; (C code: an aligned stack)
.read:
    mov rsi, rsp
    mov r11, [rel __tls_main + 49456]
    cmp r11, 1
    jb .find
    je .system
    call r11
    jmp .done
.system:
    mov eax, 228                ; clock_gettime
    syscall
.done:
    xor ecx, ecx
    cdqe
    test rax, rax
    js .out
    mov rax, [rsp]
    mov rcx, [rsp + 8]
.out:
    mov rsp, rbp
    pop rbp
    jmp .end
.find:
    mov r10d, 1
    mov rax, [rel sys_argv]
    test rax, rax
    jz .found
    mov rcx, [rel sys_argc]
    lea rax, [rax + rcx*8 + 8]
.env:
    add rax, 8
    cmp qword [rax - 8], 0
    jne .env
.gap:                           ; (more zeros where unsetenv took some out)
    cmp qword [rax], 0
    jne .aux
    add rax, 8
    jmp .gap
.aux:
    mov rcx, [rax]
    cmp rcx, 33                 ; AT_SYSINFO_EHDR
    je .image
    add rax, 16
    test rcx, rcx
    jnz .aux
    jmp .found
.image:
    mov rsi, [rax + 8]
    cmp dword [rsi], 0x464c457f
    jne .found
    movzx ecx, word [rsi + 56]  ; its program headers
    mov rdx, [rsi + 32]
    add rdx, rsi
    xor r8d, r8d                ; where it is, less where it says
    xor r9d, r9d                ; its dynamic section
.part:
    dec ecx
    js .parts
    cmp dword [rdx], 1          ; PT_LOAD
    jne .dynamic
    mov r8, rsi
    add r8, [rdx + 8]
    sub r8, [rdx + 16]
.dynamic:
    cmp dword [rdx], 2          ; PT_DYNAMIC
    jne .next
    mov r9, [rdx + 8]
    add r9, rsi
.next:
    add rdx, 56
    jmp .part
.parts:
    test r9, r9
    jz .found
    xor eax, eax                ; its symbols' names
    xor edx, edx                ; its symbols (up to the names)
.entry:
    mov rcx, [r9]
    cmp rcx, 5                  ; DT_STRTAB
    cmove rax, [r9 + 8]
    cmp rcx, 6                  ; DT_SYMTAB
    cmove rdx, [r9 + 8]
    add r9, 16
    test rcx, rcx
    jnz .entry
    test rax, rax
    jz .found
    test rdx, rdx
    jz .found
    add rax, r8
    add rdx, r8
.symbol:
    cmp rdx, rax
    jae .found
    mov ecx, [rdx]
    add rcx, rax
    mov r9, 0x635f6f7364765f5f  ; __vdso_clock_gettime
    cmp [rcx], r9
    jne .other
    mov r9, 0x7465675f6b636f6c
    cmp [rcx + 8], r9
    jne .other
    cmp dword [rcx + 16], 0x656d6974
    jne .other
    cmp byte [rcx + 20], 0
    jne .other
    mov r9, [rdx + 8]
    test r9, r9
    jz .other
    lea r10, [r9 + r8]
    jmp .found
.other:
    add rdx, 24
    jmp .symbol
.found:
    mov [rel __tls_main + 49456], r10
    jmp .read
.end:
}
;
