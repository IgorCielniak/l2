import stdlib.sl
import gvars.sl

# -O3 compiles the words below as well (each printed the same as at -O2):
# shifts by a count not known, a loop that leaves a cell each round (its
# head's stack all in memory), `jmp` (a tail jump, with values on the
# return stack too), the caller's return stack cells taken and cells left
# there (as many as taken), rpick at a depth not known, match guards of words called, word
# addresses, strings and control flow, a string pattern longer than 256
# bytes, and `with` locals whose addresses are taken (kept in the frame).

global zero

#shifts [*, x | n] -> [* | r]
word shifts with x n in x @ n @ shl x @ n @ sar + x @ n @ shr bxor end end

#leaves [* | n] -> [* | sum]
word leaves dup >r 0 swap for r@ 3 * end r> for + end end

#t1 [* | n] -> [* | m]
word t1 1 + end
#t2 [* | n] -> [* | m]
word t2 2 * end

#choose [*, n | k] -> [* | x]
word choose 0 > if &t1 else &t2 end jmp end

#count_up [* | n] -> [* | r]
word count_up dup 100 > if ret end 3 * 1 + &count_up jmp end

# (the caller's two cells taken, and left again swapped)
#rswap2 [*] -> [*]  R: [*, a | b] -> [*, b | a]
word rswap2 r> r> swap >r >r end

#rdeep [* | k] -> [* | x]
word rdeep 10 >r 20 >r 30 >r zero @ + rpick rdrop rdrop rdrop end

#isbig [* | n] -> [* | f]
word isbig 50 > end

#cls [* | n] -> [* | s]
word cls
    match
        [0] => 10
        [*] when isbig => 20
        [*] when "abc" nip 3 == swap 7 == and => 30
        [*] when &isbig drop 40 > => 40
        [*] when dup 0 < if drop 1 else 3 band 2 == end => 50
        [_] => 0
    end
end

#long_match [*, a | n] -> [* | r]
word long_match
    match
        ["LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL"] => 1
        ["LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLy"] => 2
        [_] => 0
    end
end

#bump [* | p] -> [*]
word bump dup @ 1 + ! end

#locals [* | x] -> [* | r]
word locals with x in x bump x @ x 0 c! x @ + end end

word main
    5 3 shifts puti cr -1000 70 shifts puti cr
    0 leaves puti cr 3 leaves puti cr
    5 1 choose puti cr 5 0 choose puti cr 1 count_up puti cr
    1 >r 2 >r rswap2 r> puti 32 putc r> puti cr
    0 rdeep puti 32 putc 2 rdeep puti cr
    0 cls puti 32 putc 99 cls puti 32 putc 7 cls puti 32 putc 45 cls puti 32 putc
    -3 cls puti 32 putc 6 cls puti 32 putc 5 cls puti cr
    "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL" long_match puti 32 putc "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLy" long_match puti 32 putc "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLz" long_match puti cr
    258 locals puti cr
    0
end
