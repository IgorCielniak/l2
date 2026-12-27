# ct-parser-restore goes back without reading the rest of the file, where an
# :asm body's comment has an apostrophe.
import stdlib.sl

# The rest of the definition read, and the reader back where it was.
[*] -> [*]
word back ct-parser-checkpoint ct-parser-collect-block 2drop ct-parser-restore drop end
immediate compile-only

[*] -> [* | n:int]
word f back 1 end

[*] -> [* | any:rax]
:asm g {
    mov rax, 41     ; the reader's place isn't here
} ;

word main f g + puti cr 0 end
