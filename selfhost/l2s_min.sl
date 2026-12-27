# l2s_min: the smallest compiler of a subset of L2 written in that subset; it
# compiles itself.  It reads a program on stdin and writes NASM x86-64
# assembly on stdout:
#
#     l2s_min < prog.sl > prog.asm
#     nasm -f elf64 prog.asm -o prog.o && ld prog.o -o prog
#
# The subset: `word NAME ... end`, `:asm NAME { ... } ;` (the body copied
# as it is), `if ... else ... end`, `while ... do ... end`, decimal
# integers, string literals without escapes (their address, then their
# length), `#` comments, and effects above the words, which it does not check.
# There is no standard library: a program defines its primitives as :asm
# words, as this one does below. A word calls the words defined before it, and
# itself. `main` runs first; the value it leaves on the stack, if any, is the
# exit code. The compiled code keeps the data stack in r12, as l2s's does;
# each word is a label w<N> (N: its number in the order defined) that is
# called.

# ---- Primitives ----------------------------------------------------------

[* | any] -> [*, any | any]
:asm dup {
    mov rax, [r12]
    sub r12, 8
    mov [r12], rax
} ;

[* | any] -> [*]
:asm drop {
    add r12, 8
} ;

[*, any | any] -> [*, any | any]
:asm swap {
    mov rax, [r12]
    mov rbx, [r12 + 8]
    mov [r12], rbx
    mov [r12 + 8], rax
} ;

[*, any | any] -> [*, any, any | any]
:asm over {
    mov rax, [r12 + 8]
    sub r12, 8
    mov [r12], rax
} ;

[*, a, b | c] -> [*, b, c | a]
:asm rot {
    mov rax, [r12]
    mov rbx, [r12 + 8]
    mov rcx, [r12 + 16]
    mov [r12], rcx
    mov [r12 + 8], rax
    mov [r12 + 16], rbx
} ;

[*, any | any] -> [* | any]
:asm + {
    mov rax, [r12]
    add r12, 8
    add [r12], rax
} ;

[*, any | any] -> [* | any]
:asm - {
    mov rax, [r12]
    add r12, 8
    sub [r12], rax
} ;

[*, any | any] -> [* | any]
:asm * {
    mov rax, [r12]
    add r12, 8
    imul rax, [r12]
    mov [r12], rax
} ;

[*, any | any] -> [* | any]
:asm / {
    mov rbx, [r12]
    add r12, 8
    mov rax, [r12]
    cqo
    idiv rbx
    mov [r12], rax
} ;

[*, any | any] -> [* | any]
:asm % {
    mov rbx, [r12]
    add r12, 8
    mov rax, [r12]
    cqo
    idiv rbx
    mov [r12], rdx
} ;

[*, any | any] -> [* | any]
:asm == {
    mov rax, [r12]
    add r12, 8
    cmp [r12], rax
    sete al
    movzx eax, al
    mov [r12], rax
} ;

[*, any | any] -> [* | any]
:asm < {
    mov rax, [r12]
    add r12, 8
    cmp [r12], rax
    setl al
    movzx eax, al
    mov [r12], rax
} ;

[*, any | any] -> [* | any]
:asm > {
    mov rax, [r12]
    add r12, 8
    cmp [r12], rax
    setg al
    movzx eax, al
    mov [r12], rax
} ;

[* | addr:ptr] -> [* | value:any]
:asm @ {
    mov rax, [r12]
    mov rax, [rax]
    mov [r12], rax
} ;

[*, addr:ptr | value:any] -> [*]
:asm ! {
    mov rax, [r12]
    mov rbx, [r12 + 8]
    add r12, 16
    mov [rbx], rax
} ;

[* | any] -> [* | int]
:asm u8@ {
    mov rax, [r12]
    movzx eax, byte [rax]
    mov [r12], rax
} ;

[*, any | any] -> [*]
:asm u8! {
    mov rax, [r12]
    mov rbx, [r12 + 8]
    add r12, 16
    mov [rbx], al
} ;

# The n bytes at a1 and a2 are the same.
[*, a1:ptr, a2:ptr | n:int] -> [* | bool]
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

# The compiler's memory: 64 MiB at a fixed address (its variables, the
# words' names, the input and the output).
[*] -> [*]
:asm heap-init {
    mov rax, 9
    mov rdi, 536870912
    mov rsi, 67108864
    mov rdx, 3
    mov r10, 1048610
    mov r8, -1
    xor r9, r9
    syscall
} ;

# Up to 1 MiB of stdin read into buf.
[* | buf:ptr] -> [* | n:int]
:asm sys-read {
    mov rsi, [r12]
    xor eax, eax
    xor edi, edi
    mov rdx, 1048576
    syscall
    mov [r12], rax
} ;

[*, addr:ptr, len:int | fd:int] -> [* | n:int]
:asm sys-write {
    mov rdi, [r12]
    mov rdx, [r12 + 8]
    mov rsi, [r12 + 16]
    add r12, 16
    mov eax, 1
    syscall
    mov [r12], rax
} ;

[* | code:int] -> [* | code:int]
:asm bye {
    mov rdi, [r12]
    mov eax, 60
    syscall
} ;

# ---- Memory ----------------------------------------------------------------

[*] -> [* | addr:ptr]
:asm base {
    sub r12, 8
    mov qword [r12], 536870912
} ;

[*] -> [* | ptr]
word cur base end
[*] -> [* | any]
word in-end base 8 + end
[*] -> [* | any]
word out-n base 16 + end
[*] -> [* | any]
word tok base 24 + end
[*] -> [* | any]
word tok-len base 32 + end
[*] -> [* | any]
word labels base 40 + end
[*] -> [* | any]
word nwords base 48 + end
[*] -> [* | any]
word scratch base 56 + end
[*] -> [* | any]
word dict base 4096 + end
[*] -> [* | any]
word inbuf base 16777216 + end
[*] -> [* | any]
word outbuf base 33554432 + end

# ---- Output ----------------------------------------------------------------

[* | int] -> [*]
word emit
    outbuf out-n @ + swap u8!
    out-n out-n @ 1 + !
end

[*, ptr | int] -> [*]
word put
    while dup 0 > do
        over u8@ emit
        1 - swap 1 + swap
    end
    drop drop
end

[*] -> [*]
word nl 10 emit end

[*, ptr | int] -> [*]
word line put nl end

[* | n:int] -> [*]
word num
    dup 9 > if
        dup 10 / num
    end
    10 % 48 + emit
end

[*] -> [*]
word flush
    outbuf out-n @
    while dup 0 > do
        over over 1 sys-write
        dup 1 < if
            1 bye drop
        end
        swap over - rot rot + swap
    end
    drop drop
end

[*, ptr | int] -> [*]
word err 2 sys-write drop end

[*] -> [*]
word err-nl scratch 10 u8! scratch 1 err end

# ---- Input -----------------------------------------------------------------

[*] -> [*]
word read-all
    cur inbuf !
    inbuf
    while dup sys-read dup 0 > do
        +
    end
    drop in-end swap !
end

[*] -> [* | any]
word more cur @ in-end @ < end

[*] -> [* | int]
word peek cur @ u8@ end

[*] -> [*]
word adv cur cur @ 1 + ! end

[*] -> [* | any]
word space?
    more if
        peek 33 <
    else
        0
    end
end

# An effect (`[* | int] -> [* | int]`, a line of its own above a word) is passed over as a
# comment is.
[*] -> [* | int]
word comment?
    more if
        peek 35 == peek 91 == +
    else
        0
    end
end

[*] -> [*]
word skip-line
    while more if peek 10 == 0 == else 0 end do
        adv
    end
end

[*] -> [*]
word skip
    while space? comment? + do
        comment? if
            skip-line
        else
            adv
        end
    end
end

# The next token: tok and tok-len (0 at the input's end).  A string
# literal is one token, its quotes included.
[*] -> [*]
word token
    skip
    tok cur @ !
    peek 34 == if
        adv
        while more if peek 34 == 0 == else 0 end do
            adv
        end
        adv
    else
        while more if peek 32 > else 0 end do
            adv
        end
    end
    tok-len cur @ tok @ - !
end

[*, a1:ptr, l1:int, a2:ptr | l2:int] -> [* | bool]
word s=
    rot over == if
        mem=
    else
        drop drop drop 0
    end
end

[*, ptr | int] -> [* | bool]
word tok= tok @ tok-len @ s= end

# ---- Words -----------------------------------------------------------------

# A word's entry: the address and length of its name.
[* | any] -> [* | any]
word entry 16 * dict + end

# The token as a new word: its number.
[*] -> [* | any]
word add-word
    nwords @ entry dup tok @ !
    8 + tok-len @ !
    nwords @
    nwords nwords @ 1 + !
end

[* | any] -> [* | bool]
word matches entry dup @ swap 8 + @ tok= end

# The number of the word the token names (the last defined), or -1.
[*] -> [* | any]
word find
    nwords @ 1 -
    while dup -1 > if dup matches 0 == else 0 end do
        1 -
    end
end

# ---- Code ------------------------------------------------------------------

[*] -> [* | any]
word new-label labels @ dup 1 + labels swap ! end

[* | int] -> [*]
word label "L" put num ":" line end

[* | int] -> [*]
word jump "    jmp L" put num nl end

# The top popped; to L<n> when it is 0.
[* | int] -> [*]
word branch
    "    mov rax, [r12]" line
    "    add r12, 8" line
    "    test rax, rax" line
    "    jz L" put num nl
end

[*] -> [*]
word push-tok
    "    sub r12, 8" line
    "    mov rax, " put tok @ tok-len @ line
    "    mov [r12], rax" line
end

[*] -> [*]
word push-string
    new-label
    "section .data" line
    "L" put dup num ": db " put
    tok @ 1 + tok-len @ 2 -
    while dup 0 > do
        over u8@ num "," put
        1 - swap 1 + swap
    end
    drop drop
    "0" line
    "section .text" line
    "    sub r12, 16" line
    "    mov rax, L" put num nl
    "    mov [r12 + 8], rax" line
    "    mov qword [r12], " put tok-len @ 2 - num nl
end

[* | int] -> [* | any]
word digit? dup 47 > swap 58 < * end

[*] -> [* | any]
word number?
    tok @ u8@ digit?
    tok @ u8@ 45 == tok-len @ 1 > * tok @ 1 + u8@ digit? * +
end

[*] -> [*]
word call-tok
    find dup -1 == if
        "l2s: unknown word: " err tok @ tok-len @ err err-nl 1 bye drop
    end
    "    call w" put num nl
end

# 0 a word's call, 1 if, 2 while, 3 a number, 4 a string
[*] -> [* | int]
word kind
    0
    "if" tok= if drop 1 end
    "while" tok= if drop 2 end
    number? if drop 3 end
    tok @ u8@ 34 == if drop 4 end
end

# Tokens compiled up to the one that ends them: 0 end, 1 else, 2 do, 3 the
# input's end.  An if or a while compiles its parts with this word again.
[*] -> [* | end:int]
word compile-body
    -1
    while dup -1 == do
        drop token
        -1
        tok-len @ 0 == if drop 3 end
        "end" tok= if drop 0 end
        "else" tok= if drop 1 end
        "do" tok= if drop 2 end
        dup -1 == if
            kind
            dup 0 == if call-tok end
            dup 1 == if
                new-label dup branch
                compile-body 1 == if
                    new-label dup jump
                    swap label
                    compile-body drop
                end
                label
            end
            dup 2 == if
                new-label dup label
                compile-body drop
                new-label dup branch
                compile-body drop
                swap jump label
            end
            dup 3 == if push-tok end
            4 == if push-string end
        end
    end
end

[*] -> [*]
word compile-word
    token add-word "w" put num ":" line
    compile-body drop
    "    ret" line
end

[*] -> [*]
word compile-asm
    token add-word "w" put num ":" line
    token
    cur @
    while more if peek 125 == 0 == else 0 end do
        adv
    end
    cur @ over - line
    adv token
    "    ret" line
end

[*] -> [*]
word compile-all
    while token tok-len @ 0 > do
        ":asm" tok= if
            compile-asm
        else
            compile-word
        end
    end
end

# The data stack and the start: main called, its value the exit code.
[*] -> [*]
word epilogue
    "section .bss" line
    "dstack: resb 8388608" line
    "dstack_top:" line
    "section .text" line
    "global _start" line
    "_start:" line
    "    mov r12, dstack_top" line
    "main" tok-len swap ! tok swap !
    call-tok
    "    xor edi, edi" line
    "    mov rax, dstack_top" line
    "    cmp r12, rax" line
    "    je done" line
    "    mov rdi, [r12]" line
    "done:" line
    "    mov eax, 60" line
    "    syscall" line
end

word main
    heap-init
    read-all
    "section .text" line
    compile-all
    epilogue
    flush
    0
end
