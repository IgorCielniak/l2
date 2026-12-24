import stdlib.sl

# pure: words checked to touch no memory but their locals and call only
# pure words; a call whose arguments are literals is run at compile time
# (what it prints is the same either way).

#fib [* | n] -> [* | f]
word fib dup 2 < if ret end dup 1 - fib swap 2 - fib + end
pure

#hyp2 [*, a | b] -> [* | c]
# a*a + b*b, through locals.
word hyp2 let a b in a a * b b * + end end
pure

#even? [* | n] -> [* | flag]
word even? dup 0 == if drop 1 ret end 1 - odd? end
pure

#odd? [* | n] -> [* | flag]
word odd? dup 0 == if drop 0 ret end 1 - even? end
pure

#answer [*] -> [* | n]
word answer 6 7 * end
pure

#halve [* | n] -> [* | n/2]
word halve 2 / end
pure

#count-down [* | n] -> [* | n]
# 0, by a loop.
word count-down begin dup 0 > if 1 - else ret end again end
pure

#swap-sub [*, a | b] -> [* | b-a]
word swap-sub swap - end
pure

#pick-first [*, a | b] -> [* | a]
word pick-first ignore end
pure

word main
    10 fib puti cr
    4 5 pick-first puti cr
    3 4 hyp2 puti cr
    7 even? puti 7 odd? puti cr
    answer puti cr
    9 halve puti cr
    3 10 swap-sub puti cr
    1000 count-down puti cr
    # (more than a million ops: run when the program runs)
    25 fib puti cr
    # (not a literal)
    argc 1 + fib puti cr
    0
end
