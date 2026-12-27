# match_name - match clauses that name the value
#
#   match
#       ['0'..'9' c] => c '0' -
#       ["yes" | "on" s] => s puts 1
#       [* n] when n 900 >= => n 900 -
#       [_ n] => n
#   end
#
# A name after a clause's pattern is a local with the value matched, in the
# clause's body and in its guard, which then gets no copy of the value on the
# stack.  A match on strings gives a str (s, s.ptr, s.len).  `c:KIND` gives it a
# kind.  The value is computed once.
#
# A match with such a clause is compiled as
#   let M in M match ['0'..'9'] => M let c in c '0' - end ... end end
# (M a fresh name).  A match without one, a match on a variant (its names are
# the case's fields) and a match of compile-time code stay as they are.
import stdlib.sl
import ct_store.sl
import short_circuit.sl

#__mn-lexeme [*, toks | k:int] -> [* | text]
# The text of the k-th token, "" outside the list.
word __mn-lexeme
    let toks k in
        k 0 < k toks list-length >= or if "" ret end
        toks k list-get token-lexeme
    end
end
compile-only

#__mn-name [* | lexeme] -> [* | name]
# The name in NAME or NAME:KIND, "" when it is neither.
word __mn-name
    ":" string-split 0 list-get dup identifier? not if drop "" end
end
compile-only

#__mn-joins? [* | lexeme] -> [* | flag]
# What stands between a pattern's elements, or in a range.
word __mn-joins? "| .. ," " " string-split swap list-contains? end
compile-only

#__mn-named? [* | pat] -> [* | flag]
# Whether the pattern (its tokens) ends in a name: after an element, that is
# not after a | or in a range.
word __mn-named?
    let pat in
        pat list-length 2 < if 0 ret end
        pat pat list-length 2 - __mn-lexeme
        __mn-joins? if 0 ret end
        pat pat list-length 1 - __mn-lexeme
        dup "_" string-equal? if drop 0 ret end
        __mn-name string-length 0 >
    end
end
compile-only

#__mn-variant? [* | pat] -> [* | flag]
# Whether the pattern starts with a case of one of enum.sl's variants.
word __mn-variant?
    "enum.case:" swap 0 __mn-lexeme string-append ct-store-get not if drop 0 ret end
    "enum.type:" swap string-append ct-store-get not if drop 0 ret end
    "form" map-get drop "variant" string-equal?
end
compile-only

#__mn-find [*, toks, k | text] -> [* | at:int]
# The place of the first token from the k-th on that is text, or -1.
word __mn-find
    let toks k text in
        while k toks list-length < do
            toks k __mn-lexeme text string-equal? if k ret end
            k 1 + k!
        end
        -1
    end
end
compile-only

#__mn-clause [*, toks | open:int] -> [* | clause]
# The clause whose `[` is token open: its pattern (a list of tokens) and the
# places of its `[`, its `]` and its `=>`; nil when it is none.
word __mn-clause
    let toks open in
        toks open "]" __mn-find
        let close in
            close 0 < if nil ret end
            toks close 1 + __mn-lexeme
            dup "=>" string-equal? swap "when" string-equal? or not if nil ret end
            list-new toks open 1 + close list-slice list-append open list-append close list-append
            toks close "=>" __mn-find list-append
        end
    end
end
compile-only

#__mn-clauses [* | toks] -> [* | clauses]
# The clauses of a match: toks are its tokens after `match`, the next ones the
# parser reads.  A match inside is passed over.
word __mn-clauses
    0 list-new ct-parser-checkpoint
    let toks at out back in
        while at toks list-length < do
            toks at __mn-lexeme
            let lx in
                lx "match" string-equal? if
                    # (the parser knows its end)
                    at 1 + for ct-parser-consume drop end
                    ct-parser-collect-block drop list-length 1 + at + at!
                    back ct-parser-restore drop
                elif lx "[" string-equal? if
                    toks at __mn-clause
                    let c in
                        c nil? not if out c list-append drop c 2 list-get at! end
                    end
                end
            end
            at 1 + at!
        end
        out
    end
end
compile-only

#__mn-value? [* | lexeme] -> [* | flag]
# A number or a character: no name is in it.
word __mn-value?
    dup string-length 0 == if drop 1 ret end
    0 1 string-slice "0123456789'" swap string-contains?
end
compile-only

#__mn-uses? [*, toks, from, to | name] -> [* | flag]
# Whether one of the tokens from..to has the name in it (`c`, `c!`, `s.len`, or
# a string with `{c}`).
word __mn-uses?
    let toks from to name in
        while from to < do
            toks from __mn-lexeme let lx in lx name string-contains? and-if lx __mn-value? not end if 1 ret end end
            from 1 + from!
        end
        0
    end
end
compile-only

#__mn-put [*, out, at | text] -> [*]
# The text's words added to out, each a token at the place of the token at.
word __mn-put
    " " string-split
    let out at ws in
        ws list-length for i in out at ws i list-get token-with-lexeme list-append drop end
    end
end
compile-only

#__mn-copy [*, out, toks, from | to] -> [*]
# The tokens from..to added to out.
word __mn-copy
    let out toks from to in
        while from to < do out toks from list-get list-append drop from 1 + from! end
    end
end
compile-only

#__mn-let [*, name | text:int] -> [* | text]
# `let NAME in`, a str's when text.
word __mn-let
    let name text in
        text name ":" string-contains? not and if name ":str" string-append name! end
        "let " name string-append " in" string-append
    end
end
compile-only

#__mn-of [* | clause] -> [* | text]
# What the clause names the value (NAME or NAME:KIND), "" when it does not.
word __mn-of
    0 list-get
    let pat in pat __mn-named? if pat pat list-length 1 - __mn-lexeme else "" end end
end
compile-only

#__mn-stop [*, toks, cs | k:int] -> [* | at:int]
# Where the k-th clause's code ends.
word __mn-stop
    let toks cs k in
        k 1 + cs list-length < if cs k 1 + list-get 1 list-get else toks list-length end
    end
end
compile-only

#__mn-shared [*, toks | cs] -> [* | text]
# The name for the match's own let: the first clause's that has one, so that
# the clauses with the same one need no other, or a fresh name when a clause
# that does not give the value this name has it in its code.
word __mn-shared
    ""
    let toks cs shared in
        cs list-length for k in
            shared string-length 0 == if cs k list-get __mn-of shared! end
        end
        cs list-length for k in
            cs k list-get __mn-of shared string-equal? not
            and-if toks cs k list-get 2 list-get toks cs k __mn-stop shared __mn-name __mn-uses? end if
                "match_value" gensym ret
            end
        end
        shared
    end
end
compile-only

#__mn-guard [*, out, toks, close, arrow | how] -> [*]
# A guard (from the `when` after the `]` at close to the `=>`) added to out;
# how: "" as it is, or what takes the copy of the value the match gives it.
word __mn-guard
    let out toks close arrow how in
        out toks close 1 + close 2 + __mn-copy
        how string-length 0 > if out toks close list-get how __mn-put end
        out toks close 2 + arrow __mn-copy
        how "let " string-starts-with? if out toks close list-get "end" __mn-put end
    end
end
compile-only

#__mn-arm [*, out, toks, clause, stop, shared, own | text:int] -> [*]
# A clause (its code up to stop) added to out, the value's name (own, "" for
# none) as a let, or as the match's own let has it.
word __mn-arm
    let out toks c stop shared own text in
        c 1 list-get c 2 list-get c 3 list-get
        let open close arrow in
            own string-length 0 == if out toks open stop __mn-copy ret end
            out toks open close 1 - __mn-copy
            out toks close close 1 + __mn-copy
            toks close 1 - list-get own __mn-name own shared string-equal? not
            let nt name let_ in
                close 1 + arrow < if
                    toks close arrow name __mn-uses?
                    let used in
                        out toks close arrow
                        let_ used and if own text __mn-let elif text if "2drop" else "drop" end
                        __mn-guard
                        used if toks arrow stop name __mn-uses? let_ and let_! end
                    end
                end
                out toks arrow arrow 1 + __mn-copy
                let_ if out nt shared __mn-name " " string-append own text __mn-let string-append __mn-put end
                out toks arrow 1 + stop __mn-copy
                let_ if out nt "end" __mn-put end
            end
        end
    end
end
compile-only

#__mn-text? [* | clauses] -> [* | flag:int]
# Whether the match is one on strings.
word __mn-text?
    let cs in
        cs list-length for k in
            cs k list-get 0 list-get
            let pat in pat list-length for i in pat i __mn-lexeme "\"" string-starts-with? if 1 ret end end end
        end
        0
    end
end
compile-only

#__mn-write [*, tok, toks | clauses] -> [* | out]
# The match (its token tok, those after it toks) with its names as lets.
word __mn-write
    dup __mn-text? list-new
    let tok toks cs text out in
        toks cs __mn-shared
        let shared in
            out tok shared text __mn-let " " string-append shared __mn-name string-append __mn-put
            out tok list-append drop
            out toks 0 cs 0 list-get 1 list-get __mn-copy
            cs list-length for k in
                out toks cs k list-get toks cs k __mn-stop shared cs k list-get __mn-of text __mn-arm
            end
        end
        out tok "end end" __mn-put
        out
    end
end
compile-only

#__mn-any? [* | clauses] -> [* | flag]
# Whether one of the clauses names the value; a match on a variant has none.
word __mn-any?
    0
    let cs named in
        cs list-length for k in
            cs k list-get 0 list-get
            let pat in
                pat __mn-variant? if 0 ret end
                pat __mn-named? if 1 named! end
            end
        end
        named
    end
end
compile-only

#__mn-check [* | clauses] -> [*]
# An error at a clause with two names.
word __mn-check
    let cs in
        cs list-length for k in
            cs k list-get 0 list-get
            let pat in
                pat __mn-named? pat list-length 3 >= and
                and-if pat pat list-length 3 - __mn-lexeme __mn-joins? not end if
                    "a match clause gives the value one name: '" pat pat list-length 1 - __mn-lexeme string-append
                    "' is one too many" string-append
                    pat pat list-length 1 - list-get dup token-line swap token-column ct-parser-error-at
                end
            end
        end
    end
end
compile-only

#__mn-ct? [*] -> [* | flag]
# Whether the definition around is compile-time code (`end immediate`, `end
# compile-only`), whose match reads tokens.  The parser is moved.
word __mn-ct?
    "" let before in
        while ct-parser-eof? not do
            ct-parser-consume token-lexeme
            let lx in
                lx "word" string-equal? if 0 ret end
                before "end" string-equal? and-if "immediate compile-only" " " string-split lx list-contains? end if 1 ret end
                lx "inline" string-equal? not if lx before! end
            end
        end
    end
    0
end
compile-only

#__mn-last [*, toks | end:int] -> [* | at:int]
# The parser's position after the last `]` of toks, whose `end` ends at end; 0 when
# they have none.
word __mn-last
    let toks end_ in
        toks list-length for
            toks r@ 1 - list-get token-lexeme "]" string-equal? if end_ 1 - toks list-length - r@ + ret end
        end
    end
    0
end
compile-only

#__mn-ahead? [* | last:int] -> [* | flag]
# Whether a pattern up to the position last has a name.  (Most matches have
# none: this is all that is done for them.  What is after the match is not
# read: its next `]` may be far.)
word __mn-ahead?
    let last in
        while ct-parser-get-pos last < do "]" ct-parser-collect-until drop __mn-named? if 1 ret end end
    end
    0
end
compile-only

#_mn-at-match [* | tok] -> [* | handled]
# At `match` (consumed): a match with a clause that names the value is written
# anew.
word _mn-at-match
    0 ct-parser-peek dup nil? if 2drop 0 ret end
    token-lexeme "[" string-equal? not if drop 0 ret end
    ct-parser-checkpoint
    let tok back in
        ct-parser-collect-block ct-parser-get-pos
        let toks found end_ in
            back ct-parser-restore drop
            found and-if toks end_ __mn-last __mn-ahead? end
            back ct-parser-restore drop
            not if 0 ret end
            toks __mn-clauses
            let cs in
                cs __mn-any? not if 0 ret end
                __mn-ct? back ct-parser-restore drop if 0 ret end
                cs __mn-check
                toks list-length 1 + for ct-parser-consume drop end
                tok toks cs __mn-write "the clauses of" "match" tok ct-parser-inject-as
            end
        end
    end
    1
end
compile-only

#__mn-hook-on [*] -> [*]
# (before enum.sl's hook, whichever file is imported first: it is to see the
# patterns without their names)
word __mn-hook-on
    "match-name" ct-lang-create if
        "match-name" "_mn-at-match" ct-lang-add-token-hook
        let h in
            h list-new "match" list-append ct-lang-set-token-hook-words drop
            h 100 ct-lang-set-token-hook-priority drop
        end
        "match-name" ct-lang-activate drop
    end
end
compile-only
compile-time __mn-hook-on
