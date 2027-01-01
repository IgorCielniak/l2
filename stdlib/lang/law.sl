# lang/law - rewrite rules that test themselves
#
#   import lang/law.sl
#
#   law reverse reverse =>                  # both together do nothing
#   law $x 0 + => $x                        # $x: a number, a constant, a local
#   law [* | s:str] to_upper to_upper => to_upper
#
# A law says that two pieces of code do the same.  The compiler puts the right
# side in place of the left one in the program's own words, and `l2 test` and
# `l2 fuzz --laws` run both sides with the same random inputs and compare what
# they leave, write and throw.  See docs/reference/laws.md.
#
#   law LEFT => RIGHT                       on one line, at the top level
#   law [INPUTS] LEFT => RIGHT              the inputs' types, when the words'
#   law [INPUTS] -> [OUTPUTS] LEFT => RIGHT    effects do not say them
#   trusted-law LEFT => RIGHT               used although it cannot be tested
#
# LEFT and RIGHT are code without branches: words, constants, literals, &word
# and holes.  A hole stands for one value that costs nothing to make: a literal,
# a constant, &word, or the name of a `let` or `for`.
#
#   $x           any such value of one cell
#   $x:int       a literal: int, float, char or string (a string is two cells)
#
# A law about values alone (numbers; no text, no memory, holes without a type) is used on
# what the words compute too, whatever stands between its words in the source: a `let`,
# a word copied in, a loop.  That is in the compiler's SSA form: every word at -O3, those
# with a loop below it.
#
#   l2s -p law=show app.sl                  a note where each law was used
#   l2s -p law=cost app.sl                  how often, and what it cost
#   l2s -p law=off app.sl                   without them, to compare

import ../core/core.sl
import ct_store.sl
import tree.sl
import effect_items.sl
import short_circuit.sl

# ---------------------------------------------------------------------------
#  Reading a law
# ---------------------------------------------------------------------------
# What the store keeps of a law is a map: "n" (its number, from 1), "text" (as
# written), "at" (its token), "trusted", "effect" (the inputs' text, nil), "outs"
# (the outputs', nil), "holes" ([name, constraint] each).  Its sides are words of
# the file it is in, _law_N_left and _law_N_right, so that its words are the
# ones that file sees and an unknown one is an error there; nothing calls
# them, and the program does not have them.

# A message at a law.
[*, severity:any, code:any, message:any | token:any] -> [*]
word _law-tell
    let severity code message at in
        severity code severity "error" string-equal? if "parser_error" else nil end nil message at token-origin list-new diagnostic-new
        severity "error" string-equal? if ct-diagnostic-raise elif severity "warning" string-equal? if ct-diagnostic-warning else ct-diagnostic-note end
    end
end
compile-only

[*, message:any | token:any] -> [*]
word _law-bad let m at in "error" "law-invalid" "law: " m string-append at _law-tell end end
compile-only

# The tokens after it on its line.
[* | at:any] -> [* | tokens:any]
word _law-line
    let at in
        list-new
        begin
            ct-parser-eof? if break end
            0 ct-parser-peek dup nil? if drop break end
            token-line at token-line == not if break end
            ct-parser-consume list-append
        again
    end
end
compile-only

[* | tokens:any] -> [* | text:any]
word _law-lexemes
    let ts in
        list-new ts list-length for i in ts i list-get token-lexeme list-append end " " string-join
        "[ *" "[*" string-replace " , " ", " string-replace " ]" "]" string-replace
    end
end
compile-only

# One `[ ... ]` at the start of the tokens: the rest, and its text.
[*, tokens:a | at:any] -> [*, tokens:a | text:any]
word _law-effect
    let ts at in
        ts list-length for i in
            ts i list-get token-lexeme "]" string-equal? if
                ts i 1 + ts list-length list-slice
                ts 0 i 1 + list-slice _law-lexemes
                ret
            end
        end
        "the inputs `[` have no `]` on this line" at _law-bad nil nil
    end
end
compile-only

# The hole a token is, now in holes as [name, constraint]: the name of its local, `_x` for
# `$x`; nil when it is none.
[*, token:any | holes:any] -> [* | name:any]
word _law-hole
    let t holes in
        t token-lexeme let w in
            w "$" string-starts-with? w string-length 1 > and not if
                w "$" string-contains? w "\"" string-starts-with? not and w "'" string-starts-with? not and w "\\" string-starts-with? not and if
                    "`" w string-append "`: a hole of a law is a value of its own, not a part of a word" string-append t _law-bad
                end
                nil ret
            end
            w "$$" string-starts-with? if "`" w string-append "`: a law has no holes for code, since nothing could test it; a hole `$x` is one value" string-append t _law-bad end
            "! @ . & [ ]" " " string-split let marks in marks list-length for i in w marks i list-get string-contains? if
                "`" w string-append "`: a hole of a law is a value of its own, not a part of a word" string-append t _law-bad
            end end end
            w ":" string-split let p in
                p list-length 1 > if p 1 list-get else "any" end let con in
                    "any int float char string" " " string-split con list-contains? not p list-length 2 > or if
                        "`" w string-append "`: a hole of a law is $x, or $x:int, $x:float, $x:char or $x:string for a literal" string-append t _law-bad
                    end
                    p 0 list-get "$_" string-equal? if "`$_`: a hole of a law needs a name" t _law-bad end
                    "_" p 0 list-get 1 p 0 list-get string-length string-slice string-append let name in
                        holes list-length for i in
                            holes i list-get 0 list-get name string-equal? if
                                p list-length 1 > holes i list-get 1 list-get con string-equal? not and if
                                    "`" w string-append "`: this hole was `:" string-append holes i list-get 1 list-get string-append "` before" string-append t _law-bad
                                end
                                name ret
                            end
                        end
                        holes list-new name list-append con list-append list-append drop
                        name
                    end
                end
            end
        end
    end
end
compile-only

# An error for a token that opens or closes a block, or jumps: a side is read
# as the body of a word, which it would end or change.
[* | token:any] -> [*]
word _law-no-block
    let t in
        "if else elif end while do begin again for range in let match defer try catch finally ret break continue word macro struct law trusted-law `" " " string-split t token-lexeme list-contains? if
            "`" t token-lexeme string-append "`: a law is code without branches and blocks: words, constants, literals and holes" string-append t _law-bad
        end
    end
end
compile-only

# The tokens of a side with its holes as the names of locals.
[*, tokens:a, holes:any | right:any] -> [* | tokens:a]
word _law-side
    let ts holes right in
        list-new let out in
            ts list-length for i in
                ts i list-get let t in
                    t _law-no-block
                    holes list-length t holes _law-hole let had name in
                        right holes list-length had > and if
                            "`" t token-lexeme string-append "` is not in the left side" string-append t _law-bad
                        end
                        name nil? if
                            t token-lexeme dup "\\$" string-starts-with? if t swap dup 1 swap string-length string-slice token-with-lexeme else drop t end
                        else t name token-with-lexeme end
                    end
                end
                out swap list-append out!
            end
            out
        end
    end
end
compile-only

# Defines a side: `word NAME let HOLES in TOKENS end end`.
[*, at:any, name:any, holes:any | tokens:any] -> [*]
word _law-emit
    let at name holes ts in
        list-new at "word" token-with-lexeme list-append at name token-with-lexeme list-append
        holes list-length 0 > if
            at "let" token-with-lexeme list-append
            holes list-length for i in
                holes i list-get let h in at h 0 list-get h 1 list-get "string" string-equal? if ":str" string-append end token-with-lexeme list-append end
            end
            at "in" token-with-lexeme list-append
        end
        ts list-extend
        holes list-length 0 > if at "end" token-with-lexeme list-append end
        at "end" token-with-lexeme list-append
        ct-parser-inject
    end
end
compile-only

[* | trusted:any] -> [*]
word _law-read
    ct-parser-definition dup nil? if drop else
        "a law stands at the top level, not in the definition of '" swap string-append "'" string-append ct-parser-current _law-bad
    end
    ct-parser-current dup _law-line let trusted at ts in
        ts list-length 0 == if "expected: law LEFT => RIGHT" at _law-bad end
        ts _law-lexemes let text in
            nil nil let effect outs in
                ts 0 list-get token-lexeme "[" string-equal? if
                    ts at _law-effect effect! ts!
                    ts list-length 0 > if
                        ts 0 list-get token-lexeme "->" string-equal? if
                            ts 1 ts list-length list-slice at _law-effect outs! ts!
                        end
                    end
                end
                -1 ts list-length for i in ts i list-get token-lexeme "=>" string-equal? if
                    dup 0 >= if "a law has one `=>`" ts i list-get _law-bad end
                    drop i
                end end
                let k in
                    k 0 < if "expected: law LEFT => RIGHT, on one line" at _law-bad end
                    k 0 == if "the left side has no code" at _law-bad end
                    list-new let holes in
                        ts 0 k list-slice holes 0 _law-side ts k 1 + ts list-length list-slice holes 1 _law-side let left right in
                            left _law-lexemes right _law-lexemes string-equal? if "both sides are the same" at _law-bad end
                            "law.list" list-new ct-store-get-or let all in
                                all list-length 1 + let n in
                                    "law.list" all
                                    map-new "n" n map-set "text" text map-set "at" at map-set "trusted" trusted map-set
                                    "effect" effect map-set "outs" outs map-set "holes" holes map-set
                                    list-append ct-store-set
                                    at "_law_" n int>string string-append "_right" string-append holes right _law-emit
                                    at "_law_" n int>string string-append "_left" string-append holes left _law-emit
                                    n 1 == if "program.parsed" "_law-parsed" nil ct-event-subscribe drop end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

# `law LEFT => RIGHT`: both do the same.  The compiler uses it where the program
# has the left side, and `l2 test` tests it.
[*] -> [*]
word law 0 _law-read end
immediate compile-only

# A law that is used although nothing can test it, or although it does not
# hold for every value its words take.
[*] -> [*]
word trusted-law 1 _law-read end
immediate compile-only

# ---------------------------------------------------------------------------
#  What a law takes and leaves
# ---------------------------------------------------------------------------
# The stack of a side is followed with the types in its words' effects.  A
# cell is a map: "name", "kind" (nil: none), "k" of "cnt" (a `s:str` is two
# cells), "g" (the item it is a cell of), "any" (1: a word of core.sl takes it, any
# value will do), "of" (the word whose effect has no type for it).

# The cells of the items of a word's effect.
[*, items:any | def:any] -> [* | cells:any]
word _law-cells
    let items d in
        d nil? if 0 elif d ct-def-place dup nil? if drop 0 else source-origin-path "/core.sl" string-ends-with? end
        list-new 0 let core out i in
            while i items list-length < do
                items i list-get let it in
                    it 0 list-get it 1 list-get 1 let name kind cnt in
                        i 1 + items list-length < if it items i 1 + list-get _vals-pair? if "str" kind! 1 i+! end end
                        kind nil? not if
                            kind "str" string-equal? if 2 cnt!
                            elif kind ct-kind-info dup nil? if drop else "cells" _vals-get cnt! end
                        end
                        "law.item" 0 ct-store-get-or 1 + let g in
                            "law.item" g ct-store-set
                            cnt for k in
                                out map-new "name" name map-set "kind" kind map-set "k" k map-set "cnt" cnt map-set "g" g map-set
                                "any" core kind nil? and map-set "of" d nil? if nil else d ct-def-name end map-set list-append out!
                            end
                        end
                    end
                end
                1 i+!
            end
            out
        end
    end
end
compile-only

# The value is taken as param says.
[*, cell:any | param:any] -> [*]
word _law-refine
    let c p in
        c "kind" _vals-get nil? if
            p "kind" _vals-get nil? if
                p "any" _vals-get if c "any" 1 map-set drop else c "of" p "of" _vals-get map-set "name" p "name" _vals-get map-set "vague" 1 map-set drop end
            else
                "name kind k cnt g of" " " string-split let ks in
                    ks list-length for i in c ks i list-get p over _vals-get map-set drop end
                end
            end
        end
    end
end
compile-only

# A cell that a word only moves: `[*, b | a] -> [*, a | b]`.
[*, a:any | b:any] -> [* | bool]
word _law-same-name?
    let a b in
        a "kind" _vals-get nil? b "kind" _vals-get nil? and and-if a "name" _vals-get b "name" _vals-get string-equal? end
    end
end
compile-only

# The word called on the stack followed: nil, or why it cannot be.
[*, st:any | def:any] -> [* | why:any]
word _law-call
    let st d in
        d ct-def-name ct-def-kinds let text in
            text nil? if "nobody knows what `" d ct-def-name string-append "` takes: it has no effect that says so" string-append ret end
            text _vals-sides let sides in
                sides nil? if nil nil else
                    sides 0 list-get _vals-side
                    sides list-length 2 == if sides 1 list-get _vals-side else nil end
                end
                let ins outs in
                    ins nil? outs nil? or if "`" d ct-def-name string-append "` does not take or leave a fixed number of values: " string-append text string-append ret end
                    ins d _law-cells outs d _law-cells "cells" let ps qs key in
                        ps list-length let n in
                            # (what is missing is an input)
                            while st key _vals-get list-length n < do
                                st key st key _vals-get
                                ps n st key _vals-get list-length - 1 - list-get map-clone "input" 1 map-set
                                let l c in
                                    st "closed" _vals-get if 2drop "it takes more values than its inputs say" ret end
                                    st "inputs" st "inputs" _vals-get c list-push-front map-set drop
                                    l c list-push-front
                                end
                                map-set drop
                            end
                            st key _vals-get let l in
                                l list-length n - let base in
                                    n for i in l base i + list-get ps i list-get _law-refine end
                                    l 0 base list-slice let left in
                                        qs list-length for i in
                                            qs i list-get let q in
                                                n for j in
                                                    ps j list-get q _law-same-name? if l base j + list-get q! break end
                                                end
                                                left q list-append left!
                                            end
                                        end
                                        st key left map-set drop
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        nil
    end
end
compile-only

# "int", "float" or "str": what a constant is.
[* | def:any] -> [* | kind:any]
word _law-const
    ct-def-ops dup nil? if drop "int" ret end
    dup list-empty? if drop "int" ret end
    0 list-get let op in
        op "op" _vals-get "literal" string-equal? not if "int" ret end
        op "data" _vals-get "\"" string-starts-with? if "str" else "float" end
    end
end
compile-only

[*, st:any | cell:any] -> [*]
word _law-push let st c in st "cells" st "cells" _vals-get c list-append map-set drop end end
compile-only

[*, name:any | kind:any] -> [* | cells:any]
word _law-plain list-new rot list-append swap list-append list-new swap list-append nil _law-cells end
compile-only

# The stack after the nodes of a side; nil, or why nobody can tell.
[*, st:any | nodes:any] -> [* | why:any]
word _law-follow
    let st nodes in
        nodes list-length for i in
            nodes i list-get let n in
                n node-op let what in
                    what "call" string-equal? if
                        n "def" map-get not if drop "nobody knows what `" n "name" _vals-get string-append "` takes" string-append ret end
                        st swap _law-call dup nil? if drop else ret end
                    elif what "local" string-equal? if st "holes" _vals-get n "name" _vals-get _vals-get let cs in cs list-length for k in st cs k list-get _law-push end end
                    elif what "str" string-equal? if "text" "str" _law-plain let cs in st cs 0 list-get _law-push st cs 1 list-get _law-push end
                    elif what "float" string-equal? if st "x" "float" _law-plain 0 list-get _law-push
                    elif what "const" string-equal? if
                        "value" n "def" _vals-get _law-const _law-plain let cs in cs list-length for k in st cs k list-get _law-push end end
                    else st "n" "int" _law-plain 0 list-get _law-push
                    end
                end
            end
        end
        nil
    end
end
compile-only

# Cells as an effect has them: `[*, a:int | s:str]`.
[* | cells:any] -> [* | text:any]
word _law-items
    let cs in
        list-new list-new 0 let out names i in
            while i cs list-length < do
                cs i list-get let c in
                    c "cnt" _vals-get c "kind" _vals-get c "name" _vals-get let cnt kind name in
                        kind nil? not cnt 1 > and if
                            # (all its cells, side by side)
                            1 cnt for k in
                                i k + cs list-length < and-if
                                    cs i k + list-get let d in d "g" _vals-get c "g" _vals-get == d "k" _vals-get k == and end
                                end and
                            end
                            if cnt 1 - i+! else
                                kind "str" string-equal? c "k" _vals-get 0 == and if "ptr" else "int" end
                                name kind "str" string-equal? if c "k" _vals-get if "_len" else "_addr" end else "" end string-append name! kind!
                            end
                        end
                        # (two inputs of one name)
                        name "_" string-starts-with? if name 1 name string-length string-slice name! end
                        names name list-contains? if name i int>string string-append name! end
                        names name list-append drop
                        # (any cell will do: integers)
                        kind nil? c "any" map-get not if drop 0 end and if "int" kind! end
                        out name ":" string-append kind nil? if "any" else kind end string-append list-append out!
                    end
                end
                1 i+!
            end
            out list-length 0 == if "[*]" ret end
            out list-length 1 - let last in
                last 0 == if "[* | " else "[*, " out 0 last list-slice ", " string-join string-append " | " string-append end
                out last list-get string-append "]" string-append
            end
        end
    end
end
compile-only

# An input the law says is of a kind that is narrower than what its words
# take: nothing at the place would tell whether the value is one (nil: none).
[*, given:any | found:any] -> [* | name:any]
word _law-narrow
    let gs fs in
        gs list-length fs list-length min let n in
            n for i in
                gs gs list-length n - i + list-get fs fs list-length n - i + list-get let g f in
                    g "kind" _vals-get f "kind" _vals-get let a b in
                        a nil? if continue end
                        a "int" string-equal? a "float" string-equal? or if continue end
                        b nil? if f "vague" map-get swap drop f "any" _vals-get not or if continue end
                        elif a b string-equal? if continue
                        elif b _vals-form "ptr" string-equal? if continue end
                        g "name" _vals-get ":" string-append a string-append ret
                    end
                end
            end
        end
        nil
    end
end
compile-only

# An input no values can be made for (nil: none).
[* | cells:any] -> [* | why:any]
word _law-unsure
    let text in
        text _vals-side let items in
            items list-length for i in
                items i list-get let it in
                    it 1 list-get let kind in
                        kind nil? if continue end
                        kind "ptr(" string-starts-with? kind "Quot" string-equal? or if "`" it 0 list-get string-append "` is a word to call" string-append ret end
                        kind _vals-form "ptr" string-equal? if
                            i 1 + items list-length < if it items i 1 + list-get _vals-pair? if continue end end
                            "`" it 0 list-get string-append "` is a plain " string-append kind string-append ", and nobody knows how many bytes are there" string-append ret
                        end
                    end
                end
            end
        end
        nil
    end
end
compile-only

# An input whose word's effect gives no type (nil: none).
[* | cells:any] -> [* | why:any]
word _law-vague
    let cs in
        cs list-length for i in
            cs i list-get let c in
                c "kind" _vals-get nil? c "vague" map-get not if drop 0 end and if
                    "the effect of `" c "of" _vals-get string-append "` gives no type for `" string-append c "name" _vals-get string-append "`" string-append ret
                end
            end
        end
        nil
    end
end
compile-only

# What a side starts with: holes is a map name -> cells; cells the inputs (nil: to
# be found).
[*, holes:any | cells:any] -> [* | st:any]
word _law-stack
    let holes cs in
        map-new "holes" holes map-set "closed" cs nil? not map-set
        cs nil? if list-new cs! end
        "cells" cs list-clone map-set "inputs" cs list-clone map-set
    end
end
compile-only

[* | law:any] -> [* | map:any]
word _law-hole-cells
    "holes" _vals-get map-new let hs out in
        hs list-length for i in
            hs i list-get let h in
                out h 0 list-get h 0 list-get
                h 1 list-get let con in
                    con "any" string-equal? if nil elif con "float" string-equal? if con elif con "string" string-equal? if "str" else "int" end
                end
                _law-plain
                h 1 list-get "any" string-equal? if dup 0 list-get "any" 1 map-set drop end
                map-set out!
            end
        end
        out
    end
end
compile-only

# Finds the law's inputs and outputs: "in" and "out" (texts), "why" when it cannot be
# tested, "error" when it cannot be right.
[* | law:any] -> [*]
word _law-kinds
    let w in
        w _law-hole-cells let holes in
            # (from the effects)
            holes nil _law-stack let st in
                st w "left" _vals-get _law-follow let why in
                    w "effect" _vals-get nil? not if
                        w "effect" _vals-get _vals-side let items in
                            items nil? if w "error" "its inputs are written `[*, a:int | s:str]`" map-set drop ret end
                            items nil _law-cells let given in
                                given st "inputs" _vals-get _law-narrow let narrow in
                                    narrow nil? not if
                                        w "narrow" 1 map-set "why" "its words take more than `" narrow string-append "`, and the place where it is used would not tell whether the value is one: put the word that makes the value into the left side" string-append map-set drop
                                    end
                                end
                                holes given _law-stack st!
                                st w "left" _vals-get _law-follow why!
                            end
                        end
                    end
                    why nil? if holes st "inputs" _vals-get _law-stack "closed" w "effect" _vals-get nil? not map-set else nil end let sr in
                        why nil? if
                            sr w "right" _vals-get _law-follow why!
                            why nil? if
                                # (what the right side takes more is below what the left one leaves)
                                sr "inputs" _vals-get list-length st "inputs" _vals-get list-length - let more in
                                    st "cells" _vals-get list-length more + sr "cells" _vals-get list-length let a b in
                                        a b != if
                                            w "error" "the left side leaves " a int>string string-append " " string-append a 1 == if "cell" else "cells" end string-append ", the right one " string-append b int>string string-append map-set drop ret
                                        end
                                    end
                                    sr "inputs" _vals-get let ins in
                                        w "in" ins holes w "holes" _vals-get _law-all-inputs _law-items map-set
                                        "out" sr "inputs" _vals-get 0 more list-slice st "cells" _vals-get list-extend _law-items map-set drop
                                        w "effect" _vals-get nil? if ins _law-vague why! end
                                    end
                                end
                            end
                        end
                    end
                    why nil? not if
                        # (its words do not say it: the law does)
                        w "effect" _vals-get nil? w "outs" _vals-get nil? or if
                            why "it takes more values than its inputs say" string-equal? if w "error" why map-set drop ret end
                            w "why" why map-set drop ret
                        end
                        w "in" w "effect" _vals-get _vals-side nil _law-cells holes w "holes" _vals-get _law-all-inputs _law-items map-set drop
                    end
                    w "outs" _vals-get nil? not if w "out" w "outs" _vals-get map-set drop end
                    w "in" _vals-get _law-unsure let why2 in why2 nil? not if w "why" why2 map-set drop end end
                end
            end
        end
    end
end
compile-only

# The inputs with those for the holes above them.
[*, cells:a, holes:any | order:any] -> [* | cells:a]
word _law-all-inputs
    let cs holes order in
        cs list-clone order list-length for i in holes order i list-get 0 list-get _vals-get list-extend end
    end
end
compile-only

# ---------------------------------------------------------------------------
#  Before the laws are used
# ---------------------------------------------------------------------------

# The code of a side.
[*, def:any | holes:any] -> [* | nodes:any]
word _law-nodes
    let d holes in
        d ct-def-tree holes list-length 0 > if 0 list-get "children" _vals-get end
    end
end
compile-only

# What cannot be in a law (nil: nothing).
[* | nodes:any] -> [* | why:any]
word _law-form
    let nodes in
        nodes list-length for i in
            nodes i list-get let n in
                "int float str char const addr local call" " " string-split n node-op list-contains? if continue end
                n node-op "macro" string-equal? if
                    "`" n "name" _vals-get string-append "` is a macro: a law is made of words, constants, literals and holes" string-append ret
                end
                "`" n "token" _vals-get token-lexeme string-append "`: a law is code without branches: words, constants, literals and holes" string-append ret
            end
        end
        nil
    end
end
compile-only

# The definition's own name, whatever the file at hand calls it.
[* | node:any] -> [* | name:any]
word _law-name
    dup "def" map-get if nip ct-def-name else drop "name" _vals-get end
end
compile-only

# The words of the program a side has.
[* | nodes:any] -> [* | names:any]
word _law-names
    let nodes in
        list-new nodes list-length for i in
            nodes i list-get let n in
                n node-op let op in
                    op "call" string-equal? op "const" string-equal? or op "addr" string-equal? or if n _law-name list-append end
                end
            end
        end
    end
end
compile-only

# The warning for a law that is not used.
[*, law:any | why:any] -> [*]
word _law-unused
    let w why in
        w "narrow" map-has? if
            "law-narrow" "the law is not used, because it does not hold for every value: " why string-append
        else
            "law-untested" "the law is not used, because nothing can test it: " why string-append
            w "effect" _vals-get nil? if ". Write its inputs: `law [* | s:str] ...`"
            elif w "outs" _vals-get nil? why "nobody knows" string-starts-with? and if ". Write what it leaves too: `law [* | s:str] -> [* | n:int] ...`"
            else "" end string-append
        end
        " (or `trusted-law`, when you know that it is right)" string-append
        let code text in "warning" code text w "at" _vals-get _law-tell end
    end
end
compile-only

# A side's word (in a file imported `as` a name its own has that before it).
[* | name:any] -> [* | def:any]
word _law-def-of
    let name in
        name ct-def-find dup nil? not if ret end drop
        ct-program-defs let defs in
            defs list-length for i in
                defs i list-get dup ct-def-name dup "." name string-append string-ends-with? swap name string-equal? or if ret end drop
            end
        end
        nil
    end
end
compile-only

# The laws with the code of their sides; an error for what cannot be in one.
[*] -> [* | laws:any]
word _law-sides
    "law.list" list-new ct-store-get-or let all in
        all list-length for i in
            all i list-get let w in
                "_law_" w "n" _vals-get int>string string-append dup "_left" string-append _law-def-of swap "_right" string-append _law-def-of let l r in
                    l "used" 1 ct-def-tag r "used" 1 ct-def-tag
                    w "ldef" l map-set "rdef" r map-set
                    "left" l w "holes" _vals-get _law-nodes map-set "right" r w "holes" _vals-get _law-nodes map-set drop
                end
                w "left" _vals-get _law-form dup nil? if drop w "right" _vals-get _law-form end
                dup nil? if drop else w "at" _vals-get _law-bad end
                w "words" w "left" _vals-get _law-names map-set "adds" w "right" _vals-get _law-names map-set drop
                w "words" _vals-get list-empty? if "the left side needs a word: with values alone it is found everywhere" w "at" _vals-get _law-bad end
            end
        end
        all
    end
end
compile-only

# The laws with their code and kinds; an error for a wrong one.
[*] -> [* | laws:any]
word _law-all
    _law-sides let all in
        all list-length for i in all i list-get _law-check end
        all
    end
end
compile-only

[* | law:any] -> [*]
word _law-check
    let w in
        w _law-kinds
        w "error" map-get if w "at" _vals-get _law-bad else drop end
    end
end
compile-only

[* | nodes:any] -> [* | defs:any]
word _law-handles
    let nodes in
        list-new nodes list-length for i in
            nodes i list-get "def" map-get if list-append else drop end
        end
    end
end
compile-only

# The word of the left side to look for: one of core.sl is nearly everywhere (nil:
# a built-in, not in the program).
[* | law:any] -> [* | def:any]
word _law-rare
    "left" _vals-get _law-handles let hs in
        hs list-empty? if nil ret end
        hs list-length for i in
            hs i list-get ct-def-place dup nil? if drop else
                source-origin-path "/core.sl" string-ends-with? not if hs i list-get ret end
            end
        end
        hs 0 list-get
    end
end
compile-only

# The left side for ct-def-find-ops, which is fast; nil when it has a hole (a local is two
# operations).
[* | law:any] -> [* | pattern:any]
word _law-pattern
    "left" _vals-get list-new let nodes out in
        nodes list-length for i in
            nodes i list-get let n in
                n node-op "local" string-equal? if nil ret end
                n node-op "call" string-equal? if n _law-name else "%any" end let name in
                    n node-op "call" string-equal? name "%" string-contains? name "|" string-contains? or and if nil ret end
                    out name list-append drop
                end
            end
        end
        out " " string-join
    end
end
compile-only

# The program's own words that may have the left side.
[* | law:any] -> [* | names:any]
word _law-places
    dup _law-rare swap _law-pattern map-new let d pat names in
        d nil? if names ret end
        d ct-def-callers let ds in
            ds nil? if names ret end
            ds list-length for i in
                ds i list-get let c in
                    c ct-def-own? not if continue end
                    c ct-def-name "_law_" string-contains? if continue end
                    pat nil? not if c pat ct-def-find-ops list-empty? if continue end end
                    names c ct-def-name 1 map-set drop
                end
            end
        end
        names
    end
end
compile-only

# "live" on those that another one which has places may give a place.
[* | laws:any] -> [*]
word _law-woken
    let all in
        begin
            map-new 0 let added more in
                all list-length for i in
                    all i list-get let w in
                        w "live" _vals-get if w "adds" _vals-get let as in as list-length for k in added as k list-get 1 map-set drop end end end
                    end
                end
                all list-length for i in
                    all i list-get let w in
                        w "live" _vals-get not if
                            w "words" _vals-get let ws in
                                ws list-length for k in added ws k list-get map-has? if w "live" 1 map-set drop 1 more! break end end
                            end
                        end
                    end
                end
                more not if ret end
            end
        again
    end
end
compile-only

# The law is about values alone: no text, no address, and every hole any value.
[* | law:any] -> [* | bool]
word _law-of-values?
    let w in
        w "holes" _vals-get let hs in hs list-length for i in hs i list-get 1 list-get "any" string-equal? not if 0 ret end end end
        w "effect" _vals-get dup nil? if drop "" end "str" string-contains? if 0 ret end
        w "left" _vals-get list-clone w "right" _vals-get list-extend let nodes in
            nodes list-length for i in
                nodes i list-get let n in
                    n node-op "str" string-equal? if 0 ret end
                    n "def" map-get if
                        ct-def-name ct-def-kinds let text in
                            text nil? if continue end
                            ":ptr :str :any... ptr] str]" " " string-split let marks in marks list-length for k in text marks k list-get string-contains? if 0 ret end end end
                        end
                    else drop end
                end
            end
        end
        1
    end
end
compile-only

# Gives the compiler those about values: it uses them on what the program's words
# compute, whatever stands between a law's words in the source.
[*, laws:any, off:any | show:any] -> [*]
word _law-values
    let all off show in
        "law.values" ct-store-has? if ret end
        "law.values" 1 ct-store-set
        all list-length for i in
            all i list-get let w in
                off w "n" _vals-get map-has? w _law-of-values? not or if continue end
                w _law-check
                w "why" map-get if drop w "trusted" _vals-get not if continue end else drop end
                w "ldef" _vals-get w "rdef" _vals-get w "text" _vals-get show ct-value-law
            end
        end
    end
end
compile-only

# Those that may be used, "places" the words where; a warning, once, for one that
# nothing can test.  (One of a file that is not the program's own costs nothing more
# when it has no place.)
[* | mode:any] -> [* | laws:any]
word _law-prepare
    _law-sides list-new "law.off" map-new ct-store-get-or "law.told" ct-store-has? let mode all out off told in
        all off mode "show" string-equal? _law-values
        all list-length for i in
            all i list-get let w in
                w "places" off w "n" _vals-get map-has? if map-new else w _law-places end map-set drop
                w "live" w "places" _vals-get map-length 0 > map-set drop
            end
        end
        all _law-woken
        all list-length for i in
            all i list-get let w in
                off w "n" _vals-get map-has? if continue end
                w "live" _vals-get not told w "ldef" _vals-get ct-def-own? not or and if continue end
                w _law-check
                w "why" map-get not if drop nil end let why in
                    why nil? w "trusted" _vals-get or if w "live" _vals-get if out w list-append out! end
                    elif told not if w why _law-unused end
                end
            end
        end
        "law.told" 1 ct-store-set
        out
    end
end
compile-only

# ---------------------------------------------------------------------------
#  Using them
# ---------------------------------------------------------------------------
# A match is code side by side in one list of ct-def-tree's nodes, so with no
# branch and no `end` between.  What a macro does with the tokens after it is
# seen in ct-def-ops: each node of a match has the operations made at its
# place ("a" to "b", their numbers), and they must follow each other.

[* | map:any] -> [* | key:any]
word _law-place let m in m "line" _vals-get int>string ":" string-append m "column" _vals-get int>string string-append end end
compile-only

# Gives the nodes of the lists their operations.
[*, def:any | lists:any] -> [*]
word _law-spans
    let d lists in
        d ct-def-ops map-new let ops at in
            # (the first and the last at each place; nil: not side by side)
            ops list-length for i in
                ops i list-get _law-place let key in
                    at key map-get if
                        let r in
                            r nil? if continue end
                            r 1 list-get i 1 - == if r 1 i list-set drop else at key nil map-set drop end
                        end
                    else drop at key list-new i list-append i list-append map-set drop end
                end
            end
            lists list-length for l in
                lists l list-get let ns in
                    ns list-length for i in
                        ns i list-get let n in
                            at n _law-place map-get not if drop nil end let r in
                                r nil? if continue end
                                r 0 list-get r 1 list-get let a b in
                                    ops a list-get let op in
                                        n node-op let what in
                                            what "call" string-equal? if a b == op "op" _vals-get "word" string-equal? and and-if op "data" _vals-get n _law-name string-equal? end
                                            elif what "local" string-equal? if n "set" map-has? not
                                            elif what "addr" string-equal? if a b ==
                                            elif what "int" string-equal? if a b == op "op" _vals-get "literal" string-equal? and
                                            elif what "float" string-equal? if a b ==
                                            elif what "char" string-equal? if a b ==
                                            elif what "str" string-equal? if a b ==
                                            else 0
                                            end
                                        end
                                    end
                                    if n "a" a map-set "b" b map-set drop end
                                end
                            end
                        end
                    end
                    # (a const's is its literal, at the const's own place)
                    ns list-length for i in
                        ns i list-get let n in
                            n node-op "const" string-equal? if
                                i 0 > if ns i 1 - list-get "b" map-get if 1 + else drop -1 end else -1 end let a in
                                    a 0 < i 1 + ns list-length < and if ns i 1 + list-get "a" map-get if 1 - else drop -1 end a! end
                                    a 0 >= a ops list-length < and if
                                        ops a list-get "op" _vals-get "literal" string-equal? if n "a" a map-set "b" a map-set drop end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

# The names of the word's locals: 1 for those of one cell.
[* | nodes:any] -> [* | map:any]
word _law-locals
    map-new let nodes out in
        nodes list-length for i in
            nodes i list-get let n in
                n "names" map-get not if drop list-new end let ks in
                    ks list-length for k in
                        ks k list-get token-lexeme ":" string-split let p in
                            p list-length 1 > if p 1 list-get else nil end let kind in
                                kind nil? if 1 elif kind "str" string-equal? if 0
                                elif kind ct-kind-info dup nil? if drop 1 else "cells" _vals-get 1 == end
                            end
                            let one in
                                out p 0 list-get out p 0 list-get map-get if one and else drop one end map-set drop
                            end
                        end
                    end
                end
                # (a name some block made: it hides a word too)
                n node-op "call" string-equal? n "def" map-has? not and if out n "name" _vals-get 0 map-set drop end
            end
        end
        out
    end
end
compile-only

# Whether the node is what the element of a left side says.
[*, ctx:any, elem:any, node:any | bound:any] -> [* | bool]
word _law-fits?
    let c e n bound in
        c "spans" map-has? if n "a" map-has? not if 0 ret end end
        e node-op n node-op let eo no in
            eo "local" string-equal? if
                e "name" _vals-get let h in
                    c "holes" _vals-get h _vals-get let what in
                        what "any" string-equal? if
                            "int char float addr" " " string-split no list-contains?
                            no "const" string-equal? if n "def" _vals-get _law-const "str" string-equal? not or end
                            no "local" string-equal? if c "locals" _vals-get n "name" _vals-get _vals-get 1 == or end
                        elif what "string" string-equal? if no "str" string-equal?
                        else no c "holes" _vals-get h _vals-get string-equal?
                        end
                    end
                    not if 0 ret end
                    bound h map-get if
                        let m in m node-op no string-equal? m "token" _vals-get token-lexeme n "token" _vals-get token-lexeme string-equal? and end
                    else drop bound h n map-set drop 1 end
                end
                ret
            end
            eo no string-equal? not if 0 ret end
            eo let what in
                what "int" string-equal? if e "value" _vals-get n "value" _vals-get ==
                elif what "call" string-equal? if e _law-name n _law-name string-equal?
                elif what "const" string-equal? if e _law-name n _law-name string-equal?
                elif what "addr" string-equal? if e _law-name n _law-name string-equal?
                else e "token" _vals-get token-lexeme n "token" _vals-get token-lexeme string-equal?
                end
            end
        end
    end
end
compile-only

# The holes of the law's left side at the nodes from i, or nil.
[*, ctx:any, law:any, list:any | i:int] -> [* | bound:any]
word _law-match
    let c w l i in
        w "left" _vals-get let es in
            i es list-length + l list-length > if nil ret end
            c "holes" w "cons" _vals-get map-set drop
            map-new let bound in
                es list-length for k in
                    l i k + list-get let n in
                        c es k list-get n bound _law-fits? not if nil ret end
                        k 0 > c "spans" map-has? and if l i k + 1 - list-get "b" _vals-get 1 + n "a" _vals-get == not if nil ret end end
                    end
                end
                # (a local of the word hides what the right side calls)
                w "adds" _vals-get let as in as list-length for k in c "locals" _vals-get as k list-get map-has? if nil ret end end end
                bound
            end
        end
    end
end
compile-only

# The words the right side gets to, by name: a word one of them calls does
# not have the law used in it (it would call itself).
[*, ctx:any | law:any] -> [* | names:any]
word _law-reach
    let c w in
        w "reach" map-get if ret end drop
        map-new w "right" _vals-get _law-handles let seen todo in
            while todo list-empty? not do
                todo list-pop drop swap todo! let d in
                    d ct-def-name let name in
                        seen name map-has? if continue end
                        seen name 1 map-set drop
                        c "edges" _vals-get name map-get if todo swap list-extend todo! else drop end
                        d ct-def-callees dup nil? if drop else todo swap list-extend todo! end
                    end
                end
            end
            w "reach" seen map-set drop
            seen
        end
    end
end
compile-only

# The right side in place of the nodes at i.
[*, law:any, list:any, i:int | bound:any] -> [*]
word _law-put
    let w l i bound in
        w "left" _vals-get list-length l i list-get let n first in
            first "a" _vals-get l i n + 1 - list-get "b" _vals-get let a b in
                n for l i list-remove 2drop end
                w "right" _vals-get let es in
                    es list-length for k in
                        es k list-get let e in
                            e node-op "local" string-equal? if bound e "name" _vals-get _vals-get map-clone
                            else
                                e map-clone "line" first "line" _vals-get map-set "column" first "column" _vals-get map-set "token"
                                first "token" _vals-get
                                e node-op let what in
                                    what "call" string-equal? if e _law-name
                                    elif what "const" string-equal? if e _law-name
                                    elif what "addr" string-equal? if "&" e _law-name string-append
                                    else e "token" _vals-get token-lexeme
                                    end
                                end
                                token-with-lexeme map-set
                            end
                            k 0 == if "a" a map-set else "a" b 1 + map-set end "b" b map-set
                            l i k + rot list-insert drop
                        end
                    end
                    es list-length 0 == if
                        i 0 > if l i 1 - list-get else nil end let before in
                            before nil? if 0 else before "b" map-has? end if before "b" b map-set drop
                            elif i l list-length < if l i list-get dup "a" map-has? if "a" a map-set end drop end
                        end
                    end
                end
            end
        end
    end
end
compile-only

# The laws all of whose words are among the names.
[*, ctx:any | names:any] -> [* | laws:any]
word _law-usable
    let c names in
        list-new c "laws" _vals-get let out ws in
            ws list-length for i in
                ws i list-get let w in
                    w "off" map-has? if continue end
                    1 w "words" _vals-get let all ns in
                        ns list-length for k in names ns k list-get map-has? not if 0 all! break end end
                        all if out w list-append out! end
                    end
                end
            end
            out
        end
    end
end
compile-only

# Uses the laws in one list of nodes until none fits.
[*, ctx:any, laws:any | list:any] -> [*]
word _law-list
    let c laws l in
        0 let i in
            while i l list-length < do
                0 let used in
                    laws list-length for k in
                        laws k list-get let w in
                            c w l i _law-match let bound in
                                bound nil? if continue end
                                c "spans" map-has? not if
                                    # (the first that looks like one: now for sure)
                                    c "spans" 1 map-set drop
                                    c "def" _vals-get c "tree" _vals-get tree-lists _law-spans
                                    c w l i _law-match bound!
                                    bound nil? if continue end
                                end
                                c w _law-reach c "name" _vals-get map-has? if continue end
                                c "fired" _vals-get list-new w list-append l i list-get "token" _vals-get list-append list-append drop
                                w l i bound _law-put
                                1 used! break
                            end
                        end
                    end
                    used if
                        c "fired" _vals-get list-length c "limit" _vals-get > if ret end
                        i c "longest" _vals-get - 0 max i!
                    else 1 i+! end
                end
            end
        end
    end
end
compile-only

# The laws that went on for ever in a word: they are used no more.
[* | ctx:any] -> [*]
word _law-endless
    let c in
        c "fired" _vals-get map-new list-new let fired seen names in
            # (the last ones: before them others may have been used that end)
            fired list-length dup 2 / - for i in
                fired fired list-length 2 / i + list-get 0 list-get let w in
                    seen w "n" _vals-get map-has? if continue end
                    seen w "n" _vals-get 1 map-set drop
                    w "off" 1 map-set drop
                    "law.off" "law.off" map-new ct-store-get-or w "n" _vals-get 1 map-set ct-store-set
                    names w list-append drop
                end
            end
            names list-length for i in
                names i list-get let w in
                    "warning" "law-endless"
                    names list-length 1 == if "the law makes its own left side again"
                    else
                        "the law and `" names i 1 + names list-length % list-get "text" _vals-get string-append "` make each other's left side" string-append
                    end
                    ": it would be used for ever in `" string-append c "name" _vals-get string-append "`, so it is not used" string-append
                    w "at" _vals-get _law-tell
                end
            end
        end
    end
end
compile-only

# Uses the laws in a word.
[*, ctx:any | def:any] -> [*]
word _law-def
    let c d in
        d ct-def-kind "word" string-equal? not if ret end
        d ct-def-name "_law_" string-contains? if ret end
        d "compile-only" ct-def-flag? d "immediate" ct-def-flag? or d "preserve" ct-def-flag? or if ret end
        d ct-def-callees dup nil? if drop ret end map-new let callees names in
            callees list-length for i in names callees i list-get ct-def-name 1 map-set drop end
            begin
                c names _law-usable let laws in
                    laws list-empty? if ret end
                    d ct-def-tree let tree in
                        tree nil? if ret end
                        c "def" d map-set "name" d ct-def-name map-set "tree" tree map-set "fired" list-new map-set
                        "spans" map-delete drop drop
                        tree tree-nodes let nodes in
                            c "locals" nodes _law-locals map-set "limit" nodes list-length 10 * 100 + map-set drop
                        end
                        tree tree-lists let lists in lists list-length for i in c laws lists i list-get _law-list end end
                        c "fired" _vals-get let fired in
                            fired list-length 0 == if ret end
                            fired list-length c "limit" _vals-get > if c _law-endless continue end
                            # (what a law put there may be what another one looks for)
                            names map-length fired list-length for i in
                                fired i list-get 0 list-get "adds" _vals-get let as in as list-length for k in names as k list-get 1 map-set drop end end
                            end
                            let before in names map-length before != if
                                c names _law-usable list-length laws list-length > if continue end
                            end end
                            d tree ct-def-replace
                            c _law-used
                            ret
                        end
                    end
                end
            again
        end
    end
end
compile-only

# After a word has its new body: the calls it has now, and what is told.
[* | ctx:any] -> [*]
word _law-used
    let c in
        c "fired" _vals-get c "name" _vals-get let fired name in
            c "words" c "words" _vals-get 1 + map-set drop
            "law.done" "law.done" map-new ct-store-get-or name 1 map-set ct-store-set
            fired list-length for i in
                fired i list-get 0 list-get fired i list-get 1 list-get let w at in
                    w "uses" w "uses" map-get not if drop 0 end 1 + map-set drop
                    c "edges" _vals-get let edges in
                        edges name map-has? not if edges name list-new map-set drop end
                        edges name _vals-get w "right" _vals-get _law-handles list-extend drop
                    end
                    c "laws" _vals-get let ws in
                        ws list-length for k in
                            ws k list-get "reach" map-get if
                                let r in r name map-has? if r c w _law-reach map-merge drop end end
                            else drop end
                        end
                    end
                    c "mode" _vals-get "show" string-equal? if
                        "note" "law-used" "used here: " w "text" _vals-get string-append at _law-tell
                    end
                end
            end
        end
    end
end
compile-only

# program.parsed: the laws used in the program's own words.  ("off": they are
# not; "check": they are tested; "cost": plugins/law.sl does it.)
[* | event:any] -> [*]
word _law-parsed
    let e in
        "law.mode" "" ct-store-get-or let mode in
            "off check cost" " " string-split mode list-contains? not if e mode _law-use drop end
        end
    end
end
compile-only

# Uses the laws; what was done (nil: there was nothing to do).
[*, event:any | mode:any] -> [* | ctx:any]
word _law-use
    let e mode in
        e "round" event-payload-get drop 1 == let first in
            first if ct-program-defs else e "added" event-payload-get drop end let defs in
                defs list-length 0 == if nil ret end
                # (a word whose body was replaced here comes again)
                first not if
                    "law.done" map-new ct-store-get-or let done in
                        0 defs list-length for i in done defs i list-get ct-def-name map-has? not if 1 + end end
                        "law.done" ct-store-remove
                        0 == if nil ret end
                    end
                end
                0 map-new mode _law-prepare let longest places laws in
                    laws list-length for i in
                        laws i list-get let w in
                            map-new w "holes" _vals-get let cons hs in
                                hs list-length for k in cons hs k list-get 0 list-get hs k list-get 1 list-get map-set drop end
                                w "cons" cons map-set drop
                            end
                            w "left" _vals-get list-length longest max longest!
                            places w "places" _vals-get map-merge drop
                        end
                    end
                    map-new "laws" laws map-set "edges" map-new map-set "longest" longest map-set "mode" mode map-set "words" 0 map-set
                    let c in
                        places map-length 0 > if
                            defs list-length for i in defs i list-get dup ct-def-name places swap map-has? if c swap _law-def else drop end end
                        end
                        c
                    end
                end
            end
        end
    end
end
compile-only
