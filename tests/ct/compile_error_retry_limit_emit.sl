import stdlib.sl

# An emission error resumed until the retry limit: the limit's note comes
# before the word being emitted, as for any emission error.
word resume_compile_error
    event-payload "recoverable" map-get drop if ct-recovery-resume drop end
end on-event compiler.error

word limit 2 ct-recovery-set-retry-limit drop end compile-only
compile-time limit

word main missing_word puti cr 0 end
