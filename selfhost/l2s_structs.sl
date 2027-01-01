# l2s's structs: what each struct, cstruct and cunion read is made of, kept
# after its words are made: the types of the fields of structs read later,
# the words made when they are first used, the kinds of all of them,
# --emit-structs and the program's model read it.
#
# A struct is an id into sr-tab (StructRec), a field one into sf-tab (FieldRec).

import lang/short_circuit.sl
global sr-tab
global sr-n
global late-gen         # goes up with each struct that is read or taken back (see LateField)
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

[* | id:int] -> [* | struct:StructRec]
inline word sr-ent StructRec.size * sr-tab @ + end
[* | id:int] -> [* | field:FieldRec]
inline word sf-ent FieldRec.size * sf-tab @ + end

# Room for one more record of that size in the table (the variables of its
# address, its count and its room).
[*, table:ptr, n:ptr, cap:ptr | size:int] -> [*]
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

# 0 to 255.
[*, addr:ptr | n:int] -> [* | hash:int]
word sr-hash 0xcbf29ce484222325 -rot fnv-bytes dup 32 shr bxor 255 band end

# The cell of the name's hash chain.
[*, addr:ptr | n:int] -> [* | addr:ptr]
word sr-bucket sr-hash 8 * sr-buckets @ + end

# The struct of that name, the last one read (-1: none).
[*, addr:ptr | n:int] -> [* | id:int]
word sr-find
    let a n in
        sr-n @ 0 == if -1 ret end
        a n sr-bucket @
        while dup do
            1 - dup sr-ent dup StructRec.name@ swap StructRec.name_len@ a n s= if ret end
            sr-ent StructRec.prev@
        end
        1 -
    end
end

# The fields added from here on are the next struct's.
[*] -> [*]
word sr-begin sf-first sf-n @ ! end

# A field of the struct being read (struct: the one it is, -1: none).
[*, addr:ptr, n:int, offset:int, size:int, access:int, count:int, struct:int, type:ptr | type_n:int] -> [*]
word sf-add
    let a n off size acc count st ta tn in
        sf-tab sf-n sf-cap FieldRec.size sr-room
        sf-n @ sf-ent
        let f:FieldRec in
            a f.name! n f.name_len! off f.off! size f.bytes! acc f.access! count f.count!
            st 1 + f.struct! ta f.type! tn f.type_len! file @ f.file! 0 f.lazy! 0 f.open!
            0 f.value! 0 f.value_len!
        end
        sf-n sf-n @ 1 + !
    end
end

# The first token of a cfield's type.
[*, addr:ptr | n:int] -> [*]
word sf-ctype
    let a n in
        sf-ta a ! sf-tn n ! sf-st -1 !
        sf-acc
        n 0 > and-if a n + 1 - u8@ '*' == end if 1 else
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

# The cfield's type goes on up to the token.
[*] -> [*]
word sf-ctype-end
    tok @ tok-len @ + sf-ta @ -
    dup sf-tn @ > over 256 < and if sf-tn swap ! else drop end
end

# The size of a whole field.
[* | field:FieldRec] -> [* | bytes:int]
word sf-size dup FieldRec.bytes@ swap FieldRec.count@ dup 0 < if drop else * end end

# The array of open length the struct ends in (0: none).
[* | struct:int] -> [* | field:FieldRec]
word sr-open
    sr-ent let s:StructRec in
        s.count@ 0 == if 0 ret end
        s.first@ s.count@ + 1 - sf-ent dup FieldRec.open@ if ret end drop
        0
    end
end

# The array at the struct's end S.size_for makes room for: one of open length, or
# of a COUNT of 0, as cimport makes of C's flexible array member (0: none).
[* | struct:int] -> [* | field:FieldRec]
word sr-spare
    sr-ent let s:StructRec in
        s.count@ 0 == if 0 ret end
        s.first@ s.count@ + 1 - sf-ent dup FieldRec.count@ if drop 0 end
    end
end

# The struct being read is done (its name struct-name).
[*, size:int, align:int | form:int] -> [*]
word sr-end
    let size align form in
        sr-buckets @ not if sr-buckets 2048 halloc ! sr-buckets @ 2048 0 fill-bytes end
        sr-tab sr-n sr-cap StructRec.size sr-room
        struct-name @ struct-name-len @ sr-bucket sr-n @ sr-ent
        let b s:StructRec in
            struct-name @ s.name! struct-name-len @ s.name_len! size s.bytes! align s.align! form s.form!
            sf-first @ s.first! sf-n @ sf-first @ - s.count!
            b @ s.prev!
            gen-at GenAt.file@ s.file! gen-at GenAt.line@ s.line! 0 s.letname!
            # (where its words are made: its name, or the token ct-struct-record ran at)
            form 3 == if gen-at GenAt.at@ else struct-name @ end s.at!
            sr-n sr-n @ 1 + ! late-gen 1 +! late-gen @ s.born!
            b sr-n @ !
        end
        struct-name @ struct-name-len @ sr-n @ kd-struct
        ty-last struct-name @ ! ty-last-n struct-name-len @ ! ty-last-f file @ !
    end
end

# The kind of a struct's address.
[* | struct:int] -> [* | kind:int]
word sr-kind
    sr-ent dup StructRec.name@ swap StructRec.name_len@ kd-find
    dup 0 >= and-if dup kd-form 5 == end not if drop K-PTR end
end

# The kind of the value a field (or an array's element) holds; of a struct
# in it, its address's.
[* | field:FieldRec] -> [* | kind:int]
word sf-kind
    dup FieldRec.type@ over FieldRec.type_len@ 0
    let f:FieldRec a n star in
        f.struct@ if f.struct@ 1 - sr-kind ret end
        # (code: a quotation, or a word's address)
        n 0 > and-if a u8@ '(' == end if
            "Quot" f.file@ kd-resolve dup 0 >= and-if dup kd-form 5 == end not if drop K-PTR end ret
        end
        n 4 > and-if a 4 "ptr(" s= end if K-CODE ret end
        while n 0 > if a n + 1 - u8@ dup '*' == over 33 < or else 0 0 end do
            '*' == if 1 star+! end
            -1 n+!
        end
        drop
        n 7 > and-if a 6 "struct" s= a 6 + u8@ 33 < and end if
            6 a+! -6 n+!
            while n 0 > and-if a u8@ 33 < end do 1 a+! -1 n+! end
        end
        star 1 > if K-PTR ret end
        star f.lazy@ or not if a n 0 kd-type-kind ret end
        a n f.file@ kd-resolve
        let k in
            star if k 0 >= and-if k kd-form 5 == end if k else K-PTR end ret end
            k 0 < if a n 0 kd-type-kind else k end
        end
    end
end

# ---- Reading a field
#
# `field NAME [TYPE [COUNT]]`: TYPE a number of bytes (8 when there is none), a type (i8 ... f64), a
# struct read before, NAME* (a pointer to a struct, which may come later)
# or a kind of one cell, or one of two cells K with words K@ and K!.

# The error whose text begins at s in ct-tb, with the tail, at the token.
[*, s:int, tail:ptr | tail_n:int] -> [*]
word sf-error
    tb-append tb-take str-text tok-fail
end

# The token is no type of the field.
[*, addr:ptr | n:int] -> [*]
word sf-type-error
    tok @ tok-len @ file @ kd-resolve
    ct-tb-n @
    let fa fn k s in
        k 0 >= if
            s "[parser-struct-invalid] the field '" tb-append fa fn tb-append "' of '" tb-append
            struct-name @ struct-name-len @ tb-append "' cannot be a '" tb-append tok @ tok-len @ tb-append
            "': it takes " tb-append k kd-cells tb-dec
            " cells" tb-append
            k K-STR == if ": import str.sl, which has the words for it" elif k kd-cells 2 == if
                ", and there are no words " tb-append tok @ tok-len @ tb-append "@ and " tb-append
                tok @ tok-len @ tb-append "!"
            else "" end
            sf-error ret
        end
        "[parser-struct-invalid] invalid type '" tb-append tok @ tok-len @ tb-append
        "' of the field '" tb-append fa fn tb-append "' in struct '" tb-append struct-name @ struct-name-len @ tb-append "'" tb-append
        tok @ tok-len @ kd-tb-zero if s "" sf-error ret end
        ": a number of bytes, a type (i8 u8 i16 u16 i32 u32 i64 u64 ptr f32 f64), a struct, NAME* or a kind" tb-append
        tok @ tok-len @ kd-tb-near
        tok @ tok-len @ std-type-hint
        s "" sf-error
    end
end

# A word is named so with the suffix.
[*, addr:ptr, n:int, suffix:ptr | suffix_n:int] -> [* | bool]
word sf-word?
    2swap
    ct-tb-n @
    let xa xn a n s in
        a n tb-append xa xn tb-append s tb-take str-text find-name 0 !=
    end
end

# NAME(TYPE ...) of a type of one cell that takes types, one of them not read
# yet.
[*, addr:ptr | n:int] -> [* | bool]
word sf-later-part?
    2dup kd-bracket let a n i in
        i 0 == or-if i n == or-if a n + 1 - u8@ ')' != end end if 0 ret end
        a i file @ kd-resolve dup 0 < if drop 0 ret end
        dup kd-takes 0 != swap kd-cells 1 == and
    end
end

# The token as a field's type: its size, how it is read and written, the
# struct it is (an id, -1: none), whether it is one of the types whose words
# are made when they are used.
[*] -> [*, size:int, access:int, struct:int, new:int | ok:bool]
word sf-type
    field-width if -1 0 1 ret end
    2drop
    kd-init
    tok @ tok-len @
    let a n in
        n 1 > and-if a n + 1 - u8@ '*' == end if 8 1 -1 1 1 ret end
        a n file @ kd-resolve
        let k in
            k 0 >= and-if a n struct-name @ struct-name-len @ s= not end if
                # (a variant's record is not in the struct: its address is)
                k kd-ent Kind.struct@ dup if 1 - dup pm-variant? not if dup sr-ent StructRec.bytes@ 0 rot 1 1 ret end end drop
                k kd-cells 1 == if 8 1 -1 1 1 ret end
                # (one of two cells with words that read and write it)
                k kd-cells 2 == if a n "@" sf-word? and-if a n "!" sf-word? end if 16 9 -1 1 1 ret end end
            end
        end
        # (a struct whose name is another kind's)
        a n sr-find dup 0 >= if dup sr-ent StructRec.bytes@ 0 rot 1 1 ret end drop
        # (`List(Person)` of a struct that comes later, as `Person*` may)
        a n sf-later-part? if 8 1 -1 1 1 ret end
    end
    0 0 0 0 0
end

# The type an address leads to, without its `*`s: whether there is one of that name.
[*, a:ptr, n:int | f:File] -> [* | bool]
word sf-pointee-known?
    let a n f:File in
        while n 0 > and-if a n + 1 - u8@ '*' == end do -1 n+! end
        # (`char*`: a C string, which a debugger shows as one)
        a n "char" s= if 1 ret end
        tok @ tok-len @ let t tn in
            tok a ! tok-len n !
            field-width let size acc ok in
                tok t ! tok-len tn !
                ok or-if a n f kd-resolve 0 >= end or-if a n sr-find 0 >= end
            end
        end
    end
end

# That is, when all is read: a field's `Map(str Row)` of which there is no Row is an
# error there, and so is `Row*`.
[* | f:FieldRec] -> [*]
word sf-later-known
    let f:FieldRec in
        f.lazy@ f.struct@ 0 == and and-if f.type_len@ 1 > end and-if f.file@ own-file? end not if ret end
        f.type@ f.type_len@ f.file@
        let a n g:File in
            # (a type that compile-time code gave has no place in a file)
            a g.start@ < a g.end@ >= or if ret end
            a n + 1 - u8@ '*' == let star in
            star if a n g sf-pointee-known? if ret end
            else
                n 3 > and-if a n + 1 - u8@ ')' == end and-if a u8@ '(' != end and-if a 4 "ptr(" s= not end not if ret end
                a n g kd-resolve 0 >= if ret end
                a n sr-find 0 >= if ret end
            end
            g a file-line-of ct-tb-n @
            let line s in
                "[parser-struct-invalid] invalid type '" tb-append a n tb-append "' of the field '" tb-append
                f.name@ f.name_len@ tb-append "'" tb-append
                star if ": there is no type of that name" tb-append
                elif 0 n for i in a i + u8@ '*' == if drop 1 end end if
                    ": in the brackets of a type a struct's address is the struct's name, without `*`" tb-append
                else
                    ": a name in its brackets is no type" tb-append
                end
                dg-col a col-of ! dg-len n ! dg-line line !
                s tb-take str-text 0 0 g line fail-at
            end
            end
        end
    end
end
[*] -> [*]
word sf-types-known
    kd-off @ if ret end
    sf-n @ for i in i sf-ent sf-later-known end
end

# The bracket at p holds an effect (`ptr(int -> int)`), no type (`ptr(float)`).
[* | p:ptr] -> [* | bool]
word sf-arrow?
    0 let p open in
        while p src-end @ < do
            p u8@
            match
                ['('] => 1 open+!
                [')'] => -1 open+! open 0 == if 0 ret end
                ['-'] => p 1 + u8@ '>' == if 1 ret end
                [_] =>
            end
            1 p+!
        end
        0
    end
end

# `(int int -> int)`, a quotation with that effect, or `ptr(int -> int)`, a
# word's address: its text, the token its last one (0 0: the token starts none).
[*] -> [*, addr:ptr | n:int]
word sf-code-type
    tok @ 0
    let from depth in
        "ptr" tok= and-if from 3 + u8@ '(' == and-if from 3 + sf-arrow? end end if token
        elif "(" tok= not if 0 0 ret end
        begin
            "(" tok= if 1 depth+! end
            ")" tok= if -1 depth+! end
            depth 0 == if break end
            token
            tok-len @ 0 == if
                "[parser-struct-invalid] a field's `(` has no closing `)`" fail
            end
        again
        from tok @ tok-len @ + from -
    end
end

# The count after a field's type, read when there is one: a number, or a
# const that is one (0: what stands there is no count).
[*] -> [*, count:int | given:bool]
word field-count
    peek-token let a n in
        n 0 == if 0 0 ret end
        a u8@ digit-value 10 < if token parse-number not if drop 0 end 1 ret end
        a n find-name as Entry let e:Entry in
            e if e.kind@ 1 != else 1 end if 0 0 ret end
            token tok @ tok-len @ let t tn in
                # (a const's value is a token's text, maybe another const's
                # name; its own ends nowhere)
                16 for
                    e and-if e.kind@ 1 == end not if break end
                    tok e.body@ ! tok-len e.body_n@ !
                    tok @ tok-len @ find-name as Entry e!
                end
                parse-number not if drop 0 end
                tok t ! tok-len tn !
            end
            1
        end
    end
end

# `field NAME TYPE ...`, the last one: an array of as many as there is room for
# (FieldRec.open).  The struct's size is that without them.

# "'S' ends in 'F ...', an array of open length", appended to ct-tb, for the
# struct sr-open found the field of.
[* | field:FieldRec] -> [*]
word sf-tb-open
    let f:FieldRec in
        " ends in '" tb-append f.name@ f.name_len@ tb-append "', an array of open length" tb-append
    end
end

# An error at the token, a field's name: it comes after the array of open
# length (1; 0: it does not).
[*, addr:ptr | n:int] -> [* | bool]
word sf-after-open?
    sf-n @ sf-first @ == if 2drop 0 ret end
    sf-n @ 1 - sf-ent let fa fn f:FieldRec in
        f.open@ not if 0 ret end
        ct-tb-n @ "[parser-struct-invalid] the field '" tb-append fa fn tb-append "' of '" tb-append
        struct-name @ struct-name-len @ tb-append "' comes after '" tb-append f.name@ f.name_len@ tb-append
        " ...'" tb-append "; an array of open length is the last field" sf-error
    end
    1
end

# An error at the token, the field's type (struct: the one it is, -1: none): one
# that ends in an array of open length has no size of its own (1; 0: it does not).
[*, addr:ptr, n:int | struct:int] -> [* | bool]
word sf-holds-open?
    dup 0 < if 2drop drop 0 ret end
    dup sr-open let fa fn st f in
        f 0 == if 0 ret end
        ct-tb-n @ "[parser-struct-invalid] the field '" tb-append fa fn tb-append "' of '" tb-append
        struct-name @ struct-name-len @ tb-append "' cannot be a '" tb-append
        st sr-ent dup StructRec.name@ swap StructRec.name_len@ tb-append "': it" tb-append
        f sf-tb-open "; keep its address (" tb-append
        st sr-ent dup StructRec.name@ swap StructRec.name_len@ tb-append "*)" sf-error
    end
    1
end

# The next token is `...`, read.
[*] -> [* | bool]
word open-count?
    peek-token "..." s= dup if token end
end

# `= VALUE` after a field, read: what the field read last has when a `Struct{ ... }` does
# not give it: one token, a list `[ ... ]` or a struct `T{ ... }`, kept as it is written.
[*] -> [*]
word field-value
    peek-token "=" s= not if ret end
    token token
    sf-n @ 1 - sf-ent let f:FieldRec in
        tok-len @ 0 == "end" tok= or "field" tok= or "cfield" tok= or if
            ct-tb-n @ "[parser-struct-invalid] the field '" tb-append f.name@ f.name_len@ tb-append
            "' needs a value after `=`" sf-error ret
        end
        peek-token "{" s= let braces in
            "[" tok= braces or not if tok @ f.value! tok-len @ f.value_len! ret end
            ct-tb-n @ 0 let s depth in
                begin
                    tok-len @ 0 == if break end
                    tok @ tok-len @ tb-append " " tb-append
                    "[" tok= "{" tok= or if 1 depth+! end
                    "]" tok= "}" tok= or if 1 depth-! depth 0 == if break end end
                    token
                again
                s tb-take str-text f.value_len! f.value!
            end
        end
    end
end

# A struct's field, its name the token, read: the field at the offset off
# added, the offset after it.
[* | off:int] -> [* | off:int]
word field-read
    tok @ tok-len @
    let off fa fn in
        sf-n @ sf-first @ - for i in
            sf-first @ i + sf-ent dup FieldRec.name@ swap FieldRec.name_len@ fa fn s= if
                ct-tb-n @ "[parser-struct-invalid] the field '" tb-append fa fn tb-append "' is in struct '" tb-append
                struct-name @ struct-name-len @ tb-append "' twice" sf-error off ret
            end
        end
        fa fn sf-after-open? if off ret end
        # (no type: 8 bytes, a cell of which nothing is known)
        peek-token let a n in a n "field" s= or-if a n "end" s= a n "=" s= or end end if
            fa fn off 8 1 -1 -1 "8" sf-add
            sf-n @ 1 - sf-ent 0 FieldRec.lazy!
            field-value
            off 8 + ret
        end
        token
        sf-code-type
        let ta tn in
        tn if 8 1 -1 1 1 else
            # (`field friends List(Person)` in Person: the struct's own name is a type)
            peek-token "(" s= if struct-name @ struct-name-len @ 0 kd-struct 0 kd-token-brackets end
            sf-type
        end
        let size acc st new ok in
            ok not if fa fn sf-type-error off ret end
            fa fn st sf-holds-open? if off ret end
            fa fn off size acc -1 st tn if ta tn else tok @ tok-len @ end sf-add
            sf-n @ 1 - sf-ent new FieldRec.lazy!
            open-count? if
                sf-n @ 1 - sf-ent dup 0 FieldRec.count! dup 1 FieldRec.lazy! 1 FieldRec.open!
                off ret
            end
            field-count if
                let count in
                    count 0 <= if
                        ct-tb-n @ "[parser-struct-invalid] the field '" tb-append fa fn tb-append "' of '" tb-append
                        struct-name @ struct-name-len @ tb-append "' needs a positive count, got " tb-append
                        tok @ tok-len @ sf-error off ret
                    end
                    sf-n @ 1 - sf-ent dup count FieldRec.count! 1 FieldRec.lazy!
                    size count * size!
                end
            else drop end
            field-value
            off size +
        end
        end
    end
end

# ct-struct-record [*, name:any, size:any | fields:any] -> [*]: the name's struct, a list
# of maps of its fields (name, offset, type: as `field NAME TYPE` has it).
# Its fields' words are made as those of a `struct`, its kind a pointer.
[*] -> [*]
word b-struct-record
    2 cpop-kind "[ct-argument-type] ct-struct-record: the size must be an integer" 0 cpop-int-as "ct-struct-record" cpop-string-for
    tok @ tok-len @ gen-at GenAt.at@ gen-at GenAt.file@ gen-at GenAt.line@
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
                        fname str-text st sf-holds-open? if tok t ! tok-len tn ! ret end
                        fname str-text off fsize acc -1 st type str-text sf-add
                        sf-n @ 1 - sf-ent new FieldRec.lazy!
                    end
                    tok t ! tok-len tn !
                end
            end
        end
        size 8 3 sr-end
        gen-at ga GenAt.at! gen-at gf GenAt.file! gen-at gl GenAt.line!
    end
end

# --emit-structs: `struct NAME SIZE ALIGN FORM`, then a line a field,
# `field NAME.FIELD OFFSET SIZE COUNT TYPE` (SIZE of all its elements,
# COUNT - when it is no array, ... and one's SIZE when its length is open), on stdout.
[*] -> [*]
word sr-emit
    sr-n @ for i in
        ct-tb-n @ i sr-ent
        let t s:StructRec in
            "struct " tb-append s.name@ s.name_len@ tb-append ' ' tb-byte
            s.bytes@ tb-dec ' ' tb-byte s.align@ tb-dec ' ' tb-byte s.form@ sr-form-name tb-append '\n' tb-byte
            s.count@ for j in
                s.first@ j + sf-ent
                let f:FieldRec in
                    "field " tb-append s.name@ s.name_len@ tb-append '.' tb-byte f.name@ f.name_len@ tb-append ' ' tb-byte
                    f.off@ tb-dec ' ' tb-byte f.open@ if f.bytes@ else f sf-size end tb-dec ' ' tb-byte
                    f.open@ if "..." tb-append elif f.count@ 0 < if '-' tb-byte else f.count@ tb-dec end ' ' tb-byte
                    f.type@ f.type_len@ tb-append '\n' tb-byte
                end
            end
            1 ct-tb t + ct-tb-n @ t - write-all
            ct-tb-n t !
        end
    end
end

[* | form:int] -> [*, addr:ptr | n:int]
word sr-form-name
    match [0] => "struct" [1] => "cstruct" [2] => "cunion" [_] => "record" end
end


# ---- The words made when they are used
#
# Each form of a field's words that is not made with the struct (gen-fields:
# those of a plain field of a struct, and a cstruct's 8-byte ones) is
# defined at the input's end when a word calls it, or run by compile-time
# code from a text of its own (sw-late).  A word the program defines of
# that name is the one called.  A global's NAME@ and NAME-! (gvars.sl) are made
# so too.

global sw-op            # the form of the name read last (see sw-split), the field, its
global sw-f             # offset from the struct's address (through the structs it is in)
global sw-off           # and that struct (an id); no field (0): S.[]
global sw-s
global sw-g             # the global whose NAME@ or NAME-! was read last (an Entry)

[*] -> [* | int]
inline word SW-GET 1 end        # S.f@
[*] -> [* | int]
inline word SW-SET 2 end        # S.f!
[*] -> [* | int]
inline word SW-ADDR 3 end       # S.f.addr
[*] -> [* | int]
inline word SW-SIZE 4 end       # S.f.size
[*] -> [* | int]
inline word SW-OFFSET 5 end     # S.f.offset
[*] -> [* | int]
inline word SW-COUNT 6 end      # S.f.count
[*] -> [* | int]
inline word SW-ELEM 7 end       # S.f[]
[*] -> [* | int]
inline word SW-ELEM-GET 8 end   # S.f@[]
[*] -> [* | int]
inline word SW-ELEM-SET 9 end   # S.f![]
[*] -> [* | int]
inline word SW-NTH 10 end       # S.[]
[*] -> [* | int]
inline word SW-GLOBAL 11 end    # a global's NAME@
[*] -> [* | int]
inline word SW-ROOM 12 end      # S.size_for
[*] -> [* | int]
inline word SW-ADD 13 end       # p.f+! (or p.f-!) of a let name: p.f@, an add, p.f!
[*] -> [* | int]
inline word SW-LESS 14 end      # a global's NAME-!

# The text is longer than the end and ends with it.
[*, addr:ptr, n:int, end:ptr | end_n:int] -> [* | bool]
word sw-ends?
    let a n e en in n en > and-if a n + en - en e en s= end end
end

# The form a name has by its end and the length before it (0: none).
[*, addr:ptr | n:int] -> [*, n:int | op:int]
word sw-split
    let a n in
        n 3 < if n 0 ret end
        a n + 1 - u8@
        let c in
            c '@' == if n 1 - SW-GET ret end
            c '!' == if n 1 - SW-SET ret end
            c ']' == if
                a n "@[]" sw-ends? if n 3 - SW-ELEM-GET ret end
                a n "![]" sw-ends? if n 3 - SW-ELEM-SET ret end
                a n "[]" sw-ends? if n 2 - SW-ELEM ret end
                n 0 ret
            end
            c 'r' == if
                a n ".addr" sw-ends? if n 5 - SW-ADDR ret end
                a n ".size_for" sw-ends? if n 9 - SW-ROOM ret end
            end
            c 'e' == if a n ".size" sw-ends? if n 5 - SW-SIZE ret end end
            c 't' == if
                a n ".offset" sw-ends? if n 7 - SW-OFFSET ret end
                a n ".count" sw-ends? if n 6 - SW-COUNT ret end
            end
        end
        n 0
    end
end

# The field of the struct the path (f, or f.g of a struct f in it, ...)
# names (0: none), its offset added to sw-off.
[*, struct:int, addr:ptr | n:int] -> [* | field:FieldRec]
word sf-walk
    let s a n in
        s sr-ent StructRec.count@ for i in
            s sr-ent StructRec.first@ i + sf-ent
            dup FieldRec.name_len@
            let f:FieldRec fn in
                fn n <= and-if f.name@ fn a fn s= end if
                    fn n == if sw-off sw-off @ f.off@ + ! f ret end
                    a fn + u8@ '.' == f.struct@ 0 != and f.count@ 0 < and if
                        f.struct@ 1 - a fn + 1 + n fn - 1 - sf-walk
                        dup if sw-off sw-off @ f.off@ + ! ret end
                        drop
                    end
                end
            end
        end
        0
    end
end

# The field has a word of that form.
[*, field:FieldRec | op:int] -> [* | bool]
word sf-has?
    let f:FieldRec op in
        f.open@ op SW-SIZE == op SW-COUNT == or and if 0 ret end
        op SW-ADDR >= op SW-OFFSET <= and if 1 ret end
        op SW-COUNT >= f.count@ 0 >= != if 0 ret end
        op SW-COUNT == op SW-ELEM == or if 1 ret end
        f.access@ 0 !=
    end
end

# The form of a global's word made when it is used: NAME@ or NAME-!.
[*] -> [* | bool]
word sw-global-op? sw-op @ dup SW-GLOBAL == swap SW-LESS == or end

# The global of gvars.sl whose NAME@ the name is (0: of none).
[*, addr:ptr | n:int] -> [* | global:Entry]
word sw-global
    1 -
    let a n in
        n 1 < if 0 ret end
        a n + u8@ '@' != if 0 ret end
        a n sw-global-named
    end
end

# The global of gvars.sl whose NAME-! the name is (0: of none).
[*, addr:ptr | n:int] -> [* | global:Entry]
word sw-global-less
    2 -
    let a n in
        n 1 < if 0 ret end
        a n + u8@ '-' == and-if a n + 1 + u8@ '!' == end not if 0 ret end
        a n sw-global-named
    end
end

# The global of gvars.sl of that name (0: it is none): an :asm word
# NAME with a NAME+! beside it (an eval's are calls of the program's).
[*, addr:ptr | n:int] -> [* | global:Entry]
word sw-global-named
    let a n in
        a n find-name
        let e:Entry in
            e 0 == if 0 ret end
            e.flags@ 16 band 0 == e.asmtext@ 0 == or if 0 ret end
            a n "+!" sf-word? if e else 0 end
        end
    end
end

# The name as a word of a struct's field: its form (0: it is none), with
# sw-f, sw-off, sw-s and sw-op.  The longest struct's name that begins it
# and has the field.  A global's NAME@ and NAME-! are too (SW-GLOBAL and
# SW-LESS, with sw-g).
[*, addr:ptr | n:int] -> [* | op:int]
word sw-read
    sw-op 0 !
    2dup sw-global dup if sw-g! 2drop SW-GLOBAL dup sw-op! ret end drop
    2dup sw-global-less dup if sw-g! 2drop SW-LESS dup sw-op! ret end drop
    sr-n @ 0 == if 2drop 0 ret end
    2dup sw-split
    let a n m op in
        op 0 == if 0 ret end
        op SW-ELEM == and-if a m 1 - + u8@ '.' == end if
            a m 1 - sr-find dup 0 < if drop 0 ret end
            dup sr-open if drop 0 ret end
            sw-s swap ! sw-f 0 ! sw-off 0 ! sw-op SW-NTH ! SW-NTH ret
        end
        op SW-ROOM == if
            a m sr-find dup 0 < if drop 0 ret end
            dup sr-spare 0 == if drop 0 ret end
            sw-s swap ! sw-f 0 ! sw-off 0 ! sw-op SW-ROOM ! SW-ROOM ret
        end
        m 1 -
        let k in
            while k 0 > do
                a k + u8@ '.' == if a k sr-find else -1 end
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
                -1 k+!
            end
        end
        0
    end
end

# The body of the word sw-read read, appended to ct-tb.
[*] -> [*]
word sw-text
    sw-f @ sw-off @ sw-op @
    let f:FieldRec off op in
        op SW-GLOBAL == if sw-g @ dup Entry.name@ swap Entry.name_len@ tb-append " @" tb-append ret end
        op SW-LESS == if "neg " tb-append sw-g @ dup Entry.name@ swap Entry.name_len@ tb-append "+!" tb-append ret end
        op match
            [4] => f sf-size tb-dec ret
            [5] => off tb-dec ret
            [6] => f.count@ tb-dec ret
            [_] => 0 drop
        end
        op SW-ROOM == if sw-s @ sr-spare FieldRec.bytes@ sw-tb-times sw-s @ sr-ent StructRec.bytes@ tb-dec " +" tb-append ret end
        op SW-NTH == if sw-s @ sr-ent StructRec.bytes@ sw-tb-times "+" tb-append ret end
        # (the address)
        op SW-SET == if
            f.access@ 9 == if off if "rot " tb-append off tb-dec " + -rot " tb-append end f sw-tb-pair '!' tb-byte ret end
            off 0 == if f.access@ field-store tb-append ret end
            "swap " tb-append
        end
        op SW-ELEM-SET == if f.access@ 9 == if "2swap " else "-rot " end tb-append end
        op SW-ELEM >= if f.bytes@ sw-tb-times "+ " tb-append end
        off if off tb-dec " + " tb-append end
        f.access@ 9 == if
            op SW-ELEM-SET == if "-rot " tb-append f sw-tb-pair '!' tb-byte end
            op SW-GET == op SW-ELEM-GET == or if f sw-tb-pair '@' tb-byte end
            ret
        end
        op SW-SET == op SW-ELEM-SET == or if "swap " tb-append f.access@ field-store tb-append ret end
        op SW-GET == op SW-ELEM-GET == or if f.access@ field-load tb-append end
    end
end

# The name of the kind of two cells the field has (its words are that one's
# @ and !).
[* | f:FieldRec] -> [*]
word sw-tb-pair dup FieldRec.type@ swap FieldRec.type_len@ tb-append end

# The index on top times the size.
[* | size:int] -> [*]
word sw-tb-times dup 1 == if drop else tb-dec " * " tb-append end end

global sw-from          # the references looked through (refs), and how many structs there
global sw-seen          # were then
global sw-asked         # the words compile-time code names (Text),
global sw-askn          # defined too, for the checks: how many, the room for them, and
global sw-askc          # how many are done
global sw-askd

# Compile-time code names the word.
[*, addr:ptr | n:int] -> [*]
word sw-ask
    let a n in
        a n sw-read 0 == if ret end
        pv-c? pv-lg @ 0 != and if ft-struct end
        sw-asked sw-askn sw-askc Text.size sr-room
        sw-askn @ Text.size * sw-asked @ + dup a Text.at! n Text.len!
        sw-askn sw-askn @ 1 + !
    end
end

# The next word of a struct's field that is called and not defined: its
# definition's text compiled, at the struct's name (0: there is none).
[*] -> [* | bool]
word sw-define
    while sw-askd @ sw-askn @ < do
        sw-askd @ Text.size * sw-asked @ + dup Text.at@ swap Text.len@
        sw-askd sw-askd @ 1 + !
        let a n in
            a n find-name 0 == if a n sw-read if a n sw-compile 1 ret end end
        end
    end
    sr-n @ sw-seen @ != sw-from @ nrefs @ > or if sw-from 0 ! sw-seen sr-n @ ! end
    while sw-from @ nrefs @ < do
        sw-from @ refs entry
        sw-from sw-from @ 1 + !
        dup Ref.name@ swap Ref.name_len@
        let a n in
            n 1 > and-if a n sw-read end if
                a n find-name 0 == if a n sw-compile 1 ret end
            end
        end
    end
    0
end

# Where a struct's words are made: its name, or the place in a file the name
# came from when compile-time code injected the struct.
[* | r:StructRec] -> [*, at:ptr, file:File | line:int]
word sw-place
    let r:StructRec in
        r.at@ dup if in-cimp? r.at@ addr-file or not end if
            r.at@ addr-place
            let f p in f if p f f p file-line-of ret end end
        end
        r.at@ r.file@ r.line@
    end
end

# The word sw-read read, defined.
[*, addr:ptr | n:int] -> [*]
word sw-compile
    ct-tb-n @
    let a n s in
        # (a global's as if NAME @ or neg NAME+! were written)
        sw-global-op? if "inline " tb-append end
        "word " tb-append a n tb-append " " tb-append sw-text " end\n" tb-append
        s tb-take str-text
        let t tn in
            sw-at
            let at f l in gen-at at GenAt.at! gen-at f GenAt.file! gen-at l GenAt.line! end
            gen-at t GenAt.start! gen-at t tn + GenAt.end!
            t tn compile-late
        end
    end
end

# Where the word sw-read read is made: its struct's name, its global.
[*] -> [*, at:ptr, file:File | line:int]
word sw-at
    sw-global-op? if sw-g @ lw-rec dup Def.shown@ over Def.file@ rot Def.line@ else sw-s @ sr-ent sw-place end
end

# The definition is a struct's own word of that name (made at the struct's
# name).
[* | entry:Entry] -> [* | bool]
word sw-own?
    dup Entry.name@ over Entry.name_len@ sw-read if lw-rec Def.shown@ sw-at 2drop == else drop 0 end
end

global sw-lates         # the words compile-time code has run: 256 cells, each a chain of
                        # entries (as the dictionary's, at 64 the next)

# The word of a struct's field compile-time code runs, no word having the
# name (0: it is none).
[*, addr:ptr | n:int] -> [* | entry:any]
word sw-late
    let a n in
        a n sw-read 0 == if 0 ret end
        sw-lates @ not if sw-lates 2048 halloc ! sw-lates @ 2048 0 fill-bytes end
        a n sr-hash 8 * sw-lates @ +
        let b in
            b @
            # (`before`: the struct, or the global, that it was made of)
            sw-g @ sw-op @ is? [SW-GLOBAL | SW-LESS] not if drop sw-s @ sr-ent StructRec.born@ end let of in
            while dup do
                dup Entry.name@ over Entry.name_len@ a n s= and-if dup Entry.before@ of == end if ret end
                Entry.next@
            end
            drop
            ct-tb-n @ sw-text " end" tb-append tb-take str-text
            Entry.size halloc
            let t tn e:Entry in
                e Entry.size 0 fill-bytes
                a n c-copy e.name! n e.name_len! 6 e.kind! -1 e.label! of e.before!
                b @ e.next! b e !
                cur @ src-end @
                let c se in
                    cur t ! src-end t tn + ! e ct-record cur c ! src-end se !
                end
                e
            end
            end
        end
    end
end

# What a name found so is, where compile-time code has run it before: reading a field
# is what such code does most, and nothing of it need be looked up again.
struct LateField
    field name ptr          # the name's record, as the code has it
    field gen int           # late-gen then
    field entry Entry*      # its word
    field what int          # LATE_...
    field value int
end
const LATE_WORD 0           # the word runs
const LATE_GET 1            # a cell at the address on top, `value` further
const LATE_SET 2            # the same, stored
const LATE_NUMBER 3         # the number `value`
const LATES 1024

global late-fields          # LATES of them, each at a place its name's record gives

[* | name:ptr] -> [* | r:LateField]
word late-field
    late-fields @ 0 == if LATES LateField.size * dup halloc dup late-fields! swap 0 fill-bytes end
    late-fields @ swap 3 shr LATES 1 - band LateField.[]
end

# Notes the word that sw-late has given for the name.
[*, name:ptr | entry:Entry] -> [*]
word late-note
    let name e:Entry in
        name late-field let r:LateField in
            name r.name! late-gen @ r.gen! e r.entry! LATE_WORD r.what! 0 r.value!
            e.name@ e.name_len@ sw-read let op in
                op is? [SW-GET | SW-SET | SW-SIZE | SW-OFFSET | SW-COUNT] not if ret end
                sw-f @ let f:FieldRec in
                    op match
                        [SW-GET] => f.access@ 1 == if LATE_GET r.what! sw-off @ r.value! end
                        [SW-SET] => f.access@ 1 == if LATE_SET r.what! sw-off @ r.value! end
                        [SW-SIZE] => LATE_NUMBER r.what! f sf-size r.value!
                        [SW-OFFSET] => LATE_NUMBER r.what! sw-off @ r.value!
                        [_] => LATE_NUMBER r.what! f.count@ r.value!
                    end
                end
            end
        end
    end
end

# Runs the name's word when it is noted (0: it is not; ct-late finds it).
[* | name:ptr] -> [* | ran:bool]
word late-run?
    let name in
        name late-field let r:LateField in
            r.name@ name == r.gen@ late-gen @ == and not if 0 ret end
            # (another text may be where the record was; and a word of that name defined since)
            name str-text let a n in
                r.entry@ let e:Entry in a n e.name@ e.name_len@ s= not end or-if a n find-name end if 0 ret end
            end
            # (the word itself where its run is told of, or is an error)
            ct-breaks @ tr @ or ct-exec-wanted? or if r.entry@ ct-call 1 ret end
            ct-sp @ ct-floor @ - Value.size / ct-sp @ let depth sp in
                r.what@ match
                    [LATE_GET] =>
                        depth 1 >= and-if sp Value.size - Value.kind@ 0 == end and-if sp Value.size - Value.payload@ 65536 u>= end if
                            sp Value.size - let v:Value in v.payload@ r.value@ + @ v.payload! end 1 ret
                        end
                    [LATE_SET] =>
                        depth 2 >= and-if sp Value.size - Value.kind@ sp Value.size 2 * - Value.kind@ bor 0 == end
                        and-if sp Value.size 2 * - Value.payload@ 65536 u>= end if
                            sp Value.size 2 * - Value.payload@ r.value@ + sp Value.size - Value.payload@ !
                            ct-sp sp Value.size 2 * - !
                            1 ret
                        end
                    [LATE_NUMBER] => r.value@ cpush-int 1 ret
                    [_] =>
                end
            end
            r.entry@ ct-call 1
        end
    end
end

# ---- Fields through a let name (let p:Shape in ... p.pos.x@ ...)

global ct-given         # the values under the next ct-invoke's stack that are its word's
global let-nst          # the let names of the open blocks whose kind has fields

# A let name of that kind was made.
[* | kind:int] -> [*]
word lf-kind
    dup 0 < if drop ret end
    kd-ent dup Kind.access@ if let-nst let-nst @ 1 + ! end
    Kind.struct@
    let s in s if s 1 - sr-ent 1 StructRec.letname! let-nst let-nst @ 1 + ! end end
end

# The token's first dot from that byte on, past its first (-1: none), but for
# the one in the full name of a file's private word, `FILE.sl:NAME`.
[* | at:any] -> [* | dot:any]
word lf-dot
    let i in
        while i tok-len @ < do
            tok @ i + u8@ '.' == if
                i 4 + tok-len @ < and-if tok @ i + 4 ".sl:" s= end not if i ret end
            end
            1 i+!
        end
        -1
    end
end

# The let name before a dot of the token that has a struct's kind: its dot
# and the struct (dot -1: none).  find gives the kind
# of the local the token's first n bytes name (-1: none).
[* | find:ptr(n:int -> kind:any)] -> [*, dot:any | struct:any]
word lf-find
    let find in
        1 lf-dot
        while dup 0 > do
            dup find call
            let k in
                k 0 >= if k kd-ent Kind.struct@ else 0 end
                dup if 1 - ret end
                drop
            end
            1 + lf-dot
        end
        0
    end
end

# The token is a field on a let name whose kind has a word for them
# (ct-kind-fields), and no word itself: that word is run with the name, its
# kind and the text from the dot on; what it injects is read next.
[* | find:ptr] -> [* | bool]
word let-access-word
    let find in
        1 lf-dot
        while dup 0 > do
            dup find call dup 0 >= if dup kd-ent Kind.access@ else 0 end
            let d k w:StrRec in
                w if
                    find-word if 0 ret end
                    w str-text find-name
                    let e:Entry in
                        e and-if e.flags@ 1 band end not if
                            ct-tb-n @
                            "[let-field-unknown] '" tb-append w str-text tb-append "', the word for the fields of a " tb-append
                            k kd-name tb-append ", is no immediate word" tb-append
                            tb-take str-text fail-tok
                        end
                        ct-sp @ >r
                        1 tok @ d ct-str cpush
                        1 k kd-name ct-str cpush
                        1 tok @ d + tok-len @ d - ct-str cpush
                        ct-given 3 !
                        e imm-run
                        ct-sp r> !
                    end
                    1 ret
                end
                d
            end
            1 + lf-dot
        end
        drop 0
    end
end

# ---- A type's name where no word of that name is (ct-type-words)

global tw-code          # the words of the library: for `T {` in code
global tw-const         # and for a const of `T { ... }` or `[ ... ]`
global tw-let           # and for a let with `{ x y }:T` among its names
global tw-let-word      # that let's word (another may bind names too), and how many names
global tw-let-n         # it has before the `{`

# ct-type-words [*, code:any, const:any | let:any] -> [*]: the immediate words run for them.
[*] -> [*]
word b-type-words
    "ct-type-words" cpop-string-for tw-let! "ct-type-words" cpop-string-for tw-const! "ct-type-words" cpop-string-for tw-code!
end

# Runs one of them.
[* | word:ptr] -> [*]
word type-run
    str-text 2dup find-name let a n e:Entry in
        e and-if e.flags@ 1 band end not if
            ct-tb-n @ "[ct-argument-invalid] '" tb-append a n tb-append "', given to ct-type-words, is no immediate word" tb-append
            tb-take str-text fail-tok
        end
        ct-sp @ >r
        e imm-run
        ct-sp r> !
    end
end

# The library that has them is not imported: an error at the token.
[* | const?:bool] -> [*]
word type-missing
    let ofc in
        ct-tb-n @ "[parser-fill-unavailable] " tb-append
        ofc if "a const of a struct or a list" tb-append else
            "'" tb-append tok @ tok-len @ tb-append "{ ... }', a whole struct," tb-append
        end
        " needs `import lang/fill.sl`" tb-append
        tb-take str-text fail-tok
    end
end

# The token is a struct's name and `{` comes next: its library word is run, with the
# name as the current token (0: it is not, nothing done).
[*] -> [* | bool]
word type-word
    peek-token "{" s= not or-if tok @ tok-len @ sr-find 0 < end if 0 ret end
    tw-code @ dup if type-run else drop 0 type-missing end
    1
end

# The token is the `{` of a struct's fields among the names of a word like let: the
# library's word is run, with the word's name and the names before it (let-names).
[*, word:ptr | n:int] -> [*]
word type-let
    tw-let-n! tw-let-word!
    tw-let @ 0 == if "[parser-fill-unavailable] a struct's fields among the names of a 'let' need `import lang/fill.sl`" fail-tok end
    tw-let @ type-run
end

# ct-let-names [*] -> [*, word:any | names:any]: for that word, what it opens the block with
# and the names before the `{`.
[*] -> [*]
word b-let-names
    1 tw-let-word @ dup 0 == if drop "let" ct-str end cpush
    list-make let l in
        tw-let-n @ for i in l 1 let-names @ i 16 * + dup @ swap 8 + @ ct-str list-push end
        2 l cpush
    end
end

# What comes after a const's name is a list or a whole struct: the library's word
# is run, with the name as the current token (0: it is not).
[*] -> [* | bool]
word type-const
    peek-token let a n in
        a n "[" s= or-if a n sr-find 0 >= end not if 0 ret end
    end
    tw-const @ dup if type-run else drop 1 type-missing end
    1
end

# The first name of the path is a field of the struct.
[*, struct:int, addr:ptr | n:int] -> [* | bool]
word sf-first?
    let s a n in
        0 while dup n < and-if a over + u8@ '.' != end do 1 + end
        let e in
            s sr-ent dup StructRec.first@ swap StructRec.count@
            let first nf in
                nf for i in
                    first i + sf-ent dup FieldRec.name@ swap FieldRec.name_len@ a e s= if 1 ret end
                end
            end
        end
        0
    end
end

# The struct's word the token stands for: its name and its form (of p.x+! and p.x-!
# the name of its p.x!, and SW-ADD).  An error when the struct has none,
# unless the token is a word (op 0).
[*, dot:int | struct:int] -> [*, addr:ptr, n:int | op:int]
word lf-name
    let d s in
        ct-tb-n @
        s sr-ent dup StructRec.name@ swap StructRec.name_len@ tb-append tok @ d + tok-len @ d - tb-append
        tb-take str-text
        let a n in
            a n sw-read if a n sw-op @ ret end
            local-add? if
                a n + 2 - '!' u8!
                a n 1 - sw-read if a n 1 - SW-ADD ret end
                a n + 2 - local-add-op drop u8@ u8!
            end
            find-word if a n 0 ret end
            local-add? if tok-len @ 2 - SW-SET else tok @ tok-len @ sw-split end
            let m op in
                # (a library's word for the elements of a field that is no array)
                op SW-ELEM == op SW-ELEM-GET == or if a n find-name if sw-f 0 ! a n op ret end end
                ct-tb-n @
                let b in
                    "[let-field-unknown] " tb-append
                    s sr-ent
                    let r:StructRec in
                        # (no field of that name: what the name is)
                        s tok @ d 1 + + m d - 1 - sf-first? not if
                            "'" tb-append tok @ d tb-append "' is a " tb-append r.name@ r.name_len@ tb-append ": " tb-append
                        end
                    end
                    s tok @ d 1 + over over + m d - 1 - op sf-wrong
                    b tb-take str-text fail-tok
                end
            end
        end
    end
end

# The kind of the let local the token's first n bytes name (-1: none): the one it
# is given, else what the value in it is known to be.
[* | n:int] -> [* | kind:int]
word let-kind-of
    tok @ swap locals nlocals @ find-in
    let i in
        i floor @ < if -1 ret end
        i locals entry let e:Local in
            e.flags@ 1 == not if -1 ret end
            e.kind_id@ dup 0 < if drop i ft-local-told end
        end
    end
end

# The struct's address, pushed last, put under what a word of a field of
# two cells takes with it (call: compiles the call of a word).
[*, call:ptr | op:int] -> [*]
word sw-pair-args
    let f op in
        op SW-SET == op SW-ELEM-SET == or if "-rot" f call end
        op SW-ELEM-SET == if "2swap" f call "swap" f call "2swap" f call end
        op SW-ELEM == op SW-ELEM-GET == or if "swap" f call end
    end
end

# The names of the words that read and write the field S.f! names.
[*, addr:ptr | n:int] -> [*, get:ptr, n:int, set:ptr | n:int]
word lf-add-names
    let a n in
        ct-tb-n @ a n 1 - tb-append '@' tb-byte tb-take str-text a n
    end
end

# p.f+! or p.f-! of a field of two cells: an error.
[*] -> [*]
word lf-two-cells
    sw-f @ dup if FieldRec.access@ 9 == end if
        "[parser-let-invalid] a field of two cells takes no NAME+! or NAME-!: set it with its NAME!" fail-tok
    end
end

# The token is a field's word on a let name (p.x@, v p.x!, i p.tags@[]):
# compiled as the name and the struct's word (else 0, nothing done).
[*] -> [* | bool]
word let-field
    &let-kind-of lf-find
    let d s in
        d 0 < if &let-kind-of let-access-word ret end
        d s lf-name
        let a n op in
            op 0 == if 0 ret end
            op SW-ADD == if
                lf-two-cells
                sw-f @ a n lf-add-names let f ga gn sa sn in
                    let-add-lit let v taken in
                        d ga gn SW-GET let-field-word
                        taken if v let-add-lit-put else let-under end
                        let-plus
                        # (what is compiled between may have read another field's word)
                        sw-f f !
                        d sa sn SW-SET let-field-word
                    end
                end
                1 ret
            end
            d a n op let-field-word
            1
        end
    end
end

# The name before the token's dot and the struct's word of that name and
# form.
[*, dot:int, addr:ptr, n:int | op:int] -> [*]
word let-field-word
    let d a n op in
        op SW-SIZE >= op SW-COUNT <= and not if
            tok @ d locals nlocals @ find-in 0 let-access
            op SW-SET >= sw-f @ dup if FieldRec.access@ 9 == end and if &let-call op sw-pair-args
            elif op SW-ELEM-SET == if "-rot" let-call elif op SW-SET == op SW-ELEM >= or if "swap" let-call end
        end
        a n find-name
        let e in
            e and-if e Entry.kind@ dup 1 == swap 4 >= or end not if 3 a n lg-op end
            e if e call-entry ret end
        end
        a n sw-read drop ft-struct
        tok @ tok-len @
        tok a ! tok-len n !
        add-ref-plain
        tok-len swap ! tok swap !
        rc-st? if 7 a n rc-name rc-put else "    call " put a n put-name nl end
    end
end

# As let-kind-of, in compile-time code; the local ct-floc.
[* | n:int] -> [* | kind:int]
word ct-let-kind-of
    tok-len @
    let n old in
        tok-len n ! ct-find-local tok-len old !
        -1 == if -1 ret end
        ct-floc @ 8 * cg-lflags + @
        dup 3 band 1 == if 8 shr 1 - else drop -1 end
    end
end

# As let-field, in compile-time code.
[*] -> [* | bool]
word ct-let-field
    &ct-let-kind-of lf-find
    let d s in
        d 0 < if &ct-let-kind-of let-access-word ret end
        d s lf-name
        let a n op in
            op 0 == if 0 ret end
            op SW-ADD == if
                lf-two-cells
                sw-f @ a n lf-add-names let f ga gn sa sn in
                    d ga gn SW-GET ct-let-field-word
                    ct-let-under ct-let-plus
                    sw-f f !
                    d sa sn SW-SET ct-let-field-word
                end
                1 ret
            end
            d a n op ct-let-field-word
            1
        end
    end
end

# As let-field-word, in compile-time code.
[*, dot:int, addr:ptr, n:int | op:int] -> [*]
word ct-let-field-word
    let d a n op in
        op SW-SIZE >= op SW-COUNT <= and not if
            # (one string value for a str field: its two cells, see ct-spread)
            sw-f @ dup if FieldRec.access@ 9 == end if
                op SW-SET == if 45 1 cg-op elif op SW-ELEM-SET == if 45 2 cg-op end
            end
            tok-len @ tok-len d ! ct-find-local 0 ct-let-access tok-len swap !
            op SW-SET >= sw-f @ dup if FieldRec.access@ 9 == end and if &ct-let-call op sw-pair-args
            elif op SW-ELEM-SET == if "-rot" ct-let-call elif op SW-SET == op SW-ELEM >= or if "swap" ct-let-call end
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
    end
end

# ---- What is wrong with a name

# " (it has x, y)", the first of the struct's fields' names.
[* | struct:int] -> [*]
word sr-tb-fields
    sr-ent dup StructRec.first@ swap StructRec.count@
    let first n in
        " (it has " tb-append
        n 0 == if "none" tb-append end
        n 12 min for i in
            i if ", " tb-append end
            first i + sf-ent dup FieldRec.name@ swap FieldRec.name_len@ tb-append
        end
        n 12 > if ", ..." tb-append end
        ')' tb-byte
    end
end

# Why the struct has no word of that form for the path (pre: the name's
# text before it), appended to ct-tb.
[*, struct:int, pre:ptr, pre_n:int, addr:ptr, n:int | op:int] -> [*]
word sf-wrong
    let s p pn a n op in
        # (p.x[]@)
        op SW-SET <= and-if a n "[]" sw-ends? end if
            "an element of the array is '" tb-append p pn tb-append a n 2 - tb-append op SW-SET == if '!' else '@' end tb-byte "[]'" tb-append ret
        end
        s sr-ent dup StructRec.name@ swap StructRec.name_len@
        let sa sn in
            # (S.[])
            n 0 == op SW-ELEM == and if
                s sr-open dup if
                    "'" tb-append sa sn tb-append "'" tb-append sf-tb-open
                    ": an array of them has no fixed step, keep their addresses" tb-append ret
                end
                drop
            end
            s sr-ent StructRec.count@ for i in
                s sr-ent StructRec.first@ i + sf-ent dup FieldRec.name_len@
                let f:FieldRec fn in
                    fn n < and-if f.name@ fn a fn s= a fn + u8@ '.' == and end if
                        f.struct@ 0 != f.count@ 0 < and if
                            f.struct@ 1 - p pn fn + 1 + a fn + 1 + n fn - 1 - op sf-wrong ret
                        end
                        "'" tb-append p pn fn + tb-append
                        f.struct@ if "' is an array of structs: '" tb-append p pn fn + tb-append "[]' is an element's address" else
                        "' is no struct: it has no fields" end tb-append ret
                    end
                    fn n == and-if f.name@ fn a n s= end if
                        f.count@ 0 >= op SW-SET <= and if
                            "'" tb-append p pn n + tb-append "' is an array: its elements are '" tb-append
                            p pn n + tb-append
                            f.access@ if op SW-SET == if '!' else '@' end tb-byte end
                            "[]'" tb-append ret
                        end
                        f.open@ op SW-SIZE == op SW-COUNT == or and if
                            "'" tb-append p pn n + tb-append "' is an array of open length: the program knows how many there are; '" tb-append
                            sa sn tb-append ".size_for' [* | count:int] -> [* | int] is the size with so many" tb-append ret
                        end
                        f.count@ 0 < op SW-COUNT >= and if
                            "'" tb-append p pn n + tb-append "' is no array" tb-append ret
                        end
                        f.struct@ if
                            f.struct@ 1 - sr-ent
                            let r:StructRec in
                                "'" tb-append p pn n + tb-append f.count@ 0 >= if "' is an array of structs" else
                                "' is a " tb-append r.name@ r.name_len@ tb-append " inside '" tb-append sa sn tb-append "'" end tb-append
                                ": use '" tb-append p pn n + tb-append
                                r.count@ op SW-SET <= and if
                                    "." tb-append r.first@ sf-ent dup FieldRec.name@ swap FieldRec.name_len@ tb-append
                                    op SW-SET == if '!' else '@' end tb-byte "' or '" tb-append p pn n + tb-append
                                end
                                op SW-SET > if "[]'" else ".addr'" end tb-append
                            end
                            ret
                        end
                        op 0 == f.access@ 0 != and if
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

# A name that is no word but begins with a struct's: a help saying what is
# wrong with it.
[*, addr:ptr | n:int] -> [*]
word sw-help
    2dup sw-split
    let a n m op in
        m 1 -
        while dup 0 > do
            a over + u8@ '.' == if
                a over sr-find
                let s in
                    s 0 >= if
                        1 + dup a + swap m swap -
                        let f fn in
                            fn 0 == if op SW-ELEM == and-if s sr-open end 0 == if ret end end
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
