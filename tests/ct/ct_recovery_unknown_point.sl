import stdlib/stdlib.sl

# A compiler.error handler jumping to a restore point that does not exist.
word repair_compile_error
    drop 1 ct-recovery-jump
end on-event compiler.error

word main
    missing_word
    0
end
