import stdlib.sl

# A compiler.error handler that registers a definition and resumes, for an
# error it cannot repair (no main): when the retries run out, its resume
# fails; both errors are reported, and the redefinitions are not.
word fixer
    drop "word helper 42 end" ct-definition-register-source drop ct-recovery-resume drop
end on-event compiler.error

word helper 1 end
word mian helper puti cr 0 end
