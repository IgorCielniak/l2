import stdlib.sl

# A private block the input ends in: its error is published to
# compiler.error's handlers, after it is reported.
word observe
    event-payload "diagnostic" map-get drop diagnostic-message ct-diagnostic-note
end on-event compiler.error

private
    word hidden 1 end
