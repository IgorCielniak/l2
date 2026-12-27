# peg - parsers made from a grammar in the source (parsing expression grammars)
#
#   import peg.sl
#
#   grammar Calc
#       skip [' '\t\n]*
#       rule line -> int = sum
#       rule sum -> int = a:product ( "+" b:product { a b + a! } / "-" b:product { a b - a! } )* { a }
#       rule product -> int = a:atom ( "*" b:atom { a b * a! } )* { a }
#       rule atom "a number" -> int = "(" sum ")" / <[0-9]+> { parse_int drop }
#   end
#
#   word main
#       "2 * (3 + 4)" Calc.parse exit_if_error puti cr      # 14
#       "2 * (3 + " Calc.parse exit_if_error drop           # line 1:10: expected a number,
#       0                                                   # got the end of the text
#   end
#
# `grammar NAME ... end`, at the top level, makes the word
#   NAME.parse   [*, text | len] -> [*, v, err | err_len]
# which reads the whole text by the first rule: v is its value, err is empty; or
# err says what is wrong and where (a new string) and v is 0. `exit_if_error`
# prints it and ends the program.
#
# A grammar has definitions, each `FORM NAME = EXPRESSION`:
#   skip EXPRESSION            what may stand between tokens: blanks, comments
#   token NAME ["what"] = E    a piece of text; no skipping inside
#   rule NAME ["what"] [-> KIND] = E
#                              E's parts may have skipped text before each; with
#                              a KIND it leaves a value of it
#   node NAME ["what"] = E     a rule that makes a node of a tree (see below)
#   operators NAME [-> KIND] = OPERAND LEVEL ...
#                              operators with precedence (see below)
# "what" is what an error calls it: `expected a number`.  The first rule, node or
# operators is the start.
#
# Expressions, the tightest first:
#   "text"  'c'       these bytes
#   [a-z0-9_]         one byte of the class, [^...] one not in it; \n \t \r \\ \]
#                     \- \xNN and the like as in a string; what the language reads in another
#                     way (a blank, a quote, #) in quotes: ['"'' '#], ["\"#"]
#   ~"text"           these bytes, a letter of a-z in either case (in a token):
#                     `token select = ~"select" ![a-z0-9_]`
#   .                 any byte
#   NAME              a token or a rule
#   ( E )
#   < E >             the text E matched, a value of the kind str (it points into
#                     the text parsed; nothing is copied)
#   { CODE }          L2 code, run when the parser comes there
#   E*  E+  E?        any number, one or more, one or none: as many as there are
#   &E  !E            what follows is E, is not E; nothing is taken
#   &{ CODE }         the code leaves a flag: goes on when it is not 0
#   NAME:E NAME:KIND:E   E's value under that name in the code after it, a local of
#                     the rule: `x x!` work.  It is 0 (or "") until it is set, and
#                     when E is optional and not there.
#   E E               one after the other
#   E / E             the first that matches, in this order: `"<" / "<="` never
#                     sees "<=" (an error here)
#
# Values.  A rule with a KIND, a token with a < > in it and a < > have one.  The
# code of an action finds the values before it that have no name on the stack,
# in order; what it leaves is the rule's value when it is the last part.  A rule
# whose last part is no action has the value of its only part with one:
# `"(" sum ")"`.  A choice has one when some way has a value and each other way
# has one or ends in an action, which leaves it then (`{ 0 }`); not when every
# way gives its value a name.
# An action runs when the parser comes to it, also when what follows it does not
# match and another way is tried then: what must not happen twice belongs at the
# end of a rule, or in a tree.  In it `peg` is the parser: `"the month is 1 to 12"
# peg peg_fail` ends the parse with that error, at the token read last.
#
# In a rule skipped text may stand before each string, class, token and < >; not
# inside a token or a < > without rules in it, and not between the repetitions of
# one class: `[0-9]+` is one number.  `![a-z]` looks at the very next byte, so
# that `"if" ![a-z]` is the word if.
#
# Operators, the weakest level first; the operands of an action are on the stack:
#   operators expr -> int = atom
#       left "+" { + } "-" { - }
#       left "*" { * } "/" { / }
#       prefix "-" { neg }
#       right "^" { pow }
#       postfix "!" { factorial }
#
# Trees.  With `node` instead of `rule` the parser makes a PegNode for each, its
# children the nodes made inside it, and NAME.parse leaves the root, whose first
# child is the start's node:
#   node.kind@     NAME.sum (a const for each), 0 for the root
#   node.text@     the text matched (addr len), of a node that is a token with a
#                  < > or a < > alone the text in that
#   node.first@  node.next@   the first child, the next of its parent (0: none)
# `operators` without a KIND make a node of theirs for each operator, its text the
# operator, its children the operands.  root peg_free frees the tree at once;
# NAME.kind_name gives a kind's name, NAME.show writes a tree as text.
#
# A value of the program's own for the actions: `grammar Ini with t:Table` makes
# NAME.parse take it on top of the text; actions use it as `t`.
#
# Left recursion (`sum = sum "+" x`) is refused with the way it goes, a repetition
# of what may be empty and an alternative that is never reached too.  Rules that
# go into themselves nest PEG_MAX_DEPTH deep (PEG_MAX_STACK bytes of the return
# stack), then the text is refused.
# Nothing is allocated but the parser itself (freed at the end), the text of an
# error and the nodes.

import stdlib.sl
import ct_store.sl
import peg_run.sl

# ---------------------------------------------------------------------------
#  Helpers of the compile-time code
# ---------------------------------------------------------------------------

#__pg-fail [*, message | token] -> [*]
# An error at the token.
word __pg-fail
    let msg tok in
        "error" "peg-invalid" "ct_diagnostic" nil msg tok token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

#__pg-get [*, map | key] -> [* | value]
word __pg-get map-get drop end
compile-only

#__pg-add [*, list | value] -> [*]
word __pg-add list-append drop end
compile-only

#__pg-join [*, nil, parts ... | last] -> [* | text]
# The strings from the nil on, joined.
word __pg-join
    begin
        swap dup nil? if drop break end
        swap string-append
    again
end
compile-only

#__pg-num [*, m | key] -> [* | text]
# The next number of that count, as text.
word __pg-num
    let m k in m k __pg-get 1 + dup m k rot map-set drop int>string end
end
compile-only

#__pg-cells [* | text] -> [*, addr:ptr | len:int]
# A compile-time string's bytes.
word __pg-cells
    8 halloc let s p in
        p s !
        p @ s string-utf8-length
        p hfree
    end
end
compile-only

#__pg-hex [* | byte:int] -> [* | value:int]
# A hexadecimal digit's value, -1: none.
word __pg-hex
    let ch in
        ch '0' >= ch '9' <= and if ch '0' - ret end
        ch 32 bor ch!
        ch 'a' >= ch 'f' <= and if ch 87 - else -1 end
    end
end
compile-only

#__pg-bytes [*, text, token | raw] -> [* | list]
# The bytes the text of a literal stands for (without its quotes); raw: of a
# class, where a - alone is -1.
word __pg-bytes
    list-new let s tok raw out in
        s __pg-cells 0 let a n i in
            while i n < do
                a i + u8@ i 1 + i! let ch in
                    ch '\\' == i n < and if
                        a i + u8@ i 1 + i! let e in
                            e 'n' == if 10
                            elif e 't' == if 9
                            elif e 'r' == if 13
                            elif e '0' == if 0
                            elif e 'e' == if 27
                            elif e 'a' == if 7
                            elif e 'b' == if 8
                            elif e 'f' == if 12
                            elif e 'v' == if 11
                            elif e 'u' == if
                                a i + n i - _str_code_point let cp k in
                                    raw if "a class is of bytes: write a byte as \\xNN, and another character as a string, in a choice" tok __pg-fail end
                                    k 0 == if "\\u needs a code point: \\u{1F600}" tok __pg-fail end
                                    i k + i!
                                    8 halloc let p in
                                        p cp utf8_encode let bytes in
                                            bytes 1 - for j in out p j + u8@ __pg-add end
                                            p bytes + 1 - u8@
                                        end
                                        p hfree
                                    end
                                end
                            elif e 'x' == i 1 + n < and if
                                a i + u8@ __pg-hex a i + 1 + u8@ __pg-hex let hi lo in
                                    hi 0 < lo 0 < or if "\\x needs two hexadecimal digits" tok __pg-fail end
                                    hi 16 * lo +
                                end
                                i 2 + i!
                            else
                                e 32 bor dup 'a' >= swap 'z' <= and if "no such escape: \\n \\t \\r \\0 \\e \\a \\b \\f \\v \\xNN \\u{N...}, or \\ before a sign" tok __pg-fail end
                                e
                            end
                        end
                    elif ch '-' == raw and if -1
                    else
                        ch 127 > raw and if "a class is of bytes: write this character as a string, in a choice" tok __pg-fail end
                        ch
                    end
                    out swap __pg-add
                end
            end
        end
        out
    end
end
compile-only

#__pg-quoted? [* | lexeme] -> [* | flag]
word __pg-quoted? dup "\"" string-starts-with? swap "'" string-starts-with? or end
compile-only

#__pg-inner [* | lexeme] -> [* | text]
word __pg-inner dup string-length 1 - 1 swap string-slice end
compile-only

# A set of bytes: 32 bytes of memory, a bit each.

#__pg-set-new [*] -> [* | set:ptr]
word __pg-set-new 32 halloc dup 32 memzero end
compile-only

#__pg-set-in? [*, set:ptr | byte:int] -> [* | flag]
word __pg-set-in? let s b in s b 3 shr + u8@ b 7 band shr 1 band end end
compile-only

#__pg-set-add [*, set:ptr | byte:int] -> [*]
word __pg-set-add let s b in s b 3 shr + dup u8@ 1 b 7 band shl bor u8! end end
compile-only

#__pg-set-range [*, set:ptr, lo:int | hi:int] -> [*]
# The bytes from lo to hi, a cell of the set at a time.
word __pg-set-range
    let s lo hi in
        4 for i in
            lo i 64 * - 0 max hi i 64 * - 63 min let from to in
                from to <= if s i 8 * + dup @ -1 from shl -1 63 to - shr band bor ! end
            end
        end
    end
end
compile-only

#__pg-low-bit [* | x] -> [* | n:int]
# The place of the lowest 1 bit of x, which is not 0.
word __pg-low-bit
    0 32 let x n step in
        while step do
            x 1 step shl 1 - band 0 == if x step shr x!  n step + n! end
            step 2 / step!
        end
        n
    end
end
compile-only

#__pg-set-or [*, set:ptr | other:ptr] -> [* | changed:flag]
word __pg-set-or
    0 let s o new in
        4 for i in
            s i 8 * + @ dup o i 8 * + @ bor dup s i 8 * + swap ! != if 1 new! end
        end
        new
    end
end
compile-only

#__pg-set-key [* | set:ptr] -> [* | text]
word __pg-set-key
    let s in nil 4 for i in s i 8 * + @ int>string "." end "" __pg-join end
end
compile-only

#__pg-set-one [* | set:ptr] -> [*, lo:int | hi:int]
# The first and last byte of a set that is one range, else -1 -1.
word __pg-set-one
    -1 -1 let s lo hi in
        4 for i in
            s i 8 * + @ let x in
                x if
                    x __pg-low-bit let l in
                        # (the 1 bits are one run when what is over them is all 0)
                        x l shr -1 bxor dup if __pg-low-bit else drop 64 end let n in
                            n 64 l - min n!
                            l n + 64 < if x l n + shr if -1 -1 ret end end
                            i 64 * l + let at in
                                lo 0 < if at lo! elif hi at 1 - != if -1 -1 ret end
                                at n + 1 - hi!
                            end
                        end
                    end
                end
            end
        end
        lo hi
    end
end
compile-only

# ---------------------------------------------------------------------------
#  Reading a grammar
# ---------------------------------------------------------------------------

#__pg-name-end [*, text | i:int] -> [* | j:int]
# Where the name that starts at i ends (i: there is none).
word __pg-name-end
    let s i in
        s string-length let n in
            while i n < if
                s i i 1 + string-slice let ch in
                    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_" ch string-contains?
                    ch string-utf8-length 1 > or
                end
            else 0 end do i 1 + i! end
            i
        end
    end
end
compile-only

#__pg-atom [*, atoms, type, text | token] -> [*]
word __pg-atom
    let out t x tok in
        out map-new "t" t map-set "x" x map-set "tok" tok map-set __pg-add
    end
end
compile-only

#__pg-split [*, atoms | token] -> [*]
# A token of the grammar cut into names, literals and signs.
word __pg-split
    let out tok in
        tok token-lexeme 0 let s i in
            s __pg-quoted? if out "str" s tok __pg-atom ret end
            s string-length let n in
                while i n < do
                    s i __pg-name-end let j in
                        j i > if
                            out "id" s i j string-slice tok i j token-slice __pg-atom
                        else
                            i 1 + j!
                            s i i 2 + string-slice "->" string-equal? if j 1 + j! end
                            s i j string-slice let x in
                                "()<>/*+?!&.=:->~" x string-contains? not if
                                    nil "'" x "' has no meaning in a grammar" __pg-join tok i j token-slice __pg-fail
                                end
                                out x x tok i j token-slice __pg-atom
                            end
                        end
                        j i!
                    end
                end
            end
        end
    end
end
compile-only

#__pg-class [*, atoms | open] -> [*]
# A class, its [ read: the set.
word __pg-class
    __pg-set-new list-new let out open set items in
        0 open token-column open token-line "[" let neg col line shown in
            # (unquoted: whether the last item was)
            1 let bare in
                begin
                    0 ct-parser-peek nil? if "this [ has no ]" open __pg-fail end
                    ct-parser-consume let tok in
                        tok token-lexeme let s in
                            s "]" string-equal? if break end
                            s __pg-quoted? not let b in
                                tok token-line line != tok token-column col 1 + != or bare b or and if
                                    "a blank in a class: write it as ' ', and the rest without blanks between" tok __pg-fail
                                end
                                b bare!
                            end
                            tok token-line line! tok token-column s string-length + 1 - col!
                            shown s string-append shown!
                            bare if
                                shown "[" s string-append string-equal? s "^" string-starts-with? and if 1 neg! s 1 s string-length string-slice s! end
                                s tok 1 __pg-bytes
                            else s __pg-inner tok 0 __pg-bytes end
                            let bs in
                                bs list-length 0 let n i in
                                    while i n < do
                                        bs i list-get let lo in
                                            lo 0 < if "- in a class stands between two bytes; the byte itself is '-' or \\-" tok __pg-fail end
                                            i 2 + n < if bs i 1 + list-get 0 < else 0 end if
                                                bs i 2 + list-get let hi in
                                                    hi lo < if "a range of a class goes from the smaller byte to the larger" tok __pg-fail end
                                                    set lo hi __pg-set-range
                                                end
                                                i 3 + i!
                                            else set lo __pg-set-add i 1 + i! end
                                        end
                                    end
                                end
                            end
                        end
                    end
                again
            end
            neg if 4 for i in set i 8 * + dup @ -1 bxor ! end end
            0 4 for i in set i 8 * + @ bor end 0 == if "a class of no byte" open __pg-fail end
            out map-new "t" "cls" map-set "x" shown "]" string-append map-set "tok" open map-set "set" set map-set __pg-add
        end
    end
end
compile-only

#__pg-code [*, atoms | open] -> [*]
# An action, its { read: its tokens.
word __pg-code
    list-new 0 let out open toks deep in
        begin
            0 ct-parser-peek nil? if "this { has no }" open __pg-fail end
            ct-parser-consume let tok in
                tok token-lexeme let s in
                    s "{" string-equal? if deep 1 + deep! end
                    s "}" string-equal? if deep 0 == if break end deep 1 - deep! end
                    s "ret" string-equal? if "an action cannot leave with `ret`" tok __pg-fail end
                    toks tok __pg-add
                end
            end
        again
        out map-new "t" "act" map-set "x" "{" map-set "tok" open map-set "code" toks map-set __pg-add
    end
end
compile-only

#__pg-read [* | at] -> [* | atoms]
# The grammar up to its `end`.
word __pg-read
    list-new let at out in
        begin
            0 ct-parser-peek nil? if "this grammar has no `end`" at __pg-fail end
            ct-parser-consume let tok in
                tok token-lexeme let s in
                    s "end" string-equal? if out "end" "end of the grammar" tok __pg-atom break end
                    s "[" string-equal? if out tok __pg-class
                    elif s "{" string-equal? if out tok __pg-code
                    elif s "->" string-equal? if
                        out "->" s tok __pg-atom
                        # (a kind, whole)
                        0 ct-parser-peek nil? not if ct-parser-consume dup token-lexeme swap let k t in out "kind" k t __pg-atom end end
                    else out tok __pg-split end
                end
            end
        again
        out
    end
end
compile-only

#__pg-peek [*, m | k:int] -> [* | atom]
# The atom k after the next (0: the next).
word __pg-peek
    let m k in
        m "atoms" __pg-get m "i" __pg-get k + over list-length 1 - min list-get
    end
end
compile-only

#__pg-is? [*, m, k:int | type] -> [* | flag]
word __pg-is? let m k t in m k __pg-peek "t" __pg-get t string-equal? end end
compile-only

#__pg-word? [*, m, k:int | names] -> [* | flag]
# Whether that atom is one of the names (a list).
word __pg-word?
    let m k names in
        m k "id" __pg-is? if names m k __pg-peek "x" __pg-get list-contains? else 0 end
    end
end
compile-only

#__pg-next [* | m] -> [* | atom]
word __pg-next let m in m 0 __pg-peek m "i" m "i" __pg-get 1 + map-set drop end end
compile-only

#__pg-want [*, m, type | what] -> [* | atom]
# The next atom, one of the type, or an error.
word __pg-want
    let m t what in
        m 0 t __pg-is? not if
            m 0 __pg-peek let a in
                nil what " expected, not '" a "x" __pg-get dup "act" string-equal? if drop "{" end "'" __pg-join a "tok" __pg-get __pg-fail
            end
        end
        m __pg-next
    end
end
compile-only

#__pg-forms [*] -> [* | names]
word __pg-forms "skip token rule node operators" " " string-split end
compile-only

#__pg-levels [*] -> [* | names]
word __pg-levels "left right prefix postfix" " " string-split end
compile-only

#__pg-node [*, kind | token] -> [* | e]
word __pg-node let k tok in map-new "k" k map-set "tok" tok map-set end end
compile-only

#__pg-stop? [* | m] -> [* | flag]
# Whether no part of a sequence comes next.
word __pg-stop?
    let m in
        m 0 "end" __pg-is? m 0 "/" __pg-is? or m 0 ")" __pg-is? or m 0 ">" __pg-is? or
        m 0 __pg-forms __pg-word? or
        m "in-operators" __pg-get if m 0 __pg-levels __pg-word? or end
    end
end
compile-only

#__pg-any-case [*, bytes | tok] -> [* | e]
# The bytes one after the other, each letter in either case.
word __pg-any-case
    list-new let bs tok parts in
        bs list-length for i in
            __pg-set-new bs i list-get let set b in
                set b __pg-set-add
                b 32 bor dup 'a' >= swap 'z' <= and if set b 32 bxor __pg-set-add end
                parts "set" tok __pg-node "set" set map-set "show" tok token-lexeme map-set __pg-add
            end
        end
        "alt" tok __pg-node "kids" list-new dup "seq" tok __pg-node "kids" parts map-set __pg-add map-set
    end
end
compile-only

#__pg-primary [* | m] -> [* | e]
word __pg-primary
    let m in
        m 0 __pg-peek dup "tok" __pg-get swap "x" __pg-get let tok x in
            m 0 "str" __pg-is? if
                m __pg-next drop
                x __pg-inner let s in
                    s "" string-equal? if "an empty string matches nothing" tok __pg-fail end
                    "lit" tok __pg-node "bytes" s tok 0 __pg-bytes map-set "show" nil "'" s "'" __pg-join map-set
                end
            elif m 0 "~" __pg-is? if
                m __pg-next drop
                m "form" __pg-get dup "token" string-equal? swap "skip" string-equal? or not if "~ stands in a token only" tok __pg-fail end
                m "str" "a string" __pg-want dup "tok" __pg-get swap "x" __pg-get __pg-inner let t s in
                    s "" string-equal? if "an empty string matches nothing" t __pg-fail end
                    s t 0 __pg-bytes t __pg-any-case
                end
            elif m 0 "cls" __pg-is? if
                "set" tok __pg-node "set" m __pg-next "set" __pg-get map-set "show" x map-set
            elif m 0 "." __pg-is? if
                m __pg-next drop
                __pg-set-new 4 for i in dup i 8 * + -1 ! end
                "set" tok __pg-node "set" rot map-set "show" "any byte" map-set
            elif m 0 "id" __pg-is? if
                m __pg-next drop "ref" tok __pg-node "name" x map-set
            elif m 0 "act" __pg-is? if
                "act" tok __pg-node "code" m __pg-next "code" __pg-get map-set
            elif m 0 "(" __pg-is? if
                m __pg-next drop m __pg-choice
                m 0 ")" __pg-is? not if "this ( has no )" tok __pg-fail end
                m __pg-next drop
            elif m 0 "<" __pg-is? if
                m __pg-next drop "text" tok __pg-node "kid" m __pg-choice map-set
                m 0 ">" __pg-is? not if "this < has no >" tok __pg-fail end
                m __pg-next drop
            else
                nil "a string, a class, a name, (, < or { expected, not '" x "'" __pg-join tok __pg-fail nil
            end
        end
    end
end
compile-only

#__pg-part [* | m] -> [* | e]
# [NAME[:KIND]:] [&|!] PRIMARY [*|+|?]
word __pg-part
    nil nil let m name kind in
        m 0 "id" __pg-is? if m 1 ":" __pg-is? else 0 end if
            m __pg-next name! m __pg-next drop
            m 0 "id" __pg-is? if m 1 ":" __pg-is? else 0 end if m __pg-next "x" __pg-get kind! m __pg-next drop end
        end
        m 0 __pg-peek let first in
            first "tok" __pg-get let tok in
                m 0 "&" __pg-is? m 0 "!" __pg-is? let yes no in
                    yes no or if m __pg-next drop end
                    m __pg-primary let e in
                        e "k" __pg-get "act" string-equal? let act in
                            m 0 "*" __pg-is? m 0 "+" __pg-is? m 0 "?" __pg-is? let star plus opt in
                                star plus or opt or if
                                    m __pg-next drop
                                    act if "an action cannot be repeated" tok __pg-fail end
                                    "rep" tok __pg-node "kid" e map-set "min" plus map-set "max" opt map-set e!
                                    m 0 "*" __pg-is? m 0 "+" __pg-is? or m 0 "?" __pg-is? or if
                                        "one of * + ? is enough" m 0 __pg-peek "tok" __pg-get __pg-fail
                                    end
                                end
                            end
                            yes no or if
                                act if e "k" "pred" map-set "neg" no map-set drop
                                else "look" tok __pg-node "kid" e map-set "neg" no map-set e! end
                            end
                            name nil? not if
                                yes no or act or if "only what has a value can have a name" name "tok" __pg-get __pg-fail end
                                name "x" __pg-get let n in
                                    n "_" string-starts-with? n "peg" string-equal? or n m "ctx" __pg-get dup nil? if drop "" end string-equal? or n identifier? not or if
                                        nil "'" n "' cannot be a value's name here" __pg-join name "tok" __pg-get __pg-fail
                                    end
                                    e "dest" n map-set "named" name "tok" __pg-get map-set "destkind" kind map-set drop
                                end
                            end
                            e
                        end
                    end
                end
            end
        end
    end
end
compile-only

#__pg-choice [* | m] -> [* | e]
# SEQUENCE / SEQUENCE ...: an alt of seqs.
word __pg-choice
    list-new let m kids in
        m 0 __pg-peek "tok" __pg-get let tok in
            begin
                m 0 __pg-peek "tok" __pg-get list-new let st parts in
                    while m __pg-stop? not do parts m __pg-part __pg-add end
                    kids "seq" st __pg-node "kids" parts map-set __pg-add
                end
                m 0 "/" __pg-is? not if break end
                m __pg-next drop
            again
            # (a choice in ( ) alone: that one)
            kids list-length 1 == if
                kids 0 list-get "kids" __pg-get let parts in
                    parts list-length 1 == if
                        parts 0 list-get dup "k" __pg-get "alt" string-equal? over "dest" map-has? not and if ret end drop
                    end
                end
            end
            "alt" tok __pg-node "kids" kids map-set
        end
    end
end
compile-only

#__pg-operators [*, m | def] -> [*]
# OPERAND LEVEL ..., after the =.
word __pg-operators
    list-new 0 let m d ops level in
        m "in-operators" 1 map-set drop
        d "operand" m "id" "the operand, a rule's or a token's name," __pg-want map-set drop
        begin
            m 0 __pg-levels __pg-word? not if break end
            level 1 + level!
            m __pg-next let lv in
                0 let some in
                    while m __pg-stop? not do
                        1 some!
                        m __pg-primary let e in
                            e "k" __pg-get "act" string-equal? if "an operator expected before its action" e "tok" __pg-get __pg-fail end
                            map-new "e" e map-set "assoc" lv "x" __pg-get map-set "level" level map-set
                            "code" m 0 "act" __pg-is? if m __pg-next "code" __pg-get else nil end map-set
                            let o in
                                d "kind" __pg-get "" string-equal? if
                                    o "code" __pg-get nil? not if "operators without `-> KIND` make nodes: no action here" e "tok" __pg-get __pg-fail end
                                elif o "code" __pg-get nil? if "an operator needs an action, as in \"+\" { + }" e "tok" __pg-get __pg-fail end
                                ops o __pg-add
                            end
                        end
                    end
                    some not if "a level of operators needs one" lv "tok" __pg-get __pg-fail end
                end
            end
        again
        level 0 == if "operators need a level: left, right, prefix or postfix" d "tok" __pg-get __pg-fail end
        m "in-operators" 0 map-set drop
        d "ops" ops map-set drop
    end
end
compile-only

#__pg-definitions [* | m] -> [*]
word __pg-definitions
    let m in
        begin
            m 0 "end" __pg-is? if break end
            m 0 __pg-forms __pg-word? not if
                nil "skip, token, rule, node or operators expected, not '" m 0 __pg-peek "x" __pg-get "'" __pg-join m 0 __pg-peek "tok" __pg-get __pg-fail
            end
            m __pg-next let form in
                form "x" __pg-get let f in
                    m "form" f map-set drop
                    f "skip" string-equal? if
                        m "skip" __pg-get nil? not if "a grammar has one skip" form "tok" __pg-get __pg-fail end
                        m 0 "=" __pg-is? if m __pg-next drop end
                        m "skip" m __pg-choice map-set drop
                    else
                        m "id" "a name" __pg-want let n in
                            n "x" __pg-get let name in
                                __pg-forms name list-contains? m "defs" __pg-get name map-has? or
                                name "parse" string-equal? or name "show" string-equal? or name "kind_name" string-equal? or if
                                    nil "'" name "' " m "defs" __pg-get name map-has? if "is defined already" else "is a name the grammar has itself" end __pg-join n "tok" __pg-get __pg-fail
                                end
                                map-new "form" f map-set "name" name map-set "tok" n "tok" __pg-get map-set "kind" "" map-set
                                "show" nil map-set "rec" 0 map-set "nullable" 0 map-set "used" 0 map-set "first" __pg-set-new map-set
                                let d in
                                    m 0 "str" __pg-is? if d "show" m __pg-next "x" __pg-get __pg-inner map-set drop end
                                    m 0 "->" __pg-is? if
                                        f "token" string-equal? f "node" string-equal? or if nil "a " f " has no kind" __pg-join m 0 __pg-peek "tok" __pg-get __pg-fail end
                                        m __pg-next drop d "kind" m "kind" "a kind" __pg-want "x" __pg-get map-set drop
                                    end
                                    m "=" "an =" __pg-want drop
                                    f "operators" string-equal? if m d __pg-operators else d "e" m __pg-choice map-set drop end
                                    f "node" string-equal? f "operators" string-equal? d "kind" __pg-get "" string-equal? and or if
                                        m "nodes" m "nodes" __pg-get 1 + map-set drop
                                        d "node" m "nodes" __pg-get map-set drop
                                        m "node-names" __pg-get name __pg-add
                                    else d "node" 0 map-set drop end
                                    m "defs" __pg-get name d map-set drop
                                    f "token" string-equal? not m "start" __pg-get nil? and if m "start" d map-set drop end
                                end
                            end
                        end
                    end
                end
            end
            m 0 "end" __pg-is? m 0 __pg-forms __pg-word? or not if
                nil "'" m 0 __pg-peek "x" __pg-get "' does not fit here" __pg-join m 0 __pg-peek "tok" __pg-get __pg-fail
            end
        again
        m "start" __pg-get nil? if "a grammar needs a rule" m "at" __pg-get __pg-fail end
    end
end
compile-only

# ---------------------------------------------------------------------------
#  Checking it
# ---------------------------------------------------------------------------

#__pg-is [*, e | kind] -> [* | flag]
word __pg-is let e k in e "k" __pg-get k string-equal? end end
compile-only

#__pg-def [*, m | e] -> [* | def]
# What a name stands for.
word __pg-def
    let m e in
        m "defs" __pg-get e "name" __pg-get map-get not if
            drop nil "no token or rule '" e "name" __pg-get "' in this grammar" __pg-join e "tok" __pg-get __pg-fail
        end
    end
end
compile-only

#__pg-token? [* | def] -> [* | flag]
word __pg-token? "form" __pg-get "token" string-equal? end
compile-only

#__pg-kids [* | e] -> [* | list]
# The expressions an expression is made of.
word __pg-kids
    let e in
        e "kids" map-get if ret end drop
        list-new e "kid" map-get if list-append else drop end
    end
end
compile-only

#__pg-refs [*, m, e | out] -> [*]
# The definitions named in it.
word __pg-refs
    let m e out in
        e "ref" __pg-is if out m e __pg-def __pg-add ret end
        e __pg-kids let ks in ks list-length for i in m ks i list-get out __pg-refs end end
    end
end
compile-only

#__pg-first [*, m, e | set] -> [* | nullable:flag]
# The bytes it can begin with, added; whether it can match nothing.
word __pg-first
    let m e set in
        e "k" __pg-get let k in
            k "lit" string-equal? if set e "bytes" __pg-get 0 list-get __pg-set-add 0 ret end
            k "set" string-equal? if set e "set" __pg-get __pg-set-or drop 0 ret end
            k "ref" string-equal? if m e __pg-def let d in set d "first" __pg-get __pg-set-or drop d "nullable" __pg-get end ret end
            k "seq" string-equal? if
                e "kids" __pg-get let ks in
                    ks list-length for i in m ks i list-get set __pg-first not if 0 ret end end
                end
                1 ret
            end
            k "alt" string-equal? if
                0 e "kids" __pg-get let any ks in
                    ks list-length for i in m ks i list-get set __pg-first if 1 any! end end
                    any
                end
                ret
            end
            k "rep" string-equal? if m e "kid" __pg-get set __pg-first e "min" __pg-get not or ret end
            k "text" string-equal? if m e "kid" __pg-get set __pg-first ret end
            1
        end
    end
end
compile-only

#__pg-names [*, m, e | out] -> [* | nullable:flag]
# What an error says was expected where it begins.
word __pg-names
    let m e out in
        e "k" __pg-get let k in
            k "lit" string-equal? k "set" string-equal? or if out e "show" __pg-get __pg-add 0 ret end
            k "ref" string-equal? if
                m e __pg-def let d in
                    d "show" __pg-get nil? not if out d "show" __pg-get __pg-add
                    elif d __pg-token? if out d "name" __pg-get __pg-add
                    else m d "e" __pg-get out __pg-names drop end
                    d "nullable" __pg-get
                end
                ret
            end
            k "seq" string-equal? if
                e "kids" __pg-get let ks in
                    ks list-length for i in m ks i list-get out __pg-names not if 0 ret end end
                end
                1 ret
            end
            k "alt" string-equal? if
                0 e "kids" __pg-get let any ks in
                    ks list-length for i in m ks i list-get out __pg-names if 1 any! end end
                    any
                end
                ret
            end
            k "rep" string-equal? if m e "kid" __pg-get out __pg-names e "min" __pg-get not or ret end
            k "text" string-equal? if m e "kid" __pg-get out __pg-names ret end
            1
        end
    end
end
compile-only

#__pg-lefts [*, m, e | out] -> [* | nullable:flag]
# The names it can begin with.
word __pg-lefts
    let m e out in
        e "k" __pg-get let k in
            k "ref" string-equal? if out e __pg-add m e __pg-def "nullable" __pg-get ret end
            k "seq" string-equal? if
                e "kids" __pg-get let ks in
                    ks list-length for i in m ks i list-get out __pg-lefts not if 0 ret end end
                end
                1 ret
            end
            k "alt" string-equal? if
                0 e "kids" __pg-get let any ks in
                    ks list-length for i in m ks i list-get out __pg-lefts if 1 any! end end
                    any
                end
                ret
            end
            k "rep" string-equal? if m e "kid" __pg-get out __pg-lefts e "min" __pg-get not or ret end
            k "text" string-equal? if m e "kid" __pg-get out __pg-lefts ret end
            k "look" string-equal? if m e "kid" __pg-get out __pg-lefts drop 1 ret end
            k "act" string-equal? k "pred" string-equal? or
        end
    end
end
compile-only

#__pg-left [*, m, def | path] -> [*]
# An error when the definition can begin with itself; path: those on the way.
word __pg-left
    let m d path in
        d "left-done" map-has? if ret end
        path d "name" __pg-get __pg-add
        list-new let refs in
            m d "e" __pg-get refs __pg-lefts drop
            refs list-length for i in
                refs i list-get let r in
                    path r "name" __pg-get list-find swap let found at in
                        found if
                            path at path list-length list-slice r "name" __pg-get list-append " -> " string-join let way in
                                nil "'" r "name" __pg-get "' is left recursive (" way "): it would call itself without an end; write `x (op x)*`, or operators" __pg-join
                                r "tok" __pg-get __pg-fail
                            end
                        else m m r __pg-def path __pg-left end
                    end
                end
            end
        end
        path list-pop 2drop drop
        d "left-done" 1 map-set drop
    end
end
compile-only

#__pg-lexical? [*, m | e] -> [* | flag]
# Whether it is a piece of text alone: no rule, value or action in it.
word __pg-lexical?
    let m e in
        e "dest" map-has? if 0 ret end
        e "act" __pg-is e "pred" __pg-is or e "text" __pg-is or if 0 ret end
        e "ref" __pg-is if m e __pg-def __pg-token? ret end
        e __pg-kids let ks in ks list-length for i in m ks i list-get __pg-lexical? not if 0 ret end end end
        1
    end
end
compile-only

#__pg-unit? [*, m | e] -> [* | flag]
# Whether a rule can take it as one token: no two parts one after the other,
# between which something may be skipped.
word __pg-unit?
    let m e in
        m e __pg-lexical? not if 0 ret end
        e "ref" __pg-is if 1 ret end
        e "seq" __pg-is if e "kids" __pg-get list-length 1 != if 0 ret end end
        e __pg-kids let ks in ks list-length for i in m ks i list-get __pg-unit? not if 0 ret end end end
        1
    end
end
compile-only

#__pg-prefix? [*, bytes | other] -> [* | flag]
word __pg-prefix?
    let a b in
        a list-length b list-length > if 0 ret end
        a list-length for i in a i list-get b i list-get != if 0 ret end end
        1
    end
end
compile-only

#__pg-check [*, m | e] -> [*]
# The repetitions that would not end, the ways that are never taken.
word __pg-check
    let m e in
        e "rep" __pg-is if e "max" __pg-get not else 0 end if
            __pg-set-new let set in
                m e "kid" __pg-get set __pg-first if "what is repeated can match nothing: this would not end" e "tok" __pg-get __pg-fail end
                set hfree
            end
        end
        e __pg-kids let ks in
            e "alt" __pg-is if
                ks list-length for i in
                    ks i list-get "kids" __pg-get let a in
                        a list-length 0 == i 1 + ks list-length < and if "nothing always matches: the ways after it are never tried" e "tok" __pg-get __pg-fail end
                        a list-length 1 == if a 0 list-get "lit" __pg-is else 0 end if
                            ks list-length i - 1 - for j in
                                ks i j + 1 + list-get "kids" __pg-get let b in
                                    b list-length if b 0 list-get "lit" __pg-is else 0 end if
                                        a 0 list-get "bytes" __pg-get b 0 list-get "bytes" __pg-get __pg-prefix? if
                                            nil "this way is never taken: " a 0 list-get "show" __pg-get " before it matches first; put the longer one first" __pg-join
                                            b 0 list-get "tok" __pg-get __pg-fail
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            ks list-length for i in m ks i list-get __pg-check end
        end
    end
end
compile-only

#__pg-check-token [*, m | def] -> [*]
# A token: text alone, with one < > at most, not in a choice or a repetition.
word __pg-check-token
    let m d in
        d "e" __pg-get let e in
            d "capture" 0 map-set drop
            e "alt" __pg-is if e "kids" __pg-get list-length 1 == else 0 end if
                e "kids" __pg-get 0 list-get "kids" __pg-get let ks in
                    ks list-length for i in
                        ks i list-get let k in
                            k "text" __pg-is k "dest" map-has? not and if
                                d "capture" __pg-get if "a token has one < >" k "tok" __pg-get __pg-fail end
                                d "capture" 1 map-set drop
                                m k "kid" __pg-get __pg-lexical? not if m k "kid" __pg-get __pg-not-text end
                            elif m k __pg-lexical? not if m k __pg-not-text end
                        end
                    end
                end
            elif m e __pg-lexical? not if m e __pg-not-text end
        end
    end
end
compile-only

#__pg-not-text [*, m | e] -> [*]
# The error for what a token (or the skip) cannot have, at its place.
word __pg-not-text
    let m e in
        e "dest" map-has? if "a token has no named values" e "named" __pg-get __pg-fail end
        e "act" __pg-is e "pred" __pg-is or if "a token has no actions: write it in a rule" e "tok" __pg-get __pg-fail end
        e "text" __pg-is if "a < > of a token stands in no choice, repetition or other < >" e "tok" __pg-get __pg-fail end
        e "ref" __pg-is if nil "'" e "name" __pg-get "' is a rule: only tokens in a token" __pg-join e "tok" __pg-get __pg-fail end
        e __pg-kids let ks in
            ks list-length for i in ks i list-get let k in m k __pg-lexical? not if m k __pg-not-text ret end end end
        end
    end
end
compile-only

#__pg-analyse [* | m] -> [*]
word __pg-analyse
    let m in
        m "defs" __pg-get map-values let ds in
            # (operators, as what they begin with)
            ds list-length for i in
                ds i list-get let d in
                    d "ops" map-has? if
                        list-new d "ops" __pg-get let kids ops in
                            ops list-length for k in
                                ops k list-get let o in
                                    o "assoc" __pg-get "prefix" string-equal? if kids "seq" d "tok" __pg-get __pg-node "kids" list-new o "e" __pg-get list-append map-set __pg-add end
                                end
                            end
                            d "operand" __pg-get let a in
                                kids "seq" d "tok" __pg-get __pg-node "kids" list-new "ref" a "tok" __pg-get __pg-node "name" a "x" __pg-get map-set list-append map-set __pg-add
                            end
                            d "e" "alt" d "tok" __pg-get __pg-node "kids" kids map-set map-set drop
                        end
                    end
                end
            end
            ds list-length for i in
                ds i list-get let d in
                    m d "e" __pg-get list-new __pg-refs
                    d __pg-token? if m d __pg-check-token else d "capture" 0 map-set drop end
                end
            end
            m "skip" __pg-get let e in e nil? not if m e list-new __pg-refs m e __pg-lexical? not if m e __pg-not-text end end end
            # what each can begin with, until nothing is new
            begin
                0 let new in
                    ds list-length for i in
                        ds i list-get let d in
                            __pg-set-new let set in
                                m d "e" __pg-get set __pg-first let n in
                                    n d "nullable" __pg-get != if d "nullable" n map-set drop 1 new! end
                                end
                                d "first" __pg-get set __pg-set-or if 1 new! end
                                set hfree
                            end
                        end
                    end
                    new not if break end
                end
            again
            ds list-length for i in
                ds i list-get let d in
                    m d list-new __pg-left
                    d "ops" map-has? if
                        m "defs" __pg-get d "operand" __pg-get "x" __pg-get __pg-get "nullable" __pg-get if "an operand that can match nothing" d "operand" __pg-get "tok" __pg-get __pg-fail end
                    end
                end
            end
            ds list-length for i in ds i list-get let d in d "ops" map-has? not if m d "e" __pg-get __pg-check end end end
            m "skip" __pg-get let e in e nil? not if m e __pg-check end end
            # those that come back to themselves
            ds list-length for i in
                ds i list-get let d in
                    list-new list-new let seen todo in
                        m d "e" __pg-get todo __pg-refs
                        begin
                            todo list-empty? if break end
                            todo list-pop drop swap drop let r in
                                r "name" __pg-get let n in
                                    seen n list-contains? not if
                                        seen n __pg-add
                                        m r "e" __pg-get todo __pg-refs
                                    end
                                end
                            end
                        again
                        d "rec" seen d "name" __pg-get list-contains? d "ops" map-has? or map-set drop
                    end
                end
            end
        end
    end
end
compile-only

# ---------------------------------------------------------------------------
#  The values
# ---------------------------------------------------------------------------

#__pg-seq-kind [*, m | seq] -> [* | kind]
# The kind of the value of a way: "?" an action's, nil none.
word __pg-seq-kind
    nil 0 let m q kind n in
        q "kids" __pg-get let ks in
            ks list-length 0 == if nil ret end
            ks list-last "act" __pg-is if "?" ret end
            ks list-length for i in m ks i list-get __pg-kind dup nil? if drop else kind! n 1 + n! end end
        end
        n 1 == if kind else nil end
    end
end
compile-only

#__pg-kind [*, m | e] -> [* | kind]
# The kind of an expression's value, nil: it has none.
word __pg-kind
    let m e in
        e "text" __pg-is if "str" ret end
        e "ref" __pg-is if
            m e __pg-def let d in
                d __pg-token? if d "capture" __pg-get if "str" else nil end ret end
                d "kind" __pg-get dup "" string-equal? if drop nil end ret
            end
        end
        e "rep" __pg-is if e "max" __pg-get if m e "kid" __pg-get __pg-kind else nil end ret end
        e "alt" __pg-is if
            nil e "kids" __pg-get let kind ks in
                ks list-length for i in
                    m ks i list-get __pg-seq-kind let k in
                        k nil? if nil ret end
                        kind nil? if 1 else kind "?" string-equal? end if k kind!
                        elif k "?" string-equal? k kind string-equal? or not if nil ret end
                    end
                end
                kind
            end
            ret
        end
        nil
    end
end
compile-only

#__pg-bind [*, m, name, kind | token] -> [*]
# A local of the way being planned.
word __pg-bind
    let m n k tok in
        m "binds" __pg-get let bs in
            bs n map-get if
                k string-equal? not if nil "'" n "' has two kinds here" __pg-join tok __pg-fail end
            else drop bs n k map-set drop end
        end
    end
end
compile-only

#__pg-hidden [*, m, kind | token] -> [* | name]
# A local for a value without a name.
word __pg-hidden
    let m k tok in
        nil "_v" m "values" __pg-num __pg-join let n in m n k tok __pg-bind n end
    end
end
compile-only

#__pg-named? [*, m | e] -> [* | flag]
# Whether the value of a group has a name in it: an action after the group
# has it by that name, not on the stack as well.
word __pg-named?
    let m e in
        e "rep" __pg-is if m e "kid" __pg-get __pg-named? ret end
        e "alt" __pg-is not if 0 ret end
        e "kids" __pg-get let ks in
            ks list-length for i in
                ks i list-get "kids" __pg-get 0 let ps named in
                    ps list-length for j in
                        ps j list-get let p in
                            m p __pg-kind nil? not if p "named" map-has? if 1 else m p __pg-named? end named! end
                        end
                    end
                    named not if 0 ret end
                end
            end
        end
        1
    end
end
compile-only

#__pg-plan-seq [*, m, seq | want] -> [*]
# Where the values of a way go.  want: "" nowhere, "=" the stack, else a
# local.
word __pg-plan-seq
    list-new list-new let m q want pending valued in
        q "kids" __pg-get let ks in
            ks list-length for i in
                ks i list-get let e in
                    e "act" __pg-is e "pred" __pg-is or if
                        e "args" pending map-set drop
                        list-new pending!
                    else
                        m e __pg-kind let k in
                            e "dest" map-get if
                                let n in
                                    k nil? if nil "'" n "' has no value here" e "rep" __pg-is if ": a repetition's values are collected by an action in it" else "" end __pg-join e "named" __pg-get __pg-fail end
                                    e "destkind" __pg-get dup nil? if drop k "?" string-equal? if "" else k end end let kk in
                                        m n kk e "tok" __pg-get __pg-bind
                                        valued list-new n list-append kk list-append __pg-add
                                    end
                                end
                            else
                                drop
                                k nil? if 0 else k "?" string-equal? not end if
                                    # (used by an action after it, or the way's own)
                                    0 ks list-length i - 1 - for j in ks i j + 1 + list-get dup "act" __pg-is swap "pred" __pg-is or if drop 1 end end
                                    m e __pg-named? if drop 0 end
                                    # (the way's own only when no action is its last part)
                                    let used in
                                        used if 1 else want "" string-equal? if 0 else ks list-last "act" __pg-is not end end if
                                            m k e "tok" __pg-get __pg-hidden let n in
                                                e "dest" n map-set drop
                                                used if pending n __pg-add end
                                                valued list-new n list-append k list-append __pg-add
                                            end
                                        end
                                    end
                                end
                            end
                            m e __pg-plan-part
                        end
                    end
                end
            end
            q "want" want map-set "result" nil map-set drop
            want "" string-equal? not if
                ks list-length if ks list-last "act" __pg-is else 0 end not if
                    valued list-length 1 != if
                        nil "this way has " valued list-length 0 == if "no value" else "more than one value" end ": end it with an action that leaves it, { ... }" __pg-join
                        q "tok" __pg-get __pg-fail
                    end
                    q "result" valued 0 list-get 0 list-get map-set drop
                    want "=" string-equal? if
                        m "want-kind" __pg-get valued 0 list-get 1 list-get let a b in
                            b "" string-equal? a b string-equal? or not a "str" string-equal? b "str" string-equal? or and if
                                nil "this way's value is of the kind " b ", the rule's of " a __pg-join q "tok" __pg-get __pg-fail
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

#__pg-plan-part [*, m | e] -> [*]
word __pg-plan-part
    let m e in
        e "dest" map-get not if drop "" end let dest in
            e "alt" __pg-is if
                e "kids" __pg-get let ks in ks list-length for i in m ks i list-get dest __pg-plan-seq end end
            elif e "kid" map-has? if
                e "kid" __pg-get let k in
                    e "rep" __pg-is dest "" string-equal? not and if k "dest" dest map-set drop end
                    m k __pg-plan-part
                end
            end
        end
    end
end
compile-only

#__pg-dests [*, e | out] -> [*]
# The locals set in it.
word __pg-dests
    let e out in
        e "dest" map-get if dup out swap list-contains? if drop else out swap __pg-add end else drop end
        e __pg-kids let ks in ks list-length for i in ks i list-get out __pg-dests end end
    end
end
compile-only

# ---------------------------------------------------------------------------
#  The scanners: a token, a literal or a class, in assembly
# ---------------------------------------------------------------------------
#
# rdi is the parser, rsi the place, rdx the text's end, rcx the classes; what a
# choice or a repetition goes back to is kept below rsp.

#__pg-out [*, m | text] -> [*]
word __pg-out let m s in m "asm" __pg-get s __pg-add end end
compile-only

#__pg-label [* | m] -> [* | name]
word __pg-label let m in nil ".l" m "label" __pg-num __pg-join end end
compile-only

#__pg-row [*, m | set] -> [* | offset]
# Where the class's row is in the grammar's data (added the first time).
word __pg-row
    let m set in
        set __pg-set-key let key in
            m "rows" __pg-get key map-get if ret end drop
            m "rows" __pg-get map-length 257 * let at in
                m "rows" __pg-get key at map-set drop
                m "row-sets" __pg-get set __pg-add
                at
            end
        end
    end
end
compile-only

#__pg-expect [*, m | names] -> [* | id]
# The number of the set of names an error tells.
word __pg-expect
    list-new let m names out in
        names list-length for i in names i list-get let n in out n list-contains? not if out n __pg-add end end end
        out "\t" string-join "\t" string-append let key in
            m "sets" __pg-get key map-get if ret end drop
            m "sets" __pg-get map-length let id in m "sets" __pg-get key id map-set drop id end
        end
    end
end
compile-only

#__pg-late? [*, m | e] -> [* | flag]
# Whether it can fail after it took something.
word __pg-late?
    let m e in
        e "ref" __pg-is if m e __pg-def dup __pg-token? if "e" __pg-get m swap __pg-late? else drop 0 end ret end
        e "seq" __pg-is if
            e "kids" __pg-get let ks in
                ks list-length 1 > if 1 ret end
                ks list-length 0 == if 0 ret end
                m ks 0 list-get __pg-late? ret
            end
        end
        e "alt" __pg-is if
            e "kids" __pg-get let ks in ks list-length for i in m ks i list-get __pg-late? if 1 ret end end end
            0 ret
        end
        e "rep" __pg-is if e "min" __pg-get if m e "kid" __pg-get __pg-late? else 0 end ret end
        e "text" __pg-is if m e "kid" __pg-get __pg-late? ret end
        0
    end
end
compile-only

#__pg-slot [* | deep] -> [* | operand]
word __pg-slot
    let deep in
        deep 14 > if "[rsp - 120]" ret end
        nil "[rsp - " deep 1 + 8 * int>string "]" __pg-join
    end
end
compile-only

#__pg-asm-lit [*, m, bytes | fail] -> [*]
word __pg-asm-lit
    let m bs fail in
        bs list-length 0 let n i in
            m nil "    lea rax, [rsi + " n int>string "]\n    cmp rax, rdx\n    ja " fail "\n" __pg-join __pg-out
            while i n < do
                n i - 4 >= if 4 elif n i - 2 >= if 2 else 1 end let w in
                    0 w for k in bs i k + list-get k 8 * shl bor end let v in
                        m nil "    cmp " w 4 == if "dword" elif w 2 == if "word" else "byte" end " [rsi + " i int>string "], " v int>string "\n    jne " fail "\n" __pg-join __pg-out
                    end
                    i w + i!
                end
            end
            m nil "    add rsi, " n int>string "\n" __pg-join __pg-out
        end
    end
end
compile-only

#__pg-asm-set [*, m, set | fail] -> [*]
# One byte of the set.
word __pg-asm-set
    let m set fail in
        m nil "    cmp rsi, rdx\n    jae " fail "\n" __pg-join __pg-out
        set __pg-set-one let lo hi in
            lo 0 == hi 255 == and if
            elif lo 0 >= if
                hi lo == if
                    m nil "    cmp byte [rsi], " lo int>string "\n    jne " fail "\n" __pg-join __pg-out
                else
                    m nil "    movzx eax, byte [rsi]\n    sub eax, " lo int>string "\n    cmp eax, " hi lo - int>string "\n    ja " fail "\n" __pg-join __pg-out
                end
            else
                m "classes" 1 map-set drop
                m nil "    movzx eax, byte [rsi]\n    cmp byte [rcx + rax + " m set __pg-row int>string "], 0\n    je " fail "\n" __pg-join __pg-out
            end
        end
        m "    inc rsi\n" __pg-out
    end
end
compile-only

#__pg-asm [*, m, e, fail | deep] -> [*]
# The code that takes e, to the label fail when it is not there (where rsi may
# have moved when __pg-late? says so).
word __pg-asm
    let m e fail deep in
        deep 14 > if "nested too deeply for a token" e "tok" __pg-get __pg-fail end
        nil "    mov " deep __pg-slot ", rsi\n" __pg-join nil "    mov rsi, " deep __pg-slot "\n" __pg-join let save back in
            e "k" __pg-get let k in
                k "lit" string-equal? if m e "bytes" __pg-get fail __pg-asm-lit
                elif k "set" string-equal? if m e "set" __pg-get fail __pg-asm-set
                elif k "ref" string-equal? if m m e __pg-def "e" __pg-get fail deep __pg-asm
                elif k "seq" string-equal? if
                    e "kids" __pg-get let ks in ks list-length for i in m ks i list-get fail deep __pg-asm end end
                elif k "alt" string-equal? if
                    e "kids" __pg-get let ks in
                        ks list-length 1 == if m ks 0 list-get fail deep __pg-asm ret end
                        m __pg-label ks list-length let done n in
                            m e __pg-late? if m save __pg-out end
                            n for i in
                                ks i list-get let kid in
                                    i 1 + n == if m kid fail deep 1 + __pg-asm
                                    else
                                        m __pg-label let next in
                                            m kid next deep 1 + __pg-asm
                                            m nil "    jmp " done "\n" next ":\n" __pg-join __pg-out
                                            m kid __pg-late? if m back __pg-out end
                                        end
                                    end
                                end
                            end
                            m done ":\n" string-append __pg-out
                        end
                    end
                elif k "rep" string-equal? if
                    e "kid" __pg-get let kid in
                        m kid __pg-late? let late in
                            e "min" __pg-get if m kid fail deep __pg-asm end
                            m __pg-label m __pg-label let round none in
                                m round ":\n" string-append __pg-out
                                late if m save __pg-out end
                                m kid none deep 1 + __pg-asm
                                e "max" __pg-get if
                                    late if
                                        m __pg-label let done in m nil "    jmp " done "\n" none ":\n" back done ":\n" __pg-join __pg-out end
                                    else m none ":\n" string-append __pg-out end
                                else
                                    m nil "    jmp " round "\n" none ":\n" __pg-join __pg-out
                                    late if m back __pg-out end
                                end
                            end
                        end
                    end
                elif k "look" string-equal? if
                    m save __pg-out
                    m __pg-label let none in
                        m e "kid" __pg-get none deep 1 + __pg-asm
                        m back __pg-out
                        e "neg" __pg-get if
                            m nil "    jmp " fail "\n" none ":\n" back __pg-join __pg-out
                        else
                            m __pg-label let done in m nil "    jmp " done "\n" none ":\n" back "    jmp " fail "\n" done ":\n" __pg-join __pg-out end
                        end
                    end
                elif k "text" string-equal? if
                    m "capturing" __pg-get if m "    mov r8, rsi\n" __pg-out end
                    m e "kid" __pg-get fail deep __pg-asm
                    m "capturing" __pg-get if m "    mov r9, rsi\n    sub r9, r8\n" __pg-out end
                end
            end
        end
    end
end
compile-only

#__pg-key [*, m | e] -> [* | text]
# Two expressions with the same key are the same.
word __pg-key
    let m e in
        e "k" __pg-get let k in
            k "lit" string-equal? if e "show" __pg-get ret end
            k "set" string-equal? if e "set" __pg-get __pg-set-key ret end
            k "ref" string-equal? if e "name" __pg-get ret end
            list-new let out in
                out k __pg-add
                e "min" map-get if if "+" else "*" end out swap __pg-add else drop end
                e "max" map-get if if out "?" __pg-add end else drop end
                e "neg" map-get if if out "!" __pg-add end else drop end
                out "(" __pg-add
                e __pg-kids let ks in ks list-length for i in out m ks i list-get __pg-key __pg-add end end
                out ")" __pg-add
                out " " string-join
            end
        end
    end
end
compile-only

#__pg-token-of [*, m | text] -> [* | token]
# A token of that text at the definition being made.
word __pg-token-of let m s in m "cur" __pg-get s token-with-lexeme end end
compile-only

#__pg-own [*, m | name] -> [* | text]
# GRAMMAR.name.
word __pg-own let m n in nil m "name" __pg-get "." n __pg-join end end
compile-only

#__pg-make-asm [*, m, name, effect | body] -> [*]
# An :asm word, its effect one token above it.
word __pg-make-asm
    let m n effect body in
        m "words" __pg-get let ws in
            ws m effect __pg-token-of __pg-add
            ws m ":asm" __pg-token-of __pg-add
            ws m n __pg-token-of __pg-add
            ws m "{" __pg-token-of __pg-add ws m body __pg-token-of __pg-add ws m "}" __pg-token-of __pg-add ws m ";" __pg-token-of __pg-add
        end
    end
end
compile-only

#__pg-scanner [*, m, e, capture, skip | noted] -> [* | name]
# The word that takes e as one token: [* | peg:Peg] -> [* | ok], with a capture
# [*, addr:ptr, len:int | ok].  skip: over what may be skipped first; noted:
# it was expected when it is not there.
word __pg-scanner
    let m e capture skip noted in
        nil m e __pg-key capture if "<" else "" end skip if "~" else "" end noted if "" else "-" end __pg-join let key in
            m "scanners" __pg-get key map-get if ret end drop
            m nil "__s" m "scanner" __pg-num __pg-join __pg-own let name in
                m "scanners" __pg-get key name map-set drop
                m "asm" list-new map-set "classes" 0 map-set "label" 0 map-set drop
                skip if m "skip" __pg-get nil? not else 0 end if m "capturing" 0 map-set drop m m "skip" __pg-get ".fail" 0 __pg-asm end
                m "    mov r11, rsi\n" __pg-out
                m "capturing" capture map-set drop
                # (a < > of a rule, or of the token)
                e "ref" __pg-is if m e __pg-def "capture" __pg-get else 0 end not capture and if
                    m "capturing" 0 map-set drop
                    m "    mov r8, rsi\n" __pg-out
                    m e ".fail" 0 __pg-asm
                    m "    mov r9, rsi\n    sub r9, r8\n" __pg-out
                else m e ".fail" 0 __pg-asm end
                m "    mov [rdi], rsi\n    mov [rdi + 40], rsi\n    mov [rdi + 48], r11\n    mov eax, 1\n    jmp .out\n.fail:\n" __pg-out
                skip if m "    mov [rdi], r11\n" __pg-out end
                noted if
                    list-new let names in
                        m e names __pg-names drop
                        m nil "    cmp r11, [rdi + 24]\n    jb .none\n    je .add\n    mov [rdi + 24], r11\n    mov qword [rdi + 32], 0\n.add:\n    mov rax, [rdi + 32]\n    cmp rax, 16\n    jae .none\n    mov qword [rdi + 56 + rax*8], "
                            m names __pg-expect int>string "\n    inc rax\n    mov [rdi + 32], rax\n.none:\n" __pg-join __pg-out
                    end
                end
                capture if m "    xor r8d, r8d\n    xor r9d, r9d\n" __pg-out end
                m "    xor eax, eax\n.out:\n" __pg-out
                nil "\n    mov rsi, [rdi]\n    mov rdx, [rdi + 8]\n" m "classes" __pg-get if "    mov rcx, [rdi + 16]\n" else "" end m "asm" __pg-get "" string-join __pg-join let body in
                    m name
                    capture if "[* | peg:Peg:rdi] -> [*, addr:ptr:r8, len:int:r9 | ok:int:rax]" else "[* | peg:Peg:rdi] -> [* | ok:int:rax]" end
                    body __pg-make-asm
                end
                name
            end
        end
    end
end
compile-only

#__pg-peeker [* | m] -> [* | name]
# The word that goes over what may be skipped and gives the next byte, 256 at
# the end: [* | peg:Peg] -> [* | byte].
word __pg-peeker
    let m in
        m "peeker" __pg-get dup nil? not if ret end drop
        m "__peek" __pg-own let name in
            m "peeker" name map-set drop
            m "asm" list-new map-set "classes" 0 map-set "label" 0 map-set "capturing" 0 map-set drop
            m "skip" __pg-get nil? not if m m "skip" __pg-get ".fail" 0 __pg-asm m ".fail:\n    mov [rdi], rsi\n" __pg-out end
            m "    mov eax, 256\n    cmp rsi, rdx\n    jae .out\n    movzx eax, byte [rsi]\n.out:\n" __pg-out
            m name "[* | peg:Peg:rdi] -> [* | byte:int:rax]"
            nil "\n    mov rsi, [rdi]\n    mov rdx, [rdi + 8]\n" m "classes" __pg-get if "    mov rcx, [rdi + 16]\n" else "" end m "asm" __pg-get "" string-join __pg-join
            __pg-make-asm
            name
        end
    end
end
compile-only

#__pg-db [*, out | text] -> [*]
# The bytes of the text as lines of `db`.
word __pg-db
    let out s in
        s __pg-cells let a n in
            n for i in
                out i 32 % if ", " else "\n    db " end __pg-add
                out a i + u8@ int>string __pg-add
            end
        end
    end
end
compile-only

#__pg-data [* | m] -> [*]
# The word that gives the grammar's data: the classes' rows, then the sets of
# names, then the nodes' names (`offset NAMES` in m).
word __pg-data
    list-new "0,0,0,0 1,0,0,0 0,1,0,0 1,1,0,0 0,0,1,0 1,0,1,0 0,1,1,0 1,1,1,0 0,0,0,1 1,0,0,1 0,1,0,1 1,1,0,1 0,0,1,1 1,0,1,1 0,1,1,1 1,1,1,1" " " string-split let m out fours in
        out "\n    lea rax, [rel .t]\n    jmp .out\n.t:" __pg-add
        m "row-sets" __pg-get let rs in
            rs list-length for i in
                rs i list-get let set in
                    64 for k in
                        out k 8 % if "," else "\n    db " end __pg-add
                        out fours set k 2 / + u8@ k 1 band 4 * shr 15 band list-get __pg-add
                    end
                    out "\n    db 0" __pg-add
                end
            end
        end
        m "sets" __pg-get map-keys "\n" string-join "\n" string-append let sets in
            out sets __pg-db
            m "names-at" m "row-sets" __pg-get list-length 257 * sets string-utf8-length + map-set drop
        end
        out m "node-names" __pg-get "\n" string-join "\n" string-append __pg-db
        out "\n.out:\n" __pg-add
        m m "__data" __pg-own "[*] -> [* | data:ptr:rax]" out "" string-join __pg-make-asm
    end
end
compile-only

# ---------------------------------------------------------------------------
#  The rules, in L2
# ---------------------------------------------------------------------------

#__pg-put [*, m | text] -> [*]
# Words, with one blank between two, at the definition being made.
word __pg-put
    let m s in
        s " " string-split let ws in
            ws list-length for i in
                ws i list-get dup "" string-equal? if drop else m "out" __pg-get swap m swap __pg-token-of __pg-add end
            end
        end
    end
end
compile-only

#__pg-zero [* | kind] -> [* | text]
# The value of a kind that is none.
word __pg-zero
    let k in
        k "str" string-equal? if "\"\" " ret end
        k "float" string-equal? if "0.0 " ret end
        k "" string-equal? k "int" string-equal? or k "ptr" string-equal? or if "0 " ret end
        nil "0 as " k " " __pg-join
    end
end
compile-only

#__pg-as [* | kind] -> [* | text]
word __pg-as let k in k "" string-equal? if "" else nil "as " k " " __pg-join end end end
compile-only

#__pg-local [*, name | kind] -> [* | text]
# NAME:KIND of a let.
word __pg-local let n k in k "" string-equal? if n else nil n ":" k __pg-join end end end
compile-only

#__pg-reset [*, m | e] -> [*]
# The locals set in it, none.
word __pg-reset
    list-new let m e ns in
        e ns __pg-dests
        ns list-length for i in ns i list-get let n in m nil m "binds" __pg-get n __pg-get __pg-zero n "!" __pg-join __pg-put end end
    end
end
compile-only

#__pg-tree? [* | m] -> [* | flag]
word __pg-tree? "nodes" __pg-get end
compile-only

#__pg-mark [*, m | n] -> [*]
# Where the parser is, kept in locals (their `end` is to follow).
word __pg-mark
    let m n in
        m nil "peg.p@ " m __pg-tree? if "peg.last@ peg.top@ " else "" end "let _p" n m __pg-tree? if nil " _l" n " _t" n __pg-join else "" end " in" __pg-join __pg-put
    end
end
compile-only

#__pg-back [*, m | n] -> [*]
# Back to there.
word __pg-back
    let m n in
        m m __pg-tree? if nil "peg _p" n " _l" n " _t" n " _peg_back" __pg-join else nil "_p" n " peg.p!" __pg-join end __pg-put
    end
end
compile-only

#__pg-test [*, m, set | n] -> [*]
# Whether the byte in the local _cN is in the set.
word __pg-test let m set n in m nil "peg.tab@ " m set __pg-row int>string " + _c" n " + u8@" __pg-join __pg-put end end
compile-only

#__pg-run-code [*, m | e] -> [*]
# An action's code, the values it takes before it.
word __pg-run-code
    let m e in
        e "args" __pg-get let as in as list-length for i in m as i list-get __pg-put end end
        e "code" __pg-get let ts in m "out" __pg-get ts list-extend drop end
    end
end
compile-only

#__pg-gen-seq [*, m | seq] -> [*]
# The parts, one after the other; its value goes where it was planned.
word __pg-gen-seq
    let m q in
        q "kids" __pg-get let ks in
            ks list-length for i in m ks i list-get __pg-gen end
        end
        q "want" __pg-get let want in
            want "" string-equal? not if
                q "result" __pg-get dup nil? if drop else m swap __pg-put end
                want "=" string-equal? not if m want "!" string-append __pg-put end
            end
        end
    end
end
compile-only

#__pg-gen [*, m | e] -> [*]
# Code that takes e; when it is not there it leaves the innermost loop, with
# `break` (then __pg-late? says whether the parser may have moved).
word __pg-gen
    let m e in
        e "k" __pg-get e "dest" map-get not if drop "" end let k dest in
            k "act" string-equal? if m e __pg-run-code ret end
            k "pred" string-equal? if m e __pg-run-code m e "neg" __pg-get if "if break end" else "not if break end" end __pg-put ret end
            # (a look at a class: at the very next byte)
            k "look" string-equal? if m e __pg-unit? else 0 end if
                m nil "peg " m e e __pg-near? not 0 swap 0 __pg-scanner " not if break end" __pg-join __pg-put ret
            end
            m e __pg-unit? k "ref" string-equal? not and if
                m nil "peg " m e 0 1 1 __pg-scanner " not if break end" __pg-join __pg-put ret
            end
            k "ref" string-equal? if
                m e __pg-def let d in
                    d __pg-token? if
                        dest "" string-equal? if m nil "peg " m e 0 1 1 __pg-scanner " not if break end" __pg-join __pg-put
                        else m nil "peg " m e 1 1 1 __pg-scanner " not if 2drop break end " dest "!" __pg-join __pg-put end
                    else
                        d "kind" __pg-get let kind in
                            m nil "peg " m "__" d "name" __pg-get string-append __pg-own " not if "
                                kind "" string-equal? if "" elif kind "str" string-equal? if "2drop " else "drop " end "break end" __pg-join __pg-put
                            kind "" string-equal? not if
                                dest "" string-equal? if m kind "str" string-equal? if "2drop" else "drop" end __pg-put else m dest "!" string-append __pg-put end
                            end
                        end
                    end
                end
                ret
            end
            m "level" __pg-num let n in
                k "text" string-equal? if
                    m e "kid" __pg-get __pg-lexical? if
                        dest "" string-equal? if m nil "peg " m e "kid" __pg-get 0 1 1 __pg-scanner " not if break end" __pg-join __pg-put
                        else m nil "peg " m e "kid" __pg-get 1 1 1 __pg-scanner " not if 2drop break end " dest "!" __pg-join __pg-put end
                    else
                        m "skip" __pg-get nil? not if m nil "peg " m __pg-peeker " drop" __pg-join __pg-put end
                        m nil "peg.p@ let _p" n " in" __pg-join __pg-put
                        m e "kid" __pg-get __pg-gen
                        dest "" string-equal? not if m nil "_p" n " peg.tail@ _p" n " - 0 max " dest "!" __pg-join __pg-put end
                        m "end" __pg-put
                    end
                elif k "seq" string-equal? if m e __pg-gen-seq
                elif k "alt" string-equal? if m e n __pg-gen-choice
                elif k "rep" string-equal? if
                    e "kid" __pg-get m e "kid" __pg-get __pg-late? e "min" __pg-get let kid late plus in
                        plus not if m kid __pg-reset end
                        e "max" __pg-get if
                            late if
                                m nil "0 let _o" n " in" __pg-join __pg-put m n __pg-mark
                                m "begin" __pg-put m kid __pg-gen m nil "1 _o" n "! break again _o" n " not if" __pg-join __pg-put m n __pg-back m "end end end" __pg-put
                            else m "begin" __pg-put m kid __pg-gen m "break again" __pg-put end
                        else
                            plus if m nil "0 let _n" n " in" __pg-join __pg-put end
                            m "begin" __pg-put
                            late if
                                m nil "0 let _o" n " in" __pg-join __pg-put m n __pg-mark
                                m "begin" __pg-put m kid __pg-gen m nil "1 _o" n "! break again _o" n " not if" __pg-join __pg-put m n __pg-back m "break end end end" __pg-put
                            else m kid __pg-gen end
                            plus if m nil "1 _n" n "!" __pg-join __pg-put end
                            m "again" __pg-put
                            plus if m nil "_n" n " not if break end end" __pg-join __pg-put end
                        end
                    end
                elif k "look" string-equal? if
                    m nil "0 peg.far@ peg.far_n@ peg.tail@ let _o" n " _f" n " _fn" n " _e" n " in" __pg-join __pg-put m n __pg-mark
                    m "-1 as ptr peg.far! begin" __pg-put m e "kid" __pg-get __pg-gen m nil "1 _o" n "! break again" __pg-join __pg-put
                    m n __pg-back
                    m nil "_f" n " peg.far! _fn" n " peg.far_n! _e" n " peg.tail! _o" n e "neg" __pg-get if "" else " not" end " if break end end end" __pg-join __pg-put
                end
            end
        end
    end
end
compile-only

#__pg-near? [* | e] -> [* | flag]
# Whether a look ahead is at a class, not at a string or a token.
word __pg-near?
    let e in
        begin
            e "set" __pg-is if 1 ret end
            e "alt" __pg-is e "seq" __pg-is or if
                e "kids" __pg-get let ks in ks list-length 0 == if 0 ret end ks 0 list-get e! end
            elif e "look" __pg-is e "rep" __pg-is or if e "kid" __pg-get e!
            else 0 ret end
        again
    end
end
compile-only

#__pg-choice-sets [*, m | ways] -> [* | list]
# The bytes each way can begin with (nil: it can match nothing).
word __pg-choice-sets
    list-new let m ks out in
        ks list-length for i in __pg-set-new let set in out m ks i list-get set __pg-first if nil else set end __pg-add end end
        out
    end
end
compile-only

#__pg-gen-choice [*, m, e | n] -> [*]
# The first way that matches, inside a rule.
word __pg-gen-choice
    let m e n in
        e "kids" __pg-get let ks in
            ks list-length 1 == if m ks 0 list-get __pg-gen-seq ret end
            m e __pg-reset
            m ks __pg-choice-sets let sets in
                m nil "peg " m __pg-peeker " 0 let _c" n " _o" n " in" __pg-join __pg-put m n __pg-mark
                m "begin" __pg-put
                ks list-length for i in
                    ks i list-get sets i list-get let q set in
                        set nil? not if m set n __pg-test m "if" __pg-put end
                        m "begin" __pg-put m q __pg-gen-seq m nil "1 _o" n "! break again _o" n " if break end" __pg-join __pg-put
                        m q __pg-late? if m n __pg-back end
                        set nil? not if m "end" __pg-put end
                    end
                end
                m nil "break again _o" n " not if" __pg-join __pg-put
                list-new let names in m e names __pg-names drop m nil "peg " m names __pg-expect int>string " _peg_note" __pg-join __pg-put end
                m "break end end end" __pg-put
            end
        end
    end
end
compile-only

#__pg-shallower [*, m | def] -> [*]
word __pg-shallower let m d in d "rec" __pg-get if m "peg.depth@ 1 - peg.depth!" __pg-put end end end
compile-only

#__pg-mentions? [*, tokens | name] -> [* | flag]
word __pg-mentions?
    let ts n in
        ts list-length for i in ts i list-get token-lexeme let s in s n string-equal? s n "." string-append string-starts-with? or if 1 ret end end end
        0
    end
end
compile-only

#__pg-uses-ctx? [*, m | e] -> [* | flag]
word __pg-uses-ctx?
    let m e in
        e "code" map-get if m "ctx" __pg-get __pg-mentions? if 1 ret end else drop end
        e __pg-kids let ks in ks list-length for i in m ks i list-get __pg-uses-ctx? if 1 ret end end end
        0
    end
end
compile-only

#__pg-begin [*, m, def, name | min] -> [*]
# The start of a rule's word, up to the marks (_p, _f): its `end`s are
# __pg-finish's.  min: an operand's word, that takes the level.
word __pg-begin
    let m d name min in
        m nil "word " name " let peg:Peg" min if " _min" else "" end " in" __pg-join __pg-put
        d "ctx" __pg-get if m nil "peg.ctx@ " m "ctx-kind" __pg-get __pg-as "let " m "ctx" __pg-get m "ctx-kind" __pg-get __pg-local " in" __pg-join __pg-put end
        d "rec" __pg-get if m "peg _peg_deeper" __pg-put end
        d "show" __pg-get nil? not if m "peg.far@ peg.far_n@ let _f _fn in" __pg-put end
    end
end
compile-only

#__pg-none [*, m, def | n] -> [*]
# The rule did not match: the parser back where it began, 0 for the value and
# the flag.
word __pg-none
    let m d n in
        d "show" __pg-get nil? not if m nil "peg " m list-new d "show" __pg-get list-append __pg-expect int>string " _f _fn _peg_named" __pg-join __pg-put end
        m d __pg-shallower
        d "kind" __pg-get "" string-equal? not if m d "kind" __pg-get __pg-zero __pg-put end
        m "0" __pg-put
    end
end
compile-only

#__pg-finish [*, m | def] -> [*]
word __pg-finish
    let m d in
        d "show" __pg-get nil? not if m "end" __pg-put end
        d "ctx" __pg-get if m "end" __pg-put end
        m "end end" __pg-put
    end
end
compile-only

#__pg-effect [*, name | effect] -> [*]
word __pg-effect ct-definition-set-kinds drop end
compile-only

#__pg-side [* | items] -> [* | text]
# A side of an effect with those items: "[*, a:int | b:int]".
word __pg-side
    let items in
        "[*" items list-length for i in
            i 1 + items list-length == if " | " else ", " end string-append items i list-get string-append
        end
        "]" string-append
    end
end
compile-only

#__pg-result [* | def] -> [* | text]
# What the word of a rule leaves: "[*, v:KIND | ok:int]", or "[* | ok:int]".
word __pg-result "kind" __pg-get let k in k "" string-equal? if "[* | ok:int]" else nil "[*, v:" k " | ok:int]" __pg-join end end end
compile-only

#__pg-text? [*, m | e] -> [* | flag]
# Whether it is one token with a value, or a < >.
word __pg-text?
    let m e in
        e "dest" map-has? if 0 ret end
        e "text" __pg-is if 1 ret end
        e "ref" __pg-is if m e __pg-def "capture" __pg-get else 0 end
    end
end
compile-only

#__pg-rule [*, m | def] -> [*]
word __pg-rule
    let m d in
        m "cur" d "tok" __pg-get map-set "level" 0 map-set "values" 0 map-set "want-kind" d "kind" __pg-get map-set drop
        d "e" __pg-get dup "alt" __pg-is not if let e in "alt" e "tok" __pg-get __pg-node "kids" list-new "seq" e "tok" __pg-get __pg-node "kids" list-new e list-append map-set list-append map-set end end
        d "kind" __pg-get "" string-equal? if "" else "=" end m "__" d "name" __pg-get string-append __pg-own
        let e want name in
            e "kids" __pg-get let ks in
                d "ctx" m "ctx" __pg-get nil? if 0 else m e __pg-uses-ctx? end map-set drop
                ks list-length 1 > d "node" __pg-get 0 != let several node in
                    m d name 0 __pg-begin
                    several node or d "show" __pg-get nil? not or if
                        several if m nil "peg " m __pg-peeker " let _c0 in" __pg-join __pg-put
                        elif m "skip" __pg-get nil? not if m nil "peg " m __pg-peeker " drop" __pg-join __pg-put end
                    end
                    m "0" __pg-mark
                    node if m nil "peg " d "node" __pg-get int>string " _p0 0 _peg_node let _node:PegNode in _node PegNode.first.addr peg.last!" __pg-join __pg-put end
                    m ks __pg-choice-sets let sets in
                        ks list-length for i in
                            ks i list-get sets i list-get let q set in
                                several set nil? not and if m set "0" __pg-test m "if" __pg-put end
                                m "binds" map-new map-set drop
                                # (a node that is one token or < >: its text is that one's)
                                node q "kids" __pg-get list-length 1 == and if m q "kids" __pg-get 0 list-get __pg-text? else 0 end let whole in
                                    whole if q "kids" __pg-get 0 list-get "dest" "_text" map-set "destkind" "str" map-set drop end
                                m q want __pg-plan-seq
                                # (generated first: which locals there are)
                                m "out" __pg-get list-new let outer inner in
                                    m "out" inner map-set drop
                                    m q __pg-gen-seq
                                    m "out" outer map-set drop
                                    m "begin" __pg-put
                                    m "binds" __pg-get map-keys let bs in
                                        bs list-length if
                                            bs list-length for k in m m "binds" __pg-get bs k list-get __pg-get __pg-zero __pg-put end
                                            m "let" __pg-put
                                            bs list-length for k in m bs k list-get m "binds" __pg-get bs k list-get __pg-get __pg-local __pg-put end
                                            m "in" __pg-put
                                        end
                                        outer inner list-extend drop
                                        node if
                                            m whole if "_text _node.text!" else "_node PegNode.text.addr 8 + peg.tail@ _p0 - 0 max !" end __pg-put
                                            m "_l0 _node ! _node PegNode.next.addr peg.last!" __pg-put
                                        end
                                        m d __pg-shallower
                                        m "1 ret" __pg-put
                                        bs list-length if m "end" __pg-put end
                                    end
                                end
                                end
                                m "again" __pg-put
                                several set nil? not and if m "end" __pg-put end
                                m q __pg-late? node or if
                                    m "0" __pg-back
                                    node i 1 + ks list-length < and if
                                        # (the node again, that went with it)
                                        m nil "peg " d "node" __pg-get int>string " _p0 0 _peg_node _node! _node PegNode.first.addr peg.last!" __pg-join __pg-put
                                    end
                                end
                            end
                        end
                    end
                    several if list-new let names in m e names __pg-names drop m nil "peg " m names __pg-expect int>string " _peg_note" __pg-join __pg-put end end
                    m d "0" __pg-none
                    node if m "end" __pg-put end
                    m "end" __pg-put
                    several if m "end" __pg-put end
                    m d __pg-finish
                end
            end
            m "effects" __pg-get name "[* | peg:Peg] -> " d __pg-result string-append map-set drop
        end
    end
end
compile-only

#__pg-op-length [* | o] -> [* | n]
# The bytes of an operator that is a string; a longer one is tried first, a
# token before all.
word __pg-op-length "e" __pg-get let e in e "lit" __pg-is if e "bytes" __pg-get list-length else 999 end end end
compile-only

#__pg-sorted [* | ops] -> [* | ops]
word __pg-sorted
    list-new let ops out in
        ops list-length for i in
            ops i list-get 0 let o at in
                begin
                    at out list-length >= if break end
                    out at list-get __pg-op-length o __pg-op-length < if break end
                    at 1 + at!
                again
                out at o list-insert drop
            end
        end
        out
    end
end
compile-only

#__pg-op-words [*, m, name, kind | ops] -> [*]
# A word for each operator's action (so that its stack effect is checked); in
# the operator `call`, what calls it.
word __pg-op-words
    let m name kind ops in
        ops list-length for i in
            ops i list-get let o in
                nil name "_" i 1 + int>string __pg-join o "code" __pg-get let n code in
                    code "peg" __pg-mentions? m "ctx" __pg-get nil? if 0 else code m "ctx" __pg-get __pg-mentions? end or
                    code "peg_fail" __pg-mentions? or let peg in
                        m nil "word " n peg if " let peg:Peg in" else "" end __pg-join __pg-put
                        m "ctx" __pg-get nil? peg not or not if
                            m nil "peg.ctx@ " m "ctx-kind" __pg-get __pg-as "let " m "ctx" __pg-get m "ctx-kind" __pg-get __pg-local " in" __pg-join __pg-put
                        end
                        m "out" __pg-get code list-extend drop
                        m "ctx" __pg-get nil? peg not or not if m "end" __pg-put end
                        m peg if "end end" else "end" end __pg-put
                        kind "" string-equal? if "int" else kind end let k in
                            m "effects" __pg-get n
                            list-new nil "a:" k __pg-join list-append
                            o "assoc" __pg-get dup "left" string-equal? swap "right" string-equal? or if nil "b:" k __pg-join list-append end
                            peg if "peg:Peg" list-append end
                            __pg-side nil swap " -> [* | v:" k "]" __pg-join map-set drop
                        end
                        o "call" peg if "peg " n string-append else n end map-set drop
                    end
                end
            end
        end
    end
end
compile-only

#__pg-operator-rule [*, m | def] -> [*]
# Precedence climbing: NAME.__X takes the parser, NAME.__X.at the weakest level
# it may take too.
word __pg-operator-rule
    let m d in
        m "cur" d "tok" __pg-get map-set "level" 0 map-set drop
        m "__" d "name" __pg-get string-append __pg-own d "kind" __pg-get d "node" __pg-get int>string m "defs" __pg-get d "operand" __pg-get "x" __pg-get __pg-get
        let name kind node operand in
            name ".at" string-append kind "" string-equal? list-new list-new let at tree before after in
                operand "kind" __pg-get kind string-equal? not operand __pg-token? or if
                    nil "the operand '" operand "name" __pg-get "' is " operand __pg-token? if "a token: make it a rule" elif operand "kind" __pg-get "" string-equal? if "a rule without a value" else "a rule of the kind " operand "kind" __pg-get string-append end
                    ", the operators " tree if "have none" else "of " kind string-append end __pg-join
                    d "operand" __pg-get "tok" __pg-get __pg-fail
                end
                d "ops" __pg-get let ops in
                    0 let uses in
                        ops list-length for i in
                            ops i list-get let o in
                                m o "e" __pg-get __pg-unit? not if "an operator is a string, a class, a token or a choice of these" o "e" __pg-get "tok" __pg-get __pg-fail end
                                o "assoc" __pg-get "prefix" string-equal? if before else after end o __pg-add
                                m "ctx" __pg-get nil? if 0 else o "code" __pg-get dup nil? if drop 0 else m "ctx" __pg-get __pg-mentions? end end if 1 uses! end
                            end
                        end
                        d "ctx" uses map-set drop
                    end
                end
                tree not if m name kind d "ops" __pg-get __pg-op-words end
                m nil "word " name " 1 " at " end" __pg-join __pg-put
                m d at 1 __pg-begin
                m "skip" __pg-get nil? not if m nil "peg " m __pg-peeker " drop" __pg-join __pg-put end
                m "0" __pg-mark
                tree not if m nil kind __pg-zero kind __pg-zero "let " "_a" kind __pg-local " " "_b" kind __pg-local " in" __pg-join __pg-put end
                # an operand
                m "begin" __pg-put
                before __pg-sorted let ops in
                    ops list-length for i in
                        ops i list-get let o in
                            tree if
                                m nil "peg " m o "e" __pg-get 1 1 1 __pg-scanner " let _s:str _ok in _ok if peg " node " _s _peg_node let _node:PegNode in _l0 _node ! _node PegNode.first.addr peg.last! peg " o "level" __pg-get int>string " " at " not if" __pg-join __pg-put
                                m "0" __pg-back m d "0" __pg-none m "ret end _node PegNode.next.addr peg.last! end break end end" __pg-put
                            else
                                m nil "peg " m o "e" __pg-get 0 1 1 __pg-scanner " if peg " o "level" __pg-get int>string " " at " not if " kind "str" string-equal? if "2drop" else "drop" end __pg-join __pg-put
                                m "0" __pg-back m d "0" __pg-none m nil "ret end _a! _a " o "call" __pg-get " _a! break end" __pg-join __pg-put
                            end
                        end
                    end
                end
                m nil "peg " m "__" operand "name" __pg-get string-append __pg-own " not if " tree if "" elif kind "str" string-equal? if "2drop" else "drop" end __pg-join __pg-put
                m "0" __pg-back m d "0" __pg-none m "ret end" __pg-put
                tree not if m "_a!" __pg-put end
                m "break again" __pg-put
                # the operators behind it
                m "begin" __pg-put m "1" __pg-mark
                after __pg-sorted let ops in
                    ops list-length for i in
                        ops i list-get let o in
                            o "assoc" __pg-get o "level" __pg-get let assoc level in
                                m nil "peg " m o "e" __pg-get tree 1 1 __pg-scanner tree if " let _s:str _ok in _ok if " else " if " end level int>string " _min < if" __pg-join __pg-put
                                m "1" __pg-back m "break end" __pg-put
                                tree if m nil "peg " node " _s _l0 _peg_wrap let _node:PegNode in" __pg-join __pg-put end
                                assoc "postfix" string-equal? if
                                    tree if m "_node PegNode.next.addr peg.last! end continue end end" __pg-put
                                    else
                                        m nil "_a " o "call" __pg-get " _a! continue end" __pg-join __pg-put
                                    end
                                else
                                    m nil "peg " level assoc "left" string-equal? if 1 + end int>string " " at __pg-join __pg-put
                                    tree if
                                        m "not if _l0 _node.first@ !" __pg-put m "1" __pg-back m "break end" __pg-put
                                        m "_node PegNode.next.addr peg.last! end continue end end" __pg-put
                                    else
                                        m nil "not if " kind "str" string-equal? if "2drop" else "drop" end __pg-join __pg-put m "1" __pg-back m "break end" __pg-put
                                        m nil "_b! _a _b " o "call" __pg-get " _a! continue end" __pg-join __pg-put
                                    end
                                end
                            end
                        end
                    end
                end
                m "break end again" __pg-put
                m d __pg-shallower
                tree not if m "_a" __pg-put end
                m "1" __pg-put
                tree not if m "end" __pg-put end
                m "end" __pg-put
                m d __pg-finish
                d __pg-result let res in
                    m "effects" __pg-get name "[* | peg:Peg] -> " res string-append map-set at "[*, peg:Peg | min:int] -> " res string-append map-set drop
                end
            end
        end
    end
end
compile-only

#__pg-parse [* | m] -> [*]
# NAME.parse, and for a tree NAME.kind_name, NAME.show and the kinds.
word __pg-parse
    let m in
        m "cur" m "at" __pg-get map-set drop
        m "start" __pg-get m "parse" __pg-own m "ctx" __pg-get m __pg-tree? let d name ctx tree in
            tree if "PegNode" else d "kind" __pg-get end let kind in
                tree if d "kind" __pg-get "" string-equal? not else 0 end if
                    "a grammar with nodes begins with a node, operators without a kind or a rule without one" d "tok" __pg-get __pg-fail
                end
                kind "" string-equal? if "" else kind __pg-zero end let zero in
                    list-new "the end of the text" list-append m swap __pg-expect m __pg-peeker let last peek in
                        m nil "word " name __pg-join __pg-put
                        ctx nil? not if m nil "let " ctx m "ctx-kind" __pg-get __pg-local " in" __pg-join __pg-put end
                        m nil m "__data" __pg-own " SETS-AT _peg_new let peg:Peg in" __pg-join __pg-put
                        ctx nil? not if m nil ctx " as int peg.ctx!" __pg-join __pg-put end
                        tree if m "peg _peg_root let _v:PegNode in" __pg-put
                        elif kind "" string-equal? not if m nil zero "let " "_v" kind __pg-local " in" __pg-join __pg-put end
                        m nil "peg " m "__" d "name" __pg-get string-append __pg-own " let _ok in" __pg-join __pg-put
                        tree not kind "" string-equal? not and if m "_v!" __pg-put end
                        m nil "_ok if peg " peek " 256 != if peg " last int>string " _peg_note 0 _ok! end end peg.msg@ nip if 0 _ok! end _ok if" __pg-join __pg-put
                        tree if m "peg _v _peg_parsed" __pg-put elif kind "" string-equal? not if m "_v" __pg-put end
                        m "\"\" else" __pg-put
                        tree if m "peg.block@ _peg_blocks_free" __pg-put end
                        m zero __pg-put m "peg _peg_error end peg hfree end end end" __pg-put
                        kind "" string-equal? not if m "end" __pg-put end
                        ctx nil? not if m "end" __pg-put end
                        m "effects" __pg-get name
                        list-new "text:str" list-append
                        ctx nil? not if ctx m "ctx-kind" __pg-get dup "" string-equal? if drop "any" end __pg-local list-append end
                        __pg-side " -> " string-append
                        list-new kind "" string-equal? not if "v:" kind string-append list-append end "err:str" list-append
                        __pg-side string-append
                        map-set drop
                    end
                end
            end
            tree if
                m "kind_name" __pg-own m "show" __pg-own m "__data" __pg-own let kn sh data in
                    m nil "word " kn " " data " NAMES-AT + swap _peg_line end word " sh " " data " NAMES-AT + _peg_show end" __pg-join __pg-put
                    m "effects" __pg-get kn "[* | kind:int] -> [* | str]" map-set sh "[*, sb:ptr | node:PegNode] -> [* | sb:ptr]" map-set drop
                end
            end
        end
    end
end
compile-only

#__pg-on [*] -> [*]
# What the words that are made call, imported once by its own names.
word __pg-on
    "peg.on" ct-store-has? if ret end
    "peg.on" 1 ct-store-set
    list-new let out in
        out ct-parser-current "import" token-with-lexeme __pg-add
        out ct-parser-current "peg_run.sl" token-with-lexeme __pg-add
        out list>syntax emit
    end
end
compile-only

#grammar [*] -> [*]
# grammar NAME [with CTX[:KIND]] ... end: see the top.
word grammar
    ct-parser-current let at in
        ct-parser-definition nil? not if "grammar stands at the top level" at __pg-fail end
        0 ct-parser-peek nil? if "grammar needs a name: grammar Calc ... end" at __pg-fail end
        ct-parser-consume let name in
            # (in a file imported `as m` it is m.Calc, a private one FILE:Calc)
            name token-lexeme ":" string-split list-last "." string-split list-last identifier? not if "grammar needs a name: grammar Calc ... end" name __pg-fail end
            nil "" let ctx kind in
                0 ct-parser-peek dup nil? if drop 0 else token-lexeme "with" string-equal? end if
                    ct-parser-consume drop
                    ct-parser-consume token-lexeme ":" string-split let parts in
                        parts 0 list-get ctx!
                        parts list-length 2 == if parts 1 list-get kind! end
                    end
                end
                map-new "at" name map-set "name" name token-lexeme map-set "ctx" ctx map-set "ctx-kind" kind map-set
                "i" 0 map-set "in-operators" 0 map-set "skip" nil map-set "defs" map-new map-set "start" nil map-set
                "nodes" 0 map-set "node-names" list-new "text" list-append map-set "rows" map-new map-set "row-sets" list-new map-set
                "sets" map-new map-set "scanners" map-new map-set "scanner" 0 map-set "peeker" nil map-set "effects" map-new map-set
                "words" list-new map-set "out" list-new map-set "cur" name map-set "values" 0 map-set "level" 0 map-set
                "atoms" at __pg-read map-set
                let m in
                    m __pg-definitions
                    m __pg-analyse
                    __pg-on
                    m "defs" __pg-get map-values let ds in
                        ds list-length for i in
                            ds i list-get let d in
                                d "ops" map-has? if m d __pg-operator-rule
                                elif d __pg-token? not if m d __pg-rule end
                            end
                        end
                    end
                    m __pg-parse
                    m "cur" name map-set drop
                    m __pg-data
                    # (the places in the data, now known)
                    m "row-sets" __pg-get list-length 257 * int>string m "names-at" __pg-get int>string let sets names in
                        m "out" __pg-get let out in
                            out list-length for i in
                                out i list-get token-lexeme let s in
                                    s "SETS-AT" string-equal? if out i m sets __pg-token-of list-set drop
                                    elif s "NAMES-AT" string-equal? if out i m names __pg-token-of list-set drop end
                                end
                            end
                            m "node-names" __pg-get let ns in
                                ns list-length 1 - for i in
                                    m nil "const " m ns i 1 + list-get __pg-own " " i 1 + int>string __pg-join __pg-put
                                end
                            end
                            m "words" __pg-get out list-extend list>syntax emit
                        end
                    end
                    m "effects" __pg-get let es in
                        es map-keys let ks in ks list-length for i in ks i list-get dup es swap __pg-get __pg-effect end end
                    end
                end
            end
        end
    end
end
immediate
compile-only

word __pg-forms-on
    "grammar NAME" ct-parser-register-definition-form
    "grammar" ct-parser-register-block-opener
end
compile-only
compile-time __pg-forms-on
