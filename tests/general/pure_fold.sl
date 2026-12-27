import stdlib.sl

# pure: words checked to touch no memory but their locals and call only
# pure words; a call whose arguments are literals is run at compile time
# (what it prints is the same either way).

[* | n:int] -> [* | f:any]
word fib dup 2 < if ret end dup 1 - fib swap 2 - fib + end
pure

# a*a + b*b, through locals.
[*, a:int | b:int] -> [* | c:int]
word hyp2 let a b in a a * b b * + end end
pure

[* | n:int] -> [* | bool]
word even? dup 0 == if drop 1 ret end 1 - odd? end
pure

[* | n:int] -> [* | bool]
word odd? dup 0 == if drop 0 ret end 1 - even? end
pure

[*] -> [* | n:int]
word answer 6 7 * end
pure

[* | n:int] -> [* | int]
word halve 2 / end
pure

# 0, by a loop.
[* | n:int] -> [* | n:int]
word count-down begin dup 0 > if 1 - else ret end again end
pure

[*, a:int | b:int] -> [* | b-a:int]
word swap-sub swap - end
pure

[*, a:int | b:int] -> [* | a:int]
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
