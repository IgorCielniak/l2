# &name in compile-time code: call, jmp and exec_word_ptr run the word
# (jmp's caller ends after it).
import stdlib.sl
import debug.sl

word seven 7 end
:asm eight {
    sub r12, 8
    mov qword [r12], 8
} ;
word local-five 0 with s in s 5 ! s @ end end
word tail-jump &seven jmp 99 end

word ct-check
    &seven call 7 == static-assert
    &eight call 8 == static-assert
    &local-five call 5 == static-assert
    tail-jump 7 == static-assert
    3 &seven exec_word_ptr 7 == static-assert 3 == static-assert
end compile-only
compile-time ct-check

word main 0 end
