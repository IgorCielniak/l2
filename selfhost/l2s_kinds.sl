# l2s's kinds: names for what a stack cell holds (int, ptr, flag, float,
# byte, str, any, a struct's name, and those `kind` declares), written in
# effect comments (name:KIND), in let blocks (let p:Point in) and after a
# value (3 as Fd).  They make no code: the stack check reads them.
#
# A kind is an id into kd-tab, 64 bytes each: its name (address, length),
# its form, its base (an id), its cells, a tuple's parts (addresses of ids,
# a cell each), 0, and the next kind of its hash chain (an id + 1).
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
    over over kd-find dup 0 >= if drop 2drop ret end drop
    5 K-PTR 1 0 kd-define drop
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

#kd-unknown [*, addr | n] -> [*]
# "unknown kind 'NAME'" with the closest one's name, an error at the token.
word kd-unknown
    ct-tb-n @ -1 99
    let a n s best bd in
        n 3 / 1 max 3 min
        let lim in
            kd-n @ for i in
                a n i kd-name lim osa
                let d in d bd < if d bd! i best! end end
            end
            "[parser-kind-invalid] unknown kind '" tb-append a n tb-append "'" tb-append
            bd lim <= if "; did you mean '" tb-append best kd-name tb-append "'?" tb-append end
        end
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
# is (1 a let name's kind, 2 `as`), the kind, the let name's cell in its
# frame and its name.
global kd-nt
global kd-ntn
global kd-ntc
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
            r lg-n @ ! r 8 + what ! r 16 + k ! r 24 + cell ! r 32 + a ! r 40 + n !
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
