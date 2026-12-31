import stdlib.sl
import core/mem.sl

# :asm put in place read as code on registers in the SSA form (-O3): its
# argument cells loaded first, code that leaves the stacks alone, its
# result cells written last (from a register, or an argument's not
# changed); the arguments go into those registers, the results are the
# arguments or the register.  Bodies not of that shape stay as they were.

# results: an argument moved to another cell, and a register
[*, a:any, b:any | c:any] -> [*, any | y:any]
:asm mix {
    mov rcx, [r12]
    mov rdx, [r12 + 8]
    mov rsi, [r12 + 16]
    mov [r12 + 16], rdx
    add r12, 8
    imul rcx, rdx
    sub rcx, rsi
    mov [r12], rcx
}
;

# a new cell above its argument
[* | a] -> [*, a | f:any]
:asm lt3 {
    mov rax, [r12]
    cmp rax, 3
    setl al
    movzx eax, al
    sub r12, 8
    mov [r12], rax
}
;

# no results
[*, a:any | b:any] -> [*]
:asm gone {
    mov rax, [r12]
    mov rcx, [r12 + 8]
    add r12, 16
    xor rax, rcx
}
;

# a load after code (not of the shape): as it was
[* | a:any] -> [* | b:any]
:asm late {
    mov rcx, 5
    mov rax, [r12]
    add rax, rcx
    mov [r12], rax
}
;

# code after its result written (not of the shape): as it was
[* | a:any] -> [* | b:any]
:asm after {
    mov rax, [r12]
    add rax, 1
    mov [r12], rax
    mov rax, 0
}
;

# rbx changed (a register a word keeps): as it was
[* | a:any] -> [* | b:any]
:asm keeps {
    mov rax, [r12]
    mov rbx, rax
    add rbx, rbx
    mov [r12], rbx
}
;

[*, a:int, b:int | c:int] -> [* | v:any]
word use
    mix lt3 + swap late after keeps + 2 3 gone
end noinline

[*, dst:ptr | n:int] -> [* | dst:ptr]
word copy
    over "abcdefgh" drop rot memcpy 2drop
end noinline

word main
    2 3 4 use puti cr
    7 2 1 mix puti 32 putc puti cr
    1 lt3 puti 32 putc puti 32 putc 9 lt3 puti 32 putc puti cr
    16 alloc dup 5 copy dup 5 puts
    dup 8 0 memset_bytes dup 3 + u8@ puti 32 putc dup 9 + u8@ puti cr
    16 free
    72 putc 105 putc cr
    0
end
