# l2s's kinds: names for what a stack cell holds (int, ptr, flag, float,
# byte, str, any, a struct's name, and those `kind` declares), written in
# effect comments (name:KIND), in let blocks (let p:Point in) and after a
# value (3 as Fd).  They make no code: the stack check reads them.
#
# A kind is an id into kd-tab, 64 bytes each: its name (address, length),
# its form, its base (an id), its cells, a tuple's parts (addresses of ids,
# a cell each), a struct's record (see l2s_structs.sl; an id + 1), and the next kind of its hash chain (an id + 1).
# Forms: 0 any, 1 integer-like (int, flag, byte), 2 ptr, 3 float,
# 4 distinct (its base's cells under a name of its own), 5 a pointer to
# what it names (a struct), 6 a tuple, 7 an enum (its parts 1: a C
# header's, which an int fits and which fits an int), 8 a set of bits, 9
# another name of its base.

global kd-tab
global kd-n
global kd-cap
global kd-buckets       # 256 cells: each hash chain's first kind (an id + 1)
global kd-user          # some kind is not a built-in

# The built-in kinds' ids
inline word K-ANY 0 end
inline word K-INT 1 end
inline word K-PTR 2 end
inline word K-FLAG 3 end
inline word K-FLOAT 4 end
inline word K-BYTE 5 end
inline word K-STR 6 end

#kd-ent [* | id] -> [* | addr]
inline word kd-ent 64 * kd-tab @ + end
#kd-form [* | id] -> [* | form]
word kd-form kd-ent 16 + @ end
#kd-base [* | id] -> [* | id]
word kd-base kd-ent 24 + @ end
#kd-cells [* | id] -> [* | n]
word kd-cells kd-ent 32 + @ end
#kd-parts [* | id] -> [* | addr]
word kd-parts kd-ent 40 + @ end
#kd-name [* | id] -> [*, addr | n]
word kd-name kd-ent dup @ swap 8 + @ end

#kd-bucket [*, addr | n] -> [* | addr]
# The cell of the name's hash chain.
word kd-bucket
    0xcbf29ce484222325 -rot fnv-bytes dup 32 shr bxor 255 band 8 * kd-buckets @ +
end

#kd-put [*, addr, n, form, base, cells | parts] -> [* | id]
# A kind added (the name copied).
word kd-put
    let a n form base cells parts in
        kd-n @ kd-cap @ == if
            kd-cap @ 2 * 64 max
            let cap in
                cap 64 * halloc
                let t in
                    kd-n @ if t kd-tab @ kd-n @ 64 * memmove end
                    kd-tab t !
                end
                kd-cap cap !
            end
        end
        a n c-copy
        kd-n @ kd-ent a n kd-bucket
        let name e b in
            e name ! e 8 + n ! e 16 + form ! e 24 + base ! e 32 + cells ! e 40 + parts ! e 48 + 0 !
            e 56 + b @ !
            b kd-n @ 1 + !
        end
        kd-n @
        kd-n over 1 + !
    end
end

#kd-init [*] -> [*]
# The built-in kinds.
word kd-init
    kd-n @ if ret end
    kd-buckets 256 8 * halloc !
    kd-buckets @ 256 8 * 0 fill-bytes
    "any" 0 0 1 0 kd-put drop
    "int" 1 1 1 0 kd-put drop
    "ptr" 2 2 1 0 kd-put drop
    "flag" 1 1 1 0 kd-put drop
    "float" 3 4 1 0 kd-put drop
    "byte" 1 1 1 0 kd-put drop
    16 halloc
    let p in
        p K-PTR ! p 8 + K-INT !
        "str" 6 K-STR 2 p kd-put drop
    end
end

#kd-real [* | id] -> [* | id']
# The kind an other name stands for.
word kd-real dup kd-form 9 == if kd-base end end

#kd-alias [*, addr, n | id] -> [*]
# Another name of a kind (none when the name is taken).
word kd-alias
    let a n id in
        a n kd-find 0 < if a n 9 id 1 0 kd-put drop end
    end
end

#kd-find [*, addr | n] -> [* | id]
# The kind of that name (-1: none).
word kd-find
    kd-init
    let a n in
        a n kd-bucket @
        while dup do
            dup 1 - kd-ent
            let e in
                e @ e 8 + @ a n s= if 1 - kd-real ret end
                drop e 56 + @
            end
        end
        drop -1
    end
end

#kd-find-in [*, p, pn, sep, a | n] -> [* | id]
# The kind named by the prefix, the byte sep and the name (-1: none).
word kd-find-in
    ct-tb-n @
    let p pn sep a n s in
        p pn tb-append sep tb-byte a n tb-append
        ct-tb s + ct-tb-n @ s - kd-find
        ct-tb-n s !
    end
end

#kd-find-last [*, a | n] -> [* | id]
# The one kind whose name ends in the name after a prefix (ALIAS. or
# UNIT:, as import's as and only and a private block put before a name);
# -1 when there is none or several.
word kd-find-last
    -1
    let a n found in
        kd-n @ for i in
            i kd-name
            let ka kn in
                kn n > if
                    ka kn + n - n a n s= if ka kn + n - 1 - c@ dup '.' == swap ':' == or else 0 end if
                        found 0 >= if -1 ret end
                        i found!
                    end
                end
            end
        end
        found
    end
end

#kd-resolve [*, addr, n | file] -> [* | id]
# The kind a name read in the file means (-1: none).  import's as and only
# and private rename the names of a file's code, not those in its comments
# and in NAME:KIND: the file's own under its alias or its unit first, then
# the name as it is, then the one kind of that name under a prefix.
word kd-resolve
    let a n f in
        kd-user @ not if a n kd-find ret end
        f if
            f 56 + @ if f 48 + @ f 56 + @ '.' a n kd-find-in dup 0 >= if ret end drop end
            ns-nunits @ for i in
                i 64 * ns-units @ +
                let e in
                    e @ f 16 + @ == e 8 + @ f 24 + @ == and e 32 + @ e 40 + @ f 48 + @ f 56 + @ s= and if
                        e 48 + @ e 56 + @ ':' a n kd-find-in dup 0 >= if ret end drop
                    end
                end
            end
        end
        a n kd-find dup 0 >= if ret end
        drop a n kd-find-last
    end
end

#kd-form-name [* | id] -> [*, addr | n]
word kd-form-name
    kd-form
    match
        [0] => "any" [1] => "int" [2] => "ptr" [3] => "float" [4] => "distinct"
        [5] => "pointer" [6] => "tuple" [7] => "enum" [_] => "bits"
    end
end

#kd-tb-parts [* | id] -> [*]
# A tuple's parts, "(ptr int)", appended to ct-tb.
word kd-tb-parts
    let k in
        '(' tb-byte
        k kd-cells for i in
            i if ' ' tb-byte end
            k kd-parts i 8 * + @ kd-name tb-append
        end
        ')' tb-byte
    end
end

#kd-tb-def [* | id] -> [*]
# What the kind was declared as, appended to ct-tb.
word kd-tb-def
    let k in
        k kd-form
        match
            [4] => k kd-base kd-name tb-append
            [5] => k kd-base K-PTR == if "a pointer kind" else k kd-base kd-name end tb-append
            [6] => k K-STR == if "a built-in kind" tb-append else k kd-tb-parts end
            [7] => "an enum" tb-append
            [8] => "a set of bits" tb-append
            [_] => "a built-in kind" tb-append
        end
    end
end

#kd-same? [*, id, form, base, cells | parts] -> [* | flag]
# The kind is what those give.
word kd-same?
    let k form base cells parts in
        k kd-form form == k kd-base base == and k kd-cells cells == and not if 0 ret end
        form 6 == if
            cells for i in
                k kd-parts i 8 * + @ parts i 8 * + @ != if 0 ret end
            end
        end
        1
    end
end

global ty-last      # the name of the kind, struct or enum.sl type read last
global ty-last-n
global ty-last-f     # and the file it is in

#kd-define [*, addr, n, form, base, cells | parts] -> [* | id]
# The kind of that name declared: the same as it was declared before, or a
# new one; -1 when the name is another kind's.
word kd-define
    let a n form base cells parts in
        kd-init
        ty-last a ! ty-last-n n ! ty-last-f file @ !
        form 6 == base 0 == and if kd-n @ base! end
        a n kd-find
        let k in
            k 0 >= if
                form 6 == base 0 == and if k base! end
                k K-STR > if k form base cells parts kd-same? if k ret end end
                -1 ret
            end
        end
        kd-user 1 !
        a n form base cells parts kd-put
    end
end

#kd-struct [*, addr, n | struct] -> [*]
# A struct's, cstruct's or cunion's name, a pointer kind (a name that is
# another kind's stays that one's); struct: its record (an id + 1).
word kd-struct
    let a n st in
        a n kd-find dup 0 < if drop a n 5 K-PTR 1 0 kd-define end
        dup kd-form 5 == if kd-ent 48 + st ! else drop end
    end
end

#kd-taken [*, addr | n] -> [*, addr | n]
# The message that the name is another kind's.
word kd-taken
    ct-tb-n @
    let a n s in
        "[parser-kind-invalid] kind '" tb-append a n tb-append "' is already defined as " tb-append
        a n kd-find kd-tb-def
        s tb-take str-text
    end
end

#kd-tb-near [*, addr | n] -> [*]
# "; did you mean 'NAME'?" for the kind whose name is closest, if one is
# close, appended to ct-tb.
word kd-tb-near
    -1 99
    let a n best bd in
        n 3 / 1 max 3 min
        let lim in
            kd-n @ for i in
                a n i kd-name lim osa
                let d in d bd <= if d bd! i best! end end
            end
            bd lim <= if "; did you mean '" tb-append best kd-name tb-append "'?" tb-append end
        end
    end
end

#kd-unknown [*, addr | n] -> [*]
# "unknown kind 'NAME'" with the closest one's name, an error at the token.
word kd-unknown
    ct-tb-n @
    let a n s in
        "[parser-kind-invalid] unknown kind '" tb-append a n tb-append "'" tb-append
        a n kd-tb-near
        s tb-take str-text tok-fail
    end
end

#kd-token [*] -> [* | id]
# The kind the token names (an error when it is none; 0 then).
word kd-token
    tok @ tok-len @ file @ kd-resolve
    dup 0 < if drop tok @ tok-len @ kd-unknown K-ANY end
end

#kind-form-error [*] -> [*]
# At the `kind`.
word kind-form-error
    "[parser-kind-invalid] 'kind' needs a name and a kind: kind NAME BASE or kind NAME (K1 K2 ...)" fail-at-dsp
end

#compile-kind [*] -> [*]
# `kind NAME BASE`, a kind of its own over BASE, or `kind NAME (K1 K2 ...)`,
# a tuple of cells.
word compile-kind
    kd-init
    token
    '.' name? tok @ tok-len @ ":" has-text? or tok-len @ 0 > and not if kind-form-error ret end
    tok @ tok-len @ tok-line @
    token
    let na nn nl in
        tok-len @ 0 == tok-line @ nl != or if kind-form-error ret end
        "(" tok= if
            64 8 * ct-alloc 0
            let parts cells in
                begin
                    token
                    tok-len @ 0 == if kind-form-error ret end
                    ")" tok= if break end
                    kd-token
                    let k in
                        k kd-cells cells + 64 > if
                            "[parser-kind-invalid] a kind takes at most 64 cells" tok-fail ret
                        end
                        # (a tuple in a tuple: its own cells)
                        k kd-cells for i in
                            parts cells 8 * + k kd-form 6 == if k kd-parts i 8 * + @ else k end !
                            cells 1 + cells!
                        end
                    end
                again
                cells 0 == if kind-form-error ret end
                na nn 6 0 cells parts
            end
        else
            kd-token
            let k in
                na nn
                k kd-form 6 == if
                    6 k k kd-cells k kd-parts
                else
                    k kd-form dup 2 == swap 5 == or if 5 else 4 end k 1 0
                end
            end
        end
        kd-define 0 < if tok na ! tok-len nn ! tok-line nl ! na nn kd-taken tok-fail end
    end
end

#kd-info-parts [* | id] -> [* | list]
# What the kind is made of, a list of names: a tuple's parts, else its base.
word kd-info-parts
    let k in
        list-make
        let l in
            k kd-form 6 == if
                k kd-cells for i in l 1 k kd-parts i 8 * + @ kd-name ct-str list-push end
            else
                l 1 k kd-base kd-name ct-str list-push
            end
            l
        end
    end
end

#b-kind-define [*] -> [*]
# ct-kind-define [*, name, form | parts] -> [*]: what `kind` does, for any
# form.
word b-kind-define
    2 cpop-kind "ct-kind-define" cpop-string-for "ct-kind-define" cpop-string-for
    let parts form name in
        kd-init
        form str-text
        match
            ["distinct"] => 4 ["pointer"] => 5 ["tuple"] => 6 ["enum"] => 7 ["bits"] => 8
            [_] => "[ct-argument-type] ct-kind-define: a form is distinct, pointer, tuple, enum or bits" fail-tok 0
        end
        parts @ dup 0 == over 64 > or
        let f n bad in
            bad f 6 != n 1 != and or if
                "[ct-argument-type] ct-kind-define: a tuple takes 1 to 64 parts, another form its base" fail-tok
            end
            n 8 * ct-alloc
            let ids in
                n for i in
                    parts i list-at val@
                    let k v in
                        k 1 != if "[ct-argument-type] ct-kind-define: the parts are the names of kinds" fail-tok end
                        v str-text file @ kd-resolve
                        let id in
                            id 0 < if v str-text kd-unknown ret end
                            id kd-cells 1 != if
                                "[ct-argument-type] ct-kind-define: a part or base is a kind of one cell" fail-tok
                            end
                            ids i 8 * + id !
                        end
                    end
                end
                name str-text f
                f 6 == if 0 n ids else ids @ 1 0 end
                kd-define 0 < if name str-text kd-taken fail-tok end
            end
        end
    end
end

#b-kind-info [*] -> [*]
# ct-kind-info [* | name] -> [* | map]: a map of the kind's name, form,
# base (a name), cells and parts (names); nil for no kind.
word b-kind-info
    "ct-kind-info" cpop-string-for str-text file @ kd-resolve
    let k in
        k 0 < if 7 0 cpush ret end
        map-make
        let m in
            m 1 "name" ct-str 1 k kd-name ct-str map-put
            m 1 "form" ct-str 1 k kd-form-name ct-str map-put
            m 1 "base" ct-str 1 k kd-base kd-name ct-str map-put
            m 1 "cells" ct-str 0 k kd-cells map-put
            m 1 "parts" ct-str 2 k kd-info-parts map-put
            8 m cpush
        end
    end
end

#kd-as [*] -> [* | id]
# The kind after `as` (the token), read.
word kd-as
    kd-init
    peek-token
    let a n in
        n 0 == if 1 else a n "end" s= a c@ '"' == or end if
            "[parser-kind-invalid] 'as' needs a kind after it" tok-fail K-ANY ret
        end
    end
    token
    kd-token
end

# What the code says of kinds, for the stack check: 48 bytes a note, the
# place in the log of ops it comes before (the offset, ascending), what it
# is (1 a let name's kind, 2 `as`; the definition's entry times 4 on top),
# the kind, the let name's cell in its frame and its name.
global kd-nt
global kd-ntn
global kd-ntc
global kd-own           # the definition the log's ops are of now
global kd-last          # the kind of the let name read last

#kd-note [*, what, kind, cell, addr | n] -> [*]
# A note at the end of the log.
word kd-note
    let what k cell a n in
        lg-on @ lg-mute @ 0 == and lg-n @ lg-guards >= and k 0 >= and not if ret end
        kd-ntn @ kd-ntc @ == if
            kd-ntc @ 2 * 256 max
            let cap in
                cap 48 * halloc
                let t in
                    kd-ntn @ if t kd-nt @ kd-ntn @ 48 * memmove end
                    kd-nt t !
                end
                kd-ntc cap !
            end
        end
        kd-ntn @ 48 * kd-nt @ +
        let r in
            r lg-n @ ! r 8 + kd-own @ 4 * what + ! r 16 + k ! r 24 + cell ! r 32 + a ! r 40 + n !
        end
        kd-ntn kd-ntn @ 1 + !
        k kd-cells 1 == if k ft-float? if ft-ev 2 ! end else ft-ev 2 ! end
    end
end

#kd-notes-cut [*] -> [*]
# The log's end was taken back: the notes past it go.
word kd-notes-cut
    while kd-ntn @ dup if 1 - 48 * kd-nt @ + @ lg-n @ > end do kd-ntn kd-ntn @ 1 - ! end
end

#kd-local [*, addr | n] -> [* | cells]
# A let name's kind (the text after its ':' in the token): the cells the
# local takes, 1 or 2.
word kd-local
    kd-init
    let a n in
        n 0 == if 1 ret end
        a n file @ kd-resolve
        let k in
            kd-last k !
            k 0 < if tok a ! tok-len n ! a n kd-unknown 1 ret end
            k kd-cells
            dup 2 > if
                drop
                tok a ! tok-len n !
                ct-tb-n @
                let s in
                    "[parser-kind-invalid] a local holds one or two cells; a " tb-append a n tb-append " takes " tb-append
                    k kd-cells tb-dec
                    s tb-take str-text tok-fail 1
                end
            end
        end
    end
end

#kd-item-cells [*, addr | n] -> [* | cells]
# The cells an item of an effect comment stands for, NAME or NAME:KIND
# (kd-file: the file the comment is in).
word kd-item-cells
    let a n in
        0
        while dup n < if a over + c@ ':' != else 0 end do 1 + end
        let i in
            i n >= if 1 ret end
            a i + 1 + n i - 1 - fx-trim kd-file @ kd-resolve
            dup 0 < if drop 1 else kd-cells end
        end
    end
end

global kd-file          # the file whose comment is read (a files entry, 0: none)

#kd-emit [*] -> [*]
# --emit-kinds: each kind on a line, NAME FORM BASE CELLS PARTS (parts
# separated by commas, - when it is no tuple), on stdout.
word kd-emit
    kd-init
    kd-n @ for i in
        i kd-form 9 == if continue end
        ct-tb-n @
        let s in
            i kd-name tb-append ' ' tb-byte
            i kd-form-name tb-append ' ' tb-byte
            i kd-base kd-name tb-append ' ' tb-byte
            i kd-cells tb-dec ' ' tb-byte
            i kd-form 6 == if
                i kd-cells for j in
                    j if ',' tb-byte end
                    i kd-parts j 8 * + @ kd-name tb-append
                end
            else '-' tb-byte end
            '\n' tb-byte
            1 ct-tb s + ct-tb-n @ s - write-all
            ct-tb-n s !
        end
    end
end

# ---------------------------------------------------------------------------
#  Signatures: the kinds a word takes and leaves
# ---------------------------------------------------------------------------
# A cell's kind: its id in bits 0-15 (0: any, or not known), its place in a
# tuple in 16-23 (from 0; a tuple's cell only), bit 24 a literal's, bit 25
# the literal 0's, bit 26 a word's address or quotation (the entry's number
# from bit 32 on), bit 27 the address of a frame's cell (its frame's number
# from bit 32 on, the cell from 48 on), bit 28 a literal's that is as large
# as the bits of a float (0x3ff0000000000000 for 1.0), bit 29 a literal's
# under 65536 (as a mask it takes an address's offset in its page), bit 30
# a value's a test found to be none of its kind (that kind from bit 32 on),
# bit 31 an integer a C function gave (C has no kinds over int: it fits them).

inline word KC-LIT 0x1000000 end
inline word KC-ZERO 0x2000000 end
inline word KC-WORD 0x4000000 end
inline word KC-CELL 0x8000000 end
inline word KC-BITS 0x10000000 end
inline word KC-SMALL 0x20000000 end
inline word KC-NONE 0x40000000 end
inline word KC-CINT 0x80000000 end

# A signature: the inputs' count, the outputs', then 32 bytes a cell (the
# inputs', then the outputs'): its kind, the input whose kind an output
# without one has (a name on both sides; -1: none; -2: an extern's), its
# item in the effect comment or the C declaration (address, length).  An
# extern of C's with `...` has bit 32 set in the inputs' count.

global kf-tab           # by entry: 0 not made, 1 none, 2-99 an operator's rule, else its signature
global kf-quiet         # an unknown kind is not told (it may be defined further on)
global kf-ino           # an item's: whether a side has a kind or a name of the other's

#kf-cell [*, sig | i] -> [* | addr]
inline word kf-cell 32 * + 16 + end

#kc-id [* | c] -> [* | id]
inline word kc-id 0xffff band end

#kf-side [*, cells, addr, n, e | out] -> [*]
# A side's items (its text) as the signature's cells from there on.
word kf-side
    let p a n e out in
        0
        let st in
            n 1 + for i in
                i n == if 1 else a i + c@ dup ',' == swap '|' == or end if
                    a st + i st - fx-trim
                    let xa xn in
                        i 1 + st!
                        xn 0 > if xn 1 == if xa c@ '*' == else 0 end not else 0 end if
                            p xa xn e kf-item p!
                        end
                    end
                end
            end
        end
    end
end

#kf-item [*, cells, addr, n | entry] -> [* | cells']
# An item, NAME or NAME:KIND, as its cells.
word kf-item
    let p a n e in
        0
        while dup n < if a over + c@ ':' != else 0 end do 1 + end
        let i in
            i n < if
                a i + 1 + n i - 1 - fx-trim
                let ka kn in
                    ka kn kd-file @ kd-resolve
                    let k in
                        k 0 < if
                            kn 0 > if e ka kn kw-unknown-kind end
                            0 k!
                        end
                        k if kf-ino 1 ! end
                        k kd-cells for j in
                            p k k kd-form 6 == if j 16 shl bor end !
                            p 8 + -1 ! p 16 + a ! p 24 + n !
                            p 32 + p!
                        end
                    end
                end
            else
                p 0 ! p 8 + -1 ! p 16 + a ! p 24 + n !
                p 32 + p!
            end
        end
        p
    end
end

#kf-name [* | cell] -> [*, addr | n]
# The name of the cell's item, without its kind.
word kf-name
    dup 16 + @ swap 24 + @
    let a n in
        n for i in a i + c@ ':' == if a i fx-trim ret end end
        a n
    end
end

#kf-carry [* | sig] -> [*]
# Each output without a kind whose name one input has is that input.
word kf-carry
    let s in
        s @ let nin in
            s 8 + @ for i in
                s nin i + kf-cell
                let o in
                    o @ 0 == if
                        o kf-name -1
                        let a n at in
                            nin for j in
                                s j kf-cell kf-name a n s= if at -1 == if j else -2 end at! end
                            end
                            at 0 >= if s at kf-cell @ 0xff0000 band 0 == if o 8 + at ! kf-ino 1 ! end end
                        end
                    end
                end
            end
        end
    end
end

#kf-rule [*, addr | n] -> [* | rule]
# The rule of an operator or stack word of core.sl's (1: none).
word kf-rule
    match
        ["+"] => 2 ["-"] => 3 ["*"] => 4 ["/"] => 4 ["shl"] => 4 ["shr"] => 5 ["sal"] => 4 ["sar"] => 4
        ["%"] => 5 ["min"] => 6 ["max"] => 6 ["band"] => 7 ["bor"] => 7 ["bxor"] => 7
        ["=="] => 8 ["!="] => 8 ["<"] => 8 [">"] => 8 ["<="] => 8 [">="] => 8
        ["and"] => 9 ["or"] => 9 ["not"] => 10 ["neg"] => 11 ["abs"] => 11 ["bnot"] => 11
        ["inc"] => 12 ["dec"] => 12 ["@"] => 13 ["!"] => 14 ["quot"] => 15 ["_quot_static"] => 15
        ["qcall"] => 16
        [_] => 1
    end
end

#kf-of [* | entry] -> [* | sig]
# The word's signature (1: none has a kind or a name on both sides; 2-99:
# an operator's rule).
word kf-of
    dup dict - 128 / 8 * kf-tab @ +
    let e at in
        at @ dup if ret end drop
        at 1 !
        e kf-make
        dup at swap !
    end
end

#kf-operands [*, sig | entry] -> [*]
# The cells of an :asm word that declares its operands: the declaration's
# names and kinds (the record has the top one first).
word kf-operands
    dup ad-rec
    let s e d in
        s @ for i in
            d s @ 1 - i - ad-in
            let it in s i kf-cell it it 32 + @ it 40 + @ e kf-operand end
        end
        s 8 + @ for i in
            d s 8 + @ 1 - i - ad-out
            let it in s s @ i + kf-cell it it 48 + @ it 56 + @ e kf-operand end
        end
    end
end

#kf-operand [*, cell, item, kind, kind_len | entry] -> [*]
word kf-operand
    let p it ka kn e in
        p 0 ! p 8 + -1 ! p 16 + it @ ! p 24 + it 8 + @ !
        ka 0 == kn 0 == or if ret end
        ka kn kd-file @ kd-resolve
        let k in
            k 0 < if e ka kn kw-unknown-kind ret end
            # (one register: a kind of one cell)
            k kd-cells 1 == if p k ! kf-ino 1 ! end
        end
    end
end

#kf-make [* | entry] -> [* | sig]
word kf-make
    let e in
        e 32 + @ 7 == if e kf-extern ret end
        e lw-rec 8 + @ own-file? not if
            e @ e 8 + @ kf-rule dup 1 != if ret end drop
        end
        e effect-of if 1 ret end
        e kf-build dup 0 == if drop e kf-field ret end
        kf-ino @ not if drop 1 end
    end
end

#kf-build [* | entry] -> [* | sig]
# The signature its effect comment or its operands' declaration gives (0:
# it has none, or the effect varies); kf-ino is set when it says a kind or
# has a name on both sides.
word kf-build
    let e in
        e 32 + @ 7 == if e kf-extern ret end
        e fx-read
        fx-ok @ if fx-in @ 0 >= fx-out @ 0 >= and else 0 end not if 0 ret end
        kf-ino 0 !
        fx-in @ fx-out @ + 32 * 16 + halloc
        let s in
            s fx-in @ ! s 8 + fx-out @ !
            fx-outa @ fx-outn @
            let oa on in
                oa if
                    s 0 kf-cell fx-ina @ fx-inn @ e 0 kf-side
                    s s @ kf-cell oa on e 1 kf-side
                else
                    s e kf-operands
                end
            end
            s kf-carry
            s
        end
    end
end

# ---- C functions

#kf-extern [* | entry] -> [* | sig]
# An extern's, read from its C declaration (1: it has none).
word kf-extern
    let e in
        e 40 + @ e lw-rec @
        let g p in
            g 0 == if 1 ret end
            g 24 + @ if 1 ret end
            e extern-c? not if 1 ret end
            g 8 + @ g @ 0 !=
            let nin nout in
                nin nout + 32 * 16 + halloc
                let s in
                    s nin g 16 + @ if 0x100000000 bor end ! s 8 + nout !
                    while p c@ '(' != do p 1 + p! end
                    nout if s nin kf-cell p kc-result 0 kf-ctype end
                    nin for i in
                        p 1 + p!
                        p kc-param-end
                        let q in
                            s i kf-cell p q p - 1 kf-ctype
                            q p!
                        end
                    end
                    s
                end
            end
        end
    end
end

#kc-result [* | open] -> [*, addr | n]
# The result's type, before the function's name and its `(`.
word kc-result
    while dup 1 - c@ c-space? do 1 - end
    while dup 1 - c@ c-word? over 1 - c@ dup '.' == swap ':' == or or do 1 - end
    dup dup
    let e p q in
        begin
            while q 1 - c@ dup c-space? swap '*' == or do q 1 - q! end
            q
            while dup 1 - c@ dup c-word? swap '.' == or do 1 - end
            let w in
                w q == if break end
                w q w - "extern" s= if break end
                w q! w p!
            end
        again
        p e p -
    end
end

#kc-param-end [* | addr] -> [* | addr']
# The `,` or `)` a parameter ends at.
word kc-param-end
    0
    let q depth in
        begin
            q c@
            let c in
                c 0 == if break end
                c '(' == if depth 1 + depth!
                elif c ')' == if depth 0 == if break end depth 1 - depth!
                elif c ',' == depth 0 == and if break end
            end
            q 1 + q!
        again
        q
    end
end

#kf-ctype [*, cell, addr, n | param] -> [*]
# A cell of the C type written there (with a parameter's name after it).
word kf-ctype
    0 0 0 0 0
    let cell a n param stars w wn w2 wn2 in
        a n fx-trim n! a!
        cell 0 ! cell 8 + -2 ! cell 16 + a ! cell 24 + n !
        0
        let i in
            while i n < do
                a i + c@
                let c in
                    c '*' == c '[' == or c '(' == or if stars 1 + stars! end
                    c c-word? not if i 1 + i! continue end
                end
                i
                while dup n < if a over + c@ dup c-word? swap '.' == or else 0 end do 1 + end
                let j in
                    a i + j i - kc-qualifier? not if w w2! wn wn2! a i + w! j i - wn! end
                    j i!
                end
            end
        end
        # (the last of several is the parameter's name)
        param w2 0 != and if w2 w! wn2 wn! end
        w 0 == if ret end
        ce-namen @ if w wn ce-named wn! w! end
        w wn stars kd-type-kind
        let k in
            k K-INT == if w wn kc-int-type? not if ret end end
            cell k k K-INT == param 0 == and if KC-CINT bor end !
        end
    end
end

#kc-qualifier? [*, addr | n] -> [* | flag]
# A word of a C type that says nothing of its kind.
word kc-qualifier?
    match
        ["const"] => 1 ["volatile"] => 1 ["restrict"] => 1 ["register"] => 1
        ["struct"] => 1 ["union"] => 1 ["enum"] => 1 ["extern"] => 1
        [_] => 0
    end
end

#kc-int-type? [*, addr | n] -> [* | flag]
# The name of one of C's integer types (one that holds addresses too is
# not told from them).
word kc-int-type?
    let a n in
        a n
        match
            ["int"] => 1 ["long"] => 1 ["short"] => 1 ["char"] => 1 ["signed"] => 1 ["unsigned"] => 1
            ["i8"] => 1 ["i16"] => 1 ["i32"] => 1 ["i64"] => 1 ["u16"] => 1 ["u32"] => 1 ["u64"] => 1
            ["isize"] => 1 ["usize"] => 1
            ["intptr_t"] => 0 ["uintptr_t"] => 0
            [_] => n 2 > if a n + 2 - 2 "_t" s= else 0 end
        end
    end
end

# The consts made with a kind (a C enum's, or by compile-time code): by
# entry, the kind (0: none).

global kc-tab
global kc-tabc

#kc-set [*, entry | id] -> [*]
word kc-set
    swap dict - 128 /
    let id i in
        i kc-tabc @ >= if
            i 1024 + kc-tabc @ 2 * max
            let cap in
                cap 8 * halloc
                let m in
                    m cap 8 * 0 fill-bytes
                    kc-tabc @ if m kc-tab @ kc-tabc @ 8 * memmove kc-tab @ hfree end
                    kc-tab m !
                end
                kc-tabc cap !
            end
        end
        kc-tab @ i 8 * + id !
    end
end

#kc-get [* | entry] -> [* | id]
word kc-get dict - 128 / dup kc-tabc @ < if 8 * kc-tab @ + @ else drop 0 end end

# ---- Effects given by compile-time code (ct-definition-set-kinds)

global ks-tab           # by name: 40 bytes each, the name (address, length), the effect's text
                        # (address, length), the next of its hash chain (from 1, 0: none)
global ks-n
global ks-tabc
global ks-buckets       # 256 cells

#ks-find [*, addr | n] -> [* | rec]
# The name's (0: none).
word ks-find
    ks-n @ 0 == if 2drop 0 ret end
    over over ks-bucket @
    let a n i in
        while i do
            i 1 - 40 * ks-tab @ +
            let r in
                r @ r 8 + @ a n s= if r ret end
                r 32 + @ i!
            end
        end
        0
    end
end

#ks-bucket [*, addr | n] -> [* | addr]
word ks-bucket 0xcbf29ce484222325 -rot fnv-bytes dup 32 shr bxor 255 band 8 * ks-buckets @ + end

#ks-put [*, addr, n, text | text_n] -> [*]
# The name's effect, instead of the one it had.
word ks-put
    c-copy-n
    let a n t tn in
        ks-buckets @ 0 == if ks-buckets 2048 halloc dup 2048 0 fill-bytes ! end
        a n ks-find dup if let r in r 16 + t ! r 24 + tn ! end ret end drop
        ks-n @ ks-tabc @ == if
            ks-tabc @ 2 * 64 max
            let cap in
                cap 40 * halloc
                let m in
                    ks-n @ if m ks-tab @ ks-n @ 40 * memmove ks-tab @ hfree end
                    ks-tab m !
                end
                ks-tabc cap !
            end
        end
        ks-n @ 40 * ks-tab @ + a n ks-bucket
        let r b in
            r a n c-copy ! r 8 + n ! r 16 + t ! r 24 + tn ! r 32 + b @ !
            ks-n ks-n @ 1 + !
            b ks-n @ !
        end
    end
end

#ks-read [* | entry] -> [* | flag]
# fx-read for a word whose effect compile-time code gave (0: it did not).
word ks-read
    dup @ over 8 + @ ks-find
    let e r in
        r 0 == if 0 ret end
        fx-clear
        kd-file e lw-rec 8 + @ !
        r 16 + @ r 24 + @ 0 fx-line-from drop
        1
    end
end

#ks-const [* | entry] -> [*]
# A const with an effect given: its value's kind.
word ks-const
    let e in
        e @ e 8 + @ ks-find 0 == if ret end
        e kf-build
        let s in
            s if s 8 + @ 1 == s @ 0 == and else 0 end if e s 0 kf-cell @ kc-id kc-set end
        end
    end
end

#b-def-set-kinds [*] -> [*]
# ct-definition-set-kinds [*, name | text] -> [* | ok]: the word's effect is
# the text's, as if a comment above it said so (ok 0: no effect in it).
word b-def-set-kinds
    "ct-definition-set-kinds" cpop-string-for str-text
    "ct-definition-set-kinds" cpop-string-for str-text
    let t tn a n in
        fx-clear
        t tn 0 fx-line-from drop
        fx-ok @ 0 == if 0 cpush-int ret end
        a n t tn ks-put
        a n find-name
        let e in
            e if
                # (what was known of it goes)
                e fx-forget
                e 112 + dup @ 0xc00000000000 bnot band !
                e dict - 128 / dup ft-tabc @ < if 16 * ft-tab @ + 0 ! else drop end
                e 32 + @ dup 1 == swap 4 == or if e ks-const end
            end
        end
        1 cpush-int
    end
end

#kf-tb-cells [*, sig, from | n] -> [*]
# A side of a signature: "*, a:int | b", appended to ct-tb.
word kf-tb-cells
    let s from n in
        '*' tb-byte
        0
        let i in
            while i n < do
                s from i + kf-cell
                let c in
                    c @ kc-id dup if kd-cells else drop 1 end
                    let w in
                        i w + n >= if " | " else ", " end tb-append
                        c kf-short tb-append
                        c @ kc-id if ':' tb-byte c @ kc-id kd-name tb-append end
                        i w + i!
                    end
                end
            end
        end
    end
end

#kf-short [* | cell] -> [*, addr | n]
# The cell's name; a C parameter's, x for one without.
word kf-short
    dup 8 + @ -2 != if kf-name dup 0 == if 2drop "x" end ret end
    dup 16 + @ swap 24 + @
    let a n in
        n
        while dup 0 > if a over + 1 - c@ c-word? else 0 end do 1 - end
        let at in
            0 at for i in a i + c@ c-word? or end
            at n < and if a at + n at - else "x" end
        end
    end
end

#b-def-kinds [*] -> [*]
# ct-definition-kinds [* | name] -> [* | text]: the word's effect with its
# kinds, as a comment would give it; nil when it is not known.
word b-def-kinds
    "ct-definition-kinds" cpop-string-for str-text find-name
    let e in
        e 0 == if 7 0 cpush ret end
        ct-tb-n @
        let st in
            e 32 + @ dup 1 == swap 4 == or if
                e kc-get 0 == if 7 0 cpush ret end
                "[*] -> [* | x:" tb-append e kc-get kd-name tb-append
            else
                kf-quiet 1 !
                e kf-build dup 2 < if drop e kf-field end
                kf-quiet 0 !
                let s in
                    s 2 < if 7 0 cpush ret end
                    '[' tb-byte s 0 s @ 0xffffffff band kf-tb-cells
                    s @ 32 shr if " ..." tb-append end
                    "] -> [" tb-append s s @ 0xffffffff band s 8 + @ kf-tb-cells
                end
            end
            ']' tb-byte
            1 st tb-take cpush
        end
    end
end

# ---- The enums of C headers

global ce-int           # the type of a typedef of an enum in tdefs: this "int"
global ce-keep          # such a typedef's name is kept (`enum NAME`)
global ce-kind          # the kind of the enum whose values are read (0: none)
global ce-from          # how many kinds there were before the cimport

#ce-define [*, tag, tag_n, name | n] -> [*]
# An enum of a header with its tag, its typedef's name, or both.
word ce-define
    let t tn a n in
        ce-kind 0 !
        n 0 == if t a! tn n! end
        n 0 == if ret end
        a n 7 K-INT 1 1 kd-define
        let k in
            k 0 < if ret end
            ce-kind k !
            tn if t tn k kd-alias end
        end
    end
end

# The other names of the headers' structs (a tag beside the typedef's name,
# a second typedef): 32 bytes each, the name and the name it stands for
# (map-set's entries).

global ce-names
global ce-namen
global ce-namec

#c-copy-n [*, addr | n] -> [*, addr' | n]
word c-copy-n dup >r c-copy r> end

#ce-other [*, addr, n, addr' | n'] -> [*]
# The first name stands for the second.
word ce-other
    let a n b bn in
        a n b bn s= n 0 == or if ret end
        ce-names @ ce-namen a n map-get if ret end
        ce-namen @ ce-namec @ == if
            ce-namec @ 2 * 64 max
            let cap in
                cap 32 * halloc
                let m in
                    ce-namen @ if m ce-names @ ce-namen @ 32 * memmove ce-names @ hfree end
                    ce-names m !
                end
                ce-namec cap !
            end
        end
        ce-names @ ce-namen a n c-copy-n b bn c-copy-n map-set
    end
end

#ce-tagless [*, addr | n] -> [*, addr' | n']
# Without a `struct ` or `union ` before it (0 0: neither is).
word ce-tagless
    let a n in
        n 7 > if a 7 "struct " s= if a 7 + n 7 - ret end end
        n 6 > if a 6 "union " s= if a 6 + n 6 - ret end end
        0 0
    end
end

#ce-others [*] -> [*]
# The cimport's (its maps of structs and typedefs).
word ce-others
    ncknown @ for i in
        cknown i 32 * +
        let e in e @ e 8 + @ ce-tagless dup if e 16 + @ e 24 + @ ce-other else 2drop end end
    end
    ntdefs @ for i in
        tdefs i 32 * +
        let e in
            e 16 + @ e 24 + @ ce-tagless
            let b bn in bn if e @ e 8 + @ b bn ce-other end end
        end
    end
end

#ce-named [*, addr | n] -> [*, addr' | n']
# The name of a struct's kind for one of its other names.
word ce-named
    let a n in
        8 for
            a n kd-find-last-exact 0 >= if break end
            ce-names @ ce-namen a n map-get
            let e in e 0 == if break end e 16 + @ a! e 24 + @ n! end
        end
        a n
    end
end

#ce-aliases [*] -> [*]
# The names of the cimport's enums under its `as` name.
word ce-aliases
    kd-n @
    let n in
        while ce-from @ n < do
            ce-from @ kd-real dup kd-loose? if
                ct-tb-n @
                let k s in
                    alias @ alias-len @ tb-append '.' tb-byte ce-from @ kd-name tb-append
                    ct-tb s + ct-tb-n @ s - k kd-alias
                    ct-tb-n s !
                end
            else drop end
            ce-from ce-from @ 1 + !
        end
    end
end

#ce-const [* | entry] -> [*]
# A const of a cimport's declarations: its enum's kind.
word ce-const
    let e in
        e 40 + @ dup cimp-a @ >= swap cimp-e @ < and not if ret end
        e @ e 8 + @
        let a n in
            n
            while dup 0 > if a over + 1 - c@ '.' != else 0 end do 1 - end
            let d in cemitted ncemitted a d + n d - map-get end
            dup if 16 + @ dup if e swap kc-set else drop end else drop end
        end
    end
end

# ---- The fields of structs

#kd-type-kind [*, addr, n | star] -> [* | id]
# The kind of a value of a field's or a C parameter's type (star: a
# pointer to it).
word kd-type-kind
    let a n star in
        while n 0 > if a n + 1 - c@ '*' == else 0 end do n 1 - n! star 1 + star! end
        star 1 > if K-PTR ret end
        n 0 == if K-ANY ret end
        a n kd-find-last-exact
        let k in
            star if k 0 >= if k kd-form 5 == if k ret end end K-PTR ret end
            a n
            match
                ["ptr"] => K-PTR
                ["f32"] => K-FLOAT ["f64"] => K-FLOAT ["float"] => K-FLOAT ["double"] => K-FLOAT
                ["u8"] => K-BYTE ["uint8_t"] => K-BYTE
                ["bool"] => K-FLAG ["_Bool"] => K-FLAG
                [_] =>
                    k K-STR > if k elif a c@ digit-value 10 < if K-ANY else K-INT end
            end
        end
    end
end

#kd-find-last-exact [*, addr | n] -> [* | id]
# The kind of that name, or the one of that name under a prefix.
word kd-find-last-exact 2dup kd-find dup 0 >= if nip nip ret end drop kd-find-last end

#kf-field [* | entry] -> [* | sig]
# The signature of a struct's word, by its name (1: it is none, or a size,
# an offset or a count).
word kf-field
    dup @ swap 8 + @ sw-read
    dup SW-SIZE >= over SW-COUNT <= and swap 0 == or if 1 else 144 halloc dup kf-field-sig end
end

#kf-field-sig [* | sig] -> [*]
# The signature of the word sw-read read (no size, offset or count), made
# there (144 bytes).
word kf-field-sig
    sw-op @ match
        [1] => 1 1 [2] => 2 0 [3] => 1 1 [7] => 2 1 [8] => 2 1 [9] => 3 0
        [_] => 2 1
    end
    let s nin nout in
        s nin ! s 8 + nout !
        s 0 kf-cell sw-s @ sr-kind "p" kf-put
        sw-op @ SW-ELEM >= if s 1 kf-cell K-INT "i" kf-put end
        sw-f @
        let f:FieldRec in
            s nin nout + 1 - kf-cell
            sw-op @ match
                [3] => f.struct@ if f sf-kind else K-PTR end "addr"
                [7] => f.struct@ if f sf-kind else K-PTR end "addr"
                [10] => sw-s @ sr-kind "p"
                [_] => f sf-kind f.name@ f.name_len@
            end
            kf-put
        end
    end
end

#kf-put [*, cell, kind, name | name_n] -> [*]
# A signature's cell of that kind and name.
word kf-put
    let c k a n in c k ! c 8 + -1 ! c 16 + a ! c 24 + n ! end
end

# ---------------------------------------------------------------------------
#  What fits
# ---------------------------------------------------------------------------

#kc-one [* | c] -> [* | c']
# The kind of the cell taken alone: a tuple's part's own (of a string
# literal's too: its length is no literal number).
word kc-one
    let c in
        c KC-CELL band if K-PTR ret end
        c kc-id dup if kd-form 6 == end not if c ret end
        c kc-id kd-parts c 16 shr 255 band 8 * + @
    end
end

#kc-band? [* | op] -> [* | flag]
# Whether the operator is band.
word kc-band? dup 8 + @ swap 16 + @ "band" s= end

#kc-literal [* | n] -> [* | c]
# An integer literal's kind.
word kc-literal
    dup 0 == if drop K-INT KC-LIT bor KC-ZERO bor ret end
    dup 0 > over 65536 < and if drop K-INT KC-LIT bor KC-SMALL bor ret end
    dup 0 < if neg dup 0 > if 2 * end end
    dup 0 < swap 0x10000000000000 >= or if K-INT KC-LIT bor KC-BITS bor else K-INT KC-LIT bor end
end
wrapping

#kc-root [* | id] -> [* | id']
# What a kind of its own is made over in the end.
word kc-root while dup kd-form 4 == do kd-base end end

#kd-parent [* | id] -> [* | id']
# The program's kind that the kind is made over; 0 when there is none.
word kd-parent
    dup kd-form
    match
        [4] => kd-base
        [5] => kd-base
        # (a tuple made of cells is its own base)
        [6] => dup kd-base tuck == if drop 0 end
        [_] => drop 0
    end
    dup K-STR <= if drop 0 end
end

#kd-under? [*, k | p] -> [* | flag]
# Whether k is p or is made over it, in any number of steps.
word kd-under?
    let k p in
        while k do
            k p == if 1 ret end
            k kd-parent k!
        end
        0
    end
end

#kd-common [*, i | j] -> [* | id]
# The nearest kind both are or are made over; 0 when there is none.
word kd-common
    let i j in
        while i do
            j i kd-under? if i ret end
            i kd-parent i!
        end
        0
    end
end

#kd-loose? [* | id] -> [* | flag]
# An enum of a C header.
word kd-loose? dup kd-form 7 == if kd-parts 0 != else drop 0 end end

#kc-fits? [*, c | id] -> [* | flag]
# A cell of kind c fits where one of the kind is asked (a kind of one cell).
word kc-fits?
    swap kc-one
    let p c in
        c kc-id
        let k in
            p 0 == k 0 == or k p == or if 1 ret end
            p K-STR > if k p kd-under? if 1 ret end end
            p kd-form
            match
                [1] => k kd-form 1 == k kd-loose? or
                [2] => k kd-form 5 == c KC-ZERO band 0 != or
                [3] => c KC-ZERO KC-BITS bor band 0 !=
                [4] => c kc-flexible? p kc-root kd-form k kd-form == and
                [5] => k K-PTR == c KC-ZERO band 0 != or
                [7] => p kd-loose? k kd-form 1 == and
                [8] => c KC-ZERO band 0 !=
                [_] => 0
            end
        end
    end
end

#kc-flexible? [* | c] -> [* | flag]
# A cell that fits a kind over its own: a literal, an integer of C's.
word kc-flexible? KC-LIT KC-CINT bor band 0 != end

#kc-join [*, a | b] -> [* | c]
# What a cell is where paths with these kinds meet.
word kc-join
    let a b in
        a b == if a ret end
        # (none of its kind on one path, one on the other)
        a KC-NONE band if a 32 shr b kc-id == if b ret end end
        b KC-NONE band if b 32 shr a kc-id == if a ret end end
        a KC-CELL band b KC-CELL band or if
            a kc-one a! b kc-one b!
            a b == if a ret end
        end
        # (an integer of C's stays one, also with a literal on the other path)
        a b bor KC-CINT band if
            a kc-id b kc-id == a kc-flexible? and b kc-flexible? and if K-INT KC-CINT bor ret end
        end
        # (the same kind: a literal when both are)
        a 0xffffff band b 0xffffff band == if
            a b band 0x13ffffff band
            # (0 and a float's bits: both may be a float)
            a KC-ZERO KC-BITS bor band 0 != b KC-ZERO KC-BITS bor band 0 != and if KC-BITS bor end
            ret
        end
        a kc-one b kc-one
        let x y in
            x kc-id 0 == y kc-id 0 == or if 0 ret end
            x kc-id y kc-id
            let i j in
                i j == if i ret end
                x KC-LIT band 0 != if x j kc-fits? if j ret end end
                y KC-LIT band 0 != if y i kc-fits? if i ret end end
                x KC-CINT band j kd-form 4 == and if x j kc-fits? if j ret end end
                y KC-CINT band i kd-form 4 == and if y i kc-fits? if i ret end end
                i j kd-common dup if ret end drop
                i kd-form 1 == j kd-form 1 == and if K-INT ret end
                i kd-form dup 2 == swap 5 == or j kd-form dup 2 == swap 5 == or and if K-PTR ret end
                0
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The walk
# ---------------------------------------------------------------------------
# After the stack check followed a definition's paths (each op's depth and
# whether it is reached are known), its ops are gone through once in their
# order with the kinds of the cells: a jump forward leaves its kinds at its
# target, where they are joined; a jump back to a loop's head whose kinds
# differ from those the head started with widens them there, and the
# definition is gone through again (the warnings are the last round's).

global kd-off           # -W no-kinds
global kw-e             # the definition
global kw-ops
global kw-n
global kw-sdep          # the depth at each op (a cell each)
global kw-seen          # whether each op is reached (a byte each)
global kw-tgt           # where the branches go, as fx-follow-ops has it
global kw-lh            # which ops are loops' heads (a byte each)
global kw-end           # the depth at the end
global kw-nin           # how far below its start it reads the stack
global kw-st            # 64 cells: the kinds, from the lowest on
global kw-pc            # the op looked at
global kw-limn          # the locals a test left none of their kind, and
sized_global kw-lims 512 # each: its cell, the ops it holds in, the way
global kw-fr            # the innermost frame (its number, 0: none)
global kw-frs           # the frames: 24 bytes each (the one around it, its cells' count and
                        # address), in the order the code enters them
global kw-frn
global kw-fwd           # by op: what the jumps to it left there (0: none)
global kw-heads         # by op: a loop's head's kinds
global kw-top           # the free scratch memory
global kw-round
global kw-again         # the round changed something it had used

# The warnings: 48 bytes each (the entry, the op, what, three values);
# kw-wn0 those of the definitions before this one.
global kw-w
global kw-wn
global kw-wc
global kw-wn0

#kw-warn [*, op, what, x, y | z] -> [*]
word kw-warn
    let o what x y z in
        kw-wn @ kw-wc @ == if
            kw-wc @ 2 * 64 max
            let cap in
                cap 48 * halloc
                let t in
                    kw-wn @ if t kw-w @ kw-wn @ 48 * memmove end
                    kw-w t !
                end
                kw-wc cap !
            end
        end
        kw-wn @ 48 * kw-w @ +
        let r in r kw-e @ ! r 8 + o ! r 16 + what ! r 24 + x ! r 32 + y ! r 40 + z ! end
        kw-wn kw-wn @ 1 + !
    end
end

#kw-unknown-kind [*, entry, addr | n] -> [*]
# The word's effect names a kind there is none of.
word kw-unknown-kind
    kf-quiet @ if 2drop drop ret end
    kw-e @
    let e a n was in
        kw-e e !
        0 0 a n 0 kw-warn
        kw-e was !
    end
end

#kw-at [* | depth] -> [* | addr]
# The kind of the cell at that depth (0: none kept so deep or so high).
word kw-at
    kw-nin @ + dup 0 < over 63 > or if drop 0 ret end
    8 * kw-st @ +
end

#kw@ [* | depth] -> [* | c]
word kw@ kw-at dup if @ end end

#kw! [*, depth | c] -> [*]
word kw! swap kw-at dup if swap ! else drop kw-widen end end

#kw-frame [* | number] -> [* | addr]
inline word kw-frame 24 * kw-frs @ + end

#kw-slot [* | c] -> [* | addr]
# Where the kind of a frame's cell is kept, from the kind of its address:
# 24 bytes, the kind (-1: nothing stored yet), then the name of a let
# local with a kind of its own (address, length; 0 0: none).
word kw-slot
    let c in c 32 shr 0xffff band kw-frame 16 + @ c 48 shr 24 * + end
end

#kw-widen [* | c] -> [*]
# A frame's cell whose address goes elsewhere: a local without a kind of
# its own may hold anything.
word kw-widen
    let c in
        c KC-CELL band if
            c kw-slot
            let s in s 16 + @ 0 == s @ 0 != and if s 0 ! kw-again 1 ! end end
        end
    end
end

#kw-join [*, a | b] -> [* | c]
# kc-join; an address of a local that is lost in it is one gone elsewhere.
word kw-join
    let a b in
        a b kc-join
        let c in
            a c != if a kw-widen end
            b c != if b kw-widen end
            c
        end
    end
end

#kw-misfit [*, op, slot | v] -> [*]
# A value of kind v in a let local of another (op 0: its first, told at the
# name).
word kw-misfit
    let o s v in o 2 s 8 + @ s 16 + @ s @ kc-id v kc-part-id 16 shl bor kw-warn end
end

#kw-store [*, op, c | v] -> [*]
# A value of kind v stored in the frame's cell whose address c is.
word kw-store
    let o c v in
        c kw-slot
        let s in
            s 16 + @ if
                v s @ kc-part-id kc-fits? not if o s v kw-misfit end
                v kw-widen
                ret
            end
            s @ -1 == if s v ! ret end
            s @ v kw-join
            let j in j s @ != if s j ! kw-again 1 ! end end
        end
    end
end

#kc-part-id [* | c] -> [* | id]
# The kind of the cell alone, without its flags.
word kc-part-id kc-one kc-id end

#kw-cells [* | depth] -> [* | n]
# The cells kept at that depth.
word kw-cells kw-nin @ + 0 max 64 min end

#kw-rec [*, table, pc | depth] -> [* | rec]
# The kinds kept at an op: a cell of the round, the frame, then the cells.
word kw-rec
    let t pc d in
        t pc 8 * +
        let at in
            at @ dup if ret end drop
            d kw-cells 2 + 8 *
            let n in
                kw-top @ n + src-scr >= if 0 ret end
                at kw-top @ !
                kw-top kw-top @ n + !
                at @ 0 !
            end
            at @
        end
    end
end

#kw-keep [*, rec | depth] -> [*]
# The kinds now kept there.
word kw-keep
    let r d in
        r kw-round @ ! r 8 + kw-fr @ !
        d kw-cells for i in r 16 + i 8 * + i 8 * kw-st @ + @ ! end
    end
end

#kw-meet [*, rec | depth] -> [* | changed]
# The kinds now joined into those kept there.
word kw-meet
    0
    let r d ch in
        d kw-cells for i in
            r 16 + i 8 * +
            let p in
                p @ i 8 * kw-st @ + @ kw-join
                let j in j p @ != if p j ! 1 ch! end end
            end
        end
        ch
    end
end

#kw-load [*, rec | depth] -> [*]
# The kinds kept there are those now.
word kw-load
    let r d in
        kw-fr r 8 + @ !
        d kw-cells for i in i 8 * kw-st @ + r 16 + i 8 * + @ ! end
    end
end

#kw-depth-at [* | pc] -> [* | depth]
word kw-depth-at dup kw-n @ >= if drop kw-end @ else 8 * kw-sdep @ + @ end end

#kw-jump [*, from | to] -> [*]
# A path goes to the op `to`.
word kw-jump
    let from to in
        to kw-depth-at
        let d in
            to from <= if
                kw-heads @ to 8 * + @
                let r in r if r d kw-meet if kw-again 1 ! end end end
                ret
            end
            kw-fwd @ to d kw-rec
            let r in
                r 0 == if ret end
                r @ kw-round @ != if r d kw-keep else r d kw-meet drop end
            end
        end
    end
end

#kw-head [* | pc] -> [*]
# A loop's head: the kinds joined with those the round before found there.
word kw-head
    let pc in
        pc kw-depth-at
        let d in
            kw-heads @ pc d kw-rec
            let r in
                r 0 == if ret end
                r @ 0 == if r d kw-keep else r d kw-meet drop r d kw-load end
            end
        end
    end
end

#kw-forget [*, from, d | nd] -> [*]
# Nothing is known of the cells from a depth on, the depth being d before
# and nd now.
word kw-forget
    let from d nd in
        from kw-nin @ neg max from!
        from d min d min from!
        while from d < do from kw@ kw-widen from 0 kw! from 1 + from! end
        nd 64 min nd!
        while from nd < do from 0 kw! from 1 + from! end
    end
end

# ---- Operators

#kw-op-kind [*, op, a | b] -> [* | c]
# The result of an arithmetic operator (rule 4: * / and shifts; 5: % and
# shr, which an address may be hashed with) or a
# bitwise one (7), or its warning.
word kw-op-kind
    kc-one swap kc-one swap 0
    let o a b rule in
        o 8 + @ o 16 + @ kf-rule rule!
        a kc-id b kc-id
        let i j in
            i K-FLOAT == j K-FLOAT == or if
                i 0 == j 0 == or if o 5 a b 0 kw-warn 0 ret end
                i j == if o 6 0 0 0 kw-warn K-FLOAT ret end
                a b bor KC-ZERO band if 0 ret end
                o 4 a b 0 kw-warn 0 ret
            end
            i kd-form dup 2 == swap 5 == or j kd-form dup 2 == swap 5 == or
            let ip jp in
                ip jp and if
                    rule 3 == if K-INT ret end
                    rule 6 == if i j == if i else K-PTR end ret end
                    rule 5 == if K-INT ret end
                    o 3 a b 0 kw-warn K-PTR ret
                end
                i 0 == j 0 == or if 0 ret end
                ip jp or if
                    # (an address and a number)
                    ip if j else i end kd-form
                    let f in
                        f 1 == ip if b else a end KC-LIT band 0 != or not if o 7 a b 0 kw-warn 0 ret end
                    end
                    rule 2 == if K-PTR ret end
                    rule 3 == if ip if K-PTR else o 7 a b 0 kw-warn 0 end ret end
                    rule 5 == if ip if K-INT else o 7 a b 0 kw-warn 0 end ret end
                    rule 7 == if a b bor KC-SMALL band o kc-band? and if K-INT else K-PTR end ret end
                    rule 6 == if K-PTR ret end
                    o 7 a b 0 kw-warn 0 ret
                end
            end
            a b band KC-LIT band
            let lit in
                i kd-form j kd-form
                let f g in
                    # (0 and an offset: an address when the 0 stands for one)
                    rule 2 == a b bor KC-ZERO band 0 != and if 0 ret end
                    f 1 == g 1 == and if K-INT lit bor ret end
                    # (a set of bits stays one of its kind under band, bor and
                    # bxor; an enum's value counts as a number in arithmetic)
                    rule 7 == if
                        f 8 == i j == b KC-LIT band 0 != or and if i ret end
                        g 8 == a KC-LIT band 0 != and if j ret end
                    end
                    f 7 >= g 1 == g 7 >= or and g 7 >= f 1 == and or if K-INT ret end
                    # (a kind of its own, with its like or a literal)
                    i j == if i lit bor ret end
                    i j kd-under? if j ret end
                    j i kd-under? if i ret end
                    f 4 == b KC-LIT band 0 != and if i ret end
                    g 4 == a KC-LIT band 0 != and if j ret end
                    o 7 a b 0 kw-warn 0
                end
            end
        end
    end
end

#kw-compare [*, op, a | b] -> [*]
# A comparison's operands: of one family, or one a literal.
word kw-compare
    kc-one swap kc-one swap
    let o a b in
        a kc-id dup kd-loose? if drop K-INT end b kc-id dup kd-loose? if drop K-INT end
        let i j in
            i 0 == j 0 == or if
                i K-FLOAT == j K-FLOAT == or if o 5 a b 0 kw-warn end
                ret
            end
            i K-FLOAT == j K-FLOAT == or if
                i j == if o 6 0 0 0 kw-warn elif a b bor KC-ZERO KC-BITS bor band not if o 4 a b 0 kw-warn end
                ret
            end
            a i j kw-alike? b j i kw-alike? or not if o 7 a b 0 kw-warn end
        end
    end
end

#kw-alike? [*, c, i | j] -> [* | flag]
# A cell c of kind i may be compared with one of kind j.
word kw-alike?
    let c i j in
        i j kd-under? c KC-LIT band 0 != or if 1 ret end
        c KC-CINT band if c j kc-fits? if 1 ret end end
        i kd-form j kd-form
        let f g in
            f 1 == g 1 == and
            f 2 == f 5 == or g 2 == g 5 == or and or
        end
    end
end

# ---- Calls

#kw-known [*, op, rule | d] -> [*]
# A call of an operator (its rule) at that depth.
word kw-known
    let o rule d in
        rule 7 <= if
            o d 2 - kw@ d 1 - kw@ kw-op-kind
            d 2 - kw@ kw-widen d 1 - kw@ kw-widen
            d 2 - swap kw!
            ret
        end
        rule
        match
            [8] => o d 2 - kw@ d 1 - kw@ kw-compare d 2 - K-FLAG kw!
            [9] => o d 2 - kw@ kw-truth o d 1 - kw@ kw-truth d 2 - K-FLAG kw!
            [10] => o d 1 - kw@ kw-truth d 1 - K-FLAG kw!
            [11] => d 1 - o d 1 - kw@ kw-unary kw!
            [12] => d 1 - o d 1 - kw@ kw-unary kw!
            [13] =>
                d 1 - kw@
                let a in
                    a KC-CELL band if
                        d 1 - a kw-slot kw-local-kind kw!
                    else
                        o a kw-address d 1 - 0 kw!
                    end
                end
            [14] =>
                d 2 - kw@
                let a in
                    a KC-CELL band if a kw-slot kw-lims-drop o a d 1 - kw@ kw-store else o a kw-address d 1 - kw@ kw-widen end
                end
            [_] => 0 drop
        end
    end
end

#kw-truth [*, op | c] -> [*]
# A value tested: anything but a float.
word kw-truth kc-part-id K-FLOAT == if 8 0 0 0 kw-warn else drop end end

#kw-address [*, op | c] -> [*]
# What @ and ! are given: an address.
word kw-address
    let o c in c K-PTR kc-fits? not if o 9 c 0 0 kw-warn end end
end

#kw-unary [*, op | c] -> [* | c']
# neg, abs, bnot, inc and dec: of a number.
word kw-unary
    kc-one
    let o c in
        c kc-id
        match
            [0] => 0
            [4] => o 5 c 0 0 kw-warn 0
            [_] =>
                c kc-id kd-form
                match
                    [1] => K-INT c KC-LIT band bor
                    [2 | 5] => o 8 + @ c@ dup 'i' == swap 'd' == or if K-PTR else o 10 c 0 0 kw-warn 0 end
                    [7] => K-INT
                    [_] => c 0xffff band
                end
        end
    end
end

#kw-call [*, op, sig, d | nd] -> [*]
# A call of a word with a signature, the depth before and after it.
word kw-call
    let o s d nd in
        s @ 32 shr if o s d nd kw-variadic ret end
        s @ s 8 + @
        let nin nout in
            nd d - nout nin - != nin 32 > or nout 32 > or if d nin - d nd kw-forget ret end
            o s d nin - nin kw-args
            # (the outputs, made before the inputs' cells go: a word's names
            # may carry them across)
            nout for i in
                s nin i + kf-cell
                let c in
                    c @
                    c 8 + @ dup 0 >= if
                        s over kf-cell @ swap d nin - + kw@
                        let dk a in
                            drop
                            dk 0 == if a elif a kc-id 0 == a KC-LIT band 0 != or if dk else a end
                        end
                    else drop end
                    kw-out i 8 * + swap !
                end
            end
            # (an address of a local that is no output goes elsewhere)
            nin for i in
                d nin - i + kw@
                let a in
                    a KC-CELL band if
                        0 nout for j in j 8 * kw-out + @ a == or end not if a kw-widen end
                    end
                end
            end
            nout for i in d nin - i + i 8 * kw-out + @ kw! end
        end
    end
end

#kw-variadic [*, op, sig, d | nd] -> [*]
# A call of a C function with `...`: the parameters it names, the first
# ones, and its result.
word kw-variadic
    let o s d nd in
        s @ 0xffffffff band s 8 + @
        let nin nout in
            nd nout -
            let at in
                at nin + d <= at kw-nin @ neg >= and if o s at nin kw-args end
                at d nd kw-forget
                nout if at s nin kf-cell @ kw! end
            end
        end
    end
end

sized_global kw-out 256

#kw-arg-fits? [*, c | cell] -> [* | flag]
# An argument of kind c fits a signature's cell.  A C function's integer
# parameter takes a kind over int too: C has none of its own.
word kw-arg-fits?
    let c p in
        c p @ kc-id kc-fits? if 1 ret end
        p 8 + @ -2 == p @ kc-id kd-form 1 == and if c kc-one kc-id kc-root kd-form 1 == ret end
        0
    end
end

#kw-args [*, op, sig, at | n] -> [*]
# The arguments (n of them, the first at depth at) against the kinds the
# signature gives: a tuple's cells together.
word kw-args
    let o s at n in
        0
        let i in
            while i n < do
                s i kf-cell
                let c in
                    c @ kc-id dup if kd-cells else drop 1 end
                    let w in
                        w 1 == if
                            at i + kw@ c kw-arg-fits? not if o 1 c at i + kw@ 0 kw-warn end
                        else
                            at i + c @ kc-id kw-tuple-fits? not if o 1 c at i + kw@ at i 1 + + kw@ kw-warn end
                        end
                        i w + i!
                    end
                end
            end
        end
    end
end

#kw-tuple-of? [*, at | id] -> [* | flag]
# The cells from depth at on are one value of that tuple's.
word kw-tuple-of?
    let at u in
        u kd-cells for i in at i + kw@ 0xffffff band u i 16 shl bor != if 0 ret end end
        1
    end
end

#kw-tuple-fits? [*, at | id] -> [* | flag]
# The cells from depth at on are a tuple's: its own, or each one that
# fits (not another named tuple's; a string literal is any's it fits).
word kw-tuple-fits?
    let at t in
        at kw@ kc-id
        let u in
            u kd-form 6 == if u t kd-under? if at u kw-tuple-of? if 1 ret end end end
            u 0 != u t != and if u kd-form 6 == u kd-cells t kd-cells == and at kw@ KC-LIT band 0 == and else 0 end if
                1 u kd-cells for i in at i + kw@ 0xffffff band u i 16 shl bor == and end
                if 0 ret end
            end
        end
        t kd-cells for i in
            at i + kw@
            let c in
                c 0xffffff band t i 16 shl bor == not if
                    c t kd-parts i 8 * + @ kc-fits? not if 0 ret end
                end
            end
        end
        1
    end
end

#kw-unknown [*, entry, d | nd] -> [*]
# A call of a word without a signature: the cells it may change.
word kw-unknown
    let e d nd in
        e if e fx-rec else 0 end
        let r in
            r if r @ r 24 + @ 0 >= and else 0 end if d r 24 + @ - else kw-nin @ neg end
            nd min d nd kw-forget
        end
    end
end

# ---- The code's notes

#kw-note [*, note, op | d] -> [*]
word kw-note
    let t o d in
        t 16 + @
        let k in
            t 8 + @ 3 band 2 == if
                k kd-cells
                let w in
                    w for i in d w - i + dup kw@ kw-widen k w 1 > if i 16 shl bor end kw! end
                end
                ret
            end
            kw-fr @ 0 == if ret end
            k kd-cells for i in
                kw-fr @ 32 shl t 24 + @ i + 48 shl bor KC-CELL bor kw-slot
                let s in
                    s 16 + @ 0 == if
                        k k kd-cells 1 > if kd-parts i 8 * + @ end
                        let p in
                            s @ s k k kd-cells 1 > if i 16 shl bor end !
                            s 8 + t 32 + @ ! s 16 + t 40 + @ !
                            dup -1 == if drop elif dup p kc-fits? if drop else 0 swap s swap kw-misfit end
                        end
                    end
                end
            end
        end
    end
end

#kw-enter [* | cells] -> [*]
# A frame entered (its cells' kinds stay from round to round, those the
# code gives none).
word kw-enter
    let n in
        kw-frn kw-frn @ 1 + !
        kw-frn @ kw-frame
        let f in
            f 16 + @ 0 == if
                kw-top @ n 24 * + src-scr >= if kw-fr 0 ! ret end
                f 16 + kw-top @ ! f 8 + n !
                kw-top kw-top @ n 24 * + !
                n for i in f 16 + @ i 24 * + let s in s -1 ! s 8 + 0 ! s 16 + 0 ! end end
            end
            n for i in
                f 16 + @ i 24 * +
                let s in s 16 + @ if s -1 ! s 16 + 0 ! end end
            end
            f kw-fr @ !
            kw-fr kw-frn @ !
        end
    end
end

#kw-cell [*, addr | n] -> [* | c]
# The kind of the address of the frame's cell an op names (__wl_D_K).
word kw-cell
    let a n in
        a 5 + c@ is_digit? not if a 5 + c@ 'i' == if K-INT else 0 end ret end
        a 5 + n 5 - kw-number
        let q m d in
            q 1 + m 1 - kw-number nip nip
            kw-fr @
            let k f in
                d for f if f kw-frame @ f! end end
                f 0 == if 0 ret end
                k f kw-frame 8 + @ >= if 0 ret end
                K-PTR KC-CELL bor f 32 shl bor k 48 shl bor
            end
        end
    end
end

#kw-number [*, addr | n] -> [*, addr', n' | value]
# The digits there as a number, and the text after them.
word kw-number
    0
    let a n v in
        while n 0 > if a c@ is_digit? else 0 end do
            v 10 * a c@ '0' - + v!
            a 1 + a! n 1 - n!
        end
        a n v
    end
end

#kw-target [* | pc] -> [* | target]
inline word kw-target 8 * kw-tgt @ + @ end

#kw-named [*, op, pc, d | nd] -> [* | live]
# A word's op.
word kw-named
    let o pc d nd in
        o 8 + @ o 16 + @
        let a n in
            a c@
            let c in
                c '`' == if d 0 kw! 1 ret end
                c '_' == if
                    n 5 > if a 5 "__wl_" s= else 0 end if d a n kw-cell kw! 1 ret end
                    a n "__with_leave" s= if kw-fr @ if kw-fr dup @ kw-frame @ ! end 1 ret end
                    n 13 > if a 13 "__with_enter_" s= else 0 end if
                        a 13 + n 13 - kw-number nip nip kw-enter 1 ret
                    end
                end
            end
            a n fx-entry
            let e in
                e 0 == if
                    kw-nin @ neg d nd kw-forget
                    a n fx-noret? not ret
                end
                e kf-of
                let sig in
                    sig 1 == if e d nd kw-unknown
                    elif sig 15 < if o sig d kw-known
                    elif sig 15 == if
                        # (`&W quot`: W's; `&W &BODY _quot_static`)
                        n 4 == if 1 else 2 end
                        let k in d k - kw@ KC-WORD band if else d k - K-PTR kw! end end
                    elif sig 16 == if
                        d 1 - kw@
                        let q in
                            q KC-WORD band if q 32 shr 128 * dict + kf-of else 1 end
                            let qs in
                                qs 100 < if kw-nin @ neg d nd kw-forget else o qs d 1 - nd kw-call end
                            end
                        end
                    elif a n d kw-float-op not if
                        o sig d nd kw-call
                    end
                end
                e 112 + @ 0x800000000 band 0 ==
            end
        end
    end
end

#kw-float-op [*, addr, n | d] -> [* | done]
# A float word of an operator's on two of one kind made over float: that
# kind (a flag for a comparison).
word kw-float-op
    let a n d in
        n 3 > n 2 < or if 0 ret end
        a c@ 'f' != if 0 ret end
        a 1 + c@ "+-*/<>=!" rot byte-in? not if 0 ret end
        d 2 - kw@ kc-one d 1 - kw@ kc-one
        let x y in
            x kc-id kd-form 4 == if x kc-id else y kc-id end
            let k in
                k kd-form 4 != if 0 ret end
                x k kc-fits? y k kc-fits? and k kc-root K-FLOAT == and not if 0 ret end
                d 2 - a 1 + c@ "+-*/" rot byte-in? if k else K-FLAG end kw!
                1
            end
        end
    end
end

#kw-returns [*, op | d] -> [*]
# A return at that depth: the outputs the definition's signature gives.
word kw-returns
    let o d in
        kw-e @ kf-of
        let s in
            s 100 < if ret end
            s @ s 8 + @
            let nin nout in
                nout nin - d != if ret end
                # (an output with an input's name is that input's kind)
                0
                let i in
                    while i nout < do
                        s nin i + kf-cell
                        let c in
                            c 8 + @ 0 >= if s c 8 + @ kf-cell @ else c @ end kc-id
                            dup if dup kd-cells else 1 end
                            let k w in
                                k 0 == if
                                elif w 1 == if
                                    d nout - i + kw@ k kc-fits? not if o 11 c d nout - i + kw@ 0 kw-warn end
                                elif d nout - i + k kw-tuple-fits? not if
                                    o 11 c d nout - i + kw@ d nout - i 1 + + kw@ kw-warn
                                end
                                i w + i!
                            end
                        end
                    end
                end
            end
        end
    end
end

#kw-named? [*, op, addr | n] -> [* | flag]
# Whether the op is that word.
word kw-named?
    let o a n in o @ 3 == if o 8 + @ o 16 + @ a n s= else 0 end end
end

#kw-tested [*, op | pc] -> [*, way | back]
# What an `if` asks of a value: way 1 whether it is 0 (`X 0 == if`,
# `X not if`), 2 whether it is below 0 (`X 0 < if`), negated when that is
# in the `else` (`X if`, `X 0 != if`, `X 0 >= if`), 0 for others; and how
# many ops back X's last one is.
word kw-tested
    let o pc in
        pc 1 < if 0 0 ret end
        o 48 - "not" kw-named? if 1 2 ret end
        pc 2 > if o 96 - @ 1 == o 88 - @ 0 == and else 0 end if
            o 48 - "==" kw-named? if 1
            elif o 48 - "!=" kw-named? if -1
            elif o 48 - "<" kw-named? o 48 - "<=" kw-named? or if 2
            elif o 48 - ">=" kw-named? o 48 - ">" kw-named? or if -2
            else 0 end
            3 ret
        end
        -1 1
    end
end

#kw-tested-at [*, op, pc, d | back] -> [* | addr]
# Where the kind of the value an `if` tested is kept, when the value is
# still on the stack, under the flag: a `dup`'s or `over`'s.  0 for others.
word kw-tested-at
    let o pc d back in
        back 0 == pc back < or if 0 ret end
        o back 48 * - o!
        o "dup" kw-named? if d 2 - kw-at ret end
        o "over" kw-named? if d 3 - kw-at ret end
        0
    end
end

#kw-tested-local [*, op, pc, back | way] -> [*]
# A local whose value an `if` tested is none of its kind in the branch
# (kw-lims): its frame's cell keeps the kind, one for the whole block.
word kw-tested-local
    let o pc back way in
        way 0 == pc back <= or kw-limn @ 15 > or if ret end
        o back 48 * - o!
        o "@" kw-named? not if ret end
        o 48 - o!
        o @ 3 == if o 16 + @ 5 > if o 8 + @ 5 "__wl_" s= else 0 end else 0 end not if ret end
        o 8 + @ o 16 + @ kw-cell
        dup KC-CELL band 0 == if drop ret end
        kw-slot
        pc kw-target
        let slot to in
            to 0 == if ret end
            pc 1 + to 1 -
            let from end_ in
                way 0 < if
                    # (the `else`: after the jump over it)
                    to 2 - 48 * kw-ops @ + @ 5 != if ret end
                    end_ from!
                    to 2 - kw-target 1 - end_!
                    way neg way!
                end
                end_ from <= if ret end
                kw-limn @ 32 * kw-lims +
                let e in
                    e slot ! e 8 + from ! e 16 + end_ ! e 24 + way !
                end
                kw-limn dup @ 1 + !
            end
        end
    end
end

#kw-local-kind [* | slot] -> [* | c]
# The kind of the local's value here: its cell's, or what a test left of it.
word kw-local-kind
    let slot in
        slot @ dup -1 == if drop 0 end
        kw-limn @ for i in
            i 32 * kw-lims +
            let e in
                e @ slot == e 8 + @ kw-pc @ <= and e 16 + @ kw-pc @ > and if e 24 + @ kw-none ret end
            end
        end
    end
end

#kw-lims-drop [* | slot] -> [*]
# A store into the local: it may be of its kind again.
word kw-lims-drop
    let slot in
        kw-limn @ for i in
            i 32 * kw-lims + dup @ slot == if 0 ! else drop end
        end
    end
end

#kw-none [*, c | way] -> [* | c']
# The kind of a cell of kind c where it is 0 (way 1) or below 0 (2): of an
# address, no address there; of a kind over int (a descriptor), an errno.
word kw-none
    let c way in
        c -1 == if c ret end
        c kc-id dup kd-form
        let k f in
            f 2 == f 5 == or if
                way 1 == if K-INT KC-LIT bor KC-ZERO bor else K-INT KC-NONE bor k 32 shl bor end ret
            end
            f 4 == way 2 == and if k kc-root K-INT == if KC-NONE k 32 shl bor ret end end
        end
        c
    end
end

#kw-op [*, op, pc, d | nd] -> [* | live]
# One op, the depth before and after it: whether the code goes on after it.
word kw-op
    let o pc d nd in
        kw-pc pc !
        while kw-limn @ if kw-limn @ 1 - 32 * kw-lims + 16 + @ pc <= else 0 end do kw-limn kw-limn @ 1 - ! end
        o @
        match
            [3] => o pc d nd kw-named
            [1] => d o 8 + @ kc-literal kw! 1
            [16] => d o 8 + @ if K-FLOAT KC-LIT bor else K-PTR end kw! 1
            [2] => d K-STR KC-LIT bor kw! d 1 + K-STR KC-LIT bor 1 16 shl bor kw! 1
            [12] =>
                o 8 + @ o 16 + @ fx-entry
                let e in d K-PTR e if KC-WORD bor e dict - 128 / 32 shl bor end kw! end
                1
            [4] =>
                o d 1 - kw@ kw-truth
                pc if o 48 - @ 1 == else 0 end
                if
                    o 40 - @ if 1 else pc pc kw-target kw-jump 0 end
                else
                    o pc kw-tested
                    let way back in
                        o pc back way kw-tested-local
                        o pc d back kw-tested-at
                        dup if dup @ else 0 end
                        let at was in
                            at way 0 < and if at was way neg kw-none ! end
                            pc kw-target dup if pc swap 1 - kw-jump else drop end
                            at way 0 < and if at was ! end
                            at way 0 > and if at was way kw-none ! end
                        end
                    end
                    1
                end
            [5] => pc kw-target dup if pc swap 1 - kw-jump else drop end 0
            [7] =>
                d 1 - kw@ kc-part-id K-FLOAT == if o 8 0 0 0 kw-warn end
                pc kw-target dup if pc swap kw-jump else drop end
                1
            [8] => pc kw-target dup if pc swap kw-jump else drop end 1
            [9] => o 8 + @ 1 != if o d kw-returns end 0
            [14] => nd 1 - K-PTR kw! 1
            [_] => 1
        end
    end
end

#kw-begin [*] -> [*]
# Before the definitions are gone through.
word kw-begin
    kd-init
    kf-tab nwords @ 8 * halloc dup nwords @ 8 * 0 fill-bytes !
    kw-wn 0 !
end

#kd-walk [*, entry, ops, n, sdep, seen, tgt, heads, end | low] -> [*]
# The kinds checked in a definition fx-follow-ops followed: its ops, their
# count, the depth at each, whether it is reached, where the branches go,
# the loops' heads, the depth at its end and the lowest it reaches.
word kd-walk
    neg kw-nin swap ! kw-end swap ! kw-lh swap ! kw-tgt swap ! kw-seen swap ! kw-sdep swap ! kw-n swap ! kw-ops swap ! kw-e swap !
    # (the words a struct makes: right as they are)
    kw-e @ sw-own? if ret end
    kw-e @ kf-of dup 100 >= if @ else drop 0 end kw-nin @ max kw-nin swap !
    kw-wn0 kw-wn @ !
    kw-n @
    let n in
        fx-sp @
        let p in
            kw-st p !
            kw-fwd p 512 + !
            kw-heads kw-fwd @ n 1 + 8 * + !
            kw-frs kw-heads @ n 1 + 8 * + !
            # (frame 0 is none)
            0 n for i in kw-ops @ i 48 * + let o in o @ 3 == if o 16 + @ 13 > if o 8 + @ 13 "__with_enter_" s= if 1 + end end end end end
            let frames in
                kw-top kw-frs @ frames 1 + 24 * + !
                kw-top @ src-scr >= if ret end
                p kw-top @ p - 0 fill-bytes
            end
        end
    end
    cp-any 0 !
    cp-n @ if cp-begin end
    kw-round 0 !
    begin
        kw-round kw-round @ 1 + !
        kw-again 0 ! kw-wn kw-wn0 @ !
        kw-ops-round
        kw-again @ 0 == if break end
        # (not settled: nothing is told)
        kw-round @ 8 == if kw-wn kw-wn0 @ ! break end
    again
end

#kw-ops-round [*] -> [*]
# The definition's ops gone through once.
word kw-ops-round
    kw-frn 0 ! kw-fr 0 ! kw-limn 0 !
    kw-st @ 512 0 fill-bytes
    kw-e @ kf-of
    let s in
        s 100 >= if s @ for i in i s @ - s i kf-cell @ kw! end end
    end
    kw-ops @ lg-buf - kw-note-from
    1
    let nt live in
        kw-n @ 1 + for pc in
            kw-ops @ pc 48 * +
            let o in
                while nt kd-ntn @ < if nt 48 * kd-nt @ + @ o lg-buf - <= else 0 end do
                    nt 48 * kd-nt @ +
                    # (one at its end is before the next one's first op too)
                    let t in live t 8 + @ 4 / kw-e @ == and if t o pc kw-depth-at kw-note end end
                    nt 1 + nt!
                end
                cp-any @ live and if pc pc kw-depth-at cp-check end
                pc kw-n @ == if 1 else pc kw-seen @ + c@ end if
                    pc kw-depth-at
                    let d in
                        kw-fwd @ pc 8 * + @
                        let r in
                            r if r @ kw-round @ == else 0 end if
                                live if r d kw-meet drop end
                                r d kw-load
                                1 live!
                            elif live not if
                                # (reached only from further on)
                                kw-st @ 512 0 fill-bytes kw-fr 0 !
                                pc kw-n @ < live!
                            end
                        end
                        pc kw-n @ == if
                            live if 0 d kw-returns end
                        else
                            pc kw-lh @ + c@ if pc kw-head end
                            o pc d pc 1 + kw-depth-at kw-op live!
                        end
                    end
                else
                    0 live!
                    # (a frame no path enters has its number too)
                    o @ 3 == if o 16 + @ 13 > if o 8 + @ 13 "__with_enter_" s= if kw-frn kw-frn @ 1 + ! end end end
                end
            end
        end
    end
end

#kw-note-from [* | place] -> [* | i]
# The first note at or after that place in the log.
word kw-note-from
    0 kd-ntn @
    let at lo hi in
        while lo hi < do
            lo hi + 2 /
            let mid in mid 48 * kd-nt @ + @ at < if mid 1 + lo! else mid hi! end end
        end
        lo
    end
end

# ---- The warnings told

#kw-tb-kind [* | c] -> [*]
# "an int", "a Point": the cell's kind appended to ct-tb.
word kw-tb-kind kc-part-id kw-tb-id end

#kw-tb-id [* | id] -> [*]
word kw-tb-id
    kd-name
    let a n in
        a c@ dup 'a' == over 'e' == or over 'i' == or over 'o' == or over 'u' == or
        over 'A' == or over 'E' == or over 'I' == or over 'O' == or swap 'U' == or
        if "an " else "a " end tb-append a n tb-append
    end
end

#kw-tb-item [* | cell] -> [*]
# The item of the signature's cell, as the comment writes it.
word kw-tb-item
    let c in
        c 16 + @ c 24 + @ tb-append
        c @ kc-id 0 != c 8 + @ -2 != and if c kf-name nip c 24 + @ == if ':' tb-byte c @ kc-id kd-name tb-append end end
    end
end

#kw-tb-op [* | op] -> [*]
# The op's word, in quotes.
word kw-tb-op '\'' tb-byte dup 8 + @ swap 16 + @ tb-append '\'' tb-byte end

#kw-tb-pair [*, a | b] -> [*]
# "(int ptr)", or "a Span" for the two cells of one.
word kw-tb-pair
    let a b in
        a kc-id b kc-id == if a kc-id kd-form 6 == else 0 end if
            a 0xffffff band a kc-id == b 0xffffff band a kc-id 0x10000 bor == and
        else 0 end if
            "a " tb-append a kc-id kd-name tb-append
        else
            '(' tb-byte a kc-part-id kd-name tb-append ' ' tb-byte b kc-part-id kd-name tb-append ')' tb-byte
        end
    end
end

#kw-tb-got [*, cell, a | b] -> [*]
# What came where the signature's cell is asked: one kind, or a pair for a
# tuple of two; with how to say it is one.
word kw-tb-got
    let c a b in
        c @ kc-id
        let k in
            k kd-form 6 == if
                ' ' tb-byte k kd-tb-parts ", but gets " tb-append a b kw-tb-pair
            else
                ", but gets " tb-append a kw-tb-kind
                k kd-form 4 == if "; write `as " tb-append k kd-name tb-append "` if it is one" tb-append end
            end
        end
    end
end

#kw-tb-message [* | warning] -> [*]
word kw-tb-message
    let w in
        w 8 + @ w 24 + @ w 32 + @ w 40 + @
        let o x y z in
            w 16 + @
            match
                [0] =>
                    "the effect of '" tb-append w @ @ w @ 8 + @ fx-source-name tb-append
                    "' names the kind '" tb-append x y tb-append "', which is not defined" tb-append
                    x y kd-tb-near
                [1] => o kw-tb-op " takes " tb-append x kw-tb-item x y z kw-tb-got
                [2] =>
                    '\'' tb-byte x y tb-append "' is " tb-append z 0xffff band kw-tb-id
                    "; " tb-append z 16 shr kw-tb-id " is stored in it" tb-append
                [3] => o kw-tb-op " has two addresses" tb-append
                [4] => o kw-tb-op " has a float and an int: convert the int with int>float" tb-append
                [5] =>
                    o kw-tb-op " works on integers, and one side is a float" tb-append
                [6] =>
                    o 8 + @ o 16 + @ ft-name
                    let fa fn in
                        o kw-tb-op
                        fa fn find-name if
                            " on two floats was compiled as the integer '" tb-append o 8 + @ o 16 + @ tb-append
                            "': the operator is read before both sides are known to be floats; use " tb-append
                            fa fn tb-append ", or give them the kind float before it" tb-append
                        else
                            " on two floats needs " tb-append fa fn tb-append ": import float.sl" tb-append
                        end
                    end
                [7] => o kw-tb-op " has " tb-append x kw-tb-kind " and " tb-append y kw-tb-kind
                [8] => "a float is tested: compare it with f== or the like" tb-append
                [9] => o kw-tb-op " takes an address, but gets " tb-append x kw-tb-kind
                [10] => o kw-tb-op " takes a number, but gets " tb-append x kw-tb-kind
                [12] => w cp-tb-message
                [13] => w cp-tb-message
                [14] => w cp-tb-message
                [15] => w cp-tb-message
                [_] =>
                    '\'' tb-byte w @ @ w @ 8 + @ fx-source-name tb-append "' leaves " tb-append
                    x @ kc-id kd-form 6 == if y z kw-tb-pair else y kw-tb-kind end
                    " for its output " tb-append x kw-tb-item
            end
        end
    end
end

#kw-place [* | warning] -> [*, file, line, column | length]
# Where the warning is: its op, a name in the text, or the definition.
word kw-place
    let w in
        w 8 + @
        let o in
            o if
                o 40 + @ o 24 + @ o 32 + @ o @ 3 == if o 16 + @ else 1 end ret
            end
            w kw-checkpoint? w 16 + @ 13 != and if w cp-msg-place ret end
            w 16 + @ dup 0 == over 13 == or if
                drop w 24 + @ w 32 + @
            else 2 == if
                w 24 + @ w 32 + @
            else
                w @ lw-rec
                let r in r 8 + @ r 32 + @ r lw-col 4 ret end
            end end
            let a n in
                a addr-place
                let f at in f f at file-line-of at col-of n end
            end
        end
    end
end

#kw-float-error [*, warning, addr | n] -> [*]
# Two floats and an integer operator: an error, as it adds their bits.
word kw-float-error
    let w a n in
        w kw-place
        let f l c len in
            "error"
            w 8 + @ dup 8 + @ swap 16 + @ ft-name find-name if "kind-float-late" else "kind-float-word" end
            a n f file-abs-path str-text l c len dg-render
        end
        dg-errs dg-errs @ 1 + !
    end
end

#kw-checkpoint? [* | warning] -> [* | flag]
# About a checkpoint, not a kind.
word kw-checkpoint? 16 + @ dup 12 >= swap 15 <= and end

#kw-report [*] -> [*]
# The warnings, in the order of the definitions.
word kw-report
    cp-unseen
    kw-wn @ 0 == if ret end
    opt-werror @
    let was in
        mu-err @ if opt-werror 1 ! end
        # (each definition's are together: the entries in ascending order)
        -1
        let last in
            begin
                0
                let next in
                    kw-wn @ for i in
                        i 48 * kw-w @ + @
                        let e in e last > next 0 == e next < or and if e next! end end
                    end
                    next 0 == if break end
                    kw-wn @ for i in
                        i 48 * kw-w @ +
                        let w in
                            w @ next == w kw-checkpoint? kd-off @ 0 == or and if
                                ct-tb-n @
                                let s in
                                    w kw-tb-message
                                    w 16 + @ 6 == if
                                        w s tb-take str-text kw-float-error
                                    else
                                        w kw-checkpoint? if "stack-checkpoint" else "kinds" end s tb-take str-text w kw-place lint-report
                                    end
                                end
                            end
                        end
                    end
                    next last!
                end
            again
        end
        opt-werror was !
    end
end

# ---- Checkpoints

# The `#: [*, a | b]` comments of the texts read: 40 bytes each, ascending in
# a file (the address of the '#', its file, the definition it is in, the op
# it stands before (from 1; 0: not known), whether the walk came by).
global cp-tab
global cp-n
global cp-c
global cp-any           # the definition being walked has some

#cp-at [* | i] -> [* | rec]
inline word cp-at 40 * cp-tab @ + end

#cp-note [* | addr] -> [*]
# A checkpoint at addr of the file read, unless it was read before (a look
# ahead reads a text twice).
word cp-note
    let at in
        file @ 0 == if ret end
        at file @ 40 + @ < at file @ 32 + @ >= or if ret end
        cp-n @ let i in
            while i 0 > do
                i 1 - i!
                i cp-at 8 + @ file @ == if i cp-at @ at >= if ret end break end
            end
        end
        cp-n @ cp-c @ == if
            cp-c @ 2 * 64 max
            let cap in
                cap 40 * halloc
                let t in
                    cp-n @ if t cp-tab @ cp-n @ 40 * memmove end
                    cp-tab t !
                end
                cp-c cap !
            end
        end
        cp-n @ cp-at
        let r in r at ! r 8 + file @ ! r 16 + 0 ! r 24 + 0 ! r 32 + 0 ! end
        cp-n cp-n @ 1 + !
    end
end

#cp-own [* | entry] -> [*]
# The definition's end was read: the checkpoints in it are its.
word cp-own
    let e in
        e lw-rec dup 56 + @ swap 8 + @
        let from f in
            from 0 == if ret end
            cp-n @ for i in
                i cp-at
                let r in
                    r 8 + @ f == r @ from > and r @ cur @ < and r 16 + @ 0 == and if r 16 + e ! end
                end
            end
        end
    end
end

#cp-place [* | rec] -> [*, file, line | column]
word cp-place dup 8 + @ swap @ over over file-line-of swap col-of end

#cp-begin [*] -> [*]
# The op each checkpoint of the definition walked stands before: the first
# one whose place in its file is after it, or its end.
word cp-begin
    cp-any 0 !
    cp-n @ for i in
        i cp-at
        let r in
            r 16 + @ kw-e @ == if
                cp-any 1 !
                r cp-place
                let f l c in
                    0
                    let pc in
                        while pc kw-n @ < do
                            kw-ops @ pc 48 * +
                            let o in
                                o 40 + @ f == if
                                    o 24 + @ l > o 24 + @ l == o 32 + @ c > and or if break end
                                end
                            end
                            pc 1 + pc!
                        end
                        r 24 + pc 1 + !
                    end
                end
            end
        end
    end
end

#cp-inputs [*] -> [* | n]
# The cells below its start that are the walked definition's own: its effect
# comment's inputs, or those it reads.
word cp-inputs
    kw-e @ fx-read
    fx-ok @ if fx-in @ 0 >= else 0 end if fx-in @ else kw-nin @ end
end

#cp-text [* | rec] -> [*, addr | n]
# What is between its brackets (n -1: no '[' after "#:", a plain comment;
# -2: no ']').
word cp-text
    @ 2 +
    let a in
        while a c@ dup ' ' == swap '\t' == or do a 1 + a! end
        a c@ '[' != if 0 -1 ret end
        a 1 + a!
        a
        let p in
            begin
                p c@
                match
                    [']'] => a p a - ret
                    [0] => 0 -2 ret
                    ['\n'] => 0 -2 ret
                    [_] => p 1 + p!
                end
            again
        end
    end
end

#cp-check [*, pc | d] -> [*]
# The checkpoints before that op, the depth being d there.
word cp-check
    let pc d in
        cp-n @ for i in
            i cp-at
            let r in
                r 16 + @ kw-e @ == r 24 + @ pc 1 + == and if
                    r 32 + 1 !
                    r cp-text
                    let a n in
                        n 0 >= if r a n d cp-compare elif n -2 == if r 14 0 0 cp-warn end
                    end
                end
            end
        end
    end
end

#cp-warn [*, rec, what, x | y] -> [*]
word cp-warn let r what x y in 0 what r x y kw-warn end end

#cp-rest [*, addr | n] -> [* | from]
# Where the items after a `...` start (0: there is none).
word cp-rest
    let a n in
        0
        let i in
            while i 3 + n <= do
                a i + 3 "..." s= if
                    i 3 + i!
                    while i n < if a i + c@ dup ',' == swap '|' == or not else 0 end do i 1 + i! end
                    i 1 + n min ret
                end
                i 1 + i!
            end
        end
        0
    end
end

#cp-compare [*, rec, addr, n | d] -> [*]
# The stack at depth d against the items (after a `...`, only the cells on
# top of it), whose kinds the cells not known take.
word cp-compare
    let r a n d in
        a n cp-rest cp-inputs d + 0 max
        let from have in
            a from + a! n from - n!
            a n fx-count
            let want in
                from if have want < else have want != end if
                    r 12 have want 16 shl bor d have cp-stack cp-warn ret
                end
                kw-top @ want 32 * + src-scr >= if ret end
                kw-top @ a n kw-e @ 0 kf-side
                want for i in kw-top @ i 32 * + d want - i + cp-cell end
            end
        end
    end
end

#cp-cell [*, cell | at] -> [*]
# One item of a checkpoint and the cell at that depth.
word cp-cell
    let c at in
        c @ at kw@ kc-one
        let k got in
            k kc-id 0 == if ret end
            got kc-id 0 == if at k kw! ret end
            k 0xffffff band at kw@ 0xffffff band == if ret end
            got k kc-part-id kc-fits? if ret end
            0 13 c kf-name k kc-part-id got kc-part-id 16 shl bor kw-warn
        end
    end
end

#cp-stack [*, d | have] -> [* | string]
# The definition's own cells at that depth as `[*, ptr, ? | int]`.
word cp-stack
    ct-tb-n @
    let d have s in
        "[*" tb-append
        have 12 > if ", ..." tb-append end
        have 12 - 0 max
        let i in
            while i have < do
                i 1 + have == if " | " else ", " end tb-append
                d have - i + kw@ kc-part-id
                let k in k if k kd-name tb-append else '?' tb-byte end end
                i 1 + i!
            end
        end
        ']' tb-byte
        s tb-take
    end
end

#cp-unseen [*] -> [*]
# A warning for each checkpoint of a definition the walk did not come by:
# the stack's depth is not known there.
word cp-unseen
    cp-n @ for i in
        i cp-at
        let r in
            r 24 + @ 0 == r 16 + @ 0 != and if
                r 16 + @ dup @ over 8 + @ find-name ==
                r cp-text nip -1 != and if kw-e r 16 + @ ! r 15 0 0 cp-warn end
            end
        end
    end
end

#cp-tb-message [* | warning] -> [*]
word cp-tb-message
    let w in
        w 24 + @ w 32 + @ w 40 + @
        let x y z in
            w 16 + @
            match
                [12] =>
                    "the stack has " tb-append y 0xffff band cp-tb-cells
                    " here, not " tb-append y 16 shr tb-dec ": " tb-append z str-text tb-append
                [13] =>
                    '\'' tb-byte x y tb-append "' is " tb-append z 16 shr kw-tb-id
                    " here, not " tb-append z 0xffff band kw-tb-id
                [14] => "the checkpoint has no closing ']' on its line" tb-append
                [_] => "the checkpoint cannot be checked: the stack's depth is not known here" tb-append
            end
        end
    end
end

#cp-tb-cells [* | n] -> [*]
word cp-tb-cells dup tb-dec 1 == if " cell" else " cells" end tb-append end

#cp-msg-place [* | warning] -> [*, file, line, column | length]
word cp-msg-place
    24 + @
    let r in
        r cp-place r cp-text
        let a n in n 0 >= if a n + 1 + r @ - else 2 end end
    end
end

# ---- Floats at the token
#
# `+` and the like of two floats is the float word (f+): chosen where the
# operator is read, from the ops logged of its definition so far.  They are
# gone through only when there is an operator in a definition with a float in
# it: a literal, a kind given by `let` or `as`, a word that leaves one, or an
# input.  What is read again without a log (an inline word where it is
# called, a word for compile-time use) takes the choice made at the token.

global ft-ev            # the definition read: 0 not looked at, 1 has no float, 2 has one
global ft-pos           # where in the log the ops not gone through start
global ft-nt            # and the first of kd-nt's notes not seen
global ft-made          # the state below is this definition's
global ft-live          # the code goes on here
global ft-st            # what each cell is: 0 not known, 1 a float, else a frame's cell's
global ft-sp            # address (FT-CELL, the frame from bit 16, the cell); 1024 of them, and
                        # how many
global ft-frs           # the frames entered: the one around it, its cells' count and address (24
global ft-frn           # bytes; from 1 on)
global ft-frc
global ft-fr            # the innermost one
global ft-pnd           # the ways to a label not placed: the op, the frame, the 32 cells on top
global ft-pndn
global ft-pndc
global ft-tab           # by entry: what tells its definition and its signature (0: not made, 1: none)
global ft-tabc
global ft-set           # the tokens a float word was chosen at (keys, hashed)
global ft-setn
global ft-setc
global ft-exp           # the macros' expansions: start, end, the token expanded
global ft-expn
global ft-expc

inline word FT-CELL 0x4000000000000000 end
inline word FT-WAY 272 end

#ft-grow [*, table, count, cap, size | first] -> [*]
# Room for one more in the table of items of that size (its three globals'
# addresses).
word ft-grow
    let t n c size first in
        n @ c @ < if ret end
        c @ 2 * first max
        let cap in
            cap size * halloc
            let m in
                n @ if m t @ n @ size * memmove t @ hfree end
                t m !
            end
            c cap !
        end
    end
end

#ft-begin [*] -> [*]
# A definition's ops start here.
word ft-begin ft-ev 0 ! ft-made 0 ! ft-pos lg-n @ ! ft-nt kd-ntn @ ! end

#ft-float? [* | kind] -> [* | flag]
# A kind of floats (float, or one made over it).
word ft-float? dup 0 <= if drop 0 ret end kc-root K-FLOAT == end

#ft-sig [* | entry] -> [* | sig]
# The word's inputs and outputs with their kinds, as far as they are known
# where it is called (1: not known).
word ft-sig
    let e in
        e dict - 128 /
        let i in
            i ft-tabc @ >= if
                i 1024 + ft-tabc @ 2 * max
                let cap in
                    cap 16 * halloc
                    let m in
                        m cap 16 * 0 fill-bytes
                        ft-tabc @ if m ft-tab @ ft-tabc @ 16 * memmove ft-tab @ hfree end
                        ft-tab m !
                    end
                    ft-tabc cap !
                end
            end
            ft-tab @ i 16 * +
            let r in
                # (an eval's entries and names give their places to the next)
                r @ e @ e 40 + @ 31 * + == if r 8 + @ dup if ret end drop end
                r e @ e 40 + @ 31 * + !
                kf-quiet 1 !
                e effect-of if 1 else e kf-build dup 0 == if drop e kf-field end end
                kf-quiet 0 !
                dup r 8 + swap !
            end
        end
    end
end

#ft-look [* | entry] -> [*]
# Whether the word leaves a float, found at its first call (flags
# 0x800000000000: looked at, 0x400000000000: it does).
word ft-look
    let e in
        e 112 + dup @ 0x800000000000 bor !
        e 32 + @ dup 1 == over 4 >= or swap 7 != and if ret end
        # (most words' effects name no kind)
        e 32 + @ 7 == if fx-ok 0 ! else e fx-read end
        fx-ok @ fx-outa @ 0 != and if fx-outa @ fx-outn @ ':' index_of_byte 0 < if ret end end
        e ft-sig
        let s in
            s 1 == if ret end
            s 8 + @ for i in
                s s @ 0xffffffff band i + kf-cell @ kc-id ft-float? if e 112 + dup @ 0x400000000000 bor ! ret end
            end
        end
    end
end

#ft-called [* | entry] -> [*]
# A word called in the definition read.
word ft-called
    dup 112 + @ dup 0x800000000000 band 0 == if drop dup ft-look dup 112 + @ end
    0x400000000000 band if ft-ev 2 ! end
    drop
end

#ft-own [*] -> [*]
# An operator in a definition with no float so far: whether an input is one.
word ft-own
    ft-ev 1 !
    kd-own @ dup 0 == if drop ret end
    # (most words' effects name no kind)
    dup fx-read
    fx-ok @ fx-ina @ 0 != and if fx-ina @ fx-inn @ ':' index_of_byte 0 < if drop ret end end
    ft-sig
    let s in
        s 1 == if ret end
        s @ for i in s i kf-cell @ kc-id ft-float? if ft-ev 2 ! ret end end
    end
end

# ---- The cells

#ft-push [* | c] -> [*]
word ft-push
    ft-sp @ 1024 >= if
        # (the lower half goes)
        ft-st @ dup 4096 + 4096 memmove ft-sp 512 !
    end
    ft-st @ ft-sp @ 8 * + swap !
    ft-sp ft-sp @ 1 + !
end

#ft-pop [*] -> [* | c]
word ft-pop
    ft-sp @ 0 == if 0 ret end
    ft-sp ft-sp @ 1 - !
    ft-st @ ft-sp @ 8 * + @
end

#ft-top [* | i] -> [* | c]
# The cell i below the top one.
word ft-top ft-sp @ 1 - swap - dup 0 < if drop 0 else 8 * ft-st @ + @ end end

#ft-start [*] -> [*]
# The state at the definition's start: its inputs.
word ft-start
    ft-made 1 ! ft-live 1 ! ft-frn 0 ! ft-fr 0 ! ft-pndn 0 ! ft-sp 0 !
    ft-st @ 0 == if ft-st 8192 halloc ! end
    kd-own @ dup if ft-sig else drop 1 end
    let s in
        s 1 == if ret end
        s @ for i in s i kf-cell @ kc-id ft-float? ft-push end
    end
end

#ft-frame [* | number] -> [* | addr]
inline word ft-frame 24 * ft-frs @ + end

#ft-enter [* | cells] -> [*]
word ft-enter
    ft-frs ft-frn ft-frc 24 16 ft-grow
    # (0 is none: one more place)
    ft-frn @ 1 + ft-frc @ >= if ft-frn ft-frn @ 1 + ! ft-frs ft-frn ft-frc 24 16 ft-grow ft-frn ft-frn @ 1 - ! end
    ft-frn ft-frn @ 1 + !
    ft-frn @ ft-frame
    let n f in
        f ft-fr @ ! f 8 + n ! f 16 + n 1 max 8 * halloc !
        n for i in f 16 + @ i 8 * + -1 ! end
        ft-fr ft-frn @ !
    end
end

#ft-slot [* | c] -> [* | addr]
# Where it is kept what a frame's cell holds: -1 nothing yet, 1 a float, 0
# another; 2 and 3 the same by the kind its name was given.
word ft-slot dup 16 shr 0xffffffff band ft-frame 16 + @ swap 0xffff band 8 * + end

#ft-cell [*, addr | n] -> [* | c]
# The address of the frame's cell an op names (__wl_D_K).
word ft-cell
    let a n in
        a 5 + c@ is_digit? not if 0 ret end
        a 5 + n 5 - kw-number
        let q m d in
            q 1 + m 1 - kw-number nip nip
            ft-fr @
            let k f in
                d for f if f ft-frame @ f! end end
                f 0 == if 0 ret end
                k f ft-frame 8 + @ >= if 0 ret end
                FT-CELL f 16 shl bor k bor
            end
        end
    end
end

# ---- The ways

#ft-way [* | op] -> [*]
# A way from the op to a label further on.
word ft-way
    ft-pnd ft-pndn ft-pndc FT-WAY 32 ft-grow
    ft-pndn @ FT-WAY * ft-pnd @ +
    let o r in
        r o ! r 8 + ft-fr @ !
        32 for i in r 16 + i 8 * + i ft-top ! end
    end
    ft-pndn ft-pndn @ 1 + !
end

#ft-meet [*, op | kind] -> [*]
# The label op placed: what is the same on all ways to it (those of a kind,
# 0: a jump's or a branch's).
word ft-meet
    let o kind in
        0
        let i in
            while i ft-pndn @ < do
                i FT-WAY * ft-pnd @ +
                let r in
                    r @
                    let w in
                        w o ft-same-label?
                        kind if w @ kind == else w @ dup 4 == swap 5 == or end and
                    end
                    if
                        r ft-join
                        ft-pndn ft-pndn @ 1 - !
                        i ft-pndn @ < if r ft-pndn @ FT-WAY * ft-pnd @ + FT-WAY memmove end
                    else
                        i 1 + i!
                    end
                end
            end
        end
    end
end

#ft-same-label? [*, op | op] -> [* | flag]
# Two ops of one label: its number, or its name.
word ft-same-label?
    let o w in
        o 16 + @ w 16 + @ != if 0 ret end
        o 8 + @ w 8 + @ == if 1 ret end
        o 16 + @ if o 8 + @ w 8 + @ o 16 + @ memeq else 0 end
    end
end

#ft-join [* | way] -> [*]
word ft-join
    let r in
        ft-live @ not if
            ft-live 1 ! ft-sp 0 ! ft-fr r 8 + @ !
            32 for i in r 16 + 31 i - 8 * + @ ft-push end
            ret
        end
        # (the cells further down are known no more)
        ft-sp @ 32 - 0 max for i in ft-st @ i 8 * + 0 ! end
        ft-sp @ 32 min for i in
            ft-st @ ft-sp @ 1 - i - 8 * +
            let c in c @ r 16 + i 8 * + @ != if c 0 ! end end
        end
    end
end

#ft-join-under [*, way | cells] -> [*]
# The way joined without its cells on top.
word ft-join-under
    let r cells in
        32 cells - for i in r 16 + i 8 * + dup cells 8 * + @ ! end
        cells for i in r 16 + 31 i - 8 * + 0 ! end
        r ft-join
    end
end

# ---- The ops

#ft-forget [*] -> [*]
# Nothing is known of the stack.
word ft-forget ft-sp 0 ! end

#ft-note [* | note] -> [*]
# A let name's kind or an `as`.
word ft-note
    let t in
        t 16 + @
        let k in
            t 8 + @ 3 band 2 == if
                k kd-cells
                let w in
                    w for ft-pop drop end
                    w for i in w 1 == if k else k kd-parts i 8 * + @ end ft-float? ft-push end
                end
                ret
            end
            ft-fr @ 0 == if ret end
            k kd-cells for i in
                t 24 + @ i +
                let c in
                    c ft-fr @ ft-frame 8 + @ < if
                        ft-fr @ ft-frame 16 + @ c 8 * +
                        k kd-cells 1 == if k else k kd-parts i 8 * + @ end ft-float? 2 bor !
                    end
                end
            end
        end
    end
end

sized_global ft-field 144

#ft-struct [*] -> [*]
# The struct's word sw-read read is called in the definition read.
word ft-struct
    lg-mute @ ft-ev @ 2 == or if ret end
    sw-op @ dup SW-GET == swap SW-ELEM-GET == or if sw-f @ sf-kind ft-float? if ft-ev 2 ! end end
end

#ft-word [* | op] -> [*]
# A word's op.
word ft-word
    let o in
        o 8 + @ o 16 + @
        let a n in
            n 5 > if a 5 "__wl_" s= else 0 end if a n ft-cell ft-push ret end
            n 1 == if
                a c@ '@' == if
                    ft-pop
                    let c in c FT-CELL band if c ft-slot @ dup 0 > swap 1 band and else 0 end ft-push end
                    ret
                end
                a c@ '!' == if ft-store ret end
            end
            a c@ '_' == if
                a n "__with_leave" s= if ft-fr @ if ft-fr dup @ ft-frame @ ! end ret end
                n 13 > if a 13 "__with_enter_" s= else 0 end if
                    a 13 + n 13 - kw-number nip nip ft-enter ret
                end
            end
            a c@ '`' == if 0 ft-push ret end
            a n fx-entry
            let e in
                e 0 == if
                    # (a struct's word, not made yet)
                    a n sw-read dup if
                        dup SW-SIZE >= swap SW-COUNT <= and if 0 ft-push else ft-field kf-field-sig ft-field ft-call end ret
                    end
                    drop
                    ft-forget
                    a n fx-noret? if ft-live 0 ! end
                    ret
                end
                e 112 + @ 0x800000000 band if ft-live 0 ! ret end
                e ft-sig dup 1 == if drop ft-forget else ft-call end
            end
        end
    end
end

#ft-store [*] -> [*]
# `!`: a frame's cell is what is stored in it first.
word ft-store
    ft-pop ft-pop
    let v c in
        c FT-CELL band if
            c ft-slot
            let s in s @ -1 == if s v 1 == ! end end
        end
    end
end

#ft-call [* | sig] -> [*]
# A word's inputs taken and its outputs left: a float by its kind, or the
# input of the same name.
word ft-call
    let s in
        s @ 32 shr if
            ft-forget
            s 8 + @ if s s @ 0xffffffff band kf-cell @ kc-id ft-float? ft-push end
            ret
        end
        s @ s 8 + @
        let nin nout in
            ft-sp @ nout + 1024 > if ft-forget end
            ft-sp @
            let was in
                nout for i in
                    s nin i + kf-cell
                    let c in
                        ft-st @ was i + 8 * +
                        c 8 + @ 0 < if c @ kc-id ft-float?
                        elif s c 8 + @ kf-cell @ kc-id ft-float? if 1
                        else nin 1 - c 8 + @ - ft-top end
                        !
                    end
                end
                was nin - 0 max
                let to in
                    ft-st @ to 8 * + ft-st @ was 8 * + nout 8 * memmove
                    ft-sp to nout + !
                end
            end
        end
    end
end

#ft-op [* | op] -> [*]
# One op of the log.
word ft-op
    let o in
        o @ 6 == if
            o ft-clause if ret end
            o 0 ft-meet
            # (a label of the program's own: any way may come to it)
            o 16 + @ if o 8 + @ 2 "L_" s= not if ft-forget ft-live 1 ! end end
            ret
        end
        o @ 8 == if o 7 ft-meet ret end
        ft-live @ not if ret end
        o @
        match
            [3] => o ft-word
            [1] => 0 ft-push
            [16] => o 8 + @ 1 == ft-push
            [2] => 0 ft-push 0 ft-push
            [12] => 0 ft-push
            [4] => ft-pop drop o ft-way
            [5] => o ft-way ft-live 0 !
            [7] => ft-pop drop o ft-way
            [9] => o 8 + @ 1 == if ft-forget else ft-live 0 ! end
            [10] => o ft-way
            [11] =>
            [13] => o ft-way
            [14] => o ft-list
            [15] =>
            [_] => ft-forget
        end
    end
end

#ft-list [* | op] -> [*]
# A list's end: the stack is that of its start, and the list.
word ft-list
    drop
    13 ft-last
    let i in
        i 0 < if ft-forget ret end
        ft-live 0 ! i FT-WAY * ft-pnd @ + ft-join 0 ft-push
        ft-pndn i !
    end
end

#ft-last [* | kind] -> [* | i]
# The last way an op of that kind left (-1: none).
word ft-last
    ft-pndn @
    let k i in
        while i 0 > do
            i 1 - i!
            i FT-WAY * ft-pnd @ + @ @ k == if i ret end
        end
        -1
    end
end

#ft-clause [* | op] -> [* | done]
# A label of a match: a clause's start (the stack at the match, the value
# taken), or its end, which is left to ft-meet.  The op before is the
# match's own, or the jump at a clause's end.
word ft-clause
    let o in
        o 48 - @ dup 10 == swap 5 == if o 96 - @ 11 == else 0 end or not if 0 ret end
        10 ft-last
        let i in
            i 0 < if 0 ret end
            i FT-WAY * ft-pnd @ +
            let r in
                r @ 8 + @ @ r @ 16 + @
                let cells nodef in
                    o 48 - @ 5 == if o 40 - @ o 8 + @ == else 0 end
                    let ends in
                        ends if
                            # (no clause may match without a default)
                            nodef if r cells ft-join-under end
                        else
                            ft-live 0 ! r ft-join cells for ft-pop drop end
                            1 ret
                        end
                    end
                end
            end
            ft-pndn @ 1 - i - 0 max
            let m in
                i FT-WAY * ft-pnd @ + dup FT-WAY + m FT-WAY * memmove
                ft-pndn ft-pndn @ 1 - !
            end
        end
        0
    end
end

#ft-follow [*] -> [*]
# The ops not gone through yet, up to here.
word ft-follow
    ft-made @ not if ft-start end
    lg-n @
    let last in
        begin
            while ft-nt @ kd-ntn @ < if ft-nt @ 48 * kd-nt @ + @ ft-pos @ <= else 0 end do
                ft-live @ if ft-nt @ 48 * kd-nt @ + ft-note end
                ft-nt ft-nt @ 1 + !
            end
            ft-pos @ last >= if break end
            lg-buf ft-pos @ + ft-op
            ft-pos ft-pos @ 48 + !
        again
    end
end

# ---- The choice

#ft-name [*, addr | n] -> [*, addr' | n']
# The float word of an operator ("" for another word).
word ft-name
    match
        ["+"] => "f+" ["-"] => "f-" ["*"] => "f*" ["/"] => "f/"
        ["=="] => "f==" ["!="] => "f!=" ["<"] => "f<" [">"] => "f>" ["<="] => "f<=" [">="] => "f>="
        [_] => "" 
    end
end

#ft-expanded [*, start, end | tok] -> [*]
# A macro's text, given for the token.
word ft-expanded
    ft-exp ft-expn ft-expc 24 256 ft-grow
    ft-expn @ 24 * ft-exp @ +
    let s e t r in r s ! r 8 + e ! r 16 + t ! end
    ft-expn ft-expn @ 1 + !
end

#ft-key [* | addr] -> [* | key]
# A token's key, the same each time its text is read (0: it has none): its
# place in a file, or in the text of a macro whose token has a key.
word ft-key
    let a in
        a addr-file if a ret end
        ft-expn @
        let i in
            while i 0 > do
                i 1 - i!
                ft-exp @ i 24 * +
                let r in
                    r @ a <= r 8 + @ a > and if
                        r 16 + @ ft-key
                        dup if 0x100000001b3 * a r @ - 1 + + 0x7fffffffffffffff band end
                        ret
                    end
                end
            end
        end
        0
    end
end
wrapping

#ft-find [* | key] -> [* | slot]
# The key's slot, or the empty one where it goes.
word ft-find
    dup 0x9E3779B97F4A7C15 * 32 shr
    let k h in
        begin
            h ft-setc @ 1 - band h!
            ft-set @ h 8 * + dup @ dup 0 == swap k == or if ret end drop
            h 1 + h!
        again
    end
end

#ft-add [* | key] -> [*]
word ft-add
    ft-setn @ 2 * ft-setc @ >= if
        ft-set @ ft-setc @
        let old c in
            ft-setc c 2 * 256 max !
            ft-set ft-setc @ 8 * halloc dup ft-setc @ 8 * 0 fill-bytes !
            c for i in old i 8 * + @ let k in k 1 > if k ft-find k ! end end end
            c if old hfree end
        end
    end
    let k in
        k ft-find
        let s in s @ 0 == if s k ! ft-setn ft-setn @ 1 + ! end end
    end
end

#ft-pick [* | logged] -> [* | entry]
# The float word the operator read stands for (0: the operator itself is
# meant, or another word was read), chosen from the ops logged, or as it was
# the first time.
word ft-pick
    tok-len @ 2 > if drop 0 ret end
    tok @ c@
    let c in
        # (! * + - / < = >)
        c 63 > if drop 0 ret end
        0x7000ac0200000000 c shr 1 band 0 == if drop 0 ret end
    end
    let logged in
        logged if ft-ev @ 0 == if ft-own end end
        ft-setn @ 0 == if logged if ft-ev @ 1 == else 1 end if 0 ret end end
        tok @ tok-len @ ft-name
        let a n in
            n 0 == if 0 ret end
            # (the stdlib's operator and the stdlib's float word)
            find-word dup if lw-rec 8 + @ own-file? end if 0 ret end
            a n find-name dup if dup lw-rec 8 + @ own-file? if drop 0 end end
            let e in
                e 0 == if 0 ret end
                logged if
                    ft-floats? tok @ ft-key ft-choose if e else 0 end
                else
                    tok @ ft-key dup if ft-find @ 0 != end if e else 0 end
                end
            end
        end
    end
end

#ft-floats? [*] -> [* | flag]
# The two cells on top are floats here.
word ft-floats?
    ft-ev @ 1 == if 0 ret end
    ft-follow
    ft-live @ 0 ft-top 1 == and 1 ft-top 1 == and
end

#ft-choose [*, floats | key] -> [* | flag]
# The choice kept for the token's key (one the text there before had, an
# eval's, taken back).
word ft-choose
    let f k in
        k 0 == if 0 ret end
        f if k ft-add 1 ret end
        ft-setn @ if k ft-find let s in s @ if s 1 ! end end end
        0
    end
end
