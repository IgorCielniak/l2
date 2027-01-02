# lang/is.sl - is?: whether a value is one of some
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
import ../stdlib.sl
import short_circuit.sl

# x - lo, which wraps around for an x far below (--check-overflow says nothing).
[*, x:int | lo:int] -> [* | n:int]
inline word _is_from - end wrapping

# The escapes of one character, and their codes.
const __IS_ESCAPES "n t r 0 e a b f v \\ ' \""
const __IS_ESCAPED "10 9 13 0 27 7 8 12 11 92 39 34"

# An error at the token.
[*, message:any | token:any] -> [*]
word __is-fail
    let msg tok in
        "error" "is-invalid" "ct_diagnostic" nil msg tok token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

# A number's or a character's value.
[* | text:any] -> [*, value:any | found:any]
word __is-value
    dup "'" string-starts-with? not if try-string>int ret end
    1 -1 string-slice let c in
        c "\\" string-starts-with? not if c "" source-cursor-new source-cursor-read nip 1 ret end
        c string-length 2 == if
            __IS_ESCAPES " " string-split c 1 2 string-slice list-find
            if __IS_ESCAPED " " string-split swap list-get try-string>int else 0 end
        else
            # (\xHH, \u{H...})
            "0x" c "\\x" string-starts-with? if c 2 4 else c 3 -1 end string-slice string-append try-string>int
        end
    end
end
compile-only

# The elements, | and .. of the tokens between [ and ], each a token of its own.
[* | tokens:any] -> [* | parts:any]
word __is-parts
    list-new let toks out in
        toks list-length for i in
            toks i list-get dup token-lexeme let tok text in
                # (most are one element or a | already)
                text "|" string-equal? or-if text ".." string-contains? text "|" string-contains? or not end
                or-if "'\"" text 0 1 string-slice string-contains? end if out tok list-append drop
                else
                    text "|" " | " string-replace ".." " .. " string-replace " " string-split let ws in
                        ws list-length for k in
                            ws k list-get dup string-length if out swap tok swap token-with-lexeme list-append end drop
                        end
                    end
                end
            end
        end
        out
    end
end
compile-only

# The i-th part's text, "" after the last.
[*, parts:any | i:int] -> [* | text:any]
word __is-at
    let parts i in i parts list-length < if parts i list-get token-lexeme else "" end end
end
compile-only

# The text of the element the i-th part is; an error when it is none.
[*, parts:any | i:int] -> [* | text:any]
word __is-element
    2dup __is-at let parts i text in
        # (one test for the common case, an element)
        text string-length 3 < and-if "|.._*" text string-contains? end if
            text string-length 0 == if "is?: an element is missing at the end of its [ ]" ct-parser-current __is-fail end
            text "|" string-equal? text ".." string-equal? or if
                "is?: an element is missing before '" text string-append "'" string-append parts i list-get __is-fail
            end
            text "_" string-equal? text "*" string-equal? or if
                "is?: '" text string-append "' fits every value: write what it is to be" string-append parts i list-get __is-fail
            end
        end
        text
    end
end
compile-only

# The value of a range's end.
[*, parts:any | i:int] -> [* | value:any]
word __is-end
    2dup __is-element let parts i text in
        text __is-value not if
            "is?: a range's ends are numbers or characters, not '" text string-append "'" string-append parts i list-get __is-fail
        end
    end
end
compile-only

# A range put in its place among the others (each a list of its two ends, in
# order), joined with those it touches.
[*, spans:any, lo:any | hi:any] -> [*]
word __is-add
    0 let spans lo hi i in
        while i spans list-length < do
            spans i list-get dup 0 list-get swap 1 list-get let a b in
                b lo 1 - < if 1 i+! continue end
                hi 1 + a < if break end
                a lo min lo! b hi max hi!
                spans i list-remove 2drop
            end
        end
        spans i list-new lo list-append hi list-append list-insert drop
    end
end
compile-only

[* | name:any] -> [*]
word __is-word "word" swap ct-op-emit end
compile-only

[* | n:int] -> [*]
word __is-number "literal" swap ct-op-emit end
compile-only

# lo taken off the value.
[* | lo:any] -> [*]
word __is-from dup if __is-number "_is_from" __is-word else drop end end
compile-only

# The test for one range.
[* | span:any] -> [*]
word __is-range
    dup 0 list-get swap 1 list-get let lo hi in
        lo hi == if lo __is-number "==" __is-word
        else lo __is-from hi lo - 1 + __is-number "u<" __is-word end
    end
end
compile-only

# The test for the ranges from..to-1, all in 64 values from the first one's start
# on, by a bit of a constant.
[*, spans:any, from:any | to:any] -> [*]
word __is-bits
    0 let spans from to mask in
        spans from list-get 0 list-get let lo in
            while from to < do
                spans from list-get 1 list-get 1 + spans from list-get 0 list-get
                while 2dup > do 1 over lo - shl mask bor mask! 1 + end
                2drop 1 from+!
            end
            lo __is-from
            "dup" __is-word 64 __is-number "u<" __is-word
            "swap" __is-word mask __is-number "swap" __is-word "shr" __is-word "band" __is-word
        end
    end
end
compile-only

# How far the ranges from the one at from on go that one test of a bit takes: four
# or more within 64 values, else the one.
[*, spans:any | from:any] -> [* | to:any]
word __is-near
    dup let spans from to in
        spans from list-get 0 list-get 63 + let last in
            while to spans list-length < and-if spans to list-get 1 list-get last <= end do 1 to+! end
        end
        to from - 4 >= if to else from 1 + end
    end
end
compile-only

# The word that gets the value for the k-th of some tests, the last one taking it.
[*, k:any | last:any] -> [* | name:any]
word __is-copy
    let k last in last if "swap" elif k if "over" else "dup" end end
end
compile-only

# The program's code: the ranges' tests, and those of the elements that are names (their
# tokens, for their places).
[*, at:any, spans:any | named:any] -> [*]
word __is-emit
    0 0 list-new let at spans named i k out in
        while i spans list-length < do
            spans list-length i - 4 >= if spans i __is-near else i 1 + end let to in
                named list-length 0 == to spans list-length == and let last in
                    k 0 == last and not if k last __is-copy __is-word end
                    to i 1 + == if spans i list-get __is-range else spans i to __is-bits end
                    k if "or" __is-word end
                end
                to i! 1 k+!
            end
        end
        named list-length for i in
            i 1 + named list-length == let last in
                k 0 == last and not if out at k last __is-copy token-with-lexeme list-append drop end
                out named i list-get list-append at "==" token-with-lexeme list-append drop
                k if out at "or" token-with-lexeme list-append drop end
            end
            1 k+!
        end
        named list-length if out ct-parser-inject end
    end
end
compile-only

# The words of the text added to out, at the place of the token at.
[*, out:any, at:any | text:any] -> [*]
word __is-put
    " " string-split let out at ws in
        ws list-length for i in out at ws i list-get token-with-lexeme list-append drop end
    end
end
compile-only

# Strings: a match of them.
[*, at:any | parts:any] -> [*]
word __is-text
    list-new let at parts out in
        out at "match [" __is-put
        parts list-length 1 bor for i in
            i 1 band if parts i __is-at "|" string-equal? not if "is?: a string has no range" parts i list-get __is-fail end
            elif parts i __is-element "\"" string-starts-with? not if
                "is?: all elements are strings, or none is" parts i list-get __is-fail
            end
            out parts i list-get list-append drop
        end
        out at "] => 1 [ _ ] => 0 end" __is-put
        out ct-parser-inject
    end
end
compile-only

# Numbers, characters and names.
[*, at:any | parts:any] -> [*]
word __is-numbers
    list-new list-new 0 let at parts spans named i in
        begin
            parts i __is-element parts i list-get let text tok in
                parts i 1 + __is-at ".." string-equal? if
                    parts i __is-end parts i 2 + __is-end let lo hi in
                        lo hi > if "is?: nothing is in this range: its first end is the greater one" tok __is-fail end
                        spans lo hi __is-add
                    end
                    2 i+!
                else
                    text "\"" string-starts-with? if "is?: all elements are strings, or none is" tok __is-fail end
                    text __is-value if spans swap dup __is-add else drop named tok list-append drop end
                end
            end
            1 i+!
            i parts list-length >= if break end
            parts i __is-at "|" string-equal? not if "is?: a | belongs between two elements" parts i list-get __is-fail end
            1 i+!
        again
        at spans named __is-emit
    end
end
compile-only

# The code for two numbers or characters apart, the commonest list by far; anything
# else is not done.
[* | tokens:any] -> [* | done:any]
word __is-two?
    let toks in
        toks list-length 3 == and-if toks 1 list-get token-lexeme "|" string-equal? end not if 0 ret end
        toks 0 list-get token-lexeme __is-value not if drop 0 ret end
        toks 2 list-get token-lexeme __is-value not if 2drop 0 ret end
        2dup min -rot max let lo hi in
            hi lo 1 + <= if 0 ret end
            "dup" __is-word lo __is-number "==" __is-word
            "swap" __is-word hi __is-number "==" __is-word "or" __is-word
        end
    end
    1
end
compile-only

# Whether the value is one of the elements: `c is? ['0'..'9' | '-']`.
[* | any] -> [* | bool]
word is?
    ct-parser-current let at in
        ct-parser-eof? if "" else 0 ct-parser-peek token-lexeme end "[" string-equal?
        not if "is? needs its elements after it: c is? ['a'..'z' | '_']" at __is-fail end
        ct-parser-consume drop
        "[" "]" ct-parser-collect-balanced not if "is?: no ] ends its elements" at __is-fail end
        dup __is-two? if drop ret end
        __is-parts let parts in
            at parts parts 0 __is-element "\"" string-starts-with? if __is-text else __is-numbers end
        end
    end
end
immediate compile-only
