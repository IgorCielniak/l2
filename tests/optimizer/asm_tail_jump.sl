import stdlib.sl

# An :asm word that leaves by a jump to a word (a tail jump, or a
# conditional one) is called, not copied into its callers: a copy would
# jump away from the caller, and the word jumped to return past it.
word plus1 1 + end

#via-jmp [* | x] -> [* | x+1]
:asm via-jmp {
    jmp w_plus1
} ;

#zero-to-one [* | x] -> [* | y]
:asm zero-to-one {
    cmp qword [r12], 0
    jz w_plus1
} ;

word main
    5 via-jmp puti cr
    0 zero-to-one puti cr
    7 zero-to-one puti cr
    "after" puts
    0
end
