# Without the stdlib, + is no word: under --check-rstack (its code written
# without ops, as under --debug) the error is the compiler's, not the
# assembler's.
word f + end
word main 1 2 f 0 end
