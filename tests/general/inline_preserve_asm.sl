import stdlib.sl

# `inline preserve :asm`: uses are expanded in place, and the standalone
# definition is kept, so a word pointer to it still works.
inline preserve :asm dup_top {
    mov rax, [r12]
    sub r12, 8
    mov [r12], rax
};

word main
    20 dup_top + puti cr
    5 &dup_top call + puti cr
    0
end
