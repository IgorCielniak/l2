import stdlib.sl

# Many small word calls: four a round, each a real one (noinline), on a
# value that no formula gives without running the rounds.
[* | int] -> [* | int]
word add3 3 + end noinline
[* | int] -> [* | int]
word sub1 1 - end noinline
[* | int] -> [* | int]
word twice dup + end noinline
[* | int] -> [* | int]
word mix add3 twice sub1 end noinline

word main
    0 50000000 for r@ bxor mix end puti cr 0
end
