# lang/effect_items - what an effect says, read by compile-time code
#
# values.sl (what makes values of the kinds) and law.sl (which inputs a rule
# has) ask the same: the items of `[*, a:int | str] -> [* | int]`, what a type is made of,
# and whether two items are an address and the length of a text there.

import ../core/core.sl

[*, map:any | key:any] -> [* | value:any]
word _vals-get map-get drop end
compile-only

# A name that says address, for one without a kind.
[* | name:any] -> [* | bool]
word _vals-address?
    let n in
        "addr ptr buf p" " " string-split n list-contains?
        n "_addr" string-ends-with? or n "_ptr" string-ends-with? or n "_buf" string-ends-with? or
    end
end
compile-only

# "int", "ptr", "float", "text", "fd", "tuple", "enum", "bits", "pointer",
# "any" or "" (there is no such kind), through the kinds a kind is over.
[* | kind:any] -> [* | form:any]
word _vals-form
    let k in
        begin
            k nil? if "any" ret end
            k "str" string-equal? if "text" ret end
            k "Fd" string-equal? if "fd" ret end
            k ct-kind-info let i in
                i nil? if "" ret end
                i "form" _vals-get "distinct" string-equal? not if i "form" _vals-get ret end
                i "base" _vals-get k!
            end
        again
    end
end
compile-only

# Whether two items or fields ([name, kind] each) are an address and the
# length of a text there: `addr len`, `addr2 len2`, `s_addr s_len`, `s s_len`,
# `a alen`, `text len`.
[*, first:any | second:any] -> [* | bool]
word _vals-pair?
    let a b in
        a 1 list-get _vals-form let f in
            f "ptr" string-equal? f "any" string-equal? or not if 0 ret end
        end
        b 1 list-get _vals-form let f in
            f "int" string-equal? f "any" string-equal? or not if 0 ret end
        end
        b 1 list-get dup nil? if drop 0 else "bool" string-equal? end if 0 ret end
        a 0 list-get b 0 list-get let n m in
            n "addr" string-starts-with? if
                m "len" n 4 n string-length string-slice string-append string-equal? if 1 ret end
            end
            n "_addr" string-ends-with? if n 0 n string-length 5 - string-slice else n end
            let stem in
                m stem "_len" string-append string-equal? if 1 ret end
                m stem "len" string-append string-equal? if 1 ret end
            end
            m "len" string-equal? "buf src dst data s str text bytes ptr p" " " string-split n list-contains? and
        end
    end
end
compile-only

# The text with what stands in round brackets as one item: `f:(int -> int)` is
# `f:Quot`, `ptr(int -> int)` a `ptr()`, `ptr(float)` a `ptr`; `List(int)` stays.
[* | text:a] -> [* | text:a]
word _vals-brackets
    dup "(" string-contains? not if ret end
    let s in
        "" 0 0 0 let out depth from i in
            while i s string-length < do
                s i i 1 + string-slice let c in
                    c "(" string-equal? if
                        depth 0 == if out s from i string-slice string-append out! i from! end
                        1 depth+!
                    elif c ")" string-equal? if
                        -1 depth+!
                        depth 0 == if
                            out s from i 1 + string-slice _vals-bracket out! i 1 + from!
                        end
                    end
                end
                1 i+!
            end
            out s from s string-length string-slice string-append
        end
    end
end
compile-only

# What was read, with the item in brackets after it.
[*, before:any | inside:any] -> [* | text:any]
word _vals-bracket
    let out in_ in
        # (`f:(int -> int)`, `[*, (int -> int) | ...`)
        out "" string-equal? if 1 else " :,[|" out out string-length 1 - out string-length string-slice string-contains? end
        if out "Quot" string-append ret end
        out "ptr" string-ends-with? if in_ "->" string-contains? if out "()" string-append else out end ret end
        out in_ "," " " string-replace string-append
    end
end
compile-only

# What the effect `[*, int | s:str] -> [* | int] || [* | str]` takes, then each way it
# leaves the stack: a list of sides (nil: it is no effect).
[* | effect:any] -> [* | sides:any]
word _vals-sides
    string-strip let s in
        s "[" string-starts-with? not if nil ret end
        # (R: and what follows it is about the return stack)
        s "R:" string-split 0 list-get _vals-brackets "->" string-split let p in
            p list-length 2 == not if nil ret end
            list-new p 0 list-get string-strip list-append
            p 1 list-get "||" string-split let ways in ways list-length for i in ways i list-get string-strip list-append end end
        end
    end
end
compile-only

# The items of a side, `[*, a:int, own b:ptr | any]`: [name, type] each (type nil: any
# value; the name of one without is its type, or its letter); nil when their number varies.
[* | text:any] -> [* | items:any]
word _vals-side
    string-strip let s in
        s "[" string-starts-with? s "]" string-ends-with? and not if nil ret end
        s "..." string-contains? if nil ret end
        s 1 -1 string-slice "\n" " " string-replace " | " "," string-replace "," string-split list-new let parts out in
            parts list-length for i in
                parts i list-get string-strip let item in
                    item "" string-equal? item "*" string-equal? or if continue end
                    # (own and tmp say whose the memory is)
                    item "own " string-starts-with? item "tmp " string-starts-with? or if
                        item 4 item string-length string-slice string-strip item!
                    end
                    # (`text:ptr in sb`: in whose memory it lives)
                    item " in " string-split 0 list-get item!
                    item ":" string-split let p in
                        p list-length 1 > if p 0 list-get p 1 p list-length list-slice ":" string-join else item item end
                        "|" string-split 0 list-get let name kind in
                            kind "any" string-equal? kind string-length 1 == or if nil kind! end
                            out list-new name list-append kind list-append list-append drop
                        end
                    end
                end
            end
            out
        end
    end
end
compile-only
