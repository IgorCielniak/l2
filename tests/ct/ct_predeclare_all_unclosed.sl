import stdlib.sl

# ct-definition-predeclare-all reads a later definition missing its `end`:
# that definition's error is reported (it runs into the next `word`).
word a
    ct-definition-predeclare-all
    b 1 == static-assert
end compile-time a

word b
    42

word main
    0
end
