# soa - structs of arrays: an array of structs kept a field at a time
#
#   import soa.sl
#
#   struct Point field x f32 field y f32 field id i32 end
#   make Points Soa(Point)             # Points.push, Points.x@, ... and the kind Points
#
#   100 Points.new p Points.push let ps in
#       ps 0 Points.x@ f>str puts      # element 0's x
#       ps 0 2.5 Points.x!
#       ps Points.x.column             # every x: an address and how many
#   end
#
# In memory all x stand together, then all y, then all id: a loop over one or
# two fields reads those only, and simd.sl's words take four x at once.  A
# program that uses most fields of one element at a time, or picks elements in
# no order, is better off with structs one after the other (`S.[]`) or a
# Vec(Point) of containers.sl.
#
# A field f of the struct (a field of any type `struct` takes) has the words
#
#   Points.f@       [*, ps | i] -> [* | v]       element i's field, as Point.f@
#   Points.f!       [*, ps, i | v] -> [*]
#   Points.f.addr   [*, ps | i] -> [* | addr]
#   Points.f.data   [* | ps] -> [* | addr]       the column: the f of element 0
#   Points.f.column [* | ps] -> [*, addr | n]    the column and the length
#   Points.f.size   [*] -> [* | bytes]           from one element's f to the next's
#
# On a `let ps:Points` they are the name's: `i ps.x@`, `v i ps.x!`,
# `n i ps.x+!` (adds to it), `ps.x.column`, `i k ps.tags@[]`,
# `v i k ps.tags![]`; the code is the same.
#
# A struct in the struct is one field: its column holds whole structs, and
# `ps i Points.pos.x@`, `Points.pos.addr` (a pointer to one) and the like read
# in it.  To have a column for x and one for y, make them fields of their own.
# An array field is one too, with `ps i k Points.tags@[]`, `Points.tags![]`
# and `Points.tags[]`.
#
# Each column starts at a multiple of 64, and there is room after its last
# element up to a multiple of 64: a loop that goes 16 bytes at a time may read
# and write past the length, up to the next multiple of 16.
#
# Elements go in and come out as whole structs (push, set, get), which are
# copied: the Soa keeps no address of one (so a struct with relative pointers
# of relptr.sl cannot be in one).  An index is not checked.
#
# Layout: one block of memory,
#   [h + 0]    how many elements
#   [h + 8]    how many it has room for
#   [h + 16]   how many columns
#   [h + 24]   the allocator it comes from (blk.sl; 0: blk.sl's own)
#   [h + 32]   the block's bytes
#   [h + 40 + 16 k]  the address of column k, and the size of an element in it
# and the columns.

import stdlib.sl
import blk.sl
import template.sl
import ct_store.sl

# ---- What the templates' words call -----------------------------------------

#__soa_col [*, h:ptr | k:int] -> [* | at:ptr]
# Where the handle has column k's address and size.
inline word __soa_col 16 * + 40 + end

#__soa_bytes [*, n:int, row:int | cap:int] -> [* | bytes:int]
# The bytes of a block with n columns, row bytes an element in all.
word __soa_bytes * over 16 * 40 + + swap 128 * + 64 + end

#__soa_row [* | h:ptr] -> [* | row:int]
word __soa_row
    0 let h row in
        h 16 + @ for k in h k __soa_col 8 + @ row + row! end
        row
    end
end

#__soa_place [* | h:ptr] -> [*]
# The columns' addresses, from their sizes and the capacity.
word __soa_place
    dup dup 16 + @ __soa_col let h at in
        h 16 + @ for k in
            at 63 + -64 band at!
            h k __soa_col let c in
                c at !
                # (columns of a round size would start at the same place of
                #  the cache's sets, one after the other)
                c 8 + @ h 8 + @ * at + 64 + at!
            end
        end
    end
end

#_soa_new [*, cap:int, A:ptr, n:int, row:int | sizes:ptr] -> [* | h:ptr]
# An empty one with n columns; sizes [* | at] -> [*] writes their sizes, one
# each 16 bytes.
word _soa_new
    let cap A n row sizes in
        cap 1 < if 1 cap! end
        n row cap __soa_bytes let bytes in
            A bytes a_alloc let h in
                h 0 !  h 8 + cap !  h 16 + n !  h 24 + A !  h 32 + bytes !
                h 48 + sizes call
                h __soa_place
                h
            end
        end
    end
end

#_soa_free [* | h:ptr] -> [*]
word _soa_free dup 24 + @ swap dup 32 + @ a_free end

#_soa_copy [*, h:ptr | cap:int] -> [* | new:ptr]
# A copy with room for cap elements (as many as there are, at least).
word _soa_copy
    let h cap in
        cap h @ max 1 max cap!
        h 16 + @ h __soa_row cap __soa_bytes let bytes in
            h 24 + @ bytes a_alloc let new in
                new h h 16 + @ 16 * 40 + memcpy 2drop
                new 8 + cap !
                new 32 + bytes !
                new __soa_place
                h 16 + @ for k in
                    new k __soa_col @ h k __soa_col dup @ swap 8 + @ h @ * memcpy 2drop
                end
                new
            end
        end
    end
end

#_soa_reserve [*, h:ptr | cap:int] -> [* | h:ptr]
word _soa_reserve
    over 8 + @ over >= if drop ret end
    over swap _soa_copy swap _soa_free
end
noinline

#_soa_room [* | h:ptr] -> [* | h:ptr]
# Room for one more.
word _soa_room
    dup @ over 8 + @ < if ret end
    dup 8 + @ 2 * _soa_reserve
end

#_soa_resize [*, h:ptr | n:int] -> [* | h:ptr]
word _soa_resize
    0 max let h n in
        n h 8 + @ > if h n h 8 + @ 2 * max _soa_reserve h! end
        h @ let had in
            n had > if
                h 16 + @ for k in
                    h k __soa_col dup @ swap 8 + @ let at size in at had size * + n had - size * memzero end
                end
            end
        end
        h n !
        h
    end
end

#_soa_remove [*, h:ptr | i:int] -> [*]
# Takes element i out, those after it moving down.
word _soa_remove
    let h i in
        h @ 1 - i - let after in
            h 16 + @ for k in
                h k __soa_col dup 8 + @ swap @ over i * + let size at in at at size + after size * memmove end
            end
        end
        h h @ 1 - !
    end
end

#_soa_swap_remove [*, h:ptr | i:int] -> [*]
# Takes element i out, the last one taking its place.
word _soa_swap_remove
    let h i in
        h @ 1 - let last in
            i last != if
                h 16 + @ for k in
                    h k __soa_col dup 8 + @ swap @ let size at in at i size * + at last size * + size memcpy 2drop end
                end
            end
            h last !
        end
    end
end

# ---- The words of a struct's fields -------------------------------------------

#__sa-fail [*, message | token] -> [*]
# An error at the token, at the `make` when it is one of a template's.
word __sa-fail
    dup token-expansion-chain dup list-length 0 > if nip 0 list-get expansion-frame-call-site else drop token-origin end
    let msg at in
        "error" "soa-invalid" "ct_diagnostic" nil msg at list-new diagnostic-new ct-diagnostic-raise
    end
end
compile-only

#__sa-get [*, map | key] -> [* | value]
word __sa-get map-get drop end
compile-only

#__sa-fill [*, text | list] -> [* | text]
# The text with each `$1`, `$2` ... in it the list's first, second ... item.
word __sa-fill
    let t l in
        l list-length for i in t "$" i 1 + int>string string-append l i list-get string-replace t! end
        t
    end
end
compile-only

#__sa-type [* | name] -> [* | type]
# The struct, cstruct ... of that name as ct-program-types has it, else nil.
word __sa-type
    ct-program-types let name l in
        l list-length for i in l i list-get let t in t "name" __sa-get name string-equal? if t ret end end end
        nil
    end
end
compile-only

#__sa-array? [* | field] -> [* | flag]
word __sa-array? "array?" __sa-get end
compile-only

#__sa-step [* | field] -> [* | bytes]
# The size of the field, of an array's element.
word __sa-step dup "size" __sa-get swap "count" __sa-get / end
compile-only

#__sa-holds? [*, field | what] -> [* | flag]
word __sa-holds? swap "holds" __sa-get string-equal? end
compile-only

#__sa-pair? [* | field] -> [* | flag]
# A value of two cells, of a kind with words of its own (simd.sl's vectors).
word __sa-pair? dup "bytes" __sa-holds? swap "kind" __sa-get nil? not and end
compile-only

#__sa-access [*, field | store?] -> [* | word]
# The word that reads (or writes) the field at its address, "" for one of no
# type (bytes, a struct in it).
word __sa-access
    let f store in
        f __sa-pair? if f "kind" __sa-get store if "!" else "@" end string-append ret end
        f "value" __sa-holds? not if "" ret end
        f __sa-step let size in
            size 8 == if store if "!" else "@" end ret end
            f "kind" __sa-get dup nil? if drop 0 else "float" string-equal? end if store if "f32!" else "f32@" end ret end
            size 1 == if store if "u8!" elif f "signed?" __sa-get if "i8@" else "u8@" end ret end
            store if "u" elif f "signed?" __sa-get if "i" else "u" end
            size 8 * int>string string-append store if "!" else "@" end string-append
        end
    end
end
compile-only

#__sa-times [* | size] -> [* | text]
# Code for an index times the size.
word __sa-times dup 1 == if drop "" else int>string " * " string-append end end
compile-only

#__sa-kinded [*, name | kind] -> [* | text]
# NAME:KIND in an effect.
word __sa-kinded dup nil? if drop else ":" swap string-append string-append end end
compile-only

#__sa-address [* | field] -> [* | text]
# The field's address in an effect: a struct's is of its kind.
word __sa-address "at" swap dup "struct" __sa-holds? if "kind" __sa-get else drop "ptr" end __sa-kinded end
compile-only

# Definitions being made are a map: "out" their texts, "soa" the new kind's
# name, "w" the name the next ones start with, "names" what `$1` ... in their
# code and effects stand for.

#__sa-add [*, defs, suffix, code, effect | doc] -> [*]
word __sa-add
    let d suffix code effect doc in
        d "names" __sa-get d "w" __sa-get suffix string-append let names w in
            w effect names __sa-fill ct-definition-set-kinds drop
            w doc ct-definition-set-doc
            d "out" __sa-get "inline word " w string-append " " string-append code names __sa-fill string-append " end\n" string-append list-append drop
        end
    end
end
compile-only

#__sa-field [*, defs, w, at | field] -> [*]
# The words of a field, or of one of a struct in it: w its name (Points.pos.x),
# `at` the code that makes its address of the handle and the index.
word __sa-field
    let d w at f in
        f __sa-pair? f 0 __sa-access let pair load in
            list-new
            d "soa" __sa-get list-append at list-append
            "v" f "kind" __sa-get __sa-kinded list-append
            load list-append f 1 __sa-access list-append
            f __sa-address list-append
            f __sa-step __sa-times list-append f "kind" __sa-get dup nil? if drop "" end list-append
            d swap "names" swap map-set "w" w map-set drop
            d ".addr" at "[*, s:$1 | i:int] -> [* | $6]" "The address of the field in element i." __sa-add
            f __sa-array? if
                d "[]" "-rot $2 swap $7+" "[*, s:$1, i:int | k:int] -> [* | $6]" "The address of element k of the array in element i." __sa-add
                load "" string-equal? if ret end
                d "@[]" "-rot $2 swap $7+ $4" "[*, s:$1, i:int | k:int] -> [* | $3]" "Element k of the array in element i." __sa-add
                pair if "soa-pair:" w "![]" string-append string-append 1 ct-store-set end
                d "![]" pair if "let _s _i _k _v:$8 in _s _i $2 _k $7+ _v $5 end" else "2swap $2 rot $7+ swap $5" end
                "[*, s:$1, i:int, k:int | $3] -> [*]" "Sets element k of the array in element i." __sa-add
                ret
            end
            f "struct" __sa-holds? if
                f "kind" __sa-get dup __sa-type "fields" __sa-get let S fs in
                    fs list-length for i in
                        fs i list-get "." over "name" __sa-get string-append let g name in
                            d w name string-append at " " string-append S string-append name string-append ".addr" string-append g __sa-field
                        end
                    end
                end
                ret
            end
            load "" string-equal? if ret end
            pair if "soa-pair:" w "!" string-append string-append 1 ct-store-set end
            f "kind" __sa-get dup nil? if drop else "float" string-equal? if "soa-float:" w string-append 1 ct-store-set end end
            d "@" "$2 $4" "[*, s:$1 | i:int] -> [* | $3]" "The field of element i." __sa-add
            d "!" pair if "2swap $2 -rot $5" else "-rot $2 swap $5" end "[*, s:$1, i:int | $3] -> [*]" "Sets the field of element i." __sa-add
        end
    end
end
compile-only

#__sa-column [*, defs, k | field] -> [*]
# The words of the struct's k-th field.
word __sa-column
    let d k f in
        k 16 * 40 + int>string " + @" string-append let col in
            d d "soa" __sa-get "." string-append f "name" __sa-get string-append
            "swap " col string-append " swap " string-append f "size" __sa-get __sa-times string-append "+" string-append f __sa-field
            # (its names are those of the last word made)
            d "w" d "soa" __sa-get "." string-append f "name" __sa-get string-append map-set
            "names" list-new d "soa" __sa-get list-append col list-append f __sa-address list-append f "size" __sa-get int>string list-append map-set drop
            d ".data" "$2" "[* | s:$1] -> [* | $3]" "The column: the address of element 0's field." __sa-add
            d ".column" "dup $2 swap @" "[* | s:$1] -> [*, $3 | n:int]" "The column's address, and how many elements there are." __sa-add
            d ".size" "$4" "[*] -> [* | bytes:int]" "The bytes from one element's field to the next's." __sa-add
        end
    end
end
compile-only

#__sa-move [* | bytes] -> [* | text]
# Code [*, to | from] -> [*] that copies so many bytes.
word __sa-move
    let n in
        n 1 == if "u8@ u8!" elif n 2 == if "u16@ u16!" elif n 4 == if "u32@ u32!" elif n 8 == if "@ !"
        else n int>string " memcpy 2drop" string-append end
    end
end
compile-only

#__sa-columns [*, fields | code] -> [* | text]
# The code once for each column: `$1` where its address is in the handle, `$2`
# its size, `$3` its offset in the struct, `$4` an index times the size, `$5`
# the code that copies one.
word __sa-columns
    "" let fs code text in
        fs list-length for i in
            fs i list-get let f in
                text code list-new i 16 * 40 + int>string list-append f "size" __sa-get int>string list-append f "offset" __sa-get int>string list-append
                f "size" __sa-get __sa-times list-append f "size" __sa-get __sa-move list-append __sa-fill " " string-append string-append text!
            end
        end
        text
    end
end
compile-only

#__sa-relative? [* | name] -> [* | flag]
# The struct has relative pointers (relptr.sl), which are good at one place only.
word __sa-relative?
    let name in
        "relptr:" name string-append ct-store-has? if 1 ret end
        name __sa-type "fields" __sa-get let fs in
            fs list-length for i in
                fs i list-get let f in f "struct" __sa-holds? if f "kind" __sa-get __sa-relative? if 1 ret end end end
            end
        end
        0
    end
end
compile-only

#__sa-fields [*, soa, T | token] -> [* | fields]
# The struct's fields, an error at the token when it has none to split.
word __sa-fields
    let soa T tok in
        "Soa(" T string-append "): " string-append T __sa-type let what t in
            t nil? if 0 else "struct cstruct cunion" " " string-split t "form" __sa-get list-contains? end not if
                what T string-append " is no struct" string-append tok __sa-fail
            end
            t "form" __sa-get "cunion" string-equal? if
                what "a cunion's fields lie on each other, so they cannot be apart" string-append tok __sa-fail
            end
            T __sa-relative? if
                what T string-append " has relative pointers, which cannot be moved" string-append tok __sa-fail
            end
            t "fields" __sa-get let fs in
                fs list-length for i in
                    fs i list-get "open?" __sa-get if
                        what T string-append " ends in '" string-append fs i list-get "name" __sa-get string-append
                        "', an array of open length, so each one's size is its own" string-append tok __sa-fail
                    end
                    fs i list-get "size" __sa-get 1 < if
                        what "the field " string-append fs i list-get "name" __sa-get string-append " has no size" string-append tok __sa-fail
                    end
                end
                fs list-length 0 == if what "the struct has no fields" string-append tok __sa-fail end
                fs
            end
        end
    end
end
compile-only

#__sa-under [*, rest | pair?] -> [* | text]
# The code that puts a handle, pushed last, under the operands of the word
# with that end (pair?: its value is two cells).
word __sa-under
    let rest pair in
        rest "![]" string-ends-with? if pair if "-rot >r 2swap r> -rot" else "-rot >r rot r> swap" end ret end
        rest "[]" string-ends-with? if "-rot" ret end
        rest "!" string-ends-with? if pair if "swap 2swap" else "swap rot" end ret end
        rest "@" string-ends-with? rest ".addr" string-ends-with? or if "swap" ret end
        rest ".size" string-ends-with? if "drop" ret end
        ""
    end
end
compile-only

#_soa-field [*, name, soa | rest] -> [*]
# What `ps.x@` on a `let ps:Points` is (see ct-kind-fields): name "ps", soa
# "Points", rest ".x@".  `n i ps.x+!` is `i ps.x@ n + i ps.x!`.
word _soa-field
    ct-parser-current let name soa rest at in
        rest "+!" string-ends-with? if
            soa rest 0 -2 string-slice string-append let f in
                f "@" string-append ct-definition-exists? f "!" string-append ct-definition-exists? and "soa-pair:" f string-append "!" string-append ct-store-has? not and if
                    "dup " name string-append " swap " string-append f string-append "@ rot " string-append
                    "soa-float:" f string-append ct-store-has? "f+" ct-definition-exists? and if "f+ " else "+ " end string-append
                    name string-append " -rot " string-append f string-append "!" string-append
                    " " string-split list-new let ts new in
                        ts list-length for i in new at ts i list-get token-with-lexeme list-append drop end
                        new ct-parser-inject
                    end
                    ret
                end
            end
        end
        soa rest string-append let w in
            # (a word of a field, not the Soa's `len` or `push`)
            soa "." string-append rest "." string-split 1 list-get "@" "" string-replace "!" "" string-replace "[]" "" string-replace string-append
            ".data" string-append ct-definition-exists? w ct-definition-exists? and not if
                "'" name string-append "' is a " string-append soa string-append ": it has no field word '" string-append w string-append "'" string-append
                # (its own words are not the name's)
                w ct-definition-exists? if " (write `" string-append name string-append " " string-append w string-append "`)" string-append end
                at __sa-fail
            end
            name " " string-append rest "soa-pair:" w string-append ct-store-has? __sa-under string-append " " string-append w string-append
            " " string-split list-new let ts new in
                ts list-length for i in
                    ts i list-get dup "" string-equal? if drop else at swap token-with-lexeme new swap list-append drop end
                end
                new ct-parser-inject
            end
        end
    end
end
immediate
compile-only

#_soa-words [*] -> [*]
# `_soa-words Points Point`, in the template: the words of Point's fields, and
# those Soa's own words call.
word _soa-words
    ct-parser-current ct-parser-consume ct-parser-consume token-lexeme over token-lexeme let at name T soa in
        soa "_soa-field" ct-kind-fields
        soa T name __sa-fields list-new let fs out in
            map-new "out" out map-set "soa" soa map-set let d in
                fs list-length for i in d i fs i list-get __sa-column end
            end
            0 fs list-length for i in fs i list-get "size" __sa-get + end let row in
                out
                list-new soa list-append fs list-length int>string list-append row int>string list-append
                # (its sizes, at the handle's place for the first)
                fs "dup $1 40 - + $2 !" __sa-columns list-append
                fs "_p $3 + _s $1 + @ _i $4+ $5" __sa-columns list-append
                fs "_s $1 + @ _i $4+ _p $3 + $5" __sa-columns list-append
                let names in
                    "inline word $1.__n $2 end inline word $1.__row $3 end\nword $1.__sizes $4drop end\nword $1.__get let _s _i _p in $5end end\nword $1.__set let _s _i _p in $6end end\n"
                    names __sa-fill
                end
                list-append drop
            end
            out "" string-join "<soa.sl>" ct-tokenizer-run list-new let toks new in
                toks list-length for i in new name toks i list-get token-lexeme token-with-lexeme list-append drop end
                new ct-parser-inject
            end
        end
    end
end
immediate
compile-only

# ---- Soa ---------------------------------------------------------------------

# The structs T, a column for each field. A word that can grow it gives the Soa
# back, which may have moved: use that one.
template Soa(T)
    kind Soa ptr
    _soa-words Soa T

    #Soa.new [* | cap:int] -> [* | s:Soa]
    # An empty Soa with room for cap elements (at least 1).
    word Soa.new 0 Soa.__n Soa.__row &Soa.__sizes _soa_new as Soa end

    #Soa.new_in [*, cap:int | A:ptr] -> [* | s:Soa]
    # As Soa.new, its memory from the allocator A (blk.sl), for its growth too.
    word Soa.new_in Soa.__n Soa.__row &Soa.__sizes _soa_new as Soa end

    #Soa.free [* | s:Soa] -> [*]
    # Frees the Soa, not what its fields point to.
    word Soa.free _soa_free end

    #Soa.len [* | s:Soa] -> [* | n:int]
    inline word Soa.len @ end

    #Soa.cap [* | s:Soa] -> [* | cap:int]
    # How many elements it holds before it has to grow.
    inline word Soa.cap 8 + @ end

    #Soa.empty? [* | s:Soa] -> [* | flag:flag]
    inline word Soa.empty? @ 0 == end

    #Soa.get [*, s:Soa, i:int | p:T] -> [* | p:T]
    # Copies element i to the struct at p.
    word Soa.get dup >r Soa.__get r> as T end

    #Soa.set_at [*, s:Soa, i:int | p:T] -> [*]
    # Makes element i a copy of the struct at p.
    word Soa.set_at Soa.__set end

ifndef L2_NO_OLD_NAMES
    #Soa.set [*, s:Soa, p:T | i:int] -> [*]
    # Soa.set_at, by its older name and with the struct first.
    word Soa.set swap Soa.__set end
endif

    #Soa.push [*, s:Soa | p:T] -> [* | s:Soa]
    # Adds a copy of the struct at p at the end.
    word Soa.push
        swap _soa_room swap over dup @ rot Soa.__set
        dup dup @ 1 + ! as Soa
    end

    #Soa.add [* | s:Soa] -> [*, s:Soa | i:int]
    # Adds an element whose fields are not set yet; i is its index.
    word Soa.add _soa_room dup @ 2dup 1 + ! swap as Soa swap end

    #Soa.pop [* | s:Soa] -> [* | s:Soa]
    # Takes the last element off (nothing when there is none).
    word Soa.pop dup @ 0 > if dup dup @ 1 - ! end end

    #Soa.remove [*, s:Soa | i:int] -> [* | s:Soa]
    # Takes element i out, those after it moving down.
    word Soa.remove over swap _soa_remove end

    #Soa.swap_remove [*, s:Soa | i:int] -> [* | s:Soa]
    # Takes element i out, the last one taking its place.
    word Soa.swap_remove over swap _soa_swap_remove end

    #Soa.resize [*, s:Soa | n:int] -> [* | s:Soa]
    # Makes it n elements: the last ones go, or new ones are all zero bytes.
    word Soa.resize _soa_resize as Soa end

    #Soa.reserve [*, s:Soa | cap:int] -> [* | s:Soa]
    # Room for cap elements in all.
    word Soa.reserve _soa_reserve as Soa end

    #Soa.clear [* | s:Soa] -> [* | s:Soa]
    # Removes every element, keeping the memory.
    inline word Soa.clear dup 0 ! end

    #Soa.clone [* | s:Soa] -> [* | copy:Soa]
    # A Soa of the same elements, to free too.
    word Soa.clone 0 _soa_copy as Soa end

    #Soa.extend [*, s:Soa, a:T | n:int] -> [* | s:Soa]
    # Adds copies of the n structs one after the other at a.
    word Soa.extend
        let s a n in
            s s @ n + s Soa.cap over < if s Soa.cap 2 * max end _soa_reserve as Soa s!
            n for i in s s @ i + a i T.size * + as T Soa.__set end
            s @ n + s swap !
            s
        end
    end

    #Soa.extend_vec [*, s:Soa, a:ptr | n:int] -> [* | s:Soa]
    # Adds copies of the structs whose n addresses are at a: a Vec(T)'s are
    # `v V.data v V.len`.
    word Soa.extend_vec
        let s a n in
            s s @ n + s Soa.cap over < if s Soa.cap 2 * max end _soa_reserve as Soa s!
            n for i in s s @ i + a i 8 * + @ as T Soa.__set end
            s @ n + s swap !
            s
        end
    end

    #Soa.copy_to [*, s:Soa | a:T] -> [*]
    # Writes the elements as structs one after the other to a, which has room
    # for `len` of them (T.size bytes each).
    word Soa.copy_to
        let s a in s @ for i in s i a i T.size * + as T Soa.__get end end
    end
end
