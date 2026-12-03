import stdlib.sl

# :asm words with labels are called, not put in place; in the SSA form
# (-O3) a caller keeps its values in the registers such a body does not
# name (its local labels, jumps to them, ret, push and pop read): a loop
# in the body, push/pop of a register the caller uses, a ret before the
# end (asm_jump_register: a jump not to a label of its own).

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

# values from before the calls read after them
#mix [*, a, b | c] -> [* | v]
word mix
    with a b c in
        a @ 3 * b @ 5 * c @ 7 *
        a @ count_bits b @ clamp_pos + c @ count_bits +
        + + +
        a @ b @ c @ * * +
    end
end noinline

#loop_calls [* | n] -> [* | v]
word loop_calls
    0 swap 1 swap for
        dup count_bits rot + swap
        dup -3 + clamp_pos rot + swap
        dup 1 - count_bits rot + swap
        2 *
    end drop
end noinline

word main
    13 -4 0 mix puti 32 putc 255 9 1 mix puti cr
    10 loop_calls puti cr
    0
end
