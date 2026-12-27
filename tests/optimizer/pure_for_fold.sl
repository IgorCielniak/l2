import stdlib.sl

# Calls of pure words with for loops, their arguments literals, run at compile
# time: indexes, the counter, break, continue, a ret out of a loop, a loop of no
# turns, words calling each other.  The last call takes more than a million ops,
# so it is made by the program.

[* | n:int] -> [* | r:any]
word sum-to 0 swap for i in i + end end pure
[*, b:int | n:int] -> [* | r:int]
word pow let b n in 1 n for b * end end end pure
[*, w:int | h:int] -> [* | r:any]
word grid let w h in 0 h for y in w for x in x y * + end end end end pure
[* | n:int] -> [* | r:any]
word count-down 0 swap for r@ + end end pure
[* | n:int] -> [* | r:int]
word first-square let n in 100 for i in i i * n >= if i ret end end end -1 end pure
[* | n:int] -> [* | r:any]
word skip-odd 0 swap for i in i 1 band if continue end i 7 > if break end i + end end pure
[* | n:int] -> [* | r:any]
word tree let n in 1 n for i in i tree + end end end pure
[* | n:int] -> [* | r:any]
word calls 0 swap for i in i sum-to + end end pure
[* | n:int] -> [* | r:int]
word long 0 swap for i in i bxor end end pure noinline

word main
  10 sum-to puti cr  3 5 pow puti cr  4 5 grid puti cr  6 count-down puti cr
  50 first-square puti cr  20000 first-square puti cr  20 skip-odd puti cr
  8 tree puti cr  9 calls puti cr  0 sum-to puti cr  -3 sum-to puti cr
  5000000 long puti cr
  0
end
