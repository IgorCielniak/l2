import stdlib/stdlib.sl

# A compiler.error handler sees the error's code, category and phase (the
# same in both compilers), defines the missing word and resumes.
word check_and_repair
    event-payload "diagnostic" map-get drop
    dup diagnostic-code "ct-word-unavailable" string-equal? static-assert
    dup diagnostic-category "ct_execution_error" string-equal? static-assert
    diagnostic-phase "ct-execution" string-equal? static-assert
    "word coded_word 7 end" ct-definition-register-source drop
    ct-recovery-resume drop
end on-event compiler.error

word trigger_coded
    coded_word drop
end
compile-time trigger_coded

word main
    coded_word puti cr
    0
end
