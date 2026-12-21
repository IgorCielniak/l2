import stdlib.sl

# An error at the end of the input is at the last token the parser
# dispatched, for compiler.error's handlers too: 'word' of a definition
# that has only its name, not the name.
word observe
    event-payload "diagnostic" map-get drop diagnostic-primary
    dup source-origin-start-line 12 == static-assert
    source-origin-start-column 1 == static-assert
end on-event compiler.error

word two
