import stdlib.sl

# A compiler.error handler that fails ends the compile: the parse error it
# was given is reported, then the handler's own.
word observe
    drop ct-recovery-resume drop
end on-event compiler.error

word main
    { 1 two }
    0
end
