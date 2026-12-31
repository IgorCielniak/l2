# Tokens a rewriting rule or compile-time code makes that would not be read
# back as themselves: with quotes, backticks, brackets, spaces, newlines,
# control characters or an `end` in them.  Each goes through the parser
# (next-len), a look ahead (peek-len), an injection, a let block's scan for
# its end, a quotation given to a macro, and a macro's argument; its length
# is printed each time (100 more in the let block).
import stdlib.sl
[* | n:int] -> [*]
word literal ct-parser-current swap int>string token-with-lexeme list-new swap list-append ct-parser-inject end compile-only
# the token after it, its length
word next-len ct-parser-consume token-lexeme string-length literal end immediate compile-only
word peek-len 0 ct-parser-peek token-lexeme string-length ct-parser-consume drop literal end immediate compile-only
word put-in ct-parser-current swap token-with-lexeme list-new ct-parser-current "next-len" token-with-lexeme list-append swap list-append ct-parser-inject end compile-only
macro run (b) `$b` emit ;
macro len-of (x) `next-len $x` emit ;
word bracketed-ok
    ct-parser-consume token-lexeme "a \"b[]" string-equal? not if "the [] is lost" ct-parser-error end
end immediate compile-only
macro with-brackets (x) `bracketed-ok $x[] next-len $x[] ` emit ;
word setup
    list-new "bracketed" list-append list-new "with-brackets" list-append "a \"b" list-append "grammar" nil ct-rewrite-add drop
    list-new "n0" list-append list-new "next-len" list-append "\"half a" list-append "grammar" nil ct-rewrite-add drop
    list-new "p0" list-append list-new "peek-len" list-append "\"half a" list-append "grammar" nil ct-rewrite-add drop
    list-new "w0" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "\"half a" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q0" list-append list-new "run" list-append "`" list-append "next-len" list-append "\"half a" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a0" list-append list-new "len-of" list-append "\"half a" list-append "grammar" nil ct-rewrite-add drop
    list-new "n1" list-append list-new "next-len" list-append "'q" list-append "grammar" nil ct-rewrite-add drop
    list-new "p1" list-append list-new "peek-len" list-append "'q" list-append "grammar" nil ct-rewrite-add drop
    list-new "w1" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "'q" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q1" list-append list-new "run" list-append "`" list-append "next-len" list-append "'q" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a1" list-append list-new "len-of" list-append "'q" list-append "grammar" nil ct-rewrite-add drop
    list-new "n2" list-append list-new "next-len" list-append "`open" list-append "grammar" nil ct-rewrite-add drop
    list-new "p2" list-append list-new "peek-len" list-append "`open" list-append "grammar" nil ct-rewrite-add drop
    list-new "w2" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "`open" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q2" list-append list-new "run" list-append "`" list-append "next-len" list-append "`open" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a2" list-append list-new "len-of" list-append "`open" list-append "grammar" nil ct-rewrite-add drop
    list-new "n3" list-append list-new "next-len" list-append "a\"b" list-append "grammar" nil ct-rewrite-add drop
    list-new "p3" list-append list-new "peek-len" list-append "a\"b" list-append "grammar" nil ct-rewrite-add drop
    list-new "w3" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "a\"b" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q3" list-append list-new "run" list-append "`" list-append "next-len" list-append "a\"b" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a3" list-append list-new "len-of" list-append "a\"b" list-append "grammar" nil ct-rewrite-add drop
    list-new "n4" list-append list-new "next-len" list-append "a\nb" list-append "grammar" nil ct-rewrite-add drop
    list-new "p4" list-append list-new "peek-len" list-append "a\nb" list-append "grammar" nil ct-rewrite-add drop
    list-new "w4" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "a\nb" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q4" list-append list-new "run" list-append "`" list-append "next-len" list-append "a\nb" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a4" list-append list-new "len-of" list-append "a\nb" list-append "grammar" nil ct-rewrite-add drop
    list-new "n5" list-append list-new "next-len" list-append "x`y" list-append "grammar" nil ct-rewrite-add drop
    list-new "p5" list-append list-new "peek-len" list-append "x`y" list-append "grammar" nil ct-rewrite-add drop
    list-new "w5" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "x`y" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q5" list-append list-new "run" list-append "`" list-append "next-len" list-append "x`y" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a5" list-append list-new "len-of" list-append "x`y" list-append "grammar" nil ct-rewrite-add drop
    list-new "n6" list-append list-new "next-len" list-append "a end b" list-append "grammar" nil ct-rewrite-add drop
    list-new "p6" list-append list-new "peek-len" list-append "a end b" list-append "grammar" nil ct-rewrite-add drop
    list-new "w6" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "a end b" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q6" list-append list-new "run" list-append "`" list-append "next-len" list-append "a end b" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a6" list-append list-new "len-of" list-append "a end b" list-append "grammar" nil ct-rewrite-add drop
    list-new "n7" list-append list-new "next-len" list-append "[z]" list-append "grammar" nil ct-rewrite-add drop
    list-new "p7" list-append list-new "peek-len" list-append "[z]" list-append "grammar" nil ct-rewrite-add drop
    list-new "w7" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "[z]" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q7" list-append list-new "run" list-append "`" list-append "next-len" list-append "[z]" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a7" list-append list-new "len-of" list-append "[z]" list-append "grammar" nil ct-rewrite-add drop
    list-new "n8" list-append list-new "next-len" list-append "a]b[" list-append "grammar" nil ct-rewrite-add drop
    list-new "p8" list-append list-new "peek-len" list-append "a]b[" list-append "grammar" nil ct-rewrite-add drop
    list-new "w8" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "a]b[" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q8" list-append list-new "run" list-append "`" list-append "next-len" list-append "a]b[" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a8" list-append list-new "len-of" list-append "a]b[" list-append "grammar" nil ct-rewrite-add drop
    list-new "n9" list-append list-new "next-len" list-append "" list-append "grammar" nil ct-rewrite-add drop
    list-new "p9" list-append list-new "peek-len" list-append "" list-append "grammar" nil ct-rewrite-add drop
    list-new "w9" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q9" list-append list-new "run" list-append "`" list-append "next-len" list-append "" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a9" list-append list-new "len-of" list-append "" list-append "grammar" nil ct-rewrite-add drop
    list-new "n10" list-append list-new "next-len" list-append "" list-append "grammar" nil ct-rewrite-add drop
    list-new "p10" list-append list-new "peek-len" list-append "" list-append "grammar" nil ct-rewrite-add drop
    list-new "w10" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q10" list-append list-new "run" list-append "`" list-append "next-len" list-append "" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a10" list-append list-new "len-of" list-append "" list-append "grammar" nil ct-rewrite-add drop
    list-new "n11" list-append list-new "next-len" list-append "" list-append "grammar" nil ct-rewrite-add drop
    list-new "p11" list-append list-new "peek-len" list-append "" list-append "grammar" nil ct-rewrite-add drop
    list-new "w11" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q11" list-append list-new "run" list-append "`" list-append "next-len" list-append "" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a11" list-append list-new "len-of" list-append "" list-append "grammar" nil ct-rewrite-add drop
    list-new "n12" list-append list-new "next-len" list-append "3abc" list-append "grammar" nil ct-rewrite-add drop
    list-new "p12" list-append list-new "peek-len" list-append "3abc" list-append "grammar" nil ct-rewrite-add drop
    list-new "w12" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "3abc" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q12" list-append list-new "run" list-append "`" list-append "next-len" list-append "3abc" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a12" list-append list-new "len-of" list-append "3abc" list-append "grammar" nil ct-rewrite-add drop
    list-new "n13" list-append list-new "next-len" list-append "\"ab" list-append "grammar" nil ct-rewrite-add drop
    list-new "p13" list-append list-new "peek-len" list-append "\"ab" list-append "grammar" nil ct-rewrite-add drop
    list-new "w13" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "\"ab" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q13" list-append list-new "run" list-append "`" list-append "next-len" list-append "\"ab" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a13" list-append list-new "len-of" list-append "\"ab" list-append "grammar" nil ct-rewrite-add drop
    list-new "n14" list-append list-new "next-len" list-append "a}b" list-append "grammar" nil ct-rewrite-add drop
    list-new "p14" list-append list-new "peek-len" list-append "a}b" list-append "grammar" nil ct-rewrite-add drop
    list-new "w14" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "a}b" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q14" list-append list-new "run" list-append "`" list-append "next-len" list-append "a}b" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a14" list-append list-new "len-of" list-append "a}b" list-append "grammar" nil ct-rewrite-add drop
    list-new "n15" list-append list-new "next-len" list-append "a # b" list-append "grammar" nil ct-rewrite-add drop
    list-new "p15" list-append list-new "peek-len" list-append "a # b" list-append "grammar" nil ct-rewrite-add drop
    list-new "w15" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "a # b" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q15" list-append list-new "run" list-append "`" list-append "next-len" list-append "a # b" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a15" list-append list-new "len-of" list-append "a # b" list-append "grammar" nil ct-rewrite-add drop
    list-new "n16" list-append list-new "next-len" list-append "it's ; \"x\"" list-append "grammar" nil ct-rewrite-add drop
    list-new "p16" list-append list-new "peek-len" list-append "it's ; \"x\"" list-append "grammar" nil ct-rewrite-add drop
    list-new "w16" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "it's ; \"x\"" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q16" list-append list-new "run" list-append "`" list-append "next-len" list-append "it's ; \"x\"" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a16" list-append list-new "len-of" list-append "it's ; \"x\"" list-append "grammar" nil ct-rewrite-add drop
    list-new "n17" list-append list-new "next-len" list-append " " list-append "grammar" nil ct-rewrite-add drop
    list-new "p17" list-append list-new "peek-len" list-append " " list-append "grammar" nil ct-rewrite-add drop
    list-new "w17" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append " " list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q17" list-append list-new "run" list-append "`" list-append "next-len" list-append " " list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a17" list-append list-new "len-of" list-append " " list-append "grammar" nil ct-rewrite-add drop
    list-new "n18" list-append list-new "next-len" list-append "1x" list-append "grammar" nil ct-rewrite-add drop
    list-new "p18" list-append list-new "peek-len" list-append "1x" list-append "grammar" nil ct-rewrite-add drop
    list-new "w18" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "1x" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q18" list-append list-new "run" list-append "`" list-append "next-len" list-append "1x" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a18" list-append list-new "len-of" list-append "1x" list-append "grammar" nil ct-rewrite-add drop
    list-new "n19" list-append list-new "next-len" list-append "z)" list-append "grammar" nil ct-rewrite-add drop
    list-new "p19" list-append list-new "peek-len" list-append "z)" list-append "grammar" nil ct-rewrite-add drop
    list-new "w19" list-append list-new "let" list-append "k" list-append "in" list-append "next-len" list-append "z)" list-append "k" list-append "+" list-append "end" list-append "grammar" nil ct-rewrite-add drop
    list-new "q19" list-append list-new "run" list-append "`" list-append "next-len" list-append "z)" list-append "`" list-append "grammar" nil ct-rewrite-add drop
    list-new "a19" list-append list-new "len-of" list-append "z)" list-append "grammar" nil ct-rewrite-add drop
end compile-only
compile-time setup
word i0 "\"half a" put-in end immediate compile-only
word i1 "'q" put-in end immediate compile-only
word i2 "`open" put-in end immediate compile-only
word i3 "a\"b" put-in end immediate compile-only
word i4 "a\nb" put-in end immediate compile-only
word i5 "x`y" put-in end immediate compile-only
word i6 "a end b" put-in end immediate compile-only
word i7 "[z]" put-in end immediate compile-only
word i8 "a]b[" put-in end immediate compile-only
word i9 "" put-in end immediate compile-only
word i10 "" put-in end immediate compile-only
word i11 "" put-in end immediate compile-only
word i12 "3abc" put-in end immediate compile-only
word i13 "\"ab" put-in end immediate compile-only
word i14 "a}b" put-in end immediate compile-only
word i15 "a # b" put-in end immediate compile-only
word i16 "it's ; \"x\"" put-in end immediate compile-only
word i17 " " put-in end immediate compile-only
word i18 "1x" put-in end immediate compile-only
word i19 "z)" put-in end immediate compile-only
# an :asm body with such tokens
word setup2
    list-new "seven" list-append list-new ":asm" list-append "svn" list-append "{" list-append
    "mov" list-append "rax," list-append "7" list-append "\n" list-append "; a \"half } `open\n" list-append "sub" list-append "r12," list-append "8" list-append "\n" list-append "mov" list-append "[r12]," list-append "rax" list-append
    "}" list-append ";" list-append "reader" nil ct-rewrite-add drop
end compile-only
compile-time setup2
#svn [*] -> [* | n:int]
seven
word show puti " " write_buf end
word main
    n0 show p0 show i0 show 100 w0 show q0 show a0 show cr
    n1 show p1 show i1 show 100 w1 show q1 show a1 show cr
    n2 show p2 show i2 show 100 w2 show q2 show a2 show cr
    n3 show p3 show i3 show 100 w3 show q3 show a3 show cr
    n4 show p4 show i4 show 100 w4 show q4 show a4 show cr
    n5 show p5 show i5 show 100 w5 show q5 show a5 show cr
    n6 show p6 show i6 show 100 w6 show q6 show a6 show cr
    n7 show p7 show i7 show 100 w7 show q7 show a7 show cr
    n8 show p8 show i8 show 100 w8 show q8 show a8 show cr
    n9 show p9 show i9 show 100 w9 show q9 show a9 show cr
    n10 show p10 show i10 show 100 w10 show q10 show a10 show cr
    n11 show p11 show i11 show 100 w11 show q11 show a11 show cr
    n12 show p12 show i12 show 100 w12 show q12 show a12 show cr
    n13 show p13 show i13 show 100 w13 show q13 show a13 show cr
    n14 show p14 show i14 show 100 w14 show q14 show a14 show cr
    n15 show p15 show i15 show 100 w15 show q15 show a15 show cr
    n16 show p16 show i16 show 100 w16 show q16 show a16 show cr
    n17 show p17 show i17 show 100 w17 show q17 show a17 show cr
    n18 show p18 show i18 show 100 w18 show q18 show a18 show cr
    n19 show p19 show i19 show 100 w19 show q19 show a19 show cr
    svn puti cr
    # (a [] right after one is part of it)
    bracketed puti cr
    0
end
