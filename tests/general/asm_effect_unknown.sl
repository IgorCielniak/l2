import stdlib.sl

# An :asm word's effect clause names effects the compiler knows (string-io
# and its spellings): another name is an error.
:asm seven ( effects break string ) {
    sub r12, 8
    mov qword [r12], 7
}
;

word main seven drop 0 end
