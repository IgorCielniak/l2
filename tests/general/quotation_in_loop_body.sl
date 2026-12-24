# A macro's backtick argument in the body of foreach, foreachwith, upto and
# range (their bodies are read token by token, and injected), and what
# ct-parser-peek and ct-parser-eof? say inside a quotation read so.
import stdlib.sl
import arr.sl

macro marked (n b) `$n let M in defer M puti cr end $b end` emit ;
macro twice (b) `$b $b` emit ;

#look [*] -> [*]
# Reads up to zz: each token peeked at is the one consumed next.
word look
    0 begin
        ct-parser-eof? if break end
        1 +
        0 ct-parser-peek token-lexeme dup
        ct-parser-consume token-lexeme string-equal? static-assert
        "zz" string-equal? if break end
    again
    16 == static-assert
end
immediate
compile-only

#ahead [*] -> [*]
# The offsets of ct-parser-peek past a quotation's end, from before it and
# from in it.
word ahead
    5 ct-parser-peek token-lexeme "`" string-equal? static-assert
    ct-parser-consume drop
    4 ct-parser-peek token-lexeme "`" string-equal? static-assert
    5 ct-parser-peek token-lexeme "c" string-equal? static-assert
    begin ct-parser-consume token-lexeme "zz" string-equal? if break end again
end
immediate
compile-only

word main
    [ 1 2 ] dup foreach let y in marked 0 `y puti cr` end end arr_free
    [ 3 ] dup foreachwith x marked 9 ` x @ puti cr ` end arr_free
    2 upto let y in marked 5 `
        y if 5 puti cr end
    ` end end
    0 2 range i in marked 8 `i puti "a ` b" puts` end
    2 upto let y in twice `y puti` cr end end
    look `a b "x" \` 1 ` c `d` e ( 1 ) zz 7 puti cr
    ahead `a b c d` c zz 8 puti cr
    0
end
