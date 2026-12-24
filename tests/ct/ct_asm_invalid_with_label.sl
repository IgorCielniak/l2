import stdlib.sl

# An :asm word naming a label, with an instruction the assembler does not
# know, run at compile time: the error names the instruction.
:asm bad {
    lea rax, [rel l2s_bad_label]
    dup r12, 8
}
;

word run bad end
compile-time run

word main 0 end
