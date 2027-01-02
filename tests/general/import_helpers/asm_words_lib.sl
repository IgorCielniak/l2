# What an :asm word's text says defines nothing under a prefix.
import stdlib.sl

[* | n:int] -> [* | int]
:asm plus_one {
    mov rax, [r12]      ; from word 32 on; the word dup and a const swap
    inc rax             ; a global over
    mov [r12], rax
}
;

[* | n:int] -> [* | int]
word twice dup + 32 + 32 - end

[*, a:int | b:int] -> [* | int]
word less swap over swap - swap drop end
