import stdlib.sl
import lang/gvars.sl

# A word that calls itself last and only adds to the result (or multiplies it) is a loop with a
# running sum at -O3.  Here in each form: one call and more, the result on the left, a constant,
# two arguments, several ways back; and those that must stay calls: the result taken away, used
# twice, a sum in one way and a product in the other, an effect after the call.

[* | n:int] -> [* | r:int]
word fibo dup 2 < if else dup 1 - fibo swap 2 - fibo + end end

[* | n:int] -> [* | r:int]
word fact dup 2 < if drop 1 else dup 1 - fact * end end

[* | n:int] -> [* | r:int]
word total dup 0 == if else dup 1 - total + end end

# the result on the left, and a constant
[* | n:int] -> [* | r:int]
word steps dup 1 <= if drop 0 else dup 1 band if 3 * 1 + else 2 / end steps 1 + end end

# taken away: no sum
[* | n:int] -> [* | r:int]
word alt dup 0 == if else dup 1 - alt - end end

# twice the result: no sum with what was there
[* | n:int] -> [* | r:int]
word twice dup 0 == if drop 1 else 1 - twice dup + end end

# sum in one way, product in the other
[* | n:int] -> [* | r:int]
word mixed dup 2 < if drop 1 else dup 1 band if dup 1 - mixed * else dup 1 - mixed + end end end

# an effect after the call stays after it
global seen
[* | n:int] -> [* | r:int]
word told dup 0 == if else dup 1 - told over seen @ 10 * + seen! + end end

# an effect before the call
[* | n:int] -> [* | r:int]
word before dup 0 == if else dup seen @ 10 * + seen! dup 1 - before + end end

[*, m:int | n:int] -> [* | r:int]
word gcdsum let m n in n 0 == if m ret end m n + n m n % gcdsum + end end

[*, n:int | k:int] -> [* | r:int]
word binom let n k in k 0 == n k == or if 1 ret end n 1 - k 1 - binom n 1 - k binom + end end

[* | n:int] -> [* | r:int]
word tri dup 3 < if drop 1 else dup 1 - tri over 2 - tri + swap 3 - tri + end end

[*] -> [* | code:int]
word main
    30 fibo puti cr  20 fact puti cr  25 fact puti cr  1000 total puti cr  27 steps puti cr  101 alt puti cr  10 twice puti cr
    12 mixed puti cr
    0 seen!  5 told puti cr  seen @ puti cr
    0 seen!  5 before puti cr  seen @ puti cr
    1071 462 gcdsum puti cr  20 8 binom puti cr  22 tri puti cr
    0 fibo puti cr  -5 fibo puti cr  1 fact puti cr  0 total puti cr
    0
end
