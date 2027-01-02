# lang/fill - a whole struct made in one go, its fields as locals, and fixed data made of it
#
#   import lang/fill.sl
#   import str.sl                  # for a field `str`
#
#   struct Point field x i32 field y i32 end
#   struct Server field host str = "localhost" field port int = 80 field at Point end
#
#   Server.size halloc Server{ port: 8080  at: Point{ x: 3  y: 4 } } let s:Server in ... end
#
#   ORIGIN let { x y }:Point in x y + puti end
#
#   const ORIGIN Point{ x: 0  y: 0 }
#   const DAYS [ 31 28 31 30 31 30 31 31 30 31 30 31 ]
#   const PAGES [
#       Page{ path: "/"       show: &front }
#       Page{ path: "/help"   show: &help }
#   ]
#
# `T{ FIELD: VALUE ... }` takes the address of a T (or of memory for one) and leaves it,
# with each field set.  VALUE is code that leaves the field's value.  A field that is not
# named gets the value after `=` in its declaration; one without that is an error, so a
# field added later is not forgotten.  The value of a field that is a struct itself is
# `T{ ... }` or the address of a struct to copy; that of an array is `[ ... ]`, a token or
# a `T{ ... }` for each element, or 0 (all zeros).  An array of open length is not set.
#
# `let { x y }:Point in` is the other way round: the address of a struct is taken, and the
# fields named are locals.  `{ x: across }:Point` names the local otherwise; the group may
# stand among other names.  The locals are copies with the fields' types; a field that is a
# struct or an array gives its address.
#
# `const NAME T{ ... }` and `const NAME [ ... ]` are fixed data: they are made when the
# program is compiled and lie in it, NAME leaves the address, and nothing is set up or freed
# at run time.  The values are run by the compiler, so they may be any code it can run.  In
# a const, `T{ ... }` makes its own room.  A list is one of arr.sl (`[1 2 3]`: the number of
# elements, then a cell for each), so `PAGES foreach let p:Page in ... end end` and
# the other words for lists work; of structs it holds the addresses.  A pointer in fixed
# data may be 0, `&WORD`, a text's (`"abc" drop`), a `T{ ... }`, a list or another const
# of this kind.

import ../core/core.sl
import ../core/mem.sl
import ct_store.sl
import gvars.sl
import short_circuit.sl

# ---------------------------------------------------------------------------
#  Helpers
# ---------------------------------------------------------------------------

# An error at the token.
[*, message:any | token:any] -> [*]
word __fl-fail
    let msg at in
        "error" "struct-fill-invalid" "ct_diagnostic" nil msg at token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

# The strings from the nil on, joined.
[*, nil:any, parts ... | last:any] -> [* | text:any]
word __fl-join
    begin
        swap dup nil? if drop break end
        swap string-append
    again
end
compile-only

[*, map:any | key:any] -> [* | value:any]
word __fl-get map-get drop end
compile-only

[*, tokens:any | i:int] -> [* | text:any]
word __fl-lexeme
    let l i in i l list-length < if l i list-get token-lexeme else "" end end
end
compile-only

# The type of that name when it is a struct's (nil: it is not).
[* | name:any] -> [* | type:any]
word __fl-struct
    dup "{" string-equal? if drop nil ret end
    ct-program-type dup nil? if ret end
    dup "form" __fl-get dup "struct" string-equal? swap dup "cstruct" string-equal? swap "cunion" string-equal? or or not if
        drop nil
    end
end
compile-only

# How many tokens the group that starts at i takes: one, or up to the bracket that closes it.
[*, tokens:any | i:int] -> [* | end:int]
word __fl-group
    0 let l i depth in
        begin
            l i __fl-lexeme let t in
                t "[" string-equal? t "{" string-equal? or t "(" string-equal? or if 1 depth+! end
                t "]" string-equal? t "}" string-equal? or t ")" string-equal? or if 1 depth-! end
            end
            1 i+!
            depth 0 <= i l list-length >= or if break end
        again
        i
    end
end
compile-only

# The tokens from i are `T { ... }` up to the end of the list.
[*, tokens:any | i:int] -> [* | bool]
word __fl-whole?
    let l i in
        i 1 + l list-length < not if 0 ret end
        l i 1 + __fl-lexeme "{" string-equal? not if 0 ret end
        l i 1 + __fl-group l list-length ==
    end
end
compile-only

# The tokens of a const have the room for a struct before its name: where the name is.
[* | tokens:any] -> [* | i:int]
word __fl-start
    dup 1 __fl-lexeme "_fl-room" string-ends-with? if drop 2 else drop 0 end
end
compile-only

# A token `NAME:` of a struct's fields.
[* | text:any] -> [* | bool]
word __fl-key?
    dup ":" string-ends-with? swap dup string-length 1 > swap dup "\"" string-starts-with? swap "'" string-starts-with? or not
    and and
end
compile-only

# The fields given: a list of {name token value}, value the tokens up to the next one.
[*, tokens:any | at:any] -> [* | given:any]
word __fl-given
    list-new 0 let l at out i in
        begin
            i l list-length >= if break end
            l i list-get dup token-lexeme let k name in
                name __fl-key? not if
                    nil "expected `FIELD: VALUE`, got '" name "'" __fl-join k __fl-fail
                end
                1 i+!
                list-new begin
                    i l list-length >= or-if l i __fl-lexeme __fl-key? end if break end
                    l i __fl-group let e in
                        l i e list-slice list-extend
                        e i!
                    end
                again
                let v in
                    v list-empty? if nil "'" name "' has no value" __fl-join k __fl-fail end
                    out map-new "name" name 0 -1 string-slice map-set "token" k map-set "value" v map-set list-append drop
                end
            end
        again
        out
    end
end
compile-only

# ---------------------------------------------------------------------------
#  The code of T{ ... }
# ---------------------------------------------------------------------------

# Tokens of the code made, at the place of a token.
[*, out:a, text:any | at:any] -> [* | out:a]
word __fl-add
    swap " " string-split let at parts in
        parts list-length for i in at parts i list-get token-with-lexeme list-append end
    end
end
compile-only

# A field's VALUE written in its declaration.
[*, field:any, at:any | out:a] -> [* | out:a]
word __fl-default
    let f at out in
        out f "value" __fl-get "<the field's value>" ct-tokenizer-run let v in
            v list-length for i in at v i list-get token-lexeme token-with-lexeme list-append end
        end
    end
end
compile-only

# The code that sets one field: path the name its words start with (`_f.at`), v its value.
[*, out:a, path:any, field:any, v:any | at:any] -> [* | out:a]
word __fl-field
    let out path f v at in
        nil path "." f "name" __fl-get __fl-join let name in
            v __fl-start let s in
                f "array?" __fl-get if
                    v 0 __fl-lexeme "0" string-equal? v list-length 1 == and if
                        out nil name ".addr " f "size" __fl-get int>string " 0 memset" __fl-join at __fl-add ret
                    end
                    v 0 __fl-lexeme "[" string-equal? not if
                        nil "'" f "name" __fl-get "' is an array: its value is `[ ... ]`, or 0 for all zeros" __fl-join v 0 list-get __fl-fail
                    end
                    1 0 f "count" __fl-get let i n count in
                        begin
                            v i __fl-lexeme "]" string-equal? if break end
                            v i 1 + __fl-lexeme "_fl-room" string-ends-with? if 2 i+! end
                            i 1 + v list-length < and-if v i 1 + __fl-lexeme "{" string-equal? end if i 1 + else i end
                            v swap __fl-group let e in
                                v i e list-slice let one in
                                    f "holds" __fl-get "value" string-equal? if
                                        out n int>string at __fl-add one list-extend nil name "![]" __fl-join at __fl-add drop
                                    elif one 0 __fl-whole? if
                                        out nil n int>string " " name "[]" __fl-join at __fl-add one list-extend "drop" at __fl-add drop
                                    else
                                        nil "'" f "name" __fl-get "' is an array of structs: an element is `T{ ... }`" __fl-join one 0 list-get __fl-fail
                                    end
                                end
                                e i!
                            end
                            1 n+!
                        again
                        n count != if
                            nil "'" f "name" __fl-get "' has " count int>string " elements, got " n int>string __fl-join v 0 list-get __fl-fail
                        end
                    end
                elif f "holds" __fl-get "struct" string-equal? not if
                    v list-length 1 == v 1 __fl-lexeme "_fl-cells" string-equal? v list-length 2 == and or and-if v 0 __fl-lexeme "\"" string-starts-with? f "type" __fl-get "str" string-equal? not and end if
                        nil "'" f "name" __fl-get "' is of type " f "type" __fl-get ", not a text" __fl-join v 0 list-get __fl-fail
                    end
                    out v list-extend nil name "!" __fl-join at __fl-add drop
                elif v s __fl-whole? if
                    v s __fl-lexeme __fl-struct let t in
                        t nil? or-if t "name" __fl-get f "kind" __fl-get string-equal? not end if
                            nil "'" f "name" __fl-get "' is a " f "type" __fl-get ", not a " v s __fl-lexeme __fl-join v s list-get __fl-fail
                        end
                        out name t v s 2 + -1 list-slice v s list-get __fl-fields drop
                    end
                else
                    nil name ".addr" __fl-join out swap at __fl-add v list-extend
                    f "size" __fl-get int>string at __fl-add "memcpy 2drop" at __fl-add drop
                end
            end
        end
        out
    end
end
compile-only

# The code that sets a struct's fields from the tokens between its { and }.
[*, out:a, path:any, type:any, tokens:any | at:any] -> [* | out:a]
word __fl-fields
    let out path t tokens at in
        tokens at __fl-given t "fields" __fl-get map-new list-new let given fields seen missing in
            # (a cunion's field may be smaller than it: the bytes after it are 0)
            t "form" __fl-get "cunion" string-equal? if
                out nil path dup "." string-contains? if ".addr" else "" end " " t "size" __fl-get int>string " 0 memset" __fl-join at __fl-add drop
            end
            given list-length for i in
                given i list-get dup "name" __fl-get let g name in
                    seen name map-has? if nil "'" name "' is given twice" __fl-join g "token" __fl-get __fl-fail end
                    seen name 1 map-set drop
                    nil fields list-length for j in
                        fields j list-get dup "name" __fl-get name string-equal? if nip else drop end
                    end
                    let f in
                        f nil? if
                            nil "'" t "name" __fl-get "' has no field '" name "'" __fl-join g "token" __fl-get __fl-fail
                        end
                        f "open?" __fl-get if
                            nil "'" name "' is an array of open length: set its elements one by one" __fl-join g "token" __fl-get __fl-fail
                        end
                        out path f g "value" __fl-get g "token" __fl-get __fl-field drop
                    end
                end
            end
            t "form" __fl-get "cunion" string-equal? if
                given list-length 1 != if nil "a cunion has one of its fields, got " given list-length int>string __fl-join at __fl-fail end
                out ret
            end
            fields list-length for j in
                fields j list-get let f in
                    seen f "name" __fl-get map-has? f "open?" __fl-get or not if
                        f "value" map-has? if out path f f at list-new __fl-default at __fl-field drop
                        else missing f "name" __fl-get list-append drop end
                    end
                end
            end
            missing list-empty? not if
                nil "'" t "name" __fl-get "' needs " missing ", " string-join
                " too: give a value here, or one for all in the declaration (`field NAME TYPE = VALUE`)" __fl-join at __fl-fail
            end
        end
        out
    end
end
compile-only

# A type's name without what its file is imported as.
[* | name:any] -> [* | name:any]
word __fl-base dup "(" string-contains? not if "." string-split list-last end end
compile-only

# The value that many cells under the top is the address of a struct of that type, or may
# be one; else an error at the token.
[*, depth:int, type:any, form:any | at:any] -> [*]
word __fl-takes
    3 pick ct-kind-top let depth type form at top in
        top nil? or-if top "ptr" string-equal? top "any" string-equal? or end if ret end
        top __fl-base type __fl-base string-equal? if ret end
        top __fl-struct nil? not top "int" string-equal? or top "float" string-equal? or top "str" string-equal? or top "bool" string-equal? or if
            nil "`" form "` takes the address of a " type ", not a value of the type " top __fl-join at __fl-fail
        end
    end
end
compile-only

# `T {`, T the current token (see ct-type-words).
[*] -> [*]
word _fl-code
    ct-parser-current dup token-lexeme ct-program-type 0 ct-kind-top let at t top in
        ct-parser-consume drop
        "{" "}" ct-parser-collect-balanced not if drop nil "`" at token-lexeme "{` has no closing `}`" __fl-join at __fl-fail end
        let tokens in
            0 at token-lexeme nil over "{ ... }" __fl-join at __fl-takes
            list-new
            # (memory of no known type is taken as a T)
            top nil? or-if top "ptr" string-equal? top "any" string-equal? or end if
                nil "as " at token-lexeme __fl-join at __fl-add
            end
            nil "let _f:" at token-lexeme " in" __fl-join at __fl-add
            "_f" t tokens at __fl-fields
            "_f end" at __fl-add
            ct-parser-inject
        end
    end
end
immediate
compile-only

# ---------------------------------------------------------------------------
#  Fixed data
# ---------------------------------------------------------------------------
#
# `const NAME VALUE` is made a word of compile-time code that leaves the value, run at once;
# what it left is then written as the program's data.  The addresses in it are known by
# what the store has for them: "fill.room ADDRESS", a room for a struct, {type label};
# "fill.text NUMBER ADDRESS", the length of a text in the const of that number
# ("fill.number"); and "fill.const NAME", the address of the room a const is.

# An address's key in the store.
[*, kind:any | at:any] -> [* | key:any]
word __fl-key int>string string-append end
compile-only

[* | at:any] -> [* | key:any]
word __fl-text-key
    "fill.text " "fill.number" ct-store-get drop __fl-key " " string-append swap __fl-key
end
compile-only

# Room for a struct of a const, its bytes 0.
[*, size:int | type:any] -> [* | p:ptr]
word _fl-room
    let size type in
        size alloc let p in
            p size 0 memset
            "fill.room " p __fl-key map-new "type" type map-set ct-store-set
            p
        end
    end
end
compile-only

[*, a:ptr | n:int] -> [*, a:ptr | n:int]
word __fl-two end

# A text of a const as its two cells, its address noted: it may be put in the data alone
# (`"abc" drop`, a 0 is after its bytes).
[* | text:any] -> [*, a:ptr | n:int]
word _fl-cells
    __fl-two let a n in
        a __fl-text-key n ct-store-set
        a n
    end
end
compile-only

# A const of this kind named in another: its room, the same bytes.
[* | name:any] -> [* | p:ptr]
word _fl-known
    "fill.const " swap string-append 0 ct-store-get-or
end
compile-only

# A const's tokens with the room for each struct before its name, and each text as
# its two cells, as in a program.
[* | tokens:any] -> [* | tokens:any]
word __fl-rooms
    list-new let l out in
        l list-length for i in
            l i list-get let t in
                l i 1 + __fl-lexeme "{" string-equal? and-if t token-lexeme __fl-struct nil? not end if
                    out nil t token-lexeme ".size" __fl-join t __fl-add drop
                    out t nil "\"" t token-lexeme "\"" __fl-join token-with-lexeme list-append
                    "_fl-room" t __fl-add drop
                end
                t token-lexeme _fl-known if
                    out t nil "\"" t token-lexeme "\"" __fl-join token-with-lexeme list-append
                    "_fl-known" t __fl-add drop
                else
                    out t list-append drop
                    t token-lexeme "\"" string-starts-with? if out "_fl-cells" t __fl-add drop end
                end
            end
        end
        out
    end
end
compile-only

# The data being written: its lines, the rooms and lists still to write, the labels of the
# words named in it, and the number of its next label.
[*, name:any | at:any] -> [* | data:any]
word __fl-data
    let name at in
        map-new "name" name map-set "at" at map-set "lines" list-new map-set "queue" list-new map-set
        "words" list-new map-set "next" 0 map-set
    end
end
compile-only

[*, data:any | line:any] -> [*]
word __fl-line swap "lines" __fl-get swap list-append drop end
compile-only

# A new label of the data's.
[* | data:any] -> [* | label:any]
word __fl-label
    let d in
        # (the first is the data's own)
        d "next" __fl-get if d "address?" 1 map-set drop end
        d "next" __fl-get let n in
            d "next" n 1 + map-set drop
            d "name" __fl-get gvars-label let g in
                n if nil g "_" n int>string __fl-join else g end
            end
        end
    end
end
compile-only

# The bytes at addr, a 0 after them.
[*, data:any, label:any, p:any | n:int] -> [*]
word __fl-bytes
    let d label p n in
        list-new let bytes in
            n for i in bytes p i + u8@ int>string list-append drop end
            bytes "0" list-append drop
            d nil label ": db " bytes "," string-join __fl-join __fl-line
        end
    end
end
compile-only

# Whether a value of that type is an address: a pointer to a struct, a ptr, a type over it,
# or code.
[* | type:any] -> [* | bool]
word __fl-address?
    dup nil? if drop 0 ret end
    dup "*" string-ends-with? over "ptr" string-starts-with? or over "(" string-starts-with? or if drop 1 ret end
    dup __fl-struct nil? not if drop 1 ret end
    ct-kind-info dup nil? if drop 0 ret end
    "form" __fl-get "ptr" string-equal?
end
compile-only

# Whether the type is a list's.
[* | type:any] -> [* | bool]
word __fl-list? dup nil? if drop 0 else dup "Arr" string-equal? swap "Arr(" string-starts-with? or end end
compile-only

# A cell as an operand of `dq`: a number, or the label of what it is the address of.
[*, data:any, v:any, type:any | what:any] -> [* | operand:any]
word __fl-cell
    let d v type what in
        v 0 == if "0" ret end
        # (no address is that small)
        v 4096 u< not if
            "fill.room " v __fl-key ct-store-get let r found in
                found if
                    r "label" map-has? if d "address?" 1 map-set drop r "label" __fl-get ret end
                    d __fl-label let label in
                        "fill.room " v __fl-key r "label" label map-set ct-store-set
                        d "queue" __fl-get map-new "at" v map-set "label" label map-set "type" r "type" __fl-get map-set list-append drop
                        label ret
                    end
                end
            end
            v __fl-text-key ct-store-get let bytes found in
                found if
                    d __fl-label let label in
                        d "queue" __fl-get map-new "at" v map-set "label" label map-set "bytes" bytes map-set list-append drop
                        label ret
                    end
                end
            end
        end
        type __fl-list? if
            d __fl-label let label in
                d "queue" __fl-get map-new "at" v map-set "label" label map-set "list" type "Arr" string-equal? if "" else type 4 -1 string-slice end map-set list-append drop
                label ret
            end
        end
        v ct-address-word let named label in
            named nil? not if d "words" __fl-get label list-append drop d "address?" 1 map-set drop label ret end
        end
        type __fl-address? if
            nil what " is an address in the compiler's memory: fixed data may hold 0, `&WORD`, a text, a `T{ ... }`, a list `[ ... ]` or another const of them" __fl-join
            d "at" __fl-get __fl-fail
        end
        v int>string
    end
end
compile-only

# The value of that many bytes at p, as a line.
[*, data:any, p:any, size:int, type:any | what:any] -> [*]
word __fl-value
    let d p size type what in
        size 1 == if d nil "db " p u8@ int>string __fl-join __fl-line
        elif size 2 == if d nil "dw " p u16@ int>string __fl-join __fl-line
        elif size 4 == if d nil "dd " p u32@ int>string __fl-join __fl-line
        elif size 8 == if d nil "dq " d p @ type what __fl-cell __fl-join __fl-line
        elif size 16 == and-if type "str" string-equal? end if
            p 8 + @ 0 == p @ 0 == and if d "dq 0, 0" __fl-line ret end
            d __fl-label let label in
                d nil "dq " label ", " p 8 + @ int>string __fl-join __fl-line
                d "queue" __fl-get map-new "at" p @ map-set "label" label map-set "bytes" p 8 + @ map-set list-append drop
            end
        else size for i in d nil "db " p i + u8@ int>string __fl-join __fl-line end end
    end
end
compile-only

[*, data:any | n:int] -> [*]
word __fl-pad let d n in n 0 > if d nil "times " n int>string " db 0" __fl-join __fl-line end end end
compile-only

# The struct of that type at p.
[*, data:any, p:any | type:any] -> [*]
word __fl-write
    let d p t in
        t "form" __fl-get "cunion" string-equal? if
            t "size" __fl-get for i in d nil "db " p i + u8@ int>string __fl-join __fl-line end ret
        end
        t "fields" __fl-get 0 let fields at in
            fields list-length for i in
                fields i list-get let f in
                    f "open?" __fl-get not if
                        d f "offset" __fl-get at - __fl-pad
                        f "array?" __fl-get if f "count" __fl-get else 1 end let count in
                            f "size" __fl-get count / let size in
                                count for j in
                                    p f "offset" __fl-get + j size * + let q in
                                        f "holds" __fl-get "struct" string-equal? if d q f "kind" __fl-get ct-program-type __fl-write
                                        else
                                            d q size f "type" __fl-get dup "str" string-equal? not if drop f "kind" __fl-get end
                                            nil "the field '" f "name" __fl-get "' of '" t "name" __fl-get "'" __fl-join __fl-value
                                        end
                                    end
                                end
                            end
                        end
                        f "offset" __fl-get f "size" __fl-get + at!
                    end
                end
            end
            d t "size" __fl-get at - __fl-pad
        end
    end
end
compile-only

# All that is left to write.
[* | data:any] -> [*]
word __fl-rest
    let d in
        begin
            d "queue" __fl-get list-empty? if break end
            d "queue" __fl-get list-pop-front drop swap drop let r in
                r "bytes" map-has? if d r "label" __fl-get r "at" __fl-get r "bytes" __fl-get __fl-bytes continue end
                d "align 8" __fl-line d nil r "label" __fl-get ":" __fl-join __fl-line
                r "list" map-has? if
                    r "at" __fl-get let p in
                        d nil "dq " p @ int>string __fl-join __fl-line
                        r "list" __fl-get dup "str" string-equal? if 16 else 8 end let type size in
                            p @ 8 * size / for i in
                                d p 8 + i size * + size type nil "element " i int>string " of the list" __fl-join __fl-value
                            end
                        end
                    end
                else d r "at" __fl-get r "type" __fl-get ct-program-type __fl-write end
            end
        again
    end
end
compile-only

# The word NAME, that leaves the data's address.  (The words named in the data are named in a
# comment of its code: they are in the program when it is.)
[*, name:any, type:any | data:any] -> [*]
word __fl-accessor
    let name type d in
        "fill.name" ct-store-get drop let at in
            # (without arr.sl there is no kind of a list)
            type "Arr" string-starts-with? and-if "Arr" ct-kind-info nil? end if "ptr" type! end
            name nil "[*] -> [* | p:" type "]" __fl-join ct-def-set-kinds drop
            at ":asm" token-with-lexeme
            at nil "lea rax, [rel " name gvars-label "]\nsub r12, 8\nmov [r12], rax\n; " d "words" __fl-get " " string-join "\n" __fl-join token-with-lexeme
            let asm code in `$( asm ) $( at ) { $( code ) } ;` emit end
        end
    end
end
compile-only

# The const's value has been run: v, of that type.
[*, v:any | type:any] -> [*]
word __fl-made
    "fill.name" ct-store-get drop let v type at in
        at token-lexeme let name in
            name at __fl-data let d in
                d v type nil "'" name "'" __fl-join __fl-cell drop
                d __fl-rest
                type __fl-list? if "fill.room " v __fl-key map-new "type" type map-set "label" name gvars-label map-set ct-store-set end
                # (the rooms of the structs under it are known by it alone)
                "fill.room " v __fl-key ct-store-has? and-if "fill.const " name string-append ct-store-has? not end if
                    "fill.const " name string-append v ct-store-set
                end
                nil d "address?" map-has? if "section .data.rel.ro\n" else "section .rodata\n" end d "lines" __fl-get "\n" string-join "\nsection .data" __fl-join ct-output-append-data
                name type nil? if "ptr" else type end d __fl-accessor
            end
        end
    end
end
compile-only

# (nil is under the value: a field's value that leaves one too many is told)
[*, nil:any | v:any] -> [*]
word _fl-end
    swap nil? not if
        "fill.name" ct-store-get drop let at in
            drop nil "const '" at token-lexeme "': the value of a field leaves more than its field takes" __fl-join at __fl-fail
        end
    end
    "fill.type" nil ct-store-get-or __fl-made end
compile-only

# The word that made the const is gone, once it has run.
[*] -> [*]
word _fl-done nil "_fixed." "fill.name" ct-store-get drop token-lexeme __fl-join ct-def-unregister end
compile-only

# The type of a list with those tokens: Arr(T) when each element is a `T{ ... }`, a number,
# a text or `&WORD`.
[* | tokens:any] -> [* | type:any]
word __fl-list-type
    nil 1 let l type i in
        begin
            i l list-length 1 - >= if break end
            l i __fl-lexeme let t in
                l i 1 + __fl-lexeme "{" string-equal? if i 1 + i! t
                elif t "\"" string-starts-with? if "str"
                elif t "&" string-starts-with? if "ptr"
                elif t "'" string-starts-with? if "int"
                elif t try-string>int nip if "int"
                else "Arr" ret end
                let one in
                    type nil? if one type! elif type one string-equal? not if "Arr" ret end
                end
            end
            l i __fl-group i!
        again
        type nil? if "Arr" else nil "Arr(" type ")" __fl-join end
    end
end
compile-only

# const NAME T{ ... } and const NAME [ ... ], NAME the current token (see ct-type-words).
[*] -> [*]
word _fl-const
    ct-parser-current list-new ct-parser-consume let at value first in
        value first list-append drop
        first token-lexeme "[" string-equal? if "[" "]" else value ct-parser-consume list-append drop "{" "}" end
        let open close in
            open close ct-parser-collect-balanced not if
                drop nil "const '" at token-lexeme "': '" open "' has no closing '" close "'" __fl-join at __fl-fail
            end
            value swap list-extend at close token-with-lexeme list-append drop
        end
        "fill.name" at ct-store-set "fill.number" "fill.number" 0 ct-store-get-or 1 + ct-store-set
        "fill.type" first token-lexeme "[" string-equal? if value __fl-list-type else first token-lexeme end ct-store-set
        nil "_fixed." at token-lexeme __fl-join let fixed in
            list-new "word" at __fl-add nil fixed " nil" __fl-join at __fl-add
            value __fl-rooms list-extend
            "_fl-end end compile-only compile-time" at __fl-add fixed at __fl-add "compile-time _fl-done" at __fl-add
            ct-parser-inject
        end
    end
end
immediate
compile-only

# The kind of the local for that field of the type of that name, as it is written after a
# let's name: with what the type's own name has before its `.`, when there is such a kind
# (nil: none).
[*, field:any | type:any] -> [* | kind:any]
word __fl-let-kind
    let f type in
        f "array?" __fl-get f "holds" __fl-get "bytes" string-equal? f "type" __fl-get "str" string-equal? not and or if "ptr" ret end
        f "kind" __fl-get let k in
            k nil? if nil ret end
            k "ptr(" string-starts-with? if "ptr" ret end
            type "." string-split let parts in
                parts list-length 1 > if
                    nil parts 0 parts list-length 1 - list-slice "." string-join "." k __fl-join let with in
                        with ct-kind-info nil? not with ct-program-type nil? not or if with ret end
                    end
                end
            end
            k ct-kind-info nil? k ct-program-type nil? and if nil else k end
        end
    end
end
compile-only

# `{ x y: other }` of a let's names, the { the current token: a map of the struct (type,
# name, at) and its fields ("take": name of the field, its map, the local's token), the
# tokens read up to the type's end.
[* | at:any] -> [* | group:any]
word __fl-let-group
    map-new "at" 2 pick map-set "take" list-new map-set let at g in
        list-new let names in
            begin
                ct-parser-eof? if "`{` in a let's names has no closing `}`" at __fl-fail end
                ct-parser-consume let t in
                    t token-lexeme "}" string-equal? if break end
                    names t list-append drop
                end
            again
            names list-empty? if "no fields between the { and }: write their names, `let { x y }:Point in`" at __fl-fail end
            ct-parser-eof? if "" else 0 ct-parser-peek token-lexeme end let type in
                type ":" string-starts-with? type string-length 1 > and not if
                    "the fields of what? write the struct's name after the }: `let { x y }:Point in`" at __fl-fail
                end
                ct-parser-consume drop
                type 1 type string-length string-slice type!
                ct-parser-eof? not and-if 0 ct-parser-peek token-lexeme "(" string-equal? end if
                    ct-parser-consume drop "(" ")" ct-parser-collect-balanced drop let l in
                        nil type "(" __fl-join l list-length for i in l i __fl-lexeme string-append end ")" string-append type!
                    end
                end
                type __fl-struct let s in
                    s nil? if nil "'" type "' is no struct" __fl-join at __fl-fail end
                    g "type" type map-set drop
                    s "fields" __fl-get 0 let fields i in
                        while i names list-length < do
                            names i list-get dup token-lexeme let t n in
                                n ":" string-ends-with? if
                                    n 0 n string-length 1 - string-slice n!
                                    i 1 + names list-length >= if nil "'" n ":' has no name after it for the local" __fl-join t __fl-fail end
                                    1 i+! names i list-get t!
                                end
                                t token-lexeme ":" string-contains? if
                                    nil "'" t token-lexeme "': the local has the field's type, write only its name" __fl-join t __fl-fail
                                end
                                nil fields list-length for j in
                                    fields j list-get dup "name" __fl-get n string-equal? if nip else drop end
                                end
                                let f in
                                    f nil? if nil "'" s "name" __fl-get "' has no field '" n "'" __fl-join t __fl-fail end
                                    g "take" __fl-get map-new "field" n map-set "of" f map-set "as" t map-set list-append drop
                                end
                            end
                            1 i+!
                        end
                    end
                end
            end
        end
        g
    end
end
compile-only

# No name is there twice, those before the first group (strings) and the others.
[*, names:any | items:any] -> [*]
word __fl-let-twice
    map-new let names items seen in
        names list-length for i in seen names i list-get ":" string-split 0 list-get 1 map-set drop end
        items list-length for k in
            items k list-get let g in
                g "name" map-has? if
                    list-new map-new "as" g "at" __fl-get map-set list-append
                else g "take" __fl-get end
                let take in
                    take list-length for i in
                        take i list-get "as" __fl-get let t in
                            t token-lexeme ":" string-split 0 list-get let n in
                                seen n map-has? if nil "'" n "' is there twice among the names" __fl-join t __fl-fail end
                                seen n 1 map-set drop
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

# The names of a let (or of another word that binds names, `word`) with a struct's fields
# among them, from the first `{` on (the current token; see ct-type-words): the
# values are put where plain names take them, and the same block opened with plain names.
#   p let { x y: height }:Point n in   is   >r >r r@ Point.x@ r> Point.y@ r> let x height n in
[*] -> [*]
word _fl-let
    ct-let-names ct-parser-current list-new list-new let word_ names at items out in
        at let t in
            begin
                t token-lexeme "{" string-equal? if items t __fl-let-group list-append drop
                else
                    # (a kind in brackets after a name)
                    t token-lexeme let n in
                        n ":" string-contains? and-if ct-parser-eof? not end and-if 0 ct-parser-peek token-lexeme "(" string-equal? end if
                            ct-parser-consume drop "(" ")" ct-parser-collect-balanced drop let l in
                                nil n "(" __fl-join l list-length for i in l i __fl-lexeme string-append end ")" string-append n!
                            end
                        end
                        items map-new "name" n map-set "at" t map-set list-append drop
                    end
                end
                ct-parser-eof? if nil "'" word_ "' without 'in' after its names" __fl-join at __fl-fail end
                ct-parser-consume t!
                t token-lexeme "in" string-equal? if break end
            again
            # (a str takes two cells)
            0 let depth in
                items list-length for k in
                    items items list-length 1 - k - list-get let g in
                        g "name" map-has? if
                            g "name" __fl-get ":str" string-ends-with? if out ">r" at __fl-add drop 1 depth+! end
                        else depth g "type" __fl-get nil "let { ... }:" g "type" __fl-get __fl-join g "at" __fl-get __fl-takes end
                        out ">r" at __fl-add drop
                        1 depth+!
                    end
                end
            end
            names items __fl-let-twice
            items list-length for k in
                items k list-get let g in
                    g "name" map-has? if
                        out "r>" at __fl-add drop
                        g "name" __fl-get ":str" string-ends-with? if out "r>" at __fl-add drop end
                    else
                        g "take" __fl-get let take in
                            take list-length for i in
                                take i list-get let f in
                                    out i take list-length 1 - == if "r>" else "r@" end at __fl-add
                                    nil g "type" __fl-get "." f "field" __fl-get
                                    f "of" __fl-get dup "array?" __fl-get over "holds" __fl-get "value" string-equal? not or swap "type" __fl-get "str" string-equal? not and if ".addr" else "@" end
                                    __fl-join f "as" __fl-get __fl-add drop
                                end
                            end
                        end
                    end
                end
            end
            out word_ at __fl-add drop
            names list-length for i in out names i list-get at __fl-add drop end
            items list-length for k in
                items k list-get let g in
                    g "name" map-has? if out g "name" __fl-get g "at" __fl-get __fl-add drop
                    else
                        g "take" __fl-get let take in
                            take list-length for i in
                                take i list-get let f in
                                    f "of" __fl-get g "type" __fl-get __fl-let-kind let kind in
                                        out f "as" __fl-get token-lexeme kind nil? not if nil swap ":" kind __fl-join end f "as" __fl-get __fl-add drop
                                    end
                                end
                            end
                        end
                    end
                end
            end
            out "in" t __fl-add ct-parser-inject
        end
    end
end
immediate
compile-only

[*] -> [*]
word __fl-start-up "_fl-code" "_fl-const" "_fl-let" ct-type-words end
compile-only
compile-time __fl-start-up
