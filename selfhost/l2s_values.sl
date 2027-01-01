# Of l2s.sl, the compiler: the values of compile-time code (texts, lists and maps of
# them), which the compiler keeps much of its own in too, and the memory they are in.

var ct-free                     # compile-time memory's next byte
var ct-sp:Value                       # the data stack (its next value),
var ct-floor:Value                    # the bottom the code running sees,
var ct-rp                       # the return stack and the locals'
var ct-lp                       # frames
var cg-base:CgOp                     # the body being compiled: its
var cg-n                        # operations and their number,
var cg-nloc                     # its locals' names and the first of
var cg-locfloor                 # them it sees, the cells of its
var cg-slots                    # frame and the ones taken, a
var cg-slot                     # macro's parameters (0: none),
var cg-params
var cg-nsegs                    # a quotation's parts
var ct-args:Value                     # the running macro's arguments
var ct-eb-n                     # the text emitted, not read yet,
var ct-tb-n                     # text being made, and the lines
var ct-data-n                   # for the output's data and bss
var ct-bss-n
var ct-gensym                   # gensym's count
var ct-eb-base                  # where the running word's emitted
                                # text starts

table ct-heap 0x80000000        # values (256 MiB)
table ct-stack 0x4000000
table ct-rstack 0x4000000
table ct-lstack 0x4000000
table cg-tmp 0x4000000          # bodies being compiled
table cg-locs 0x4000000         # locals: name, length, cell
table cg-segs 0x4000000         # quotations' parts: kind, value
table ct-eb 0x8000000
table ct-tb 0x8000000
table ct-data 0x8000000
table ct-bss 0x8000000

# (not inlined: a call on one way of its `if` makes the SSA form build
# each word inlining it again for each copy, l2s 25% slower to compile)
# n bytes of compile-time memory (kept).
[* | n:int] -> [* | addr:ptr]
word ct-alloc
    ct-free @ swap
    7 + -8 band ct-free @ + ct-free swap !
    ct-mend @ if ct-free @ ct-mend @ > if ct-memory-hit end end
end noinline

# (not inlined: a call on one way of its `if` makes the SSA form build
# each word inlining it again for each copy, l2s 25% slower to compile)
[*, addr:ptr, n:int | byte:int] -> [*]
word fill-bytes
    # (rep stosb, through the stdlib's memset_bytes; no count, no bytes)
    over 0 > if memset_bytes else drop 2drop end
end noinline

# The compile-time memory from addr on free again, zeros as before (records
# made in it later leave out what is 0).
[* | addr:ptr] -> [*]
word ct-give-back
    dup dup ct-free @ swap - 0 fill-bytes
    ct-free swap !
end

# n bytes copied from src to dst (rep movsb, through the stdlib's memmove).
[*, src:ptr, dst:ptr | n:int] -> [*]
word copy-bytes >r swap r> memmove end

# A string's record.
[*, addr:ptr | n:int] -> [* | rec:StrRec]
word ct-str
    let a n in
        n 9 + ct-alloc
        dup n !
        a over StrRec.size + n copy-bytes
        dup StrRec.size + n + 0 u8!
    end
end

[* | rec:StrRec] -> [*, addr:ptr | n:int]
word str-text dup StrRec.size + swap StrRec.len@ end

[* | value:Value] -> [*, kind:int | payload:any]
inline word val@ dup Value.kind@ swap Value.payload@ end

[*, value:Value, kind:int | payload:any] -> [*]
word val-put
    let a:Value k v in
        k a.kind!
        v a.payload!
    end
end

# ---- Lists

# An empty list with room for that many values.
[* | room:int] -> [* | list:CtList]
word list-sized
    CtList.size ct-alloc
    let n l:CtList in
        0 l.count! n l.room! n Value.size * ct-alloc l.items!
        l
    end
end

[*] -> [* | list:CtList]
word list-make 8 list-sized end

[*, list:CtList, kind:int | payload:any] -> [*]
word list-push
    let l:CtList k v in
        l.count@ l.room@ == if
            l.room@ 2 * Value.size * ct-alloc
            let nb in
                l.items@ nb l.count@ Value.size * copy-bytes
                nb l.items!
                l.room@ 2 * l.room!
            end
        end
        l.items@ l.count@ Value.[] k v val-put
        1 l.count+!
    end
end

# An index from the end when it is negative.
[*, list:CtList | i:int] -> [* | i:int]
word list-norm
    let l:CtList i in
        i 0 < if
            i l.count@ +
        else
            i
        end
    end
end

# Value i's cells (i from the end when it is negative).
[*, list:CtList | i:int] -> [* | value:Value]
word list-at
    let l:CtList i in
        l i list-norm i!
        i 0 < i l.count@ >= or if
            "compile-time code: a list index out of range" fail-tok
        end
        l.items@ i Value.[]
    end
end

# A value put first.
[*, list:CtList, kind:int | payload:any] -> [*]
word list-front
    let l:CtList k v in
        l k v list-push
        l.count@ 1 - 0 max
        let j in
            while j 0 > do
                l.items@ j Value.[] l.items@ j 1 - Value.[] val@ val-put
                -1 j+!
            end
        end
        l.items@ k v val-put
    end
end

# A copy (the values themselves shared).
[* | list:CtList] -> [* | list:CtList]
word list-copy
    dup CtList.count@ 1 max list-sized
    let src:CtList l:CtList in
        src.items@ l.items@ src.count@ Value.size * copy-bytes
        src.count@ l.count!
        l
    end
end

# Value i taken out, the ones after it moved down.
[*, list:CtList | i:int] -> [*]
word list-delete
    let l:CtList i in
        l.items@ i Value.[]
        dup Value.size + swap l.count@ i - 1 - Value.size * copy-bytes
        -1 l.count+!
    end
end

var vq-strict                   # tokens equal only from the same place

# The values are equal, compared as in list-find and a map's keys (strings and
# tokens by their text, lists and maps by their values).
[*, ak:int, ap:ptr, bk:int | bp:ptr] -> [* | bool]
word val-eq?
    let ak ap bk bp in
        ak bk != if
            0 ret
        end
        ak
        match
            [7] => 1
            [1] => ap str-text bp str-text s=
            [3] => ap TokenValue.text@ str-text bp TokenValue.text@ str-text s=
                   # (strictly: from the same place too)
                   vq-strict @ if ap TokenValue.at@ bp TokenValue.at@ == ap TokenValue.len@ bp TokenValue.len@ == and and end
            [4] => ap str-text bp str-text s=
            [2] => ap bp list-eq?
            [8] => ap bp map-eq?
            [_] => ap bp ==
        end
    end
end

[*, CtList | CtList] -> [* | int]
word list-eq?
    0
    let a:CtList b:CtList i in
        a.count@ b.count@ != if
            0 ret
        end
        while i a.count@ < do
            a i list-at val@ b i list-at val@ val-eq? not if
                0 ret
            end
            1 i+!
        end
        1
    end
end

# The first value equal to it, or -1.
[*, list:CtList, kind:int | payload:any] -> [* | i:int]
word list-index
    0
    let l:CtList k v i in
        while i l.count@ < do
            l i list-at val@ k v val-eq? if
                i ret
            end
            1 i+!
        end
        -1
    end
end

# Lists and maps in it copied too.
[* | list:CtList] -> [* | list:CtList]
word list-deep
    list-copy 0
    let o:CtList i in
        while i o.count@ < do
            o.items@ i Value.[]
            let v:Value in
                v.kind@ is? [2 | 8] if v v val@ deep-copy val-put end
            end
            1 i+!
        end
        o
    end
end

[*, kind:int | payload:any] -> [*, kind:int | payload:any]
word deep-copy
    let k v in
        k 2 == if
            2 v list-deep ret
        end
        k 8 == if
            map-alloc
            dup v CtMap.keys@ list-copy CtMap.keys!
            dup v CtMap.vals@ list-deep CtMap.vals!
            v over map-index-copy
            8 swap ret
        end
        k v
    end
end

# A string of a list.
[*, list:CtList | i:int] -> [*, addr:ptr | n:int]
word list-text Value.size * swap CtList.items@ + Value.payload@ str-text end

# i, or -1: the string's index in a list of strings.
[*, list:CtList, addr:ptr | n:int] -> [* | i:int]
word list-index-text
    0
    let l:CtList a n i in
        while i l.count@ < do
            l i list-at Value.payload@ str-text a n s= if
                i ret
            end
            1 i+!
        end
        -1
    end
end

# The strings sorted (byte order).
[* | list:CtList] -> [*]
word sort-strings
    let l in
        l @ for
            l @ r@ -
            let i in
                while i 0 > and-if
                    l i list-text l i 1 - list-text strcmp 0 <
                end do
                    l CtList.items@ i Value.[]
                    let b:Value in
                        b.payload@ b Value.size - Value.payload@
                        b.payload! b Value.size - swap Value.payload!
                    end
                    -1 i+!
                end
            end
        end
    end
end

# The string into the sorted list of strings.
[*, list:CtList | rec:StrRec] -> [*]
word sorted-insert
    let l:CtList s in
        l 7 0 list-push
        l.count@ 1 -
        let i in
            begin
                i 0 == if
                    break
                end
                l i 1 - list-at Value.payload@ str-text s str-text text< if
                    break
                end
                l i list-at l i 1 - list-at val@ val-put
                -1 i+!
            again
            l i list-at 1 s val-put
        end
    end
end

# A map: a table of 32-byte entries and the address of its count.

# Added (found before the older ones).
[*, table:ptr, count-addr:ptr, ka:ptr, kn:int, va:any | vn:any] -> [*]
word map-set
    let tb cnt ka kn va vn in
        tb cnt @ NameTo.[]
        let e:NameTo in
            ka e.name! kn e.name_len! va e.to! vn e.to_len!
        end
        cnt cnt @ 1 + !
    end
end

# The newest of that key (0: none).
[*, table:NameTo, count:ptr, ka:ptr | kn:int] -> [* | entry:NameTo]
word map-get
    let tb cnt ka kn in
        cnt @
        while dup 0 > do
            1 -
            tb over NameTo.[]
            let e:NameTo in
                e.name@ e.name_len@ ka kn s= if
                    drop e ret
                end
            end
        end
        drop 0
    end
end

# A map is its keys' list and its values' list, in the order the keys were
# first set, and the index of its keys (0: none): for 16 keys or more, how
# many of them it holds, its slots, and in each a key's number from 1.

[*] -> [* | map:CtMap]
word map-alloc CtMap.size ct-alloc dup 0 CtMap.index! end

[*, kind:int | payload:any] -> [* | h:int]
word key-hash
    let k v in
        k 1 == if v str-text dce-hash else v 0x9e3779b97f4a7c15 * end
        dup 32 shr bxor
    end
end

# A map's index: how many keys it holds, its slots (a power of two), and
# after them each slot's key, as its number from 1 (0: free).
struct MapIndex
    field count int
    field room int
end

# The key numbered i put into the index, after the ones of its hash.
[*, index:MapIndex, kind:int, payload:any | i:int] -> [*]
word map-index-add
    let x:MapIndex k v i in
        x.room@ 1 - let m in
            k v key-hash m band let h in
                while x MapIndex.size + h 8 * + @ do h 1 + m band h! end
                x MapIndex.size + h 8 * + i 1 + !
            end
        end
    end
end

# The index of the map's keys, when they are 16 or more, made or completed.
[* | map:CtMap] -> [*]
word map-indexed
    let m:CtMap in
        m.keys@ CtList.count@ 16 < if ret end
        m.keys@ CtList.count@ m.index@
        let n x:MapIndex in
            x if x.count@ 2 * x.room@ >= n 2 * x.room@ > or else 1 end if
                64 while dup n 4 * < do 2 * end
                let c in
                    c 8 * MapIndex.size + ct-alloc x!
                    x c 8 * MapIndex.size + 0 fill-bytes
                    c x.room!
                end
                x m.index!
            end
            while x.count@ n < do
                x m.keys@ x.count@ list-at val@ x.count@ map-index-add
                1 x.count+!
            end
        end
    end
end

# The index of a copy of the map: the same one (it has the keys' numbers, by
# the hash of what they are).
[*, from:CtMap | to:CtMap] -> [*]
word map-index-copy
    let from:CtMap to:CtMap in
        from.index@
        let x:MapIndex in
            x if x.count@ from.keys@ CtList.count@ != else 1 end if to map-indexed ret end
            x.room@ 8 * MapIndex.size +
            let n in n ct-alloc dup to.index! x swap n copy-bytes end
        end
    end
end

[*] -> [* | map:CtMap]
word map-make
    map-alloc
    dup list-make CtMap.keys!
    dup list-make CtMap.vals!
end

# The key's index, or -1.
[*, map:CtMap, kind:int | payload:any] -> [* | i:int]
word map-find
    let m:CtMap k v in
        # (a lookup allocates nothing: the index is map-put's)
        m.index@ let x:MapIndex in
            x if x.count@ m.keys@ CtList.count@ != else 1 end if m.keys@ k v list-index ret end
            x.room@ 1 - k v key-hash over band
            let t h in
                while x MapIndex.size + h 8 * + @ dup do
                    1 - let i in
                        m.keys@ i list-at val@ k v val-eq? if i ret end
                    end
                    h 1 + t band h!
                end
                drop -1
            end
        end
    end
end

[*, map:CtMap, kk:int, kp:StrRec, vk:int | vp:any] -> [*]
word map-put
    let m:CtMap kk kp vk vp in
        m kk kp map-find
        dup 0 >= if
            m.vals@ swap list-at vk vp val-put
        else
            drop
            m.keys@ kk kp list-push
            m.vals@ vk vp list-push
            m map-indexed
        end
    end
end noinline

# The map's string key set.
[*, map:CtMap, addr:ptr, n:int, kind:int | payload:any] -> [*]
word map-sput
    let m a n k v in
        m 1 a n ct-str k v map-put
    end
end

# A copy (its keys and values lists new).
[* | map:CtMap] -> [* | map:CtMap]
word map-copy
    map-alloc
    let m:CtMap c:CtMap in
        m.keys@ list-copy c.keys!
        m.vals@ list-copy c.vals!
        c map-indexed
        c
    end
end

[*, CtMap | CtMap] -> [* | int]
word map-eq?
    0
    let a:CtMap b:CtMap i in
        a.keys@ CtList.count@ b.keys@ CtList.count@ != if
            0 ret
        end
        while i a.keys@ CtList.count@ < do
            b a.keys@ i list-at val@ map-find
            dup 0 < if
                drop 0 ret
            end
            b.vals@ swap list-at val@ a.vals@ i list-at val@ val-eq? not if
                0 ret
            end
            1 i+!
        end
        1
    end
end

# The value of the map's string key.
[*, map:CtMap, addr:ptr | n:int] -> [*, kind:int, payload:any | bool]
word map-lookup
    let m:CtMap a n in
        # (a small one, as a control frame is: no string made to look with)
        m.index@ 0 == if
            m.keys@ CtList.count@ for i in
                m.keys@ i list-at let c:Value in
                    c.kind@ 1 == if
                        c.payload@ str-text a n s= if m.vals@ i list-at val@ 1 ret end
                    end
                end
            end
            7 0 0 ret
        end
        m 1 a n ct-str map-find
        dup 0 < if
            drop 7 0 0 ret
        end
        m.vals@ swap list-at val@ 1
    end
end

# The map has the string key.
[*, map:CtMap, key-addr:ptr | key-n:int] -> [* | bool]
word map-has-key?
    map-lookup nip nip
end

# A string field's text record (0: not a string).
[*, map:CtMap, addr:ptr | n:int] -> [* | payload:any]
word map-str-field
    map-lookup drop
    swap 1 == if
        ret
    end
    drop 0
end

var ct-mend                     # the end of the memory it allows (0: none)
