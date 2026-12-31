import stdlib.sl

# ct-def-predeclare-all reads a later definition missing its `end`:
# that definition's error is reported (it runs into the next `word`).
word a
    ct-def-predeclare-all
    b 1 == static-assert
end compile-time a

word b
    42

word main
    0
end
