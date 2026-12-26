# peg.sl: grammars with values, actions, a value of the program's own, looks
# ahead, operators, trees, and the errors of texts that do not match.

import stdlib.sl
import peg.sl
import math.sl

struct Date field y int field m int field d int end

# a context, peg_fail, & and !, names of a rule, a value str and a struct
grammar Dates with out:Date
    skip [' ']*
    rule date "a date" = y:num '-' m:num { m 12 > if "a month is 1 to 12" peg peg_fail end } '-' d:num
        { y out.y! m out.m! d out.d! }
    token digits "a number" = <[0-9]+>
    rule num -> int = digits { parse_int drop }
end

grammar Words
    skip ([' '\n\t] / comment)*
    token comment = "/*" (!"*/" .)* "*/"
    token word = <[a-z]+> ![a-z]
    rule list -> int = n:int:zero ( !"stop" w:word { w write_buf "," write_buf n 1 + n! } )+ "stop" x:(yes / no) { n x + }
    rule zero -> int = { 0 }
    rule yes -> int = "yes" { 100 }
    rule no -> int = "no" { 200 }
end

grammar Str
    rule s -> str = '<' <inner+> '>'
    rule inner = [a-z]+ / '<' inner '>'
end
grammar Pred
    rule s -> int = t:<[0-9]+> &{ t parse_int drop 100 < } { t parse_int drop }
          / <.*> { nip }
end
grammar Deep
    rule d -> int = '(' d:d ')' { d 1 + } / { 0 }
end
grammar Ex
    skip [' '\n]*
    operators expr -> int = atom
        left "+" { + } "-" { - }
        left "*" { * } "/" { / } "%" { % }
        prefix "-" { 0 swap - }
        right "**" { ipow }
        postfix "!" { let n in 1 n for i in i 1 + * end end }
    rule atom "a number" -> int = "(" v:expr ")" { v } / <[0-9]+> { parse_int drop }
end
grammar Tree
    skip ([' '\n\t] / '#' [^\n]*)*
    token name = [a-z_][a-z0-9_]*
    node prog = stmt* 
    rule stmt = set / call ";"
    node set = id "=" expr ";"
    node call = id "(" (expr ("," expr)*)? ")"
    operators expr = atom
        left "+" "-"
        left "*" "/"
        prefix "-"
        right "^"
    rule atom = call / id / num / "(" expr ")"
    node id = <name>
    node num = <[0-9]+>
end
#ex [* | text:str] -> [*]
word ex Ex.parse let v err:str in err nip if err puts err str_free else v puti cr end end end

#tree [* | text:str] -> [*]
word tree
    Tree.parse let t:PegNode err:str in
        err nip if err puts err str_free ret end
        64 strbuf_new t Tree.show dup strbuf_str puts strbuf_free
        t peg_free
    end
end

#wrong [* | err:str] -> [*]
word wrong 2dup puts str_free end

word main
    Date.size halloc let d:Date in
        "2026 - 12-26" d Dates.parse exit_if_error d.y@ puti d.m@ puti d.d@ puti cr
        "2026-13-26" d Dates.parse wrong
        "2026-1 326" d Dates.parse wrong
        "x" d Dates.parse wrong
        d hfree
    end
    " ab /* c */ de stip stop  no" Words.parse exit_if_error puti cr
    "ab de" Words.parse wrong drop
    "ab stop maybe" Words.parse wrong drop
    "<ab<c>d>" Str.parse exit_if_error puts
    "42" Pred.parse exit_if_error puti cr
    "4200" Pred.parse exit_if_error puti cr
    "((()))" Deep.parse exit_if_error puti cr

    # operators
    "1+2*3" ex "2**3**2" ex "-2**2" ex "10-3-2" ex "3!*2" ex "(1+2)*-3" ex "2*" ex "2 2" ex
    # trees
    "a = 1 + 2*3; f(x, -y^2);" tree
    "" tree
    "a = 1 - 2 - 3 * 4;" tree
    "f(1,2,3); g(); # the end" tree
    "a = ;" tree
    "a(1" tree
    "a = 1 # c\nb" tree
    # a tree of many blocks, some of it given up on the way
    1 strbuf_new let sb in
        5000 for sb "f(1,(2+3)*4);\n" strbuf_append drop end
        sb strbuf_str Tree.parse exit_if_error let t:PegNode in
            0 let n in
                t.first@ PegNode.first@ let c:PegNode in while c do n 1 + n! c.next@ c! end end
                n puti cr
            end
            t.first@ PegNode.kind@ Tree.prog == puti cr
            t peg_free
        end
        sb strbuf_free
    end
    0
end
