import stdlib.sl

# :asm words with labels are called, not put in place; in the SSA form
# (-O3) a caller keeps its values in the registers such a body does not
# name (its local labels, jumps to them, ret, push and pop read): a loop
# in the body, push/pop of a register the caller uses, a ret before the
# end, a jump to a label not its own (every register taken as changed).

#count_bits [* | x] -> [* | n]
:asm count_bits {
    mov rax, [r12]
    xor rcx, rcx
.again:
    test rax, rax
    je .done
    mov rdx, rax
    and rdx, 1
    add rcx, rdx
    shr rax, 1
    jmp .again
.done:
    mov [r12], rcx
} ;

#clamp_pos [* | x] -> [* | y]
:asm clamp_pos {
    push rbx
    mov rbx, [r12]
    test rbx, rbx
    jns .keep
    xor rbx, rbx
    mov [r12], rbx
    pop rbx
    ret
.keep:
    pop rbx
} ;

#far_zero [* | x] -> [* | y]
:asm far_zero {
    mov rbx, 55
    mov r14, 66
    mov rsi, 77
    mov rdi, 88
    mov r8, 99
    mov qword [r12], 5
} ;

#far [* | x] -> [* | y]
:asm far {
    mov rax, [r12]
    test rax, rax
    jne .on
    jmp w_far_zero
.on:
    add rax, 100
    mov [r12], rax
} ;

# values from before the calls read after them
#mix [*, a, b | c] -> [* | v]
word mix
    with a b c in
        a @ 3 * b @ 5 * c @ 7 *
        a @ count_bits b @ clamp_pos + c @ far +
        + + +
        a @ b @ c @ * * +
    end
end noinline

#loop_calls [* | n] -> [* | v]
word loop_calls
    0 swap 1 swap for
        dup count_bits rot + swap
        dup -3 + clamp_pos rot + swap
        dup 1 - far rot + swap
        2 *
    end drop
end noinline

word main
    13 -4 0 mix puti 32 putc 255 9 1 mix puti cr
    10 loop_calls puti 32 putc 3 far_zero puti cr
    0
end
