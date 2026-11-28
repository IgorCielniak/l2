import stdlib.sl

# die prints "error: " and the message to stderr and exits with status 1.
word main
    "before" puts
    "something broke" die
    "not reached" puts
    0
end
