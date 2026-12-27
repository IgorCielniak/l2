# typeinfo - what a program knows of its types while it runs: their fields,
# names and cases, and any value of them printed
#
#   import typeinfo.sl
#
#   struct Point field x i32 field y i32 end type-info
#   enum Color red green end
#   type-info Color                       # or on a line of its own, by name
#
#   p type-of Point print_any             # Point(x: 1, y: 2)
#   type-of Point type_len                # 2: its fields
#   type-of Point 0 type_member member_name puts     # x
#   "Point" type_find                     # by a name the program has only then
#
# Nothing is there that was not asked for: `type-info [NAME ...]` puts the
# types it names (without one, the type read last) in a table in the program's
# data, with those their fields hold; a field that points to a type (Node*)
# asks for nothing.  l2s --type-info puts all types of the program's own files
# in it.  A program with neither is the same, byte for byte, as without this
# import, and to use the table then is an error where it is used.
#
# A type is a struct, a cstruct, a cunion, an enum, a bits type or a variant
# (enum.sl).  typetable.sl has the words that read a type (type_name,
# type_form, type_size, type_len, type_member, member_name, member_kind,
# member_offset, member_load ...) and the table's format, for other tools.

import stdlib.sl
import typetable.sl
import strbuf.sl
import ct_store.sl
import plugins/typeinfo.sl

#type_count [*] -> [* | n:int]
# How many types have type info.
word type_count _type_table tt_count end

#type_at [* | i:int] -> [* | T:TypeInfo]
# The i-th type, from 0; 0 when there is none.
word type_at _type_table swap tt_at end

#type_find [*, name:ptr | len:int] -> [* | T:TypeInfo]
# The type of that name; 0 when it has no type info.
word type_find _type_table -rot tt_find end

#show_any [*, sb:ptr, v:any | T:TypeInfo] -> [* | sb:ptr]
# v, a value of the type T (a struct's or variant's address, an enum's or bits
# type's number), appended to a strbuf.sl buffer as derive.sl's show writes
# it: Point(x: 1, y: 2), Color.red, Shape.rect(w: 3, h: 4), Point(nil).  A field
# that is a struct, an enum or a variant is shown by its type; 16 structs
# in one another at most.  Of a type without type info (T 0, as type_find gives)
# it is the number: <no type info: 5>.
word show_any
    dup 0 == if drop let sb v in sb "<no type info: " strbuf_append v as int strbuf_append_int ">" strbuf_append end ret end
    TypeShow.size alloc as TypeShow let how:TypeShow in
        0 how.read! 16 how.depth! 0x7fffffff how.items! 0 how.width! 0 how.text!
        how type_show
        how TypeShow.size free
    end
end

#print_any [*, v:any | T:TypeInfo] -> [*]
# show_any, printed as a line.
word print_any
    let v ty in 128 strbuf_new v ty show_any dup strbuf_str puts strbuf_free end
end

# ---------------------------------------------------------------------------
#  Asking for it
# ---------------------------------------------------------------------------

#type-info [*] -> [*]
# type-info [NAME ...]: the types named up to the line's end, or the type
# read last, have type info.
word type-info
    ct-parser-current list-new let t asked in
        begin
            0 ct-parser-peek dup nil? if drop break end
            token-line t token-line == not if break end
            asked ct-parser-consume list-append drop
        again
        asked list-length 0 == if
            ct-type-last dup nil? if drop "type-info: no type of this file before it; name one: type-info NAME" t _ti-fail end
            asked t rot token-with-lexeme list-append drop
        end
        "typeinfo.asked" "typeinfo.asked" list-new ct-store-get-or asked list-extend ct-store-set
    end
    ct-program-events? not if _ti-here end
end
immediate
compile-only

#type-of [*] -> [*]
# type-of NAME: the type's record in the table, [* | T:TypeInfo].
word type-of
    ct-parser-eof? if "type-of needs a type's name after it" ct-parser-current _ti-fail end
    ct-parser-current ct-parser-consume let t name in
        name name _ti-mark token-with-lexeme list-new swap list-append list>syntax emit
    end
end
immediate
compile-only

#_ti-use [*] -> [*]
# The program can read the table.
word _ti-use
    "typeinfo.used" 1 ct-store-set
    ct-program-events? if _ti-on else _ti-here end
end
compile-only
compile-time _ti-use
