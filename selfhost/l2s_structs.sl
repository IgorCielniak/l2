# l2s's structs: what each struct, cstruct and cunion read is made of, kept
# after its words are made: the types of the fields of structs read later,
# the words made when they are first used, the kinds of all of them,
# --emit-structs and the program's model read it.
#
# A struct is an id into sr-tab, 96 bytes each: its name (address, length),
# its size, its alignment, its form (0 struct, 1 cstruct, 2 cunion), its
# first field (an id) and how many it has, the struct before it in its hash
# chain (an id + 1), and the file and the line of its name.
#
# A field is an id into sf-tab, 88 bytes each, a struct's one after the
# other: its name (address, length), its offset, the size of one element,
# how one is read and written (see field-width; 0: only its address), how
# many there are (-1: it is no array), the struct it is (an id + 1; 0: none),
# its type as it is written (address, length), the file its type is read in,
# and whether none of its words are made with the struct (all are when they
# are used).

global sr-tab
global sr-n
global sr-cap
global sr-buckets       # 256 cells: each hash chain's last struct (an id + 1)
global sf-tab
global sf-n
global sf-cap
global sf-first         # the first field of the struct being read

global sf-acc           # the cfield being read: its access, the struct it is (an id, -1:
global sf-st            # none), its type's text, and whether it has a count
global sf-ta
global sf-tn
global sf-counted

#sr-ent [* | id] -> [* | addr]
inline word sr-ent 96 * sr-tab @ + end
#sf-ent [* | id] -> [* | addr]
inline word sf-ent 88 * sf-tab @ + end

#sr-room [*, table, n, cap | size] -> [*]
# Room for one more record of that size in the table (the variables of its
# address, its count and its room).
word sr-room
    let tab n cap size in
        n @ cap @ < if ret end
        cap @ 2 * 64 max
        let c in
            c size * halloc
            let t in
                n @ if t tab @ n @ size * memmove end
                tab t !
            end
            cap c !
        end
    end
end

#sr-hash [*, addr | n] -> [* | hash]
# 0 to 255.
word sr-hash 0xcbf29ce484222325 -rot fnv-bytes dup 32 shr bxor 255 band end

#sr-bucket [*, addr | n] -> [* | addr]
# The cell of the name's hash chain.
word sr-bucket sr-hash 8 * sr-buckets @ + end

#sr-find [*, addr | n] -> [* | id]
# The struct of that name, the last one read (-1: none).
word sr-find
    let a n in
        sr-n @ 0 == if -1 ret end
        a n sr-bucket @
        while dup do
            1 - dup sr-ent dup @ swap 8 + @ a n s= if ret end
            sr-ent 56 + @
        end
        1 -
    end
end

#sr-begin [*] -> [*]
# The fields added from here on are the next struct's.
word sr-begin sf-first sf-n @ ! end

#sf-add [*, addr, n, offset, size, access, count, struct, type | type_n] -> [*]
# A field of the struct being read (struct: the one it is, -1: none).
word sf-add
    let a n off size acc count st ta tn in
        sf-tab sf-n sf-cap 88 sr-room
        sf-n @ sf-ent
        let f in
            f a ! f 8 + n ! f 16 + off ! f 24 + size ! f 32 + acc ! f 40 + count !
            f 48 + st 1 + ! f 56 + ta ! f 64 + tn ! f 72 + file @ ! f 80 + 0 !
        end
        sf-n sf-n @ 1 + !
    end
end

#sf-ctype [*, addr | n] -> [*]
# The first token of a cfield's type.
word sf-ctype
    let a n in
        sf-ta a ! sf-tn n ! sf-st -1 !
        sf-acc
        n 0 > if a n + 1 - c@ '*' == else 0 end if 1 else
            a n
            match
                ["struct"] => 0 ["void"] => 0
                ["uint8_t"] => 2 ["u8"] => 2 ["bool"] => 2 ["_Bool"] => 2
                ["char"] => 3 ["int8_t"] => 3 ["i8"] => 3
                ["uint16_t"] => 4 ["u16"] => 4
                ["short"] => 5 ["int16_t"] => 5 ["i16"] => 5
                ["uint32_t"] => 6 ["u32"] => 6
                ["int"] => 7 ["int32_t"] => 7 ["i32"] => 7
                ["float"] => 8 ["f32"] => 8
                [_] => 1
            end
        end
        !
    end
end

#sf-ctype-end [*] -> [*]
# The cfield's type goes on up to the token.
word sf-ctype-end
    tok @ tok-len @ + sf-ta @ -
    dup sf-tn @ > over 256 < and if sf-tn swap ! else drop end
end

#sf-size [* | field] -> [* | bytes]
# The size of a whole field.
word sf-size dup 24 + @ swap 40 + @ dup 0 < if drop else * end end

#sr-end [*, size, align | form] -> [*]
# The struct being read is done (its name struct-name).
word sr-end
    let size align form in
        sr-buckets @ not if sr-buckets 2048 halloc ! sr-buckets @ 2048 0 fill-bytes end
        sr-tab sr-n sr-cap 96 sr-room
        struct-name @ struct-name-len @ sr-bucket sr-n @ sr-ent
        let b s in
            s struct-name @ ! s 8 + struct-name-len @ ! s 16 + size ! s 24 + align ! s 32 + form !
            s 40 + sf-first @ ! s 48 + sf-n @ sf-first @ - !
            s 56 + b @ !
            s 64 + gen-at 8 + @ ! s 72 + gen-at 16 + @ ! s 80 + 0 !
            # (where its words are made: its name, or the token ct-struct-record ran at)
            s 88 + form 3 == if gen-at @ else struct-name @ end !
            sr-n sr-n @ 1 + !
            b sr-n @ !
        end
        struct-name @ struct-name-len @ sr-n @ kd-struct
        ty-last struct-name @ ! ty-last-n struct-name-len @ ! ty-last-f file @ !
    end
end

#sr-field [*, struct, addr | n] -> [* | field]
# The struct's field of that name (its record's address; 0: none).
word sr-field
    let s a n in
        s sr-ent 48 + @ for i in
            s sr-ent 40 + @ i + sf-ent
            let f in f @ f 8 + @ a n s= if f ret end end
        end
        0
    end
end

#sr-kind [* | struct] -> [* | kind]
# The kind of a struct's address.
word sr-kind
    sr-ent dup @ swap 8 + @ kd-find
    dup 0 >= if dup kd-form 5 == else 0 end not if drop K-PTR end
end

#sf-kind [* | field] -> [* | kind]
# The kind of the value a field (or an array's element) holds; of a struct
# in it, its address's.
word sf-kind
    dup 56 + @ over 64 + @ 0
    let f a n star in
        f 48 + @ if f 48 + @ 1 - sr-kind ret end
        while n 0 > if a n + 1 - c@ dup '*' == over 33 < or else 0 0 end do
            '*' == if star 1 + star! end
            n 1 - n!
        end
        drop
        n 7 > if a 6 "struct" s= a 6 + c@ 33 < and else 0 end if
            a 6 + a! n 6 - n!
            while n 0 > if a c@ 33 < else 0 end do a 1 + a! n 1 - n! end
        end
        star 1 > if K-PTR ret end
        star f 80 + @ or not if a n 0 kd-type-kind ret end
        a n f 72 + @ kd-resolve
        let k in
            star if k 0 >= if k kd-form 5 == else 0 end if k else K-PTR end ret end
            k 0 < if a n 0 kd-type-kind else k end
        end
    end
end

# ---- Reading a field
#
# `field NAME TYPE [COUNT]`: TYPE a number of bytes, a type (i8 ... f64), a
# struct read before, NAME* (a pointer to a struct, which may come later)
# or a kind of one cell.

#sf-error [*, s, tail | tail_n] -> [*]
# The error whose text begins at s in ct-tb, with the tail, at the token.
word sf-error
    tb-append tb-take str-text tok-fail
end

#sf-type-error [*, addr | n] -> [*]
# The token is no type of the field.
word sf-type-error
    tok @ tok-len @ file @ kd-resolve
    ct-tb-n @
    let fa fn k s in
        k 0 >= if
            s "[parser-struct-invalid] the field '" tb-append fa fn tb-append "' of '" tb-append
            struct-name @ struct-name-len @ tb-append "' cannot be a '" tb-append tok @ tok-len @ tb-append
            "': it takes " tb-append k kd-cells tb-dec
            " cells" k K-STR == if tb-append "; use a ptr and an i64" end sf-error ret
        end
        "[parser-struct-invalid] invalid type '" tb-append tok @ tok-len @ tb-append
        "' of the field '" tb-append fa fn tb-append "' in struct '" tb-append struct-name @ struct-name-len @ tb-append
        "': a number of bytes, a type (i8 u8 i16 u16 i32 u32 i64 u64 ptr f32 f64), a struct, NAME* or a kind" tb-append
        tok @ tok-len @ kd-tb-near
        s "" sf-error
    end
end

#sf-type [*] -> [*, size, access, struct, new | ok]
# The token as a field's type: its size, how it is read and written, the
# struct it is (an id, -1: none), whether it is one of the types whose words
# are made when they are used.
word sf-type
    field-width if -1 0 1 ret end
    2drop
    kd-init
    tok @ tok-len @
    let a n in
        n 1 > if a n + 1 - c@ '*' == else 0 end if 8 1 -1 1 1 ret end
        a n file @ kd-resolve
        let k in
            k 0 >= if
                # (a variant's record is not in the struct: its address is)
                k kd-ent 48 + @ dup if 1 - dup pm-variant? not if dup sr-ent 16 + @ 0 rot 1 1 ret end end drop
                k kd-cells 1 == if 8 1 -1 1 1 ret end
            end
        end
        # (a struct whose name is another kind's)
        a n sr-find dup 0 >= if dup sr-ent 16 + @ 0 rot 1 1 ret end drop
    end
    0 0 0 0 0
end

#field-read [* | off] -> [* | off']
# A struct's field, its name the token, read: the field at the offset off
# added, the offset after it.
word field-read
    tok @ tok-len @
    let off fa fn in
        sf-n @ sf-first @ - for i in
            sf-first @ i + sf-ent dup @ swap 8 + @ fa fn s= if
                ct-tb-n @ "[parser-struct-invalid] the field '" tb-append fa fn tb-append "' is in struct '" tb-append
                struct-name @ struct-name-len @ tb-append "' twice" sf-error off ret
            end
        end
        token
        sf-type
        let size acc st new ok in
            ok not if fa fn sf-type-error off ret end
            fa fn off size acc -1 st tok @ tok-len @ sf-add
            sf-n @ 1 - sf-ent 80 + new !
            peek-token 0 > if c@ digit-value 10 < else drop 0 end if
                token parse-number not if drop 0 end
                let count in
                    count 0 <= if
                        ct-tb-n @ "[parser-struct-invalid] the field '" tb-append fa fn tb-append "' of '" tb-append
                        struct-name @ struct-name-len @ tb-append "' needs a positive count, got " tb-append
                        tok @ tok-len @ sf-error off ret
                    end
                    sf-n @ 1 - sf-ent dup 40 + count ! 80 + 1 !
                    size count * size!
                end
            end
            off size +
        end
    end
end

#b-struct-record [*] -> [*]
# ct-struct-record [*, name, size | fields] -> [*]: the name's struct, a list
# of maps of its fields (name, offset, type: as `field NAME TYPE` has it).
# Its fields' words are made as those of a `struct`, its kind a pointer.
word b-struct-record
    2 cpop-kind "[ct-argument-type] ct-struct-record: the size must be an integer" 0 cpop-int-as "ct-struct-record" cpop-string-for
    tok @ tok-len @ gen-at @ gen-at 8 + @ gen-at 16 + @
    let fields size name t tn ga gf gl in
        name str-text struct-name-len swap ! struct-name swap !
        gen-place
        kd-init sr-begin
        fields @ for i in
            fields i list-at val@
            let k m in
                k 8 == if m "name" map-str-field m "type" map-str-field m "offset" map-lookup else 0 0 0 0 0 end
                let fname type ok off found in
                    fname 0 == type 0 == or found 0 == or ok or if
                        "[ct-argument-type] ct-struct-record: a field is a map of a name, an offset and a type" fail-tok
                    end
                    type str-text tok-len swap ! tok swap !
                    sf-type
                    let fsize acc st new known in
                        known not if
                            fname str-text sf-type-error tok t ! tok-len tn !
                            ret
                        end
                        fname str-text off fsize acc -1 st type str-text sf-add
                        sf-n @ 1 - sf-ent 80 + new !
                    end
                    tok t ! tok-len tn !
                end
            end
        end
        size 8 3 sr-end
        gen-at ga ! gen-at 8 + gf ! gen-at 16 + gl !
    end
end

#sr-emit [*] -> [*]
# --emit-structs: `struct NAME SIZE ALIGN FORM`, then a line a field,
# `field NAME.FIELD OFFSET SIZE COUNT TYPE` (SIZE of all its elements,
# COUNT - when it is no array), on stdout.
word sr-emit
    sr-n @ for i in
        ct-tb-n @ i sr-ent
        let t s in
            "struct " tb-append s @ s 8 + @ tb-append ' ' tb-byte
            s 16 + @ tb-dec ' ' tb-byte s 24 + @ tb-dec ' ' tb-byte s 32 + @ sr-form-name tb-append '\n' tb-byte
            s 48 + @ for j in
                s 40 + @ j + sf-ent
                let f in
                    "field " tb-append s @ s 8 + @ tb-append '.' tb-byte f @ f 8 + @ tb-append ' ' tb-byte
                    f 16 + @ tb-dec ' ' tb-byte f sf-size tb-dec ' ' tb-byte
                    f 40 + @ dup 0 < if drop '-' tb-byte else tb-dec end ' ' tb-byte
                    f 56 + @ f 64 + @ tb-append '\n' tb-byte
                end
            end
            1 ct-tb t + ct-tb-n @ t - write-all
            ct-tb-n t !
        end
    end
end

#sr-form-name [* | form] -> [*, addr | n]
word sr-form-name
    match [0] => "struct" [1] => "cstruct" [2] => "cunion" [_] => "record" end
end


# ---- The words made when they are used
#
# Each form of a field's words that is not made with the struct (gen-fields:
# those of a plain field of a struct, and a cstruct's 8-byte ones) is
# defined at the input's end when a word calls it, or run by compile-time
# code from a text of its own (sw-late).  A word the program defines of
# that name is the one called.

global sw-op            # the form of the name read last (see sw-split), the field, its
global sw-f             # offset from the struct's address (through the structs it is in)
global sw-off           # and that struct (an id); no field (0): S.[]
global sw-s

inline word SW-GET 1 end        # S.f@
inline word SW-SET 2 end        # S.f!
inline word SW-ADDR 3 end       # S.f.addr
inline word SW-SIZE 4 end       # S.f.size
inline word SW-OFFSET 5 end     # S.f.offset
inline word SW-COUNT 6 end      # S.f.count
inline word SW-ELEM 7 end       # S.f[]
inline word SW-ELEM-GET 8 end   # S.f@[]
inline word SW-ELEM-SET 9 end   # S.f![]
inline word SW-NTH 10 end       # S.[]

#sw-ends? [*, addr, n, end | end_n] -> [* | flag]
# The text is longer than the end and ends with it.
word sw-ends?
    let a n e en in n en > if a n + en - en e en s= else 0 end end
end

#sw-split [*, addr | n] -> [*, n' | op]
# The form a name has by its end and the length before it (0: none).
word sw-split
    let a n in
        n 3 < if n 0 ret end
        a n + 1 - c@
        let c in
            c '@' == if n 1 - SW-GET ret end
            c '!' == if n 1 - SW-SET ret end
            c ']' == if
                a n "@[]" sw-ends? if n 3 - SW-ELEM-GET ret end
                a n "![]" sw-ends? if n 3 - SW-ELEM-SET ret end
                a n "[]" sw-ends? if n 2 - SW-ELEM ret end
                n 0 ret
            end
            c 'r' == if a n ".addr" sw-ends? if n 5 - SW-ADDR ret end end
            c 'e' == if a n ".size" sw-ends? if n 5 - SW-SIZE ret end end
            c 't' == if
                a n ".offset" sw-ends? if n 7 - SW-OFFSET ret end
                a n ".count" sw-ends? if n 6 - SW-COUNT ret end
            end
        end
        n 0
    end
end

#sf-walk [*, struct, addr | n] -> [* | field]
# The field of the struct the path (f, or f.g of a struct f in it, ...)
# names (0: none), its offset added to sw-off.
word sf-walk
    let s a n in
        s sr-ent 48 + @ for i in
            s sr-ent 40 + @ i + sf-ent
            dup 8 + @
            let f fn in
                fn n <= if f @ fn a fn s= else 0 end if
                    fn n == if sw-off sw-off @ f 16 + @ + ! f ret end
                    a fn + c@ '.' == f 48 + @ 0 != and f 40 + @ 0 < and if
                        f 48 + @ 1 - a fn + 1 + n fn - 1 - sf-walk
                        dup if sw-off sw-off @ f 16 + @ + ! ret end
                        drop
                    end
                end
            end
        end
        0
    end
end

#sf-has? [*, field | op] -> [* | flag]
# The field has a word of that form.
word sf-has?
    let f op in
        op SW-ADDR >= op SW-OFFSET <= and if 1 ret end
        op SW-COUNT >= f 40 + @ 0 >= != if 0 ret end
        op SW-COUNT == op SW-ELEM == or if 1 ret end
        f 32 + @ 0 !=
    end
end

#sw-read [*, addr | n] -> [* | op]
# The name as a word of a struct's field: its form (0: it is none), with
# sw-f, sw-off, sw-s and sw-op.  The longest struct's name that begins it
# and has the field.
word sw-read
    sw-op 0 !
    sr-n @ 0 == if 2drop 0 ret end
    2dup sw-split
    let a n m op in
        op 0 == if 0 ret end
        op SW-ELEM == if a m 1 - + c@ '.' == else 0 end if
            a m 1 - sr-find dup 0 < if drop 0 ret end
            sw-s swap ! sw-f 0 ! sw-off 0 ! sw-op SW-NTH ! SW-NTH ret
        end
        m 1 -
        let k in
            while k 0 > do
                a k + c@ '.' == if a k sr-find else -1 end
                let s in
                    s 0 >= if
                        sw-off 0 !
                        s a k + 1 + m k - 1 - sf-walk
                        let f in
                            f if
                                f op sf-has? not if 0 ret end
                                sw-s s ! sw-f f ! sw-op op !
                                op ret
                            end
                        end
                    end
                end
                k 1 - k!
            end
        end
        0
    end
end

#sw-text [*] -> [*]
# The body of the word sw-read read, appended to ct-tb.
word sw-text
    sw-f @ sw-off @ sw-op @
    let f off op in
        op match
            [4] => f sf-size tb-dec ret
            [5] => off tb-dec ret
            [6] => f 40 + @ tb-dec ret
            [_] => 0 drop
        end
        op SW-NTH == if sw-s @ sr-ent 16 + @ sw-tb-times "+" tb-append ret end
        # (the address)
        op SW-SET == if
            off 0 == if f 32 + @ field-store tb-append ret end
            "swap " tb-append
        end
        op SW-ELEM-SET == if "-rot " tb-append end
        op SW-ELEM >= if f 24 + @ sw-tb-times "+ " tb-append end
        off if off tb-dec " + " tb-append end
        op SW-SET == op SW-ELEM-SET == or if "swap " tb-append f 32 + @ field-store tb-append ret end
        op SW-GET == op SW-ELEM-GET == or if f 32 + @ field-load tb-append end
    end
end

#sw-tb-times [* | size] -> [*]
# The index on top times the size.
word sw-tb-times dup 1 == if drop else tb-dec " * " tb-append end end

global sw-from          # the references looked through (refs), and how many structs there
global sw-seen          # were then
global sw-asked         # the words compile-time code names, 16 bytes each (address, length),
global sw-askn          # defined too, for the checks: how many, the room for them, and
global sw-askc          # how many are done
global sw-askd

#sw-ask [*, addr | n] -> [*]
# Compile-time code names the word.
word sw-ask
    let a n in
        a n sw-read 0 == if ret end
        pv-c? pv-lg @ 0 != and if ft-struct end
        sw-asked sw-askn sw-askc 16 sr-room
        sw-askn @ 16 * sw-asked @ + dup a ! 8 + n !
        sw-askn sw-askn @ 1 + !
    end
end

#sw-define [*] -> [* | flag]
# The next word of a struct's field that is called and not defined: its
# definition's text compiled, at the struct's name (0: there is none).
word sw-define
    while sw-askd @ sw-askn @ < do
        sw-askd @ 16 * sw-asked @ + dup @ swap 8 + @
        sw-askd sw-askd @ 1 + !
        let a n in
            a n find-name 0 == if a n sw-read if a n sw-compile 1 ret end end
        end
    end
    sr-n @ dup 0 == if ret end
    sw-seen @ != sw-from @ nrefs @ > or if sw-from 0 ! sw-seen sr-n @ ! end
    while sw-from @ nrefs @ < do
        sw-from @ refs entry
        sw-from sw-from @ 1 + !
        dup @ swap 8 + @
        let a n in
            n 3 > if a n sw-read else 0 end if
                a n find-name 0 == if a n sw-compile 1 ret end
            end
        end
    end
    0
end

#sw-compile [*, addr | n] -> [*]
# The word sw-read read, defined.
word sw-compile
    ct-tb-n @
    let a n s in
        "word " tb-append a n tb-append " " tb-append sw-text " end\n" tb-append
        s tb-take str-text
        let t tn in
            sw-s @ sr-ent
            let r in
                gen-at r 88 + @ ! gen-at 8 + r 64 + @ ! gen-at 16 + r 72 + @ !
            end
            gen-at 24 + t ! gen-at 32 + t tn + !
            t tn compile-late
        end
    end
end

#sw-own? [* | entry] -> [* | flag]
# The definition is a struct's own word of that name (made at the struct's
# name).
word sw-own?
    dup @ over 8 + @ sw-read if lw-rec 56 + @ sw-s @ sr-ent 88 + @ == else drop 0 end
end

#sr-used? [* | struct] -> [* | flag]
# Another struct has a field that is the struct or a pointer to it, or a
# let name its kind.
word sr-used?
    dup sr-kind
    let s k in
        s sr-ent 80 + @ if 1 ret end
        sf-n @ for i in
            i s sr-ent 40 + @ - dup 0 >= swap s sr-ent 48 + @ < and not if
                i sf-ent sf-kind k == if 1 ret end
            end
        end
        0
    end
end

global sw-lates         # the words compile-time code has run: 256 cells, each a chain of
                        # entries (as the dictionary's, at 64 the next)

#sw-late [*, addr | n] -> [* | entry]
# The word of a struct's field compile-time code runs, no word having the
# name (0: it is none).
word sw-late
    let a n in
        a n sw-read 0 == if 0 ret end
        sw-lates @ not if sw-lates 2048 halloc ! sw-lates @ 2048 0 fill-bytes end
        a n sr-hash 8 * sw-lates @ +
        let b in
            b @
            while dup do
                dup @ over 8 + @ a n s= if ret end
                64 + @
            end
            drop
            ct-tb-n @ sw-text " end" tb-append tb-take str-text
            128 halloc
            let t tn e in
                e 128 0 fill-bytes
                a n c-copy e swap ! e 8 + n ! e 32 + 6 ! e 88 + -1 !
                e 64 + b @ ! b e !
                cur @ src-end @
                let c se in
                    cur t ! src-end t tn + ! e ct-record cur c ! src-end se !
                end
                e
            end
        end
    end
end

# ---- Fields through a let name (let p:Shape in ... p.pos.x@ ...)

global let-nst          # the let names of the open blocks that have a struct's kind

#lf-kind [* | kind] -> [*]
# A let name of that kind was made.
word lf-kind
    dup 0 < if drop ret end
    kd-ent 48 + @
    let s in s if s 1 - sr-ent 80 + 1 ! let-nst let-nst @ 1 + ! end end
end

#lf-dot [* | at] -> [* | dot]
# The token's first dot from that byte on, past its first (-1: none).
word lf-dot
    let i in
        while i tok-len @ < do
            tok @ i + c@ '.' == if i ret end
            i 1 + i!
        end
        -1
    end
end

#lf-find [* | find] -> [*, dot | struct]
# The let name before a dot of the token that has a struct's kind: its dot
# and the struct (dot -1: none).  find [* | n] -> [* | kind] gives the kind
# of the local the token's first n bytes name (-1: none).
word lf-find
    let find in
        1 lf-dot
        while dup 0 > do
            dup find call
            let k in
                k 0 >= if k kd-ent 48 + @ else 0 end
                dup if 1 - ret end
                drop
            end
            1 + lf-dot
        end
        0
    end
end

#sf-first? [*, struct, addr | n] -> [* | flag]
# The first name of the path is a field of the struct.
word sf-first?
    let s a n in
        0 while dup n < if a over + c@ '.' != else 0 end do 1 + end
        let e in
            s sr-ent dup 40 + @ swap 48 + @
            let first nf in
                nf for i in
                    first i + sf-ent dup @ swap 8 + @ a e s= if 1 ret end
                end
            end
        end
        0
    end
end

#lf-name [*, dot | struct] -> [*, addr, n | op]
# The struct's word the token stands for: its name and its form.  An error
# when the struct has none, unless the token is a word (op 0).
word lf-name
    let d s in
        ct-tb-n @
        s sr-ent dup @ swap 8 + @ tb-append tok @ d + tok-len @ d - tb-append
        tb-take str-text
        let a n in
            a n sw-read if a n sw-op @ ret end
            find-word if a n 0 ret end
            tok @ tok-len @ sw-split
            let m op in
                ct-tb-n @
                let b in
                    "[let-field-unknown] " tb-append
                    s sr-ent
                    let r in
                        # (no field of that name: what the name is)
                        s tok @ d 1 + + m d - 1 - sf-first? not if
                            "'" tb-append tok @ d tb-append "' is a " tb-append r @ r 8 + @ tb-append ": " tb-append
                        end
                    end
                    s tok @ d 1 + over over + m d - 1 - op sf-wrong
                    b tb-take str-text fail-tok
                end
            end
            a n 0
        end
    end
end

#let-kind-of [* | n] -> [* | kind]
# The kind of the let local the token's first n bytes name (-1: none).
word let-kind-of
    tok @ swap locals nlocals @ find-in
    let i in
        i floor @ < if -1 ret end
        i locals entry dup 32 + @ 3 band 1 == if 56 + @ else drop -1 end
    end
end

#let-field [*] -> [* | flag]
# The token is a field's word on a let name (p.x@, v p.x!, i p.tags@[]):
# compiled as the name and the struct's word (else 0, nothing done).
word let-field
    &let-kind-of lf-find
    let d s in
        d 0 < if 0 ret end
        d s lf-name
        let a n op in
            op 0 == if 0 ret end
            op SW-SIZE >= op SW-COUNT <= and not if
                tok @ d locals nlocals @ find-in 0 let-access
                op SW-ELEM-SET == if "-rot" let-call elif op SW-SET == op SW-ELEM >= or if "swap" let-call end
            end
            a n find-name
            let e in
                e if e 32 + @ dup 1 == swap 4 >= or else 0 end not if 3 a n lg-op end
                e if e call-entry 1 ret end
            end
            a n sw-read drop ft-struct
            tok @ tok-len @
            tok a ! tok-len n !
            add-ref-plain
            tok-len swap ! tok swap !
            rc-st? if 7 a n rc-name rc-put else "    call " type a n put-name nl end
            1
        end
    end
end

#ct-let-kind-of [* | n] -> [* | kind]
# As let-kind-of, in compile-time code; the local ct-floc.
word ct-let-kind-of
    tok-len @
    let n old in
        tok-len n ! ct-find-local tok-len old !
        -1 == if -1 ret end
        ct-floc @ 8 * cg-lflags + @
        dup 3 band 1 == if 8 shr 1 - else drop -1 end
    end
end

#ct-let-field [*] -> [* | flag]
# As let-field, in compile-time code.
word ct-let-field
    &ct-let-kind-of lf-find
    let d s in
        d 0 < if 0 ret end
        d s lf-name
        let a n op in
            op 0 == if 0 ret end
            op SW-SIZE >= op SW-COUNT <= and not if
                tok-len @ tok-len d ! ct-find-local 0 ct-let-access tok-len swap !
                op SW-ELEM-SET == if "-rot" ct-let-call elif op SW-SET == op SW-ELEM >= or if "swap" ct-let-call end
            end
            a n find-name
            let e in
                tok @ tok-len @
                tok a ! tok-len n !
                e if e pv-cop-ref e ct-word-ref else
                    a n pv-cop-add
                    a n sw-ask
                    26 a n ct-str cg-op
                end
                tok-len swap ! tok swap !
            end
            1
        end
    end
end

# ---- What is wrong with a name

#sr-tb-fields [* | struct] -> [*]
# " (it has x, y)", the first of the struct's fields' names.
word sr-tb-fields
    sr-ent dup 40 + @ swap 48 + @
    let first n in
        " (it has " tb-append
        n 0 == if "none" tb-append end
        n 12 min for i in
            i if ", " tb-append end
            first i + sf-ent dup @ swap 8 + @ tb-append
        end
        n 12 > if ", ..." tb-append end
        ')' tb-byte
    end
end

#sf-wrong [*, struct, pre, pre_n, addr, n | op] -> [*]
# Why the struct has no word of that form for the path (pre: the name's
# text before it), appended to ct-tb.
word sf-wrong
    let s p pn a n op in
        s sr-ent dup @ swap 8 + @
        let sa sn in
            s sr-ent 48 + @ for i in
                s sr-ent 40 + @ i + sf-ent dup 8 + @
                let f fn in
                    fn n < if f @ fn a fn s= a fn + c@ '.' == and else 0 end if
                        f 48 + @ 0 != f 40 + @ 0 < and if
                            f 48 + @ 1 - p pn fn + 1 + a fn + 1 + n fn - 1 - op sf-wrong ret
                        end
                        "'" tb-append p pn fn + tb-append
                        f 48 + @ if "' is an array of structs: '" tb-append p pn fn + tb-append "[]' is an element's address" else
                        "' is no struct: it has no fields" end tb-append ret
                    end
                    fn n == if f @ fn a n s= else 0 end if
                        f 40 + @ 0 >= op SW-SET <= and if
                            "'" tb-append p pn n + tb-append "' is an array: its elements are '" tb-append
                            p pn n + tb-append
                            f 32 + @ if op SW-SET == if '!' else '@' end tb-byte end
                            "[]'" tb-append ret
                        end
                        f 40 + @ 0 < op SW-COUNT >= and if
                            "'" tb-append p pn n + tb-append "' is no array" tb-append ret
                        end
                        f 48 + @ if
                            f 48 + @ 1 - sr-ent
                            let r in
                                "'" tb-append p pn n + tb-append f 40 + @ 0 >= if "' is an array of structs" else
                                "' is a " tb-append r @ r 8 + @ tb-append " inside '" tb-append sa sn tb-append "'" end tb-append
                                ": use '" tb-append p pn n + tb-append
                                r 48 + @ op SW-SET <= and if
                                    "." tb-append r 40 + @ sf-ent dup @ swap 8 + @ tb-append
                                    op SW-SET == if '!' else '@' end tb-byte "' or '" tb-append p pn n + tb-append
                                end
                                op SW-SET > if "[]'" else ".addr'" end tb-append
                            end
                            ret
                        end
                        op 0 == f 32 + @ 0 != and if
                            "'" tb-append p pn n + tb-append "' is a field of '" tb-append sa sn tb-append "': use '" tb-append
                            p pn n + tb-append "@', '" tb-append p pn n + tb-append "!' or '" tb-append
                            p pn n + tb-append ".addr'" tb-append ret
                        end
                        "the field '" tb-append p pn n + tb-append
                        "' has no @ or ! (its width is not 1, 2, 4 or 8 bytes): '" tb-append
                        p pn n + tb-append op SW-SET > if "[]" else ".addr" end tb-append "' is its address" tb-append
                        ret
                    end
                end
            end
            "the struct '" tb-append sa sn tb-append "' has no field '" tb-append a n tb-append "'" tb-append
            s sr-tb-fields
        end
    end
end

#sw-help [*, addr | n] -> [*]
# A name that is no word but begins with a struct's: a help saying what is
# wrong with it.
word sw-help
    2dup sw-split
    let a n m op in
        m 1 -
        while dup 0 > do
            a over + c@ '.' == if
                a over sr-find
                let s in
                    s 0 >= if
                        1 + dup a + swap m swap -
                        let f fn in
                            fn 0 == if ret end
                            ct-tb-n @
                            s a f a - f fn op sf-wrong
                            tb-take str-text help+
                        end
                        ret
                    end
                end
            end
            1 -
        end
        drop
    end
end
