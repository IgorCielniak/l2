import stdlib.sl

# An error found at the end of the input is recorded before it is
# published: a handler failing on it is reported after it.
word observe
    drop 0 static-assert
end on-event compiler.error

word main
    0
