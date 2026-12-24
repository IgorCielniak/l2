import stdlib.sl

# -O3: a path that ends at a call of a word that does not return (die,
# exit: noreturn) ends there: no code after the call, no state where the
# ways join (the word keeps its arguments in registers); a word whose
# every path ends so; such a path in a with block and in a for loop.

#check [* | x] -> [* | y]
word check dup 0 < if "negative" die end 2 * end noinline

#pick3 [* | x] -> [* | y]
word pick3 dup 0 == if drop 10 elif dup 1 == if drop "one" die else 3 * end end noinline

#always [*] -> [*]
word always "always" die end noinline

#withx [*, a | b] -> [* | v]
word withx with a b in a @ b @ + 100 > if "big" die end a @ b @ * end end noinline

#loopx [* | n] -> [* | s]
word loopx 0 swap for r@ 5 == if "five" die end r@ + end end noinline

#main [*] -> [* | code]
word main
    5 check puti cr 0 pick3 puti cr 2 pick3 puti cr 3 4 withx puti cr 4 loopx puti cr
    argc 5 > if always end
    0
end
