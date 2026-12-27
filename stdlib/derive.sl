# derive - words made for a type: its text, equality, hash and JSON
#
#   import derive.sl
#   import json.sl                      # for json
#
#   struct Point field x i32 field y i32 end derive show eq hash json
#   enum Color red green end derive show
#   derive show for Point               # or on a line of its own, by name
#
# `derive NAME ... [for TYPE]` reads the names up to its line's end and makes
# their words for the type read last, or for TYPE:
#
#   show  T.show [*, sb:ptr | v:T] -> [* | sb:ptr]
#         v appended to a strbuf.sl buffer: Point(x: 1, y: 2), Color.red,
#         Perm.r|Perm.w, Shape.rect(w: 3, h: 4)
#   eq    T.eq [*, a:T | b:T] -> [* | flag:flag]
#         every field equal (a variant: the case, then its fields)
#   hash  T.hash [* | v:T] -> [* | hash:int]
#         the same for equal values; not negative
#   json  T.json [* | v:T] -> [* | node:ptr]
#         a json.sl node: an object of a struct's fields, an enum's value by
#         its name, the names of a bit set in an array, a variant as an
#         object of "case" and the case's fields
#         T.from-json [* | node:ptr] -> [*, v:T | ok:flag]
#         and back; 0 0 when a field is missing, of another type or out of
#         its type's range.  A struct's is on the heap (hfree it); T.from-json.at
#         [*, node:ptr | p:T] -> [* | ok:flag] fills one that is there.
#
# T is a struct, a cstruct, an enum, a bits type, a variant (enum.sl) or a
# `kind`.  A field that is a struct, an enum, a bits type or a variant uses
# its type's word (Vec.show), made by derive or written by hand; one of a
# `kind` its word when there is one, else it is the number the kind is over;
# a pointer `T*` is an address for show, eq and hash, and nothing json takes.
# Arrays are written [1, 2, 3], one of open length (`field rows Row ...`) as
# [...]: nothing says how many there are, so only show takes it.  The address 0 is a value too: Point(nil),
# null in JSON.
#
# The words are made when the whole program is read, so a word the program
# defines itself, wherever it is, is kept (with a note).  In an eval and in
# the REPL they are made at once.
#
# derive-register NAME WORD adds a name: WORD is compile-time code
# [* | type] -> [* | text], given the type as ct-program-types has it (a map:
# name, form, size, fields ...; a kind's: name, form "kind" and base), and
# gives the source of the words it makes ("" for none).

import stdlib.sl
import strbuf.sl
import float.sl
import hma.sl
import ct_store.sl

# ---------------------------------------------------------------------------
#  What the words made call
# ---------------------------------------------------------------------------

#_derive_show_float [*, sb:ptr | x] -> [* | sb:ptr]
word _derive_show_float as float f>str_short strbuf_append end

#_derive_show_ptr [*, sb:ptr | p:ptr] -> [* | sb:ptr]
word _derive_show_ptr
    let p in "0x" strbuf_append p as int strbuf_append_hex end
end

#_derive_show_bits [*, sb:ptr, v, name:str | bit:ptr] -> [* | sb:ptr]
# The names of v's bits with the type's name before each (bit: its T.bit),
# the bits without one as a number.
word _derive_show_bits
    0 0 let sb v name:str bit i some in
        begin
            i bit call let b s:str in
                s nip 0 == if break end
                v b band if
                    some if sb "|" strbuf_append drop end
                    sb name strbuf_append "." strbuf_append s strbuf_append drop
                    1 some! v b bxor v!
                end
            end
            i 1 + i!
        again
        v some 0 == or if
            some if sb "|" strbuf_append drop end
            sb name strbuf_append v if "(0x" strbuf_append v strbuf_append_hex else "(0" strbuf_append end
            ")" strbuf_append drop
        end
        sb
    end
end

# What a hash starts from.
const _derive_hash_seed 0x2bf29ce484222325

#_derive_hash_end [* | hash:int] -> [* | hash:int]
word _derive_hash_end 0x7fffffffffffffff band end

#_derive_mix [*, hash:int | x:any] -> [* | hash:int]
word _derive_mix bxor 0x100000001b3 * dup 32 shr bxor end
wrapping

#_derive_mix_bytes [*, hash:int, addr:ptr | len:int] -> [* | hash:int]
word _derive_mix_bytes
    let a n in n for i in a i + u8@ _derive_mix end end
end

# ---------------------------------------------------------------------------
#  A type's fields
# ---------------------------------------------------------------------------
# A type being made, and each of its fields, is its map in ct-program-types
# with a "run": a map all of them share of what they need, "types" (the
# program's types by name), "words" (the names of the words to be made),
# "effects" (those of the words made now), "op" and "token" (the name being
# made, where derive has it).

#__dv-shown [* | name] -> [* | name]
# A name as the source has it: a private one is UNIT:NAME.
word __dv-shown ":" string-split list-last end
compile-only

#__dv-fail [*, message | token] -> [*]
# An error at the token.
word __dv-fail
    let msg tok in
        "error" "derive-invalid" "ct_diagnostic" nil msg tok token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

#__dv-get [*, map | key] -> [* | value]
word __dv-get map-get drop end
compile-only

#__dv-run-get [*, field | key] -> [* | value]
# What its run has at the key.
word __dv-run-get swap "run" __dv-get swap __dv-get end
compile-only

#__dv-cannot [*, field | why] -> [*]
# The error that says why the word being made cannot be: "at" of the field
# is what it is called.
word __dv-cannot
    let f why in
        "derive " f "op" __dv-run-get string-append ": '" string-append f "at" __dv-get __dv-shown string-append "' " string-append
        why string-append f "token" __dv-run-get __dv-fail
    end
end
compile-only

#__dv-known? [*, field | name] -> [* | flag]
# A word of the program, or one to be made.
word __dv-known?
    dup ct-definition-exists? if 2drop 1 ret end
    swap "words" __dv-run-get swap map-has?
end
compile-only

#__dv-form [*, field | kind] -> [* | form]
# The form of the type or kind of that name: ct-program-types' or
# ct-kind-info's ("" for none).
word __dv-form
    let f k in
        f "types" __dv-run-get k map-get if "form" __dv-get ret end drop
        k ct-kind-info dup nil? if drop "" ret end
        "form" __dv-get
    end
end
compile-only

#__dv-pointer? [* | field] -> [* | flag]
word __dv-pointer?
    "type" map-get if string-strip "*" string-ends-with? else drop 0 end
end
compile-only

#__dv-unsigned? [* | field] -> [* | flag]
word __dv-unsigned? "signed?" map-get if not else drop 0 end end
compile-only

#__dv-class [* | field] -> [* | class]
# How a field, or an element of an array, is taken: "bytes", "ptr", "int",
# "uint", "flag", "float", or "KIND" after a `:` for one whose type has the
# word.  A kind over another one without a word of its own is that one.
word __dv-class
    let f in
        f "holds" map-get if else drop "" end "bytes" string-equal? if "bytes" ret end
        f __dv-pointer? if "ptr" ret end
        f "kind" __dv-get dup nil? if drop "" end
        let k in
            begin
                k "" string-equal? if break end
                f k __dv-form let form in
                    form "ptr" string-equal? if "ptr" ret end
                    form "float" string-equal? if "float" ret end
                    form "distinct" string-equal? not if
                        "struct cstruct cunion variant enum bits pointer" " " string-split form list-contains?
                        if ":" k string-append ret end
                        k "flag" string-equal? if "flag" ret end
                        break
                    end
                    f k "." string-append f "op" __dv-run-get string-append __dv-known? if ":" k string-append ret end
                    k ct-kind-info "base" __dv-get k!
                end
            again
        end
        f __dv-unsigned? if "uint" else "int" end
    end
end
compile-only

#__dv-of [* | class] -> [* | kind]
# The KIND of a class ":KIND" (its own `:` kept: UNIT:NAME).
word __dv-of ":" string-split 0 list-remove drop ":" string-join end
compile-only

#__dv-word [*, field, class | suffix] -> [* | word]
# The word of a class ":KIND" that ends in the suffix (".show"), an error
# when there is none.
word __dv-word
    let f class suffix in
        class __dv-of
        let k in
            k suffix string-append
            let w in
                f w __dv-known? if w ret end
                f "is a " k __dv-shown string-append ", which has no " string-append w __dv-shown string-append
                " (derive " string-append f "op" __dv-run-get string-append " for " string-append k __dv-shown string-append
                ", or write it)" string-append __dv-cannot
                w
            end
        end
    end
end
compile-only

#__dv-fill [*, text | list] -> [* | text]
# The text with each `$1`, `$2` ... in it the list's first, second ... item.
word __dv-fill
    let t l in
        l list-length for i in t "$" i 1 + int>string string-append l i list-get string-replace t! end
        t
    end
end
compile-only

#__dv-open? [* | field] -> [* | flag]
# An array of open length: how many it has is not known.
word __dv-open? "open?" map-get not if drop 0 end end
compile-only

#__dv-closed [* | fields] -> [* | fields]
# An error for a field of open length.
word __dv-closed
    dup list-length for i in
        dup i list-get dup __dv-open? if "is an array of open length: nothing says how many there are; write the word yourself" __dv-cannot else drop end
    end
end
compile-only

#__dv-1 [*, text | a] -> [* | text]
word __dv-1 list-new swap list-append __dv-fill end
compile-only

#__dv-2 [*, text, a | b] -> [* | text]
word __dv-2 let a b in list-new a list-append b list-append __dv-fill end end
compile-only

#__dv-3 [*, text, a, b | c] -> [* | text]
word __dv-3 let a b c in list-new a list-append b list-append c list-append __dv-fill end end
compile-only

#__dv-array [* | field] -> [* | count]
# How many elements the field is, -1 when it is no array.
word __dv-array
    let f in f "array?" map-get if if f "count" __dv-get else -1 end else drop -1 end end
end
compile-only

#__dv-value? [* | field] -> [* | flag]
# A value that is read and written, not a struct in it or bytes.
word __dv-value? "holds" map-get if "value" string-equal? else drop 1 end end
compile-only

#__dv-struct-in? [* | field] -> [* | flag]
word __dv-struct-in? "holds" map-get if "struct" string-equal? else drop 0 end end
compile-only

#__dv-fields [*, type, name | fields] -> [* | fields]
# The type's fields (or those of its case of that name) with the names of their words: "at" (Point.x, Shape.rect.w), and
# "get" the code that reads one of `_v` (an array's its element `_i`).
word __dv-fields
    list-new
    let t name fs out in
        fs list-length for i in
            fs i list-get map-clone "run" t "run" __dv-get map-set name "." string-append over "name" __dv-get string-append
            let f at in
                f "at" at map-set
                f __dv-value? if "$1@" else "$1.addr" end
                f __dv-array 0 < not if drop "_i " f __dv-value? if "$1@[]" else "$1[]" end string-append end
                at __dv-1 "get" swap map-set
                out swap list-append drop
            end
        end
        out
    end
end
compile-only

#__dv-each [*, field | code] -> [* | text]
# The code for one value, run for each element of an array.
word __dv-each
    let f code in
        f __dv-array let n in
            n 0 < if code ret end
            "$1 for _i in $2 end" n int>string code __dv-2
        end
    end
end
compile-only

#__dv-struct? [* | type] -> [* | flag]
# A struct or cstruct; an error for a cunion.
word __dv-struct?
    let t in
        t "form" __dv-get
        dup "cunion" string-equal? if
            t "is a cunion: nothing says which field it holds" __dv-cannot
        end
        dup "struct" string-equal? swap "cstruct" string-equal? or
    end
end
compile-only

#__dv-form? [*, type | form] -> [* | flag]
word __dv-form? swap "form" __dv-get string-equal? end
compile-only

#__dv-as-field [* | type] -> [* | field]
# A `kind` as a value of what it is over, for its own words.
word __dv-as-field
    let t in
        map-new "name" "" map-set "at" t "name" __dv-get map-set "run" t "run" __dv-get map-set "kind" t "base" __dv-get map-set "type" "" map-set
    end
end
compile-only

#__dv-cases [*, type | word] -> [* | text]
# A variant's match on its tag: for each case `[I] =>` and what
# [*, case, its full name | its fields] -> [* | text] gives.
word __dv-cases
    ""
    let t w out in
        t "fields" __dv-get let cs in
            cs list-length for i in
                cs i list-get let c in
                    t "name" __dv-get "." string-append c "name" __dv-get string-append
                    let full in
                        out "        [" string-append c "value" __dv-get int>string string-append "] => " string-append
                        c full t full c "fields" map-get not if drop list-new end __dv-fields w call string-append
                        "\n" string-append out!
                    end
                end
            end
        end
        out
    end
end
compile-only

#__dv-effect [*, type, word | effect] -> [*]
# The word's effect ($1 the type), given to it when it is made.
word __dv-effect
    let t w e in t "effects" __dv-run-get w e t "name" __dv-get __dv-1 map-set drop end
end
compile-only

# ---------------------------------------------------------------------------
#  show
# ---------------------------------------------------------------------------

#__dv-show-value [* | field] -> [* | text]
# [*, sb | value] -> [* | sb] of the field's type.
word __dv-show-value
    let f in
        f __dv-class let c in
            c ":" string-starts-with? if f c ".show" __dv-word ret end
            c "float" string-equal? if "_derive_show_float" ret end
            c "ptr" string-equal? if "_derive_show_ptr" ret end
            c "uint" string-equal? if "strbuf_append_uint" ret end
            # (an int, or a type over it: an Fd, a Pid)
            "as int strbuf_append_int"
        end
    end
end
compile-only

#__dv-show-fields [* | fields] -> [* | text]
# "(x: ", the value, ", y: ", ... ")", appended to the strbuf on the stack.
word __dv-show-fields
    "\"(\" strbuf_append "
    let fs out in
        fs list-length for i in
            fs i list-get let f in
                out "\"$1$2: \" strbuf_append " i if ", " else "" end f "name" __dv-get __dv-2 string-append
                f __dv-open? if "\"[...]\" strbuf_append "
                elif f __dv-class "bytes" string-equal? if
                    "\"<$1 bytes>\" strbuf_append " f "size" __dv-get int>string __dv-1
                else
                    f __dv-array 0 < if "_v $1 $2 " f "get" __dv-get f __dv-show-value __dv-2 else
                        "\"[\" strbuf_append $1 for _i in _i if \", \" strbuf_append end _v $2 $3 end \"]\" strbuf_append "
                        f "count" __dv-get int>string f "get" __dv-get f __dv-show-value __dv-3
                    end
                end
                string-append out!
            end
        end
        out "\")\" strbuf_append" string-append
    end
end
compile-only

#__dv-show-case [*, case, full | fields] -> [* | text]
word __dv-show-case
    let c full fs in
        "_sb \"$1\" strbuf_append " full __dv-shown __dv-1
        fs list-length if fs __dv-show-fields string-append end
    end
end
compile-only

#__dv-show [* | type] -> [* | text]
word __dv-show
    let t in
        t "name" __dv-get dup __dv-shown let n s in
            t __dv-struct? if
                "word $1.show
    let _sb:ptr _v:$1 in
        _v 0 == if _sb \"$2(nil)\" strbuf_append ret end
        _sb \"$2\" strbuf_append " t n t "fields" __dv-get __dv-fields __dv-show-fields string-append
                "
    end
end\n" string-append
            elif t "variant" __dv-form? if
                "word $1.show
    let _sb:ptr _v:$1 in
        _v 0 == if _sb \"$2(nil)\" strbuf_append ret end
        _v $1.tag match\n" t &__dv-show-case __dv-cases string-append
                "        [_] => _sb \"$2(?)\" strbuf_append
        end
    end
end\n" string-append
            elif t "enum" __dv-form? if
                "word $1.show
    dup $1.name let _sb:ptr _v:$1 _s:str in
        _s nip 0 == if _sb \"$2(\" strbuf_append _v as int strbuf_append_int \")\" strbuf_append ret end
        _sb \"$2.\" strbuf_append _s strbuf_append
    end
end\n"
            elif t "bits" __dv-form? if
                "word $1.show \"$2\" &$1.bit _derive_show_bits end\n"
            else
                "word $1.show " t __dv-as-field __dv-show-value string-append " end\n" string-append
            end
            n s __dv-2
            t n ".show" string-append "[*, sb:ptr | v:$1] -> [* | sb:ptr]" __dv-effect
        end
    end
end
compile-only

# ---------------------------------------------------------------------------
#  eq
# ---------------------------------------------------------------------------

#__dv-eq-field [* | field] -> [* | text]
# Leaves the word with 0 when _a's and _b's differ.
word __dv-eq-field
    let f in
        f __dv-class let c in
            c "bytes" string-equal? if
                "_a $1.addr _b $1.addr $2 memeq" f "at" __dv-get f "size" __dv-get int>string __dv-2
            else
                "_a $1 _b $1 $2" f "get" __dv-get
                c "float" string-equal? if "f==" elif f c __dv-eq-word? if f c ".eq" __dv-word else "==" end
                __dv-2
            end
            " not if 0 ret end" string-append f swap __dv-each "\n        " string-append
        end
    end
end
compile-only

#__dv-eq-word? [*, field | class] -> [* | flag]
# Compared by its type's word: a struct or variant, and what has one.
word __dv-eq-word?
    let f c in
        c ":" string-starts-with? not if 0 ret end
        c __dv-of let k in
            f k ".eq" string-append __dv-known? if 1 ret end
            f k __dv-form dup "enum" string-equal? swap "bits" string-equal? or not
        end
    end
end
compile-only

#__dv-eq-fields [* | fields] -> [* | text]
word __dv-eq-fields
    __dv-closed "" let fs out in
        fs list-length for i in out fs i list-get __dv-eq-field string-append out! end
        out
    end
end
compile-only

#__dv-eq-case [*, case, full | fields] -> [* | text]
word __dv-eq-case __dv-eq-fields nip nip "1" string-append end
compile-only

#__dv-eq [* | type] -> [* | text]
word __dv-eq
    let t in
        t "name" __dv-get let n in
            t __dv-struct? t "variant" __dv-form? or if
                "word $1.eq
    let _a:$1 _b:$1 in
        _a _b == if 1 ret end
        _a 0 == _b 0 == or if 0 ret end
        " t "variant" __dv-form? if
                    "_a $1.tag _b $1.tag == not if 0 ret end
        _a $1.tag match\n" string-append t &__dv-eq-case __dv-cases string-append "        [_] => 0\n        end" string-append
                else t n t "fields" __dv-get __dv-fields __dv-eq-fields string-append "1" string-append end
                "
    end
end\n" string-append
            else
                "word $1.eq " t "base" map-get if drop t __dv-as-field __dv-class "float" string-equal? else drop 0 end
                if "f==" else "==" end string-append " end\n" string-append
            end
            n __dv-1
            t n ".eq" string-append "[*, a:$1 | b:$1] -> [* | same:flag]" __dv-effect
        end
    end
end
compile-only

# ---------------------------------------------------------------------------
#  hash
# ---------------------------------------------------------------------------

#__dv-hash-value [* | field] -> [* | text]
# [*, hash | value] -> [* | hash] of the field's type.  (0.0 and -0.0 are
# equal: `0.0 f+` makes them one.)
word __dv-hash-value
    let f in
        f __dv-class let c in
            c ":" string-starts-with? if
                c __dv-of let k in
                    f k ".hash" string-append __dv-known? f k __dv-form dup "enum" string-equal? swap "bits" string-equal? or not or
                    if f c ".hash" __dv-word " _derive_mix" string-append ret end
                end
            end
            c "float" string-equal? if "0.0 f+ _derive_mix" else "_derive_mix" end
        end
    end
end
compile-only

#__dv-hash-fields [* | fields] -> [* | text]
word __dv-hash-fields
    __dv-closed "" let fs out in
        fs list-length for i in
            fs i list-get let f in
                f __dv-class "bytes" string-equal? if
                    "_v $1.addr $2 _derive_mix_bytes" f "at" __dv-get f "size" __dv-get int>string __dv-2
                else
                    f "_v $1 $2" f "get" __dv-get f __dv-hash-value __dv-2 __dv-each
                end
                " " string-append out swap string-append out!
            end
        end
        out
    end
end
compile-only

#__dv-hash-case [*, case, full | fields] -> [* | text]
word __dv-hash-case
    __dv-hash-fields let c full text in "_derive_hash_seed $1 _derive_mix " c "value" __dv-get int>string __dv-1 text string-append end
end
compile-only

#__dv-hash [* | type] -> [* | text]
word __dv-hash
    let t in
        t "name" __dv-get let n in
            t __dv-struct? if
                "word $1.hash
    let _v:$1 in
        _v 0 == if 0 ret end
        _derive_hash_seed " t n t "fields" __dv-get __dv-fields __dv-hash-fields string-append "_derive_hash_end
    end
end\n" string-append
            elif t "variant" __dv-form? if
                "word $1.hash
    let _v:$1 in
        _v 0 == if 0 ret end
        _v $1.tag match\n" t &__dv-hash-case __dv-cases string-append "        [_] => _derive_hash_seed
        end _derive_hash_end
    end
end\n" string-append
            else
                "word $1.hash _derive_hash_seed swap " t "base" map-get if drop t __dv-as-field __dv-hash-value else drop "_derive_mix" end
                string-append " _derive_hash_end end\n" string-append
            end
            n __dv-1
            t n ".hash" string-append "[* | v:$1] -> [* | hash:int]" __dv-effect
        end
    end
end
compile-only

# ---------------------------------------------------------------------------
#  json
# ---------------------------------------------------------------------------

#__dv-json-class [* | field] -> [* | class]
# The field's class, an error for what JSON has no form of.
word __dv-json-class
    let f in
        f __dv-class let c in
            c "bytes" string-equal? if f "is bytes without a type, which JSON has no form for" __dv-cannot end
            c "ptr" string-equal? if f "is a pointer, which JSON has no form for" __dv-cannot end
            c
        end
    end
end
compile-only

#__dv-json-value [* | field] -> [* | text]
# [* | value] -> [* | node] of the field's type.
word __dv-json-value
    let f in
        f __dv-json-class let c in
            c ":" string-starts-with? if f c ".json" __dv-word ret end
            c "flag" string-equal? if "as flag json_new_bool" ret end
            c "uint" string-equal? f __dv-wide? and if "_derive_json_uint" ret end
            c "float" string-equal? if "as float json_new_float" else "as int json_new_int" end
        end
    end
end
compile-only

#__dv-json-fields [* | fields] -> [* | text]
# Each field set in the object on the stack.
word __dv-json-fields
    __dv-closed "" let fs out in
        fs list-length for i in
            fs i list-get let f in
                out "\"$1\" " f "name" __dv-get __dv-1
                f __dv-array 0 < if "_v $1 $2" else
                    "json_new_array " string-append f "count" __dv-get int>string string-append
                    " for _i in _v $1 $2 json_push end"
                end
                f "get" __dv-get f __dv-json-value __dv-2 string-append " json_set " string-append
                string-append out!
            end
        end
        out
    end
end
compile-only

#__dv-json-case [*, case, full | fields] -> [* | text]
word __dv-json-case
    __dv-json-fields let c full text in
        "json_new_object \"case\" \"$1\" json_new_str json_set " c "name" __dv-get __dv-1 text string-append
    end
end
compile-only

#__dv-wide? [* | field] -> [* | flag]
# A value of 8 bytes.
word __dv-wide?
    let f in f "size" map-get if f __dv-array dup 0 > if / else drop end 8 == else drop 1 end end
end
compile-only

#__dv-range [* | field] -> [*, low | high]
# The integers the field's type holds, as text.
word __dv-range
    let f in
        f "size" map-get if f __dv-array dup 0 > if / else drop end else drop 8 end
        let size in
            f __dv-unsigned? if "0" 1 size 8 * shl 1 - int>string ret end
            size 8 >= if "-9223372036854775808" "9223372036854775807" ret end
            1 size 8 * 1 - shl let top in top neg int>string top 1 - int>string end
        end
    end
end
compile-only

#__dv-from-value [* | field] -> [* | text]
# [* | node] -> [*, value | ok] of the field's type (a struct's address
# below the node: [* | ok]).
word __dv-from-value
    let f in
        f __dv-json-class let c in
            f __dv-struct-in? if f c ".from-json.at" __dv-word ret end
            c ":" string-starts-with? if f c ".from-json" __dv-word ret end
            c "flag" string-equal? if "_derive_from_flag" ret end
            c "float" string-equal? if "_derive_from_float" ret end
            c "uint" string-equal? f __dv-wide? and if "_derive_from_uint" ret end
            f __dv-range "$1 $2 _derive_from_int" -rot __dv-2
        end
    end
end
compile-only

#__dv-as [* | field] -> [* | text]
# "as KIND " for a field of a `kind`, whose number was read as what it is over.
word __dv-as
    let f in
        f "kind" __dv-get dup nil? if drop "" ret end
        dup f swap __dv-form "distinct" string-equal? if "as " swap string-append " " string-append else drop "" end
    end
end
compile-only

#__dv-from-fields [* | fields] -> [* | text]
# Each field of the object _j written at _v; the word left with 0 when one
# is not there or not of its type.
word __dv-from-fields
    __dv-closed "" let fs out in
        fs list-length for i in
            fs i list-get let f in
                f "at" __dv-get f "get" __dv-get f __dv-from-value
                f __dv-struct-in?
                f __dv-array 0 < not
                let at get conv st arr in
                    out
                    arr if
                        "_j \"$1\" json_get let _l:ptr in
            _l $2 _derive_array? not if 0 ret end
            $2 for _i in _l _i json_at " f "name" __dv-get f "count" __dv-get int>string __dv-2
                    else "_j \"$1\" json_get " f "name" __dv-get __dv-1 end
                    st if "_v $1 $2 not if 0 ret end" get conv __dv-2 string-append
                    else
                        "$1 not if drop 0 ret end $2let _x in _v " conv f __dv-as __dv-2 string-append
                        arr if "_i _x $1![] end" else "_x $1! end" end at __dv-1 string-append
                    end
                    arr if " end\n        end" string-append end
                    "\n        " string-append
                    string-append out!
                end
            end
        end
        out
    end
end
compile-only

#__dv-from-case [*, type | case] -> [* | text]
# A clause of a match on "case"'s text: the case's fields read, and its
# record made.
word __dv-from-case
    let t c in
        t "name" __dv-get "." string-append c "name" __dv-get string-append
        "            [\"$1\"] => " c "name" __dv-get __dv-1
        let full out in
            t full c "fields" map-get not if drop list-new end __dv-fields let fs in
                fs list-length for i in
                    fs i list-get let f in
                        out "_j \"$1\" json_get $2 not if " f "name" __dv-get f __dv-from-value __dv-2 string-append
                        i 1 + for "drop " string-append end "0 0 ret end " string-append f __dv-as string-append out!
                    end
                end
                out full string-append " 1\n" string-append
            end
        end
    end
end
compile-only

#__dv-json [* | type] -> [* | text]
word __dv-json
    let t in
        t "name" __dv-get let n in
            t __dv-struct? if
                t n t "fields" __dv-get __dv-fields let fs in
                    "word $1.json
    let _v:$1 in
        _v 0 == if json_new_null ret end
        json_new_object " fs __dv-json-fields string-append "
    end
end\n" string-append
                    "word $1.from-json.at
    let _j:ptr _v:$1 in
        _j json_type JSON_OBJECT != if 0 ret end
        " string-append fs __dv-from-fields string-append "1
    end
end
word $1.from-json
    let _j:ptr in
        _j json_type JSON_NULL == if 0 as $1 1 ret end
        $1.size _derive_new as $1 let _v:$1 in
            _j _v $1.from-json.at if _v 1 else _v hfree 0 as $1 0 end
        end
    end
end\n" string-append
                end
                t n ".from-json.at" string-append "[*, node:ptr | p:$1] -> [* | ok:flag]" __dv-effect
            elif t "variant" __dv-form? if
                "word $1.json
    let _v:$1 in
        _v 0 == if json_new_null ret end
        _v $1.tag match\n" t &__dv-json-case __dv-cases string-append "        [_] => json_new_null
        end
    end
end
word $1.from-json
    let _j:ptr in
        _j json_type JSON_NULL == if 0 as $1 1 ret end
        _j \"case\" json_get _derive_text
        match\n" string-append
                t "fields" __dv-get let cs in
                    cs list-length for i in t cs i list-get __dv-from-case string-append end
                end
                "            [_] => 0 as $1 0
        end
    end
end\n" string-append
            elif t "enum" __dv-form? if
                "word $1.json dup $1.name _derive_json_enum end
word $1.from-json
    _derive_text
    match\n"
                t "fields" __dv-get let ms in
                    ms list-length for i in
                        "        [\"$2\"] => $1.$2 1\n" n ms i list-get "name" __dv-get __dv-2 string-append
                    end
                end
                "        [_] => 0 as $1 0
    end
end\n" string-append
            elif t "bits" __dv-form? if
                "word $1.json &$1.bit _derive_json_bits end
word $1.from-json &$1.bit _derive_from_bits end\n"
            else
                t __dv-as-field let f in
                    "word $1.json " f __dv-json-value string-append " end
word $1.from-json " string-append f __dv-from-value string-append " let _ok in as $1 _ok end end\n" string-append
                end
            end
            n __dv-1
            t n ".json" string-append "[* | v:$1] -> [* | node:ptr]" __dv-effect
            t n ".from-json" string-append "[* | node:ptr] -> [*, v:$1 | ok:flag]" __dv-effect
        end
    end
end
compile-only

# ---------------------------------------------------------------------------
#  derive
# ---------------------------------------------------------------------------

#__dv-builtin? [* | name] -> [* | flag]
word __dv-builtin? "show eq hash json" " " string-split swap list-contains? end
compile-only

#__dv-syntax [*, token | text] -> [* | syntax]
# The text's tokens, placed at the token.
word __dv-syntax
    "<derive.sl>" ct-tokenizer-run list-new
    let t toks out in
        toks list-length for k in
            out t toks k list-get token-lexeme token-with-lexeme list-append drop
        end
        out list>syntax
    end
end
compile-only

#__dv-types [*] -> [* | map]
# The program's types by name.
word __dv-types
    map-new let m in
        ct-program-types let l in
            l list-length for i in l i list-get let t in m t "name" __dv-get t map-set drop end end
        end
        m
    end
end
compile-only

#__dv-type [*, types, name | token] -> [* | type]
# The type's map; a kind's {name form base}.
word __dv-type
    let types n tok in
        types n map-get if ret end drop
        n ct-kind-info dup nil? if
            drop "derive: '" n __dv-shown string-append "' is no struct, enum, bits type, variant or kind" string-append
            tok __dv-fail nil ret
        end
        let k in
            k "form" __dv-get "distinct" string-equal? not if
                "derive: '" n __dv-shown string-append "' is a built-in kind or a tuple, which has no words of its own" string-append
                tok __dv-fail
            end
            map-new "name" n map-set "form" "kind" map-set "base" k "base" __dv-get map-set
        end
    end
end
compile-only

#__dv-text [*, name | type] -> [* | text]
# The source of the words the name makes for the type.
word __dv-text
    let n t in
        n "show" string-equal? if t __dv-show ret end
        n "eq" string-equal? if t __dv-eq ret end
        n "hash" string-equal? if t __dv-hash ret end
        n "json" string-equal? if t __dv-json ret end
        t map-clone "run" map-delete drop "at" map-delete drop
        "derive.names" map-new ct-store-get-or n __dv-get call
        dup nil? if drop "" end
    end
end
compile-only

#__dv-kept [*, type | name] -> [*]
# The note for a word the program defines itself.
word __dv-kept
    let t w in
        "note" "derive-kept" nil nil
        "'" w __dv-shown string-append "' is written by hand" string-append
        w ct-definition-get-by-name drop "handle" __dv-get ct-def-place let p in
            p nil? not if
                " (" string-append p "path" __dv-get string-append ":" string-append p "start_line" __dv-get int>string string-append
                ")" string-append
            end
        end
        "; derive leaves it" string-append
        t "token" __dv-run-get token-origin list-new diagnostic-new ct-diagnostic-note
    end
end
compile-only

#__dv-missing [*, type, done | text] -> [* | text]
# The words of the text the program does not have (done: those made before,
# a map); a note for the others.
word __dv-missing
    "\n" swap string-append "\nword " string-split "" let t done l out in
        l list-length for i in
            l i list-get let part in
                i 0 == if out part string-append out! else
                    part string-strip "\n" " " string-replace " " string-split 0 list-get let w in
                        done w map-has? not if
                            w ct-definition-exists? if t w __dv-kept
                            else
                                done w 1 map-set drop
                                t "effects" __dv-run-get w map-get if w swap ct-definition-set-kinds drop else drop end
                                out "\nword " string-append part string-append out!
                            end
                        end
                    end
                end
            end
        end
        out
    end
end
compile-only

#__dv-add [* | syntax] -> [*]
# Source for the program: read after the handler, or here in an eval.
word __dv-add ct-program-events? if ct-program-add-source else emit end end
compile-only

#__dv-make [*, request, run | done] -> [*]
# The words of one request.
word __dv-make
    let r run done in
        r "names" __dv-get run "types" __dv-get r "type" __dv-get r "token" __dv-get __dv-type map-clone
        "run" run map-set "at" r "type" __dv-get map-set
        let names t in
            names list-length for i in
                names i list-get let tok in
                    tok token-lexeme let n in
                        run "op" n map-set "token" tok map-set "effects" map-new map-set drop
                        t done n t __dv-text __dv-missing let text in
                            text string-strip "" string-equal? not if tok text __dv-syntax __dv-add end
                        end
                    end
                end
            end
        end
    end
end
compile-only

#__dv-words [* | requests] -> [* | map]
# The names of the words the requests make.
word __dv-words
    map-new let rs words in
        rs list-length for i in
            rs i list-get let r in
                r "names" __dv-get let names in
                    names list-length for k in
                        names k list-get token-lexeme let n in
                            n "json" string-equal? if ".json .from-json .from-json.at" else "." n string-append end
                            " " string-split let ends in
                                ends list-length for e in
                                    words r "type" __dv-get ends e list-get string-append 1 map-set drop
                                end
                            end
                        end
                    end
                end
            end
        end
        words
    end
end
compile-only

#__dv-run [*] -> [*]
# Makes the words of the requests there are.
word __dv-run
    "derive.requests" list-new ct-store-get-or
    let rs in
        rs list-length 0 == if ret end
        "derive.requests" list-new ct-store-set
        rs __dv-words map-new "types" __dv-types map-set
        "derive.done" map-new ct-store-get-or
        let words run done in
            run "words" words map-set drop
            rs list-length for i in rs i list-get run done __dv-make end
            "derive.done" done ct-store-set
        end
    end
end
compile-only

#_derive-parsed [* | event] -> [*]
word _derive-parsed drop __dv-run end
compile-only

#__dv-line [* | token] -> [* | tokens]
# The tokens after it on its line.
word __dv-line
    list-new let t out in
        begin
            0 ct-parser-peek dup nil? if drop break end
            token-line t token-line == not if break end
            out ct-parser-consume list-append drop
        again
        out
    end
end
compile-only

#__dv-names [* | tokens] -> [*, names | type]
# The names before a `for`, and the type after it or read last.
word __dv-names
    list-new let toks names in
        toks list-length for i in
            toks i list-get let tok in
                tok token-lexeme let n in
                    n "for" string-equal? if
                        toks list-length i 2 + == not if "derive: `for` needs one type after it" tok __dv-fail end
                        names toks i 1 + list-get token-lexeme ret
                    end
                    n __dv-builtin? "derive.names" map-new ct-store-get-or n map-has? or not if
                        "derive: '" n string-append "' is not show, eq, hash or json, or a name derive-register added" string-append
                        tok __dv-fail
                    end
                    names tok list-append drop
                end
            end
        end
        names ct-type-last
    end
end
compile-only

#__dv-json-on [* | token] -> [*]
# What json's words call, read once.
word __dv-json-on
    "derive.json" ct-store-has? if drop ret end
    "derive.json" 1 ct-store-set
    "import derive_json.sl" __dv-syntax emit
end
compile-only

#derive [*] -> [*]
# derive NAME ... [for TYPE]: see the top.
word derive
    ct-parser-current dup __dv-line __dv-names let t names type in
        names list-length 0 == if "derive needs names: show, eq, hash, json" t __dv-fail end
        type nil? if "derive: no type of this file before it; name one with `for TYPE`" t __dv-fail end
        "derive.requests" "derive.requests" list-new ct-store-get-or
        map-new "type" type map-set "names" names map-set "token" t map-set list-append ct-store-set
        names list-length for i in names i list-get token-lexeme "json" string-equal? if t __dv-json-on end end
    end
    ct-program-events? not if __dv-run ret end
    "derive.on" ct-store-has? not if
        "derive.on" 1 ct-store-set
        "program.parsed" "_derive-parsed" nil ct-event-subscribe drop
    end
end
immediate
compile-only

#_derive-register [*, word:ptr | name] -> [*]
word _derive-register
    "derive.names" map-new ct-store-get-or let w n names in "derive.names" names n w map-set ct-store-set end
end
compile-only

#derive-register [*] -> [*]
# derive-register NAME WORD: derive NAME is WORD's text.
word derive-register
    ct-parser-current dup __dv-line let at toks in
        toks list-length 2 == not if "derive-register needs a name and a compile-time word" at __dv-fail end
        toks 0 list-get toks 1 list-get token-lexeme over token-lexeme
        let t w n in
            n identifier? not n __dv-builtin? or n "for" string-equal? or if
                "derive-register: '" n string-append "' cannot be a name of a derive" string-append t __dv-fail
            end
            w ct-definition-exists? not if
                "derive-register: no word '" w string-append "' is defined before it" string-append toks 1 list-get __dv-fail
            end
            t "word _derive_reg_$1 &$2 \"$1\" _derive-register end compile-only compile-time _derive_reg_$1" n w __dv-2 __dv-syntax emit
        end
    end
end
immediate
compile-only
