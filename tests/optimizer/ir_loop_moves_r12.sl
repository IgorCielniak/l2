import stdlib.sl

# Loops whose bodies call :asm words that keep to their cells and move r12
# (the data stack in memory one cell deeper or shallower after the call):
# under -O3 the loop's head keeps its cells in registers, r12 moved back on
# the way round, the values below the call's arguments left where they are.

# two in, one out: the second plus the first, then doubled (a memory operand)
#cfold [*, a | b] -> [* | c]
:asm cfold {
    mov rax, [r12]
    add [r12 + 8], rax
    shl qword [r12 + 8], 1
    add r12, 8
} ;

# one in, two out: the low byte under the rest
#csplit [* | a] -> [*, lo | hi]
:asm csplit {
    mov rax, [r12]
    movzx rcx, al
    mov [r12], rcx
    sar rax, 8
    sub r12, 8
    mov [r12], rax
} ;

# two in, two out, called (labels): the larger first, a flag of a swap
#corder [*, a | b] -> [*, hi | swapped]
:asm corder {
    mov rax, [r12 + 8]
    mov rcx, [r12]
    cmp rax, rcx
    jge .keep
    mov [r12 + 8], rcx
    mov qword [r12], 1
    ret
.keep:
    mov qword [r12], 0
} ;

# a total and a count kept below the calls each round
#fold_loop [*, x | n] -> [*, t | c]
word fold_loop
    0 swap for
        swap r@ 3 * cfold 1 + swap 1 +
    end
end noinline

#split_loop [* | x] -> [* | s]
word split_loop
    0 swap
    while dup 0 != do
        csplit -rot + swap
    end
    drop
end noinline

#order_loop [*, a | n] -> [*, m | k]
word order_loop
    0 rot rot for
        r@ 7 * 13 % corder rot + swap
    end
    swap
end noinline

# a value read from the cell under the loop's own on each round
#under [*, k, x | n] -> [*, k | v]
word under
    for 2 pick cfold r@ + end
end noinline

word main
    5 4 fold_loop puti 32 putc puti cr
    0 3 fold_loop puti 32 putc puti cr
    66051 split_loop puti 32 putc 0 split_loop puti 32 putc 4294967295 split_loop puti cr
    -1 9 order_loop puti 32 putc puti cr
    100 1 order_loop puti 32 putc puti cr
    3 1 5 under puti 32 putc puti cr
    0
end
