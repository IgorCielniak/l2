import stdlib.sl

# A word ends where it jumps (`jmp` is a tail jump at every optimization
# level), and an :asm body's `ret` in the middle leaves the word (such a
# body is not inlined, where it would run on).

word target "in target" puts end
word leave &target jmp "after jmp" puts end

:asm seven {
    mov qword [r12], 7
    ret
    mov qword [r12], 9
} ;

word main
    leave
    0 seven puti cr
    0
end
