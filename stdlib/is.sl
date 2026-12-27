# is.sl - is?: whether a value is one of some
#
#   c is? [' ' | '\t' | '\r' | '\n']
#   c is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '_']
#   kind is? [Kind.number | Kind.string]
#   word_addr word_len is? ["if" | "while" | "for"]
#
# `V is? [A | B | C..D]` takes V and leaves 1 or 0.  An element is what a clause of
# `match` has: a number or a character, a range of them (both ends included), the
# name of a const or of an enum's member, or strings (then V is an address and
# a length).  A name may also be a local's, for its value.
#
# The code has no jumps, but for strings: numbers side by side are one range,
# a range is one comparison, and four or more elements within 64 of each other
# are one test of a bit.  So it costs no more than `c A == c B == or`
# written out, and less with ranges.  With strings it is a match.
import stdlib.sl

#_is_from [*, x:int | lo:int] -> [* | n:int]
# x - lo, which wraps around for an x far below (--check-overflow says nothing).
inline word _is_from - end wrapping

# The characters from the code 32 on.
const __IS_PRINT " !\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~"
# The escapes of one character, and their codes.
const __IS_ESCAPES "n t r 0 e a b f v \\ ' \""
const __IS_ESCAPED "10 9 13 0 27 7 8 12 11 92 39 34"

#__is-fail [*, message | token] -> [*]
# An error at the token.
word __is-fail
    let msg tok in
        "error" "is-invalid" "ct_diagnostic" nil msg tok token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

#__is-code [* | text] -> [*, value | found]
# The code of a character literal's text.
word __is-code
    1 -1 string-slice let c in
        c string-length 1 == if
            95 for i in __IS_PRINT i i 1 + string-slice c string-equal? if i 32 + 1 ret end end
            0 0 ret
        end
        c "\\" string-starts-with? not if 0 0 ret end
        c 1 2 string-slice let e in
            c string-length 2 == if
                __IS_ESCAPES " " string-split e list-find
                if __IS_ESCAPED " " string-split swap list-get try-string>int else 0 end
                ret
            end
            e "x" string-equal? if "0x" c 2 4 string-slice string-append try-string>int ret end
            e "u" string-equal? if "0x" c 3 -1 string-slice string-append try-string>int ret end
        end
        0 0
    end
end
compile-only

#__is-value [* | text] -> [*, value | found]
# A number's or a character's value.
word __is-value
    dup "'" string-starts-with? if __is-code else try-string>int end
end
compile-only

#__is-cut [*, out, token | text] -> [*]
# The text of a token cut at each | and .. in it, each part a token of its own.
word __is-cut
    let out tok text in
        text "|" string-split let alts in
            alts list-length for a in
                a if out tok "|" token-with-lexeme list-append drop end
                alts a list-get ".." string-split let ends in
                    ends list-length for e in
                        e if out tok ".." token-with-lexeme list-append drop end
                        ends e list-get dup string-length if out swap tok swap token-with-lexeme list-append end drop
                    end
                end
            end
        end
    end
end
compile-only

#__is-parts [* | tokens] -> [* | parts]
# The elements, | and .. of the tokens between [ and ].
word __is-parts
    list-new let toks out in
        toks list-length for i in
            toks i list-get dup token-lexeme let tok text in
                text "'" string-starts-with? text "\"" string-starts-with? or
                if out tok list-append drop else out tok text __is-cut end
            end
        end
        out
    end
end
compile-only

#__is-part? [*, parts, i | text] -> [* | flag]
word __is-part?
    let parts i text in
        i parts list-length < if parts i list-get token-lexeme text string-equal? else 0 end
    end
end
compile-only

#__is-element [*, parts | i] -> [* | token]
# The element the i-th part is; an error when it is none.
word __is-element
    let parts i in
        i parts list-length >= if "is?: an element is missing at the end of its [ ]" ct-parser-current __is-fail end
        parts i list-get
        dup token-lexeme let text in
            text "|" string-equal? text ".." string-equal? or if
                "is?: an element is missing before '" text string-append "'" string-append over __is-fail
            end
            text "_" string-equal? text "*" string-equal? or if
                "is?: '" text string-append "' fits every value: write what it is to be" string-append over __is-fail
            end
        end
    end
end
compile-only

#__is-end [*, parts | i] -> [* | value]
# The value of a range's end.
word __is-end
    __is-element dup token-lexeme __is-value not if
        drop "is?: a range's ends are numbers or characters, not '" over token-lexeme string-append "'" string-append over __is-fail
    end
    nip
end
compile-only

#__is-add [*, spans, lo | hi] -> [*]
# A range put in its place among the others (each a list of its two ends, in
# order), joined with those it touches.
word __is-add
    let spans lo hi in
        0 let i in
            while i spans list-length < do
                spans i list-get dup 0 list-get swap 1 list-get let a b in
                    b lo 1 - < if i 1 + i! continue end
                    hi 1 + a < if break end
                    a lo min lo! b hi max hi!
                    spans i list-remove 2drop
                end
            end
            spans i list-new lo list-append hi list-append list-insert drop
        end
    end
end
compile-only

#__is-range [*, name, lo | hi] -> [* | text]
# The code that tests for one range.
word __is-range
    let name lo hi in
        lo hi == if name " " string-append lo int>string string-append " ==" string-append ret end
        name lo if " " string-append lo int>string string-append " _is_from" string-append end
        " " string-append hi lo - 1 + int>string string-append " u<" string-append
    end
end
compile-only

#__is-bits [*, name, spans, from | to] -> [* | text]
# The code that tests for the ranges from..to-1, all in 64 values from the first
# one's start on, by a bit of a constant.
word __is-bits
    let name spans from to in
        spans from list-get 0 list-get 0 let lo mask in
            to from - for k in
                spans from k + list-get dup 0 list-get swap 1 list-get let a b in
                    b a - 1 + for i in 1 a lo - i + shl mask bor mask! end
                end
            end
            name lo if " " string-append lo int>string string-append " _is_from" string-append end
            "is_bit" gensym let d in
                " let " string-append d string-append " in " string-append d string-append " 64 u< " string-append
                mask int>string string-append " " string-append d string-append " shr band end" string-append
            end
        end
    end
end
compile-only

#__is-near [*, spans | from] -> [* | to]
# How far the ranges from the one at from on go that fit in 64 values.
word __is-near
    let spans from in
        spans from list-get 0 list-get let lo in
            from while dup spans list-length < if spans over list-get 1 list-get lo - 64 u< else 0 end do 1 + end
        end
    end
end
compile-only

#__is-tests [*, name | spans] -> [* | tests]
# The code of each test that the ranges take.
word __is-tests
    list-new let name spans out in
        0 while dup spans list-length < do
            let i in
                spans i __is-near let to in
                    to i - 4 >= if
                        out name spans i to __is-bits list-append drop to
                    else
                        out name spans i list-get dup 0 list-get swap 1 list-get __is-range list-append drop i 1 +
                    end
                end
            end
        end
        drop out
    end
end
compile-only

#__is-put [*, out, at, parts | text] -> [*]
# A word of the code added to out, with the place of the element it is, else of
# is?.
word __is-put
    let out at parts text in
        parts list-length for i in
            parts i list-get dup token-lexeme text string-equal? if out swap list-append drop ret end drop
        end
        out at text token-with-lexeme list-append drop
    end
end
compile-only

#__is-emit [*, at, parts, tests | name] -> [*]
# The tests as the program's code.
word __is-emit
    let at parts tests name in
        tests " or " string-join
        # (after each test but the first)
        tests list-length 1 > if
            "let " name string-append " in " string-append tests 0 list-get string-append
            tests list-length 1 - for i in " " string-append tests i 1 + list-get string-append " or" string-append end
            " end" string-append nip
        end
        " " string-split list-new let ws out in
            ws list-length for i in ws i list-get let w in w string-length if out at parts w __is-put end end end
            out ct-parser-inject
        end
    end
end
compile-only

#__is-text [*, at | parts] -> [*]
# Strings: a match of them.
word __is-text
    let at parts in
        list-new at "match" token-with-lexeme list-append at "[" token-with-lexeme list-append
        parts list-length for i in
            parts i list-get dup token-lexeme let tok text in
                i 1 band if
                    text "|" string-equal? not if "is?: a string has no range" tok __is-fail end
                else
                    parts i __is-element drop
                    text "\"" string-starts-with? not if "is?: all elements are strings, or none is" tok __is-fail end
                end
                tok list-append
            end
        end
        parts list-length 1 band not if parts parts list-length __is-element drop end
        "] => 1 [ _ ] => 0 end" " " string-split let ws in
            ws list-length for i in at ws i list-get token-with-lexeme list-append end
        end
        ct-parser-inject
    end
end
compile-only

#__is-numbers [*, at | parts] -> [*]
# Numbers, characters and names.
word __is-numbers
    "is" gensym list-new list-new 0 let at parts name spans named i in
        begin
            parts i __is-element let tok in
                parts i 1 + ".." __is-part? if
                    parts i __is-end parts i 2 + __is-end let lo hi in
                        lo hi > if "is?: nothing is in this range: its first end is the greater one" tok __is-fail end
                        spans lo hi __is-add
                    end
                    i 3 + i!
                else
                    tok token-lexeme "\"" string-starts-with? if "is?: all elements are strings, or none is" tok __is-fail end
                    tok token-lexeme __is-value if spans swap dup __is-add
                    else drop named name " " string-append tok token-lexeme string-append " ==" string-append list-append drop end
                    i 1 + i!
                end
            end
            i parts list-length >= if break end
            parts i "|" __is-part? not if "is?: a | belongs between two elements" parts i list-get __is-fail end
            i 1 + i!
        again
        name spans __is-tests named list-extend let tests in
            tests list-length 1 == if
                # (the value is where the name would be)
                tests 0 tests 0 list-get name string-length 1 + tests 0 list-get string-length string-slice list-set drop
            end
            at parts tests name __is-emit
        end
    end
end
compile-only

#is? [*, x | [elements]] -> [* | flag]
# Whether the value is one of the elements: `c is? ['0'..'9' | '-']`.
word is?
    ct-parser-current let at in
        ct-parser-eof? if 0 else 0 ct-parser-peek token-lexeme "[" string-equal? end
        not if "is? needs its elements after it: c is? ['a'..'z' | '_']" at __is-fail end
        ct-parser-consume drop
        "[" "]" ct-parser-collect-balanced not if "is?: no ] ends its elements" at __is-fail end
        __is-parts let parts in
            parts 0 __is-element token-lexeme "\"" string-starts-with?
            if at parts __is-text else at parts __is-numbers end
        end
    end
end
immediate compile-only
