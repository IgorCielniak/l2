import stdlib.sl

# As lexer_error_first, with what the reader has to pass over before the
# unterminated string: quotes in an :asm body's comments and strings (one
# that no other closes), a } in a comment, quotations, and characters
# that are quotes.
:asm odd (* -- n) {
    ; a coroutine's " and a }
    ; it's
    mov rax, '"'    ; "}"
    mov rbx, "`"
    sub r12, 8
    mov [r12], rax
} ;
word chars '"' drop '\'' drop '`' drop "'\"}`" drop drop end   # it's a "}
word main continue 0 end
word q1 `odd drop` drop end
word other "unterminated end
