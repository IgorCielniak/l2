# lang/foreach - the loop over what a value holds, and how it goes over a type of yours
#
#   people foreach let p:Person in p.name@ puts end end
#   ages foreach let name:str age in name write_buf " " write_buf age puti cr end end
#   days foreach i in i puti " " write_buf puti cr end
#   0 10 range i in i puti cr end
#
# The libraries with lists, maps, sets and queues import this file and say how foreach goes
# over their types.  `each-with` says it for one of yours:
#
#   each-with TYPE LEN GET      LEN leaves how many elements it has, GET ([*, xs | i]) the
#                               element i
#   each-with TYPE NEXT         NEXT ([* | xs]) leaves the next value and 1, or only 0 at the
#                               end: for what is used up, a reader or a generator
#   each-with TYPE by STEP      STEP ([*, xs | at]) leaves the value at the place `at`, the
#                               place after it and 1, or only 0 at the end.  A place is a cell, 0
#                               at first; what else it is STEP says: an index, an address
#   each-with TYPE through START [FREE]
#                               START ([* | xs]) makes something of the value that has an
#                               each-with itself; FREE takes that at the end, also after a
#                               break, a ret or a throw
#
# GET, NEXT and STEP may leave more than one value: a map's leave the key and the value, and
# `let k v in` names them.  A type with parameters may have one each-with for all, `Map`, and
# others for some, `Map(str any)`.

import core/core.sl
import ct_store.sl
import short_circuit.sl

# The tokens up to the `end` closing the block (nested blocks included, those of
# words that register as block openers too).
[*] -> [* | body:any]
word __fw-collect-body
    ct-parser-collect-block not if
        "unterminated 'foreach' or 'range' block (missing 'end')" ct-parser-error
    end
end
compile-only

# The new token keeps the template token's origin.
[*, out:a, template:any | lexeme:any] -> [* | out:a]
word __fw-append-lex-at
    token-with-lexeme
    list-append
end
compile-only

# Appends the space-separated words of text to out as tokens, each with the
# template token's origin.
[*, out:a, tpl:any | text:any] -> [* | out:a]
word __fw-append-words
    " " string-split
    let out_ tpl words in
        0 while dup words list-length < do
            out_ tpl 2 pick words swap list-get __fw-append-lex-at out_!
            1 +
        end
        drop out_
    end
end
compile-only

# `NAME in` after the block's word: its name's token, both read (nil when
# the block has no name: nothing read).
[*] -> [* | name:any]
word __fw-named
    0 ct-parser-peek dup nil? if exit end
    1 ct-parser-peek dup nil? if drop drop nil exit end
    token-lexeme "in" string-equal? not if drop nil exit end
    dup token-lexeme identifier? not if drop nil exit end
    ct-parser-consume drop ct-parser-consume drop
end
compile-only

# The loop over what has a length, read by len_word, and elements by their
# index, which get_word ([*, list | i]) pushes; name: the index's token, or nil.
[*, len_word:any, get_word:any, tpl:any, name:any | body:any] -> [*]
word __fe-counted
    let lenw getw tpl name body in
        list-new tpl
        name nil? if
            "0 let __fe_a __fe_i in while __fe_i __fe_a " lenw string-append
            " < do __fe_a __fe_i " string-append getw string-append
            " __fe_i 1 + __fe_i!" string-append
            __fw-append-words
            body list-extend
            tpl "end end" __fw-append-words
        else
            "let __fe_a in __fe_a " lenw string-append " for" string-append
            __fw-append-words
            name list-append
            tpl "in __fe_a " name token-lexeme string-append " " string-append
            getw string-append __fw-append-words
            body list-extend
            tpl "end end" __fw-append-words
        end
        ct-parser-inject
    end
end
compile-only

# The loop over an Arr: its data and its length are read once.
[*, tpl:any | body:any] -> [*]
word __fe-cells
    let tpl body in
        list-new tpl
        "dup 8 + swap @ 0 swap let __fe_d __fe_i __fe_n in while __fe_i __fe_n < do __fe_d __fe_i 8 * + @ 1 __fe_i+!"
        __fw-append-words
        body list-extend
        tpl "end end" __fw-append-words
        ct-parser-inject
    end
end
compile-only

# The loop over what gives one value after the other: pull_word ([* | it]) leaves
# the next and 1, or only 0.
[*, pull_word:any, tpl:any | body:any] -> [*]
word __fe-pulled
    let pull tpl body in
        list-new tpl "let __fe_g in while __fe_g " pull string-append " do" string-append __fw-append-words
        body list-extend
        tpl "end end" __fw-append-words
        ct-parser-inject
    end
end
compile-only

# The loop over what gives its elements by a place in it: step_word ([*, xs | at], at 0 at
# first) leaves the values there, where to go on and 1, or only 0.
[*, step_word:any, tpl:any | body:any] -> [*]
word __fe-stepped
    let step tpl body in
        list-new tpl "0 as any let __fe_a __fe_at in while __fe_a __fe_at " step string-append " do __fe_at!" string-append __fw-append-words
        body list-extend
        tpl "end end" __fw-append-words
        ct-parser-inject
    end
end
compile-only

# The loop over what start_word ([* | xs] -> [* | it]) makes of it, of a type with an
# each-with of its own; free_word (nil: none) takes that at the end, however the loop is left.
[*, start_word:any, free_word:any, tpl:any, name:any | body:any] -> [*]
word __fe-through
    let start free_ tpl name body in
        list-new tpl
        start " let __fe_t in " string-append
        free_ nil? not if "defer __fe_t " string-append free_ string-append " end " string-append end
        "__fe_t foreach" string-append __fw-append-words
        name nil? not if name list-append tpl "in" __fw-append-words end
        body list-extend
        tpl "end end" __fw-append-words
        ct-parser-inject
    end
end
compile-only

# A type as it is written, `List` or `List(str)`, read: its full name.
[*] -> [* | name:any]
word __fe-type
    ct-parser-consume token-lexeme
    0 ct-parser-peek token-lexeme "(" string-equal? if
        begin
            ct-parser-consume token-lexeme let w in
                w string-append
                w ")" string-equal? if break end
                0 ct-parser-peek token-lexeme ")" string-equal? w "(" string-equal? or not if " " string-append end
            end
        again
    end
    dup ct-kind-info dup nil? if drop "'" swap string-append "' is no type" string-append ct-parser-error end
    nip "name" map-get drop
end
compile-only

# How foreach goes over a type (see the top of the file): the words after it, kept.
[*] -> [*]
word each-with
    ct-parser-current token-line __fe-type let line type in
        list-new
        begin
            0 ct-parser-peek dup nil? if drop break end
            token-line line != if break end
            ct-parser-consume token-lexeme list-append
        again
        "foreach " type string-append swap ct-store-set
    end
end
immediate
compile-only

# The names of a type's parameters, `str` and `List(int)` of `Map(str List(int))`.
[* | type:any] -> [* | params:any]
word __fe-params
    list-new 0 "" let type params depth word_ in
        type "(" string-split 0 list-get string-length let open in
            open type string-length == if params exit end
            type open 1 + type string-length 1 - string-slice " " string-split let parts in
                parts list-length for i in
                    parts i list-get let part in
                        part "" string-equal? if continue end
                        word_ "" string-equal? if part else word_ " " string-append part string-append end word_!
                        part "(" string-split list-length part ")" string-split list-length - depth+!
                        depth 0 == if params word_ list-append drop "" word_! end
                    end
                end
            end
        end
        params
    end
end
compile-only

# The each-with of a type, or of the one that has `any` for its last parameters (nil: none).
[* | type:any] -> [* | way:any]
word __fe-way-of
    dup __fe-params let type params in
        "foreach " type string-append ct-store-get if exit end drop
        params list-length let n in
            while n 0 > do
                -1 n+!
                "foreach " type "(" string-split 0 list-get string-append "(" string-append
                params list-length for i in
                    i 0 > if " " string-append end
                    i n < if params i list-get else "any" end string-append
                end
                ")" string-append ct-store-get if exit end drop
            end
        end
        nil
    end
end
compile-only

# How foreach goes over the type of that name, or over what it is made of: the
# words of its each-with (nil: it has none).
[* | type:any] -> [* | way:any]
word __fe-way
    begin
        let type in
            type nil? if nil exit end
            type __fe-way-of dup nil? not if exit end drop
            type ct-kind-info dup nil? if exit end
            "base" map-get drop
            dup type string-equal? if drop nil exit end
        end
    again
end
compile-only

# `xs foreach ... end` runs the body once per element of xs, first to last,
# with the element on top of the stack; the body takes it and sees the
# caller's stack under it.  `xs foreach let p:Person in ... end end` names the
# element, `xs foreach i in ... end` the index.
#
# The type of xs says which words read it (see each-with).  Where the
# type is not known `xs as List foreach` says it.
#
# xs and the index are let locals of the loop's own: `ret`, `break` and
# `continue` work as in any let block (nothing to drop), and r@ in the body
# reads that frame, not the counter of a `for` around the loop.  The length
# is read at each turn (but an Arr's), so the body may push to or pop from xs;
# with a named index it is read once.
[*] -> [*]
word foreach
    # (the token anchors the generated ones, taken before the body is read)
    0 ct-kind-top ct-parser-current
    let type tpl in
        type __fe-way let way in
            way nil? if
                type nil? or-if type "ptr" string-equal? end if "foreach does not know the type of what it goes over: say it, `xs as List foreach` or `let xs:List in`"
                else "foreach cannot go over a '" type string-append "': its library has no `each-with` for it (`xs as List foreach` when it is a list)" string-append end
                ct-parser-error
            end
            __fw-named __fw-collect-body let name body in
                way 0 list-get let first in
                    first "through" string-equal? if
                        way 1 list-get way list-length 2 > if way 2 list-get else nil end tpl name body __fe-through
                        exit
                    end
                    way list-length 1 == first "by" string-equal? or if
                        name nil? not if "a '" type string-append "' has no index: `foreach let x in ... end end`" string-append ct-parser-error end
                        first "by" string-equal? if way 1 list-get tpl body __fe-stepped else first tpl body __fe-pulled end
                    elif name nil? and-if first "arr_len" string-equal? end if tpl body __fe-cells
                    else first way 1 list-get tpl name body __fe-counted end
                end
            end
        end
    end
end
immediate
compile-only
# (a generator, or a stream, gives its next value by a word that may throw)
throws

# `lo hi range NAME in ... end` runs the body with NAME lo, lo+1, ... hi-1 (not
# at all when hi <= lo): a for loop of hi - lo turns, with hi kept on the
# return stack under its counter.
[*] -> [*]
word range
    ct-parser-current __fw-named
    dup nil? if "'range' needs a name for its index: `lo hi range NAME in ... end`" ct-parser-error end
    __fw-collect-body
    let tpl name body in
        list-new tpl "dup >r swap - __for_kept for" __fw-append-words
        name list-append
        tpl "in" __fw-append-words
        body list-extend
        tpl "end rdrop" __fw-append-words
        ct-parser-inject
    end
end
immediate
compile-only

# foreach and range open blocks that `end` closes: the compiler's scans ahead
# for an `end` (an else-if chain's, a let's) count them as such.
[*] -> [*]
word __fw-register
    "foreach" ct-parser-register-block-opener
    "range" ct-parser-register-block-opener
end
immediate
compile-only
__fw-register
