import stdlib.sl

# --no-dce at -O3: the places of the register entries (wr_) of words in no
# block of their own move down with the inline words' code dropped before them:
# the crash handler's table names them, and the first pick2 has its label
# written over when there is a second.

[*, a:int:rcx | b:int:rax] -> [* | r:int:rax]
:asm pick2 {
    test rcx, rcx
    jz .b
    mov rax, rcx
.b:
} ;

[*, a:int | b:int] -> [* | r:int]
word first pick2 10 * end noinline

[*, a:int:rcx | b:int:rax] -> [* | r:int:rax]
:asm pick2 {
    test rax, rax
    jz .a
    add rcx, 100
    jmp .e
.a: neg rcx
.e: mov rax, rcx
} ;

[*, a:int | b:int] -> [* | r:int]
word second pick2 1 + end noinline

word main
    0 7 first puti cr
    5 7 first puti cr
    0 7 second puti cr
    5 0 second puti cr
    0
end
