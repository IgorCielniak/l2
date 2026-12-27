# short_circuit.sl - and-if and or-if: conditions whose second half runs only
# when it matters.
#
#   p 0 != and-if p @ 5 == end if ... end         # p @ only when p is not 0
#   n 0 == or-if text u8@ '#' == end if ... end    # text u8@ only when n is not 0
#
# `and` and `or` compute both sides.  `A and-if B end` runs B only when A is not
# 0, and is 0 else; `A or-if B end` runs B only when A is 0, and is 1 else.
# B is any code that leaves one cell.  They compile to the code of
# `A if B else 0 end` and `A if 1 else B end`.  Several
# in a row are read from left to right:
#
#   a and-if b end and-if c end or-if d end       # ((a and b) and c) or d

#__sc-has? [*, tokens | names] -> [* | flag]
# One of the tokens is one of the names.
word __sc-has?
    let toks names in
        toks list-length for i in names toks i list-get token-lexeme list-contains? if 1 ret end end
        0
    end
end
compile-only

#__sc-look [*] -> [*]
# The usual mistake, `A and-if B if`: B's own `end` left out, before the `if`
# or `do` that tests it.  The definition then has one `end` too few, an error at
# the next `word`: a note says where the `end` may be missing.  Looked for only
# when B has an `if` or a `do` in it, and where the blocks around can be counted
# (an elif's condition has an `end` less to come than blocks).
word __sc-look
    ct-control-depth 1 > if ret end
    ct-control-depth if ct-control-peek "type" ct-control-get? "elif" string-equal? if ret end end
    ct-parser-current ct-parser-checkpoint let at back in
        ct-parser-collect-block swap "if do" " " string-split __sc-has? and if
            ct-control-depth 1 + for
                ct-parser-collect-block swap "word" " " string-split __sc-has? if
                    drop
                    "note" "short-circuit-end" nil nil "is the 'end' of this '" at token-lexeme string-append
                    "' missing? It comes before the 'if' or 'do' that tests the condition" string-append
                    at token-origin list-new diagnostic-new ct-diagnostic-note
                    break
                end
                not if break end
            end
        end
        back ct-parser-restore drop
    end
end
compile-only

#and-if [*] -> [*]
# Compile time: `A and-if B end`: B when A is not 0, else 0.
word and-if
    __sc-look
    "and_if_false" ct-label-new "and_if_end" ct-label-new let no done in
        "branch_zero" no ct-op-emit
        "and-if" ct-control-frame-new
        "jump" done ct-control-add-close-op
        "label" no ct-control-add-close-op
        "literal" 0 ct-control-add-close-op
        "label" done ct-control-add-close-op
        ct-control-push
    end
end
immediate compile-only

#or-if [*] -> [*]
# Compile time: `A or-if B end`: 1 when A is not 0, else B.
word or-if
    __sc-look
    "or_if_false" ct-label-new "or_if_end" ct-label-new let no done in
        "branch_zero" no ct-op-emit
        "literal" 1 ct-op-emit
        "jump" done ct-op-emit
        "label" no ct-op-emit
        "or-if" ct-control-frame-new "label" done ct-control-add-close-op ct-control-push
    end
end
immediate compile-only

#__sc-register [*] -> [*]
word __sc-register
    "and-if" ct-parser-register-block-opener
    "or-if" ct-parser-register-block-opener
end
immediate compile-only
__sc-register
