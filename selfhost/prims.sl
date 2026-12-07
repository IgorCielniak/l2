# The primitives of l2s and of the programs it compiles, as :asm words:
# l2s has no standard library.  They are the stdlib's words of the same
# names (the same stack effects and results), so l2c compiles a program
# that imports this file as l2s does.

# ---- Stack -----------------------------------------------------------------

:asm dup {
    mov rax, [r12]
    sub r12, 8
    mov [r12], rax
} ;

:asm drop {
    add r12, 8
} ;

:asm swap {
    mov rax, [r12]
    mov rbx, [r12 + 8]
    mov [r12], rbx
    mov [r12 + 8], rax
} ;

:asm over {
    mov rax, [r12 + 8]
    sub r12, 8
    mov [r12], rax
} ;

:asm pick {
    mov rcx, [r12]
    mov rax, [r12 + rcx * 8 + 8]
    mov [r12], rax
} ;

# a b c -- b c a
:asm rot {
    mov rax, [r12]
    mov rbx, [r12 + 8]
    mov rcx, [r12 + 16]
    mov [r12], rcx
    mov [r12 + 8], rax
    mov [r12 + 16], rbx
} ;

:asm nip {
    mov rax, [r12]
    add r12, 8
    mov [r12], rax
} ;

:asm 2drop {
    add r12, 16
} ;

# ---- Arithmetic --------------------------------------------------------------

:asm + {
    mov rax, [r12]
    add r12, 8
    add [r12], rax
} ;

:asm - {
    mov rax, [r12]
    add r12, 8
    sub [r12], rax
} ;

:asm * {
    mov rax, [r12]
    add r12, 8
    imul rax, [r12]
    mov [r12], rax
} ;

:asm / {
    mov rbx, [r12]
    add r12, 8
    mov rax, [r12]
    cqo
    idiv rbx
    mov [r12], rax
} ;

:asm % {
    mov rbx, [r12]
    add r12, 8
    mov rax, [r12]
    cqo
    idiv rbx
    mov [r12], rdx
} ;

:asm band {
    mov rax, [r12]
    add r12, 8
    and [r12], rax
} ;

:asm bor {
    mov rax, [r12]
    add r12, 8
    or [r12], rax
} ;
:asm bxor {
    mov rax, [r12]
    add r12, 8
    xor [r12], rax
} ;

# x n -- x shifted left (right) by n bits
:asm shl {
    mov rcx, [r12]
    add r12, 8
    shl qword [r12], cl
} ;

:asm shr {
    mov rcx, [r12]
    add r12, 8
    shr qword [r12], cl
} ;

# ---- Comparison and logic ------------------------------------------------------

:asm == {
    mov rax, [r12]
    add r12, 8
    cmp [r12], rax
    sete al
    movzx eax, al
    mov [r12], rax
} ;

:asm != {
    mov rax, [r12]
    add r12, 8
    cmp [r12], rax
    setne al
    movzx eax, al
    mov [r12], rax
} ;

:asm < {
    mov rax, [r12]
    add r12, 8
    cmp [r12], rax
    setl al
    movzx eax, al
    mov [r12], rax
} ;

:asm > {
    mov rax, [r12]
    add r12, 8
    cmp [r12], rax
    setg al
    movzx eax, al
    mov [r12], rax
} ;

:asm <= {
    mov rax, [r12]
    add r12, 8
    cmp [r12], rax
    setle al
    movzx eax, al
    mov [r12], rax
} ;

:asm >= {
    mov rax, [r12]
    add r12, 8
    cmp [r12], rax
    setge al
    movzx eax, al
    mov [r12], rax
} ;

# Flags: any nonzero cell is true; the results are 0 or 1.
:asm not {
    mov rax, [r12]
    test rax, rax
    setz al
    movzx eax, al
    mov [r12], rax
} ;

:asm and {
    mov rax, [r12]
    add r12, 8
    mov rbx, [r12]
    test rax, rax
    setnz al
    test rbx, rbx
    setnz bl
    and al, bl
    movzx eax, al
    mov [r12], rax
} ;

:asm or {
    mov rax, [r12]
    add r12, 8
    or rax, [r12]
    setnz al
    movzx eax, al
    mov [r12], rax
} ;

# ---- Memory --------------------------------------------------------------------

# addr -- value
:asm @ {
    mov rax, [r12]
    mov rax, [rax]
    mov [r12], rax
} ;

# addr value --
:asm ! {
    mov rax, [r12]
    mov rbx, [r12 + 8]
    add r12, 16
    mov [rbx], rax
} ;

:asm c@ {
    mov rax, [r12]
    movzx eax, byte [rax]
    mov [r12], rax
} ;

:asm c! {
    mov rax, [r12]
    mov rbx, [r12 + 8]
    add r12, 16
    mov [rbx], al
} ;

# a1 a2 n -- flag: the n bytes at a1 and a2 are the same
:asm mem= {
    mov rcx, [r12]
    mov rdi, [r12 + 8]
    mov rsi, [r12 + 16]
    add r12, 16
    xor eax, eax
    repe cmpsb
    sete al
    mov [r12], rax
} ;

# a -- n: the length of the NUL-terminated string at a
:asm strlen {
    mov rdi, [r12]
    xor eax, eax
    mov rcx, -1
    repne scasb
    not rcx
    dec rcx
    mov [r12], rcx
} ;

# ---- Return stack and calls ------------------------------------------------------

:asm >r {
    mov rax, [r12]
    add r12, 8
    sub r13, 8
    mov [r13], rax
} ;

:asm r> {
    mov rax, [r13]
    add r13, 8
    sub r12, 8
    mov [r12], rax
} ;

:asm r@ {
    mov rax, [r13]
    sub r12, 8
    mov [r12], rax
} ;

:asm rdrop {
    add r13, 8
} ;

# ... addr -- ...: call the word at addr (from &NAME)
:asm call {
    mov rax, [r12]
    add r12, 8
    call rax
} ;

# ---- System ------------------------------------------------------------------------

:asm argc {
    mov rax, [rel sys_argc]
    sub r12, 8
    mov [r12], rax
} ;

:asm argv {
    mov rax, [rel sys_argv]
    sub r12, 8
    mov [r12], rax
} ;

# fd buf n -- result
:asm sys-read {
    mov rdx, [r12]
    mov rsi, [r12 + 8]
    mov rdi, [r12 + 16]
    add r12, 16
    xor eax, eax
    syscall
    mov [r12], rax
} ;

:asm sys-write {
    mov rdx, [r12]
    mov rsi, [r12 + 8]
    mov rdi, [r12 + 16]
    add r12, 16
    mov eax, 1
    syscall
    mov [r12], rax
} ;

# path flags mode -- fd (path NUL-terminated)
:asm sys-open {
    mov rdx, [r12]
    mov rsi, [r12 + 8]
    mov rdi, [r12 + 16]
    add r12, 16
    mov eax, 2
    syscall
    mov [r12], rax
} ;

# fd -- result
:asm sys-close {
    mov rdi, [r12]
    mov eax, 3
    syscall
    mov [r12], rax
} ;

# fd buf -- result: the file's stat structure into buf (144 bytes)
:asm sys-fstat {
    mov rsi, [r12]
    mov rdi, [r12 + 8]
    add r12, 8
    mov eax, 5
    syscall
    mov [r12], rax
} ;

# a b -- the smaller
:asm min {
    mov rax, [r12]
    add r12, 8
    mov rbx, [r12]
    cmp rbx, rax
    cmovg rbx, rax
    mov [r12], rbx
} ;

# a b -- the larger
:asm max {
    mov rax, [r12]
    add r12, 8
    mov rbx, [r12]
    cmp rbx, rax
    cmovl rbx, rax
    mov [r12], rbx
} ;

# addr len prot flags fd offset -- result
:asm sys-mmap {
    mov r9, [r12]
    mov r8, [r12 + 8]
    mov r10, [r12 + 16]
    mov rdx, [r12 + 24]
    mov rsi, [r12 + 32]
    mov rdi, [r12 + 40]
    add r12, 40
    mov eax, 9
    syscall
    mov [r12], rax
} ;

# code --
:asm exit {
    mov rdi, [r12]
    mov eax, 60
    syscall
} ;

# code sp rp -- sp': the machine code at code run with sp as its data stack
# (r12) and rp as its return stack (r13); the data stack it leaves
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

# A fault's handler (SIGSEGV, SIGBUS): l2s's word whose address is at
# 0x20000568 runs, on the signal's stack (it does not return)
:asm fault-entry {
    and rsp, -16
    mov rax, [0x20000568]
    call rax
} ;
