import stdlib.sl

# :asm words with loops in them, called from a register entry and written in
# place, in a loop and outside of one: the assembler moves their jumps, and the
# heads of the short ones, to where a processor runs them best.

# A loop in a loop, a way out of the middle, and an end two places share.
[*, n:int:rcx | m:int:rdx] -> [* | sum:int:rax]
:asm grid {
    xor eax, eax
    test rcx, rcx
    jle .none
.row:
    mov r8, rdx
.cell:
    test r8, r8
    jz .next
    add rax, r8
    cmp rax, 1000000
    ja .far
    dec r8
    jmp .cell
.next:
    dec rcx
    jnz .row
    jmp .end
.none:
    mov rax, -1
.end:
    jmp .out
.far:
    mov rax, -2
    jmp .end
.out:
}
;

# The carry read after dec: the two are not one operation.
[* | n:int:rcx] -> [* | bits:int:rax]
:asm carries {
    xor eax, eax
.again:
    shr rcx, 1
    dec edx
    jc .one
    jmp .more
.one:
    inc eax
.more:
    test rcx, rcx
    jnz .again
}
;

[* | n:int] -> [* | sum:int]
word inside 0 swap for i in i i 3 band grid + i carries + end end

word main
    argc 1 -
    dup 3 + 4 grid puti cr
    dup grid-none puti cr
    dup 2000 + 2000 grid puti cr
    dup 255 + carries puti cr
    100 + inside puti cr
    0
end

[* | n:int] -> [* | sum:int]
word grid-none 5 grid end noinline
