import stdlib.sl

# Errors at the end of the input are reported as they are found, before
# compiler.error's handlers run on them: a note a handler raises follows
# its error (the definition's, then the block's, each published).
word observe
    event-payload "diagnostic" map-get drop diagnostic-message ct-diagnostic-note
end on-event compiler.error

word main
    1 if
        2
