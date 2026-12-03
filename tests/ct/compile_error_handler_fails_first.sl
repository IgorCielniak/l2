import stdlib.sl

# A compiler.error handler that fails on its first dispatch: its error is
# reported before the error it was given (that one was not recorded yet).
word observe
    drop 0 static-assert
end on-event compiler.error

word main
    { 1 two }
    0
end
