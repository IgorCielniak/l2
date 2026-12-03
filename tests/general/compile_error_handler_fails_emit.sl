import stdlib.sl

# A compiler.error handler for an emission error (an unknown word) that
# resumes without a repair: when the retries run out, the terminal dispatch
# has no restore point and the handler fails; each error is reported at its
# own place, with its own code.
word repair_compile_error
    drop "word helper 42 end" ct-definition-register-source drop ct-recovery-resume drop
end on-event compiler.error

word caller helper drop end immediate

word main
    1 if
        caller
        helper in puti cr
    end
    0
end
