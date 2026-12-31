import stdlib.sl
import lang/is.sl

# memeq and streq of a known length, compared in place at -O3: every length to
# 18 of a literal and of memory, the same and with each byte changed.

macro differ (n) `
    p "The quick brown fox jumps" drop $n memcpy 2drop
    p "The quick brown fox jumps" drop $n memeq puti
    q p 24 memcpy 2drop
    p q $n memeq puti
    0 $n for
        q r@ 1 - + dup u8@ r@ 1 and 128 band 1 bor bxor u8!
        p q $n memeq +
        q "The quick brown fox jumps" drop $n memeq 100 * +
        q r@ 1 - + p r@ 1 - + u8@ u8!
    end puti
    # (a byte past them does not count)
    q $n + 33 u8! p q $n memeq puti
    32 putc
` emit ;

word all
    let p q in
        differ 0 differ 1 differ 2 differ 3 differ 4 differ 5 differ 6 differ 7 differ 8 cr
        differ 9 differ 10 differ 11 differ 12 differ 13 differ 14 differ 15 differ 16
        differ 17 differ 18 differ -1 cr
    end
end

[*, a:ptr | n:int] -> [* | k:bool]
word which
    let a n in
        a n "" streq if 100 ret end
        a n "a" streq if 1 ret end
        a n "if" streq if 2 ret end
        a n "for" streq if 3 ret end
        a n "else" streq if 4 ret end
        a n "while" streq if 5 ret end
        a n is? ["return" | "retour"] if 6 ret end
        a n "default" streq if 7 ret end
        a n "function" streq if 8 ret end
        a n "aggregate" streq if 9 ret end
        a n "sixteen letters." streq if 16 ret end
        a n "seventeen letters" streq if 17 ret end
        a n "for" streq not
    end
end

word main
    32 alloc 40 alloc
    let p q in
        p q 8 + all
        p 32 free q 40 free
    end
    "" which puti cr "a" which puti cr "if" which puti cr "for" which puti cr "else" which puti cr
    "while" which puti cr "return" which puti cr "retour" which puti cr "default" which puti cr
    "function" which puti cr "aggregate" which puti cr "sixteen letters." which puti cr
    "seventeen letters" which puti cr "b" which puti cr "fob" which puti cr "whale" which puti cr
    "retire" which puti cr "eighteen letters.." which puti cr
    0
end
