import stdlib.sl

# Words that -O3 calls with their arguments and results in registers
# (and the same words in every other build): recursion, mutual recursion,
# several results, an argument cell left alone, a word with no effect
# comment, calls through a pointer (the stack-convention entry), tail
# recursion.

word fib dup 2 < if else dup 1 - fib swap 2 - fib + end end

[*, m:int | n:int] -> [* | r:any]
word ack
    over 0 == if nip 1 + ret end
    dup 0 == if drop 1 - 1 ack ret end
    over swap 1 - ack swap 1 - swap ack
end

[* | n:int] -> [* | bool]
word is_even dup 0 == if drop 1 else 1 - is_odd end end
[* | n:int] -> [* | bool]
word is_odd dup 0 == if drop 0 else 1 - is_even end end

[*, a:int | b:int] -> [*, q:int, r:int | a:int]
word divmod3 2dup / -rot swap over % swap end

[*, a | b:int] -> [*, a | c:int]
word keep_below 3 * end

[* | n:int] -> [* | s:any]
word sum_to 0 swap for r@ + end end

word apply_twice dup >r call r> call end

# Tail recursion: at -O3 the last call of each way is a jump.
[*, acc:int | n:int] -> [* | acc:int]
word count_down dup 0 == if drop else swap 1 + swap 1 - count_down end end
[* | n:int] -> [* | seven:any]
word to_seven dup 0 == if drop 7 else 1 - to_seven end end

word main
    20 fib puti cr
    2 3 ack puti cr
    17 is_even puti 32 putc 10 is_even puti cr
    17 5 divmod3 puti 32 putc puti 32 putc puti cr
    7 8 keep_below puti 32 putc puti cr
    100 sum_to puti cr
    3 &fib apply_twice puti cr
    0 1000 count_down puti 32 putc 1000 to_seven puti cr
    0
end
