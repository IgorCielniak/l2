# Compile-time code can go to every position it was at, or that is before
# it: also into what the parser reads as one token (a quotation), and among
# those the source does not have as they are read (a constant's value, the
# cells of a with, an :asm body).
import stdlib.sl

const K 42
macro two (b) `$b $b +` emit ;

#at [* | pos] -> [* | text]
# The token at the position.
word at
    let p in
        ct-parser-get-pos
        let back in
            p ct-parser-set-pos drop
            ct-parser-consume token-lexeme
            back ct-parser-set-pos drop
        end
    end
end compile-only

#last [* | n] -> [*]
# The n tokens before it, printed when the program runs.
word last
    ct-parser-consume token-lexeme try-string>int drop
    let n in
        ct-parser-get-pos 2 - n - ""
        let from s in
            n for i in s from i + at string-append "|" string-append s! end
            ct-parser-current "\"" s string-append "\"" string-append token-with-lexeme
            list-new swap list-append
            ct-parser-current "write_buf" token-with-lexeme list-append
            ct-parser-current "cr" token-with-lexeme list-append
            ct-parser-inject
        end
    end
end immediate compile-only

#left [*] -> [*]
# The tokens left to read are as many wherever they are counted from.
word left
    ct-parser-get-pos ct-parser-remaining
    let here n in
        20 for i in
            here i 1 + - ct-parser-set-pos drop
            ct-parser-remaining n i 1 + + != if "the count of the tokens left is wrong" ct-parser-error end
        end
        here ct-parser-set-pos drop
    end
end immediate compile-only

#ahead [*] -> [*]
# The 12 tokens from the with before it on, looked at from there.
word ahead
    ct-parser-get-pos ""
    let here s in
        here 12 - ct-parser-set-pos drop
        12 for i in s i ct-parser-peek token-lexeme string-append "|" string-append s! end
        s "with|a|b|in|__wl_0_1|swap|!|__wl_0_0|swap|!|a|ahead|" string-equal? not if s ct-parser-error end
        here ct-parser-set-pos drop
    end
end immediate compile-only

#once [*] -> [*]
# The parser goes on n tokens before it, the first time (kept in a setting
# nothing here uses).
word once
    ct-parser-consume token-lexeme try-string>int drop
    let n in
        ct-rewrite-get-max-steps 77777 == if 100000 ct-rewrite-set-max-steps ret end
        77777 ct-rewrite-set-max-steps
        ct-parser-get-pos 2 - n - ct-parser-set-pos drop
    end
end immediate compile-only

:asm seven [*] -> [* | n:rax] {
    mov rax, 7
} ;

word asm-body seven last 14 puti cr end
word quoted two `3 4 *` puti cr last 9 left end
word const-value K puti cr last 4 end
word with-cells 1 2 with a b in a @ b @ - puti cr last 20 left end end
word cells-ahead 1 2 with a b in a ahead @ puti cr end end
word again-value K once 1 + puti cr end
word again-cells 5 6 7 with a b in once 3 a @ b @ - puti cr end end
word main asm-body quoted const-value with-cells cells-ahead again-value again-cells 0 end
