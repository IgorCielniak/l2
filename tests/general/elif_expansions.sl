# An `if` out of an expansion in an elif's condition that has its `end` too is a block of its
# own (?ret's, ?fail's, a macro's); one without is the elif's.
import stdlib.sl
import except.sl

[* | n:int] -> [*, r:int | err:Err]
word a
    let n in
        n 1 == if 10 elif n checked ?ret 5 > if 20 elif n 2 - checked ?ret 1 == if 25 else 30 end 0
    end
end

[* | n:int] -> [* | r:int]
word b let n in n 1 == if 10 elif n checked ?fail "low" 5 > if 20 else 30 end end end

macro size-of (x) `$x 0 == if 7 elif $x 1 == if 8 else $x end` emit ;

[*] -> [*]
word small-if
    ct-parser-current list-new
    over "3" token-with-lexeme list-append
    over "<" token-with-lexeme list-append
    swap "if" token-with-lexeme list-append
    ct-parser-inject
end
immediate compile-only

[* | n:int] -> [* | r:int]
word c let n in n 9 == if 1 elif size-of n 7 == if 2 elif n small-if 3 else 4 end end end

[*] -> [*]
word sign-of
    ct-parser-current list-new
    over "dup" token-with-lexeme list-append
    over "0" token-with-lexeme list-append
    over "<" token-with-lexeme list-append
    over "if" token-with-lexeme list-append
    over "drop" token-with-lexeme list-append
    over "-1" token-with-lexeme list-append
    over "else" token-with-lexeme list-append
    over "drop" token-with-lexeme list-append
    over "1" token-with-lexeme list-append
    swap "end" token-with-lexeme list-append
    ct-parser-inject
end
immediate compile-only

[* | n:int] -> [* | r:int]
word d let n in n 9 == if 1 elif n sign-of 0 < if 2 else 3 end end end

# (at compile time too)
[*] -> [*]
word at-compile-time
    0 let r in
        r 1 == if 5 elif r sign-of 1 == if 6 else 7 end r!
        list-new ct-parser-current r int>string token-with-lexeme list-append ct-parser-inject
    end
end
immediate compile-only

[* | n:int] -> [*]
word show puti 32 putc end

[* | n:int] -> [*]
word show-a a let r err in err if "error " write_buf err as int show else r show end end end

word main
    1 show-a 9 show-a 2 show-a 3 show-a -7 show-a cr
    1 b show 9 b show 2 b show try -7 b show catch err_code show end cr
    9 c show 0 c show 1 c show 2 c show 7 c show 8 c show cr
    9 d show -4 d show 4 d show at-compile-time show cr
    0
end
