import stdlib.sl

# Many small word calls.
word add3 3 + end
word sub1 1 - end
word twice dup + end
word mix add3 twice sub1 end

word main
    0 100000000 for 1 mix + end puti cr 0
end
