import stdlib.sl

# An :asm word with an instruction the assembler does not know, run at
# compile time.
:asm bad {
    dup r12, 8
}
;

word run bad end
compile-time run

word main 0 end
