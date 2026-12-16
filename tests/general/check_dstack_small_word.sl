import stdlib.sl

# A word small enough to be inlined still checks its inputs under
# --check-dstack: it is called, so the underflow is reported in it.
#add3 [*, a, b | c] -> [* | sum]
word add3 + + end

word main
    "start" puts
    1 2 add3 puti cr
    0
end
