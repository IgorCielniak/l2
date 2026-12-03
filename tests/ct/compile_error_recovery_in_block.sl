import stdlib.sl

# A compiler.error handler registers a definition while a block of the
# definition being parsed is open: the source's `end` closes its own
# definition, not the block.
word repair_compile_error
    drop "word helper 42 end" ct-definition-register-source drop ct-recovery-resume drop
end on-event compiler.error

word caller helper drop end immediate

word main
    1 if
        caller
        helper puti cr
    end
    0
end
