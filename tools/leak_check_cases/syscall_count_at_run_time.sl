import stdlib.sl

# A file opened by the builtin syscall written in place with its count known
# only at run time (the code that clamps it has labels of its own, inside
# the word): the report names the word and its caller.
word open-it "/dev/null\0" drop 0 0 argc 2 + 2 syscall drop end
word main open-it 0 end
