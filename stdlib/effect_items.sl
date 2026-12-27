# effect_items - what an effect comment says, read by compile-time code
#
# values.sl (what makes values of the kinds) and law.sl (which inputs a rule
# has) ask the same: the items of `[*, a:int | b]`, what a kind is made of,
# and whether two items are an address and the length of a text there.

import core.sl

#_vals-get [*, map | key] -> [* | value]
word _vals-get map-get drop end
compile-only

#_vals-address? [* | name] -> [* | flag]
# A name that says address, for one without a kind.
word _vals-address?
    let n in
        "addr ptr buf p" " " string-split n list-contains?
        n "_addr" string-ends-with? or n "_ptr" string-ends-with? or n "_buf" string-ends-with? or
    end
end
compile-only

#_vals-form [* | kind] -> [* | form]
# "int", "ptr", "float", "text", "fd", "tuple", "enum", "bits", "pointer",
# "any" or "" (there is no such kind), through the kinds a kind is over.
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

#_vals-pair? [*, first | second] -> [* | flag]
# Whether two items or fields ([name, kind] each) are an address and the
# length of a text there: `addr len`, `addr2 len2`, `s_addr s_len`, `s s_len`,
# `a alen`, `text len`.
word _vals-pair?
    let a b in
        a 1 list-get _vals-form let f in
            f "ptr" string-equal? f "any" string-equal? or not if 0 ret end
        end
        b 1 list-get _vals-form let f in
            f "int" string-equal? f "any" string-equal? or not if 0 ret end
        end
        b 1 list-get dup nil? if drop 0 else dup "flag" string-equal? swap "byte" string-equal? or end if 0 ret end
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

#_vals-side [* | text] -> [* | items]
# The items of one side of an effect, `[*, a:int | b]`: [name, kind] each
# (kind nil: none; without the marks `own` and `tmp`); nil when their number varies
# (`args ...`).
word _vals-side
    string-strip let s in
        s "[" string-starts-with? s "]" string-ends-with? and not if nil ret end
        s "..." string-contains? if nil ret end
        s 1 -1 string-slice "|" "," string-replace "," string-split list-new let parts out in
            parts list-length for i in
                parts i list-get string-strip let item in
                    item "" string-equal? item "*" string-equal? or if continue end
                    item "own " string-starts-with? item "tmp " string-starts-with? or if
                        item 4 item string-length string-slice string-strip item!
                    end
                    item ":" string-split let p in
                        out list-new p 0 list-get string-strip list-append
                        p list-length 1 > if p 1 p list-length list-slice ":" string-join string-strip else nil end list-append
                        list-append drop
                    end
                end
            end
            out
        end
    end
end
compile-only
