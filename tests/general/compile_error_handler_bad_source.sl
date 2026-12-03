import stdlib/stdlib.sl

# A compiler.error handler whose repair source does not parse (a macro
# inside a word): the handler's error is reported at the source's own
# place, then the error it was given, at its own place.
word repair_compile_error
    drop "word nested_missing_word 42 macro end" ct-definition-register-source drop ct-recovery-resume drop
end on-event compiler.error

word compile_time_caller
    nested_missing_word
end immediate

word main
    compile_time_caller
    0
end
