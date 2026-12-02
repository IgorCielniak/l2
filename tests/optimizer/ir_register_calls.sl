import stdlib.sl

# Words that l2c -O3 calls with their arguments and results in registers
# (and the same words in every other build): recursion, mutual recursion,
# several results, an argument cell left alone, a word with no effect
# comment, calls through a pointer (the stack-convention entry), tail
# recursion.

word fib dup 2 < if else dup 1 - fib swap 2 - fib + end end

#ack [*, m | n] -> [* | r]
word ack
    over 0 == if nip 1 + ret end
    dup 0 == if drop 1 - 1 ack ret end
    over swap 1 - ack swap 1 - swap ack
end

#is_even [* | n] -> [* | flag]
word is_even dup 0 == if drop 1 else 1 - is_odd end end
#is_odd [* | n] -> [* | flag]
word is_odd dup 0 == if drop 0 else 1 - is_even end end

#divmod3 [*, a | b] -> [*, q, r, a]
word divmod3 2dup / -rot swap over % swap end

#keep_below [*, a | b] -> [*, a | c]
word keep_below 3 * end

#sum_to [* | n] -> [* | s]
word sum_to 0 swap for r@ + end end

word apply_twice dup >r call r> call end

# Tail recursion: at -O3 the last call of each way is a jump.
#count_down [*, acc | n] -> [* | acc]
word count_down dup 0 == if drop else swap 1 + swap 1 - count_down end end
#to_seven [* | n] -> [* | seven]
word to_seven dup 0 == if drop 7 else 1 - to_seven end end

word main
    20 fib puti cr
    2 3 ack puti cr
    17 is_even puti 32 putc 10 is_even puti cr
    17 5 divmod3 puti 32 putc puti 32 putc puti cr
    7 8 keep_below puti 32 putc puti cr
    100 sum_to puti cr
    3 &fib apply_twice puti cr
    0 50000 count_down puti 32 putc 50000 to_seven puti cr
    0
end
