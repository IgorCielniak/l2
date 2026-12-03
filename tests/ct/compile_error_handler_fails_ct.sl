import stdlib.sl

# A compiler.error handler for a compile-time error that resumes without a
# repair: when the retries run out, the terminal dispatch has no restore
# point and the handler fails; the error is reported first, at its place.
word repair
    event-payload "restore-point-id" map-get drop
    ct-recovery-get-restore-point drop
    ct-recovery-resume drop
end on-event compiler.error

word trigger missing_ct_word end
compile-time trigger

word main 0 end
