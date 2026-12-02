import stdlib.sl

# Register bodies (l2c -O3) that call words on the stack: while those calls
# run, the arguments' cells are below the caller's (which stay as they
# were), and rbx and r14 are kept for the caller (the word called on the
# stack changes them).  The :asm word returns in the middle, so it is a
# call, not inlined; the words calling it are not inlined either.

#mul_on_stack [*, a | b] -> [* | c]
:asm mul_on_stack {
    mov rax, [r12]
    add r12, 8
    imul rax, [r12]
    mov [r12], rax
    mov rbx, 12345
    mov r14, 54321
    ret
    mov qword [r12], 0
} ;

#scaled_sum [*, a, b | k] -> [* | s]
word scaled_sum with a b k in a @ k @ mul_on_stack b @ k @ mul_on_stack + end end noinline

#pair [*, a | b] -> [*, x | y]
word pair 2dup mul_on_stack -rot + end noinline

#power [*, x | n] -> [* | p]
word power 1 swap for over mul_on_stack end nip end noinline

#combo [*, a | b] -> [* | c]
word combo 2dup 3 scaled_sum >r 2dup pair + r> + -rot + + end noinline

word main
    777 3 4 5 scaled_sum puti 32 putc puti cr
    777 6 7 pair puti 32 putc puti 32 putc puti cr
    777 3 4 power puti 32 putc 2 0 power puti 32 putc puti cr
    777 5 -2 combo puti 32 putc puti cr
    0
end
