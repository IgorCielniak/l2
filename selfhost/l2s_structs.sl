# l2s's structs: what each struct, cstruct and cunion read is made of, kept
# after its words are made: the types of the fields of structs read later,
# the words made when they are first used, the kinds of all of them,
# --emit-structs and the program's model read it.
#
# A struct is an id into sr-tab, 80 bytes each: its name (address, length),
# its size, its alignment, its form (0 struct, 1 cstruct, 2 cunion), its
# first field (an id) and how many it has, the struct before it in its hash
# chain (an id + 1), and the file and the line of its name.
#
# A field is an id into sf-tab, 72 bytes each, a struct's one after the
# other: its name (address, length), its offset, the size of one element,
# how one is read and written (see field-width; 0: only its address), how
# many there are (-1: it is no array), the struct it is (an id + 1; 0: none)
# and its type as it is written (address, length).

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
inline word sr-ent 80 * sr-tab @ + end
#sf-ent [* | id] -> [* | addr]
inline word sf-ent 72 * sf-tab @ + end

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

#sr-bucket [*, addr | n] -> [* | addr]
# The cell of the name's hash chain.
word sr-bucket
    0xcbf29ce484222325 -rot fnv-bytes dup 32 shr bxor 255 band 8 * sr-buckets @ +
end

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
        sf-tab sf-n sf-cap 72 sr-room
        sf-n @ sf-ent
        let f in
            f a ! f 8 + n ! f 16 + off ! f 24 + size ! f 32 + acc ! f 40 + count !
            f 48 + st 1 + ! f 56 + ta ! f 64 + tn !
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
        sr-tab sr-n sr-cap 80 sr-room
        struct-name @ struct-name-len @ sr-bucket sr-n @ sr-ent
        let b s in
            s struct-name @ ! s 8 + struct-name-len @ ! s 16 + size ! s 24 + align ! s 32 + form !
            s 40 + sf-first @ ! s 48 + sf-n @ sf-first @ - !
            s 56 + b @ !
            s 64 + gen-at 8 + @ ! s 72 + gen-at 16 + @ !
            sr-n sr-n @ 1 + !
            b sr-n @ !
        end
        struct-name @ struct-name-len @ sr-n @ kd-struct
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

#sf-kind [* | field] -> [* | kind]
# The kind of the value a field holds.
word sf-kind
    dup 56 + @ swap 64 + @ 0
    let a n star in
        while n 0 > if a n + 1 - c@ dup '*' == over 33 < or else 0 0 end do
            '*' == if star 1 + star! end
            n 1 - n!
        end
        drop
        n 7 > if a 6 "struct" s= a 6 + c@ 33 < and else 0 end if
            a 6 + a! n 6 - n!
            while n 0 > if a c@ 33 < else 0 end do a 1 + a! n 1 - n! end
            star 0 == if K-ANY ret end
        end
        a n star kd-type-kind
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
    match [0] => "struct" [1] => "cstruct" [_] => "cunion" end
end
