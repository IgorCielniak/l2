# l2s's kinds: names for what a stack cell holds (int, ptr, flag, float,
# byte, str, any, a struct's name, and those `kind` declares), written in
# effect comments (name:KIND), in let blocks (let p:Point in) and after a
# value (3 as Fd).  They make no code: the stack check reads them.
#
# A kind is an id into kd-tab, 64 bytes each: its name (address, length),
# its form, its base (an id), its cells, a tuple's parts (addresses of ids,
# a cell each), a struct's fields (see kd-flds), and the next kind of its hash chain (an id + 1).
# Forms: 0 any, 1 integer-like (int, flag, byte), 2 ptr, 3 float,
# 4 distinct (its base's cells under a name of its own), 5 a pointer to
# what it names (a struct), 6 a tuple, 7 an enum, 8 a set of bits.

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

#kd-find [*, addr | n] -> [* | id]
# The kind of that name (-1: none).
word kd-find
    kd-init
    let a n in
        a n kd-bucket @
        while dup do
            dup 1 - kd-ent
            let e in
                e @ e 8 + @ a n s= if 1 - ret end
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

#kd-define [*, addr, n, form, base, cells | parts] -> [* | id]
# The kind of that name declared: the same as it was declared before, or a
# new one; -1 when the name is another kind's.
word kd-define
    let a n form base cells parts in
        kd-init
        form 6 == if kd-n @ base! end
        a n kd-find
        let k in
            k 0 >= if
                form 6 == if k base! end
                k K-STR > if k form base cells parts kd-same? if k ret end end
                -1 ret
            end
        end
        kd-user 1 !
        a n form base cells parts kd-put
    end
end

#kd-struct [*, addr | n] -> [*]
# A struct's, cstruct's or cunion's name, a pointer kind (a name that is
# another kind's stays that one's).
word kd-struct
    over over kd-find dup 0 < if drop 5 K-PTR 1 0 kd-define else nip nip end
    # (its fields, read just before it)
    dup kd-form 5 == if kd-ent 48 + kd-fldp @ ! else drop end
    kd-fldp 0 !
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
                    6 0 k kd-cells k kd-parts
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
        lg-on @ lg-mute @ 0 == and lg-n @ lg-guards >= and k 0 > and not if ret end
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
# from bit 32 on, the cell from 48 on).

inline word KC-LIT 0x1000000 end
inline word KC-ZERO 0x2000000 end
inline word KC-WORD 0x4000000 end
inline word KC-CELL 0x8000000 end

# A signature: the inputs' count, the outputs', then 32 bytes a cell (the
# inputs', then the outputs'): its kind, the input whose kind an output
# without one has (a name on both sides; -1: none), its item in the effect
# comment (address, length).

global kf-tab           # by entry: 0 not made, 1 none, 2-99 an operator's rule, else its signature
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
        e 32 + @ 7 == if 1 ret end
        e lw-rec 8 + @ own-file? not if
            e @ e 8 + @ kf-rule dup 1 != if ret end drop
        end
        e effect-of if 1 ret end
        e fx-read
        fx-ok @ if fx-in @ 0 >= fx-out @ 0 >= and else 0 end not if e kf-field ret end
        fx-in @ fx-out @ + 0 == if 1 ret end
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
            kf-ino @ if s else 1 end
        end
    end
end

# ---- The fields of structs

global kd-flds          # 48 bytes a field: name (address, length), type (address, length), whether
                        # it is a pointer to that type, the struct's next field (from 1, 0: none)
global kd-fldn
global kd-fldc
global kd-fldp          # the last field of the struct being read

#kd-field [*, addr, n, type, type_n | star] -> [*]
# A field of the struct being read.
word kd-field
    let a n ta tn star in
        kd-fldn @ kd-fldc @ == if
            kd-fldc @ 2 * 256 max
            let cap in
                cap 48 * halloc
                let t in
                    kd-fldn @ if t kd-flds @ kd-fldn @ 48 * memmove end
                    kd-flds t !
                end
                kd-fldc cap !
            end
        end
        kd-fldn @ 48 * kd-flds @ +
        let r in r a ! r 8 + n ! r 16 + ta ! r 24 + tn ! r 32 + star ! r 40 + kd-fldp @ ! end
        kd-fldn kd-fldn @ 1 + !
        kd-fldp kd-fldn @ !
    end
end

#kd-cfield [*, addr | n] -> [*]
# A cfield of type struct NAME, NAME the token: a pointer to one when a
# star follows, else its bytes.
word kd-cfield
    tok @ tok-len @ 2dup + 1 - c@ '*' ==
    peek-token if c@ '*' == else drop 0 end
    let a n ta tn s1 s2 in
        a n ta s1 s2 or if tn else 0 end s2 kd-field
    end
end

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
# The signature of a struct's word: S.f@ [* | p:S] -> [* | f], S.f!
# [*, p:S | f] -> [*], S.f.addr [* | p:S] -> [* | addr:ptr] (1: it is none).
word kf-field
    dup @ swap 8 + @
    let a n in
        n 4 < if 1 ret end
        a n + 1 - c@
        let c in
            c '@' == if 1 elif c '!' == if 2 elif n 6 > if a n + 5 - 5 ".addr" s= if 3 else 0 end else 0 end
            let op in
                op 0 == if 1 ret end
                op 3 == if n 5 - else n 1 - end n!
                n
                while dup 0 > if a over + 1 - c@ '.' != else 0 end do 1 - end
                let dot in
                    dot 2 < if 1 ret end
                    a dot 1 - kd-find
                    let k in
                        k 0 < if 1 ret end
                        k kd-ent 48 + @
                        while dup do
                            1 - 48 * kd-flds @ +
                            let f in
                                f @ f 8 + @ a dot + n dot - s= if f k op kf-field-sig ret end
                                f 40 + @
                            end
                        end
                        drop 1
                    end
                end
            end
        end
    end
end

#kf-field-sig [*, field, struct | op] -> [* | sig]
word kf-field-sig
    let f k op in
        112 halloc
        let s in
            s 0 kf-cell k ! s 0 kf-cell 8 + -1 ! s 0 kf-cell 16 + "p" drop ! s 0 kf-cell 24 + 1 !
            s 1 kf-cell 8 + -1 ! s 1 kf-cell 16 + f @ ! s 1 kf-cell 24 + f 8 + @ !
            s 1 kf-cell op 3 == if K-PTR else f 16 + @ f 24 + @ f 32 + @ kd-type-kind end !
            op 2 == if s 2 ! s 8 + 0 ! else s 1 ! s 8 + 1 ! end
            s
        end
    end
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

#kc-root [* | id] -> [* | id']
# What a kind of its own is made over in the end.
word kc-root while dup kd-form 4 == do kd-base end end

#kc-fits? [*, c | id] -> [* | flag]
# A cell of kind c fits where one of the kind is asked (a kind of one cell).
word kc-fits?
    swap kc-one
    let p c in
        c kc-id
        let k in
            p 0 == k 0 == or k p == or if 1 ret end
            p kd-form
            match
                [1] => k kd-form 1 ==
                [2] => k kd-form 5 == c KC-ZERO band 0 != or
                [3] => c KC-ZERO band 0 !=
                [4] => c KC-LIT band 0 != p kc-root kd-form k kd-form == and
                [5] => k K-PTR == c KC-ZERO band 0 != or
                [8] => c KC-ZERO band 0 !=
                [_] => 0
            end
        end
    end
end

#kc-join [*, a | b] -> [* | c]
# What a cell is where paths with these kinds meet.
word kc-join
    let a b in
        a b == if a ret end
        a KC-CELL band b KC-CELL band or if
            a kc-one a! b kc-one b!
            a b == if a ret end
        end
        # (the same kind: a literal when both are)
        a 0xffffff band b 0xffffff band == if a b band 0x3ffffff band ret end
        a kc-one b kc-one
        let x y in
            x kc-id 0 == y kc-id 0 == or if 0 ret end
            x kc-id y kc-id
            let i j in
                i j == if i ret end
                x KC-LIT band 0 != if x j kc-fits? if j ret end end
                y KC-LIT band 0 != if y i kc-fits? if i ret end end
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
                    rule 7 == if K-PTR ret end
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
        a kc-id b kc-id
        let i j in
            i 0 == j 0 == or if
                i K-FLOAT == j K-FLOAT == or if o 5 a b 0 kw-warn end
                ret
            end
            i K-FLOAT == j K-FLOAT == or if
                i j == if o 6 0 0 0 kw-warn elif a b bor KC-ZERO band not if o 4 a b 0 kw-warn end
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
        i j == c KC-LIT band 0 != or if 1 ret end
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
                        a kw-slot @ dup -1 == if drop 0 end d 1 - swap kw!
                    else
                        o a kw-address d 1 - 0 kw!
                    end
                end
            [14] =>
                d 2 - kw@
                let a in
                    a KC-CELL band if o a d 1 - kw@ kw-store else o a kw-address d 1 - kw@ kw-widen end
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

sized_global kw-out 256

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
                            at i + kw@ c @ kc-id kc-fits? not if o 1 c at i + kw@ 0 kw-warn end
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

#kw-tuple-fits? [*, at | id] -> [* | flag]
# The cells from depth at on are a tuple's: its own, or each one that
# fits (not another named tuple's; a string literal is any's it fits).
word kw-tuple-fits?
    let at t in
        at kw@ kc-id
        let u in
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
                    else
                        o sig d nd kw-call
                    end
                end
                e 112 + @ 0x800000000 band 0 ==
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

#kw-op [*, op, pc, d | nd] -> [* | live]
# One op, the depth before and after it: whether the code goes on after it.
word kw-op
    let o pc d nd in
        o @
        match
            [3] => o pc d nd kw-named
            [1] => d K-INT KC-LIT bor o 8 + @ 0 == if KC-ZERO bor end kw! 1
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
                    pc kw-target dup if pc swap 1 - kw-jump else drop end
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
    kw-frn 0 ! kw-fr 0 !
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
        c @ kc-id 0 != if c kf-name nip c 24 + @ == if ':' tb-byte c @ kc-id kd-name tb-append end end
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
                [6] => o kw-tb-op " works on integers, and both sides are floats: use f" tb-append o 8 + @ o 16 + @ tb-append
                [7] => o kw-tb-op " has " tb-append x kw-tb-kind " and " tb-append y kw-tb-kind
                [8] => "a float is tested: compare it with f== or the like" tb-append
                [9] => o kw-tb-op " takes an address, but gets " tb-append x kw-tb-kind
                [10] => o kw-tb-op " takes a number, but gets " tb-append x kw-tb-kind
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
            w 16 + @ dup 0 == if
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

#kw-report [*] -> [*]
# The warnings, in the order of the definitions.
word kw-report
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
                            w @ next == if
                                ct-tb-n @
                                let s in
                                    w kw-tb-message
                                    "kinds" s tb-take str-text w kw-place lint-report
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
