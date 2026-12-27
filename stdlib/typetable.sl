# typetable - a program's types as data: the format, the words that read it,
# those that build one while a program runs, and values shown by their type
#
# typeinfo.sl puts such a table in a program (type-info, --type-info); l2db
# builds one from debug information and the REPL one of the compiler's types.
#
# The format, version 1.  Every number is little-endian.  A `->` is an i32,
# the distance to what it names from the start of the record it is in (0:
# nothing), so a table can be anywhere in memory or in a file.  A name is its
# bytes, a NUL after them and their count as an u16 before them.
#
#   the table   u32 0x4954324c ("L2TI"), u32 the version, u32 the table's
#               bytes, u32 how many types, -> the list: an u32 for each type,
#               how far it is from the table's start
#   a type      u32 form (TF_STRUCT ...), -> name, u32 size, u32 align,
#               u32 how many members, u32 0, then the members
#   a member    -> name, -> its kind's name (i32, Color, Node*), -> its type,
#               u32 what it holds (TM_INT ...), i32 how many elements (-1: no
#               array), u32 the bytes of one, i64 its offset, or its value
#
# The members are a struct's fields, an enum's or a bits type's names (with
# their values) and a variant's cases: a case's value is its tag, and its
# type a type of the form TF_CASE, whose members are the case's fields.  A
# field has a type when it holds a struct (TM_STRUCT), a value of an enum, a
# bits type or a variant, or a struct's address in a case (TM_TYPE); and when
# it is a pointer to a struct (TM_PTR) that is in the table too.

import stdlib.sl
import strbuf.sl
import float.sl
import str.sl
import short_circuit.sl
import is.sl

const TT_MAGIC 0x4954324c
const TT_VERSION 1

# The forms of a type.
const TF_STRUCT 1
const TF_CSTRUCT 2
const TF_CUNION 3
const TF_ENUM 4
const TF_BITS 5
const TF_VARIANT 6
const TF_CASE 7

# What a member holds.
const TM_NONE 0         # nothing: an enum's name, a variant's case
const TM_INT 1          # an integer with a sign
const TM_UINT 2         # one without
const TM_FLOAT 3
const TM_PTR 4          # an address
const TM_TYPE 5         # a value of its type: an enum's or bits type's number, a
                        # variant's or a struct's address
const TM_STRUCT 6       # a struct, in place
const TM_BYTES 7        # bytes without a type

struct TypeTable
    field magic u32
    field version u32
    field bytes u32
    field count u32
    field list i32
end

struct TypeInfo
    field form u32
    field name i32
    field bytes u32
    field align u32
    field count u32
    field zero u32
end

struct MemberInfo
    field name i32
    field kind i32
    field type i32
    field what u32
    field count i32
    field bytes u32
    field value i64
end

# ---------------------------------------------------------------------------
#  Reading a table
# ---------------------------------------------------------------------------

#_tt_text [*, record:ptr | at:int] -> [*, addr:ptr | len:int]
# The name there ("" for none).
word _tt_text
    dup 0 == if 2drop "" ret end
    + dup 2 - u16@
end

#tt_in_bytes [*, addr:ptr | len:int] -> [* | table:TypeTable]
# The table somewhere in the bytes, which a program's file or an object may
# be; 0 when there is none.
word tt_in_bytes
    let a n in
        begin
            a n "L2TI" index_of let k in
                k 0 < k TypeTable.size + n > or if 0 as TypeTable ret end
                k a+! n k - n!
            end
            a as TypeTable let t:TypeTable in
                t.version@ TT_VERSION == t.bytes@ TypeTable.size >= and t.bytes@ n <= and if t ret end
            end
            4 a+! -4 n+!
        again
    end
end

#tt_count [* | table:TypeTable] -> [* | n:int]
# How many types the table has.
word tt_count TypeTable.count@ end

#tt_at [*, table:TypeTable | i:int] -> [* | T:TypeInfo]
# The i-th type, from 0; 0 when there is none.
word tt_at
    let t:TypeTable i in
        i 0 < i t.count@ >= or if 0 as TypeInfo ret end
        t t t.list@ + i 4 * + u32@ + as TypeInfo
    end
end

#tt_find [*, table:TypeTable, name:ptr | len:int] -> [* | T:TypeInfo]
# The type of that name; 0 when the table has none.
word tt_find
    let t:TypeTable a n in
        t.count@ for i in t i tt_at let ty in ty type_name a n streq if ty ret end end end
        0 as TypeInfo
    end
end

#type_name [* | T:TypeInfo] -> [*, addr:ptr | len:int]
word type_name dup TypeInfo.name@ _tt_text end

#type_form [* | T:TypeInfo] -> [* | form:int]
# TF_STRUCT, TF_CSTRUCT, TF_CUNION, TF_ENUM, TF_BITS, TF_VARIANT or TF_CASE.
word type_form TypeInfo.form@ end

#type_size [* | T:TypeInfo] -> [* | bytes:int]
# A struct's bytes, a variant's largest record's; an enum's or a bits type's 8.
word type_size TypeInfo.bytes@ end

#type_align [* | T:TypeInfo] -> [* | bytes:int]
word type_align TypeInfo.align@ end

#type_len [* | T:TypeInfo] -> [* | n:int]
# How many members it has: fields, names or cases.
word type_len TypeInfo.count@ end

#type_member [*, T:TypeInfo | i:int] -> [* | m:MemberInfo]
# The i-th member, from 0; 0 when there is none.
word type_member
    let t:TypeInfo i in
        i 0 < i t.count@ >= or if 0 as MemberInfo ret end
        t TypeInfo.size + i MemberInfo.size * + as MemberInfo
    end
end

#type_member_find [*, T:TypeInfo, name:ptr | len:int] -> [* | m:MemberInfo]
# The member of that name; 0 when there is none.
word type_member_find
    let t:TypeInfo a n in
        t.count@ for i in t i type_member let m in m member_name a n streq if m ret end end end
        0 as MemberInfo
    end
end

#type_member_of [*, T:TypeInfo | value] -> [* | m:MemberInfo]
# The member with that value: an enum's name, a variant's case by its tag;
# 0 when there is none.
word type_member_of
    let t:TypeInfo x in
        t.count@ for i in t i type_member let m in m MemberInfo.value@ x == if m ret end end end
        0 as MemberInfo
    end
end

#member_name [* | m:MemberInfo] -> [*, addr:ptr | len:int]
word member_name dup MemberInfo.name@ _tt_text end

#member_kind [* | m:MemberInfo] -> [*, addr:ptr | len:int]
# The name of what it holds, as the source has it: i32, Color, Node*; "" for
# bytes, a name or a case.
word member_kind dup MemberInfo.kind@ _tt_text end

#member_type [* | m:MemberInfo] -> [* | T:TypeInfo]
# Its type (see the format); 0 when it has none in the table.
word member_type
    dup MemberInfo.type@ dup if + else nip end as TypeInfo
end

#member_what [* | m:MemberInfo] -> [* | what:int]
# TM_NONE, TM_INT, TM_UINT, TM_FLOAT, TM_PTR, TM_TYPE, TM_STRUCT or TM_BYTES.
word member_what MemberInfo.what@ end

#member_count [* | m:MemberInfo] -> [* | n:int]
# How many elements an array has; -1 when it is none.
word member_count MemberInfo.count@ end

#member_size [* | m:MemberInfo] -> [* | bytes:int]
# The bytes of the field, of an array's element.
word member_size MemberInfo.bytes@ end

#member_offset [* | m:MemberInfo] -> [* | bytes:int]
# How far a field is from its struct's start.
word member_offset MemberInfo.value@ end

#member_value [* | m:MemberInfo] -> [* | value]
# The value of an enum's or bits type's name, a case's tag.
word member_value MemberInfo.value@ end

#member_addr [*, p:ptr, m:MemberInfo | i:int] -> [* | addr:ptr]
# Where the field of the struct at p is; an array's element i (0 for a field
# that is none).
word member_addr
    let p m:MemberInfo i in p m.value@ + i m.bytes@ * + end
end

#member_load [*, p:ptr, m:MemberInfo | i:int] -> [* | x]
# The value of the field, or an array's element i: an integer, the bits of a
# float (an f32's as a float), an address; a struct in it or bytes: where
# they are.
word member_load
    let p m:MemberInfo i in
        p m i member_addr
        m _tt_in_place? if ret end
        m.bytes@ m.what@ _tt_cell
    end
end

#_tt_in_place? [* | m:MemberInfo] -> [* | flag:flag]
# What it holds is no value of a cell: a struct, or bytes.
word _tt_in_place? MemberInfo.what@ TM_STRUCT >= end

#_tt_cell [*, addr:ptr, bytes:int | what:int] -> [* | x]
word _tt_cell
    let a n what in
        what TM_FLOAT == n 4 == and if a f32@ ret end
        n match
            [1] => a u8@ what TM_UINT != if 56 shl 56 sar end
            [2] => what TM_UINT == if a u16@ else a i16@ end
            [4] => what TM_UINT == if a u32@ else a i32@ end
            [_] => a @
        end
    end
end

# ---------------------------------------------------------------------------
#  Building one
# ---------------------------------------------------------------------------

struct TypeBuilder
    field text ptr              # a strbuf: the table as far as it is there
    field types ptr             # a dyn_arr of where the types in the list are
end

#tt_new [*] -> [* | own b:TypeBuilder]
# A table to fill: tt_add each type, tt_member! their members (a member's type
# is one added before), then tt_done.
word tt_new
    TypeBuilder.size halloc as TypeBuilder
    let b:TypeBuilder in
        1024 strbuf_new TypeTable.size strbuf_append_zeros b.text!
        64 strbuf_new b.types!
        b
    end
end

#_tt_name [*, b:TypeBuilder, addr:ptr | len:int] -> [* | at:int]
# A name added; where it is.
word _tt_name
    0xffff min
    let b:TypeBuilder a n in
        b.text@ n 2 strbuf_append_le b.text!
        b.text@ strbuf_len
        b.text@ a n strbuf_append 0 strbuf_append_char dup strbuf_len 3 band 4 swap - 3 band strbuf_append_zeros b.text!
    end
end

#tt_add [*, b:TypeBuilder, name:ptr, len:int, form:int, bytes:int, align:int | count:int] -> [* | t:int]
# A type with room for count members (each to be given by tt_member!).
word tt_add
    let b:TypeBuilder a n form bytes align count in
        b.text@ strbuf_len
        let t in
            b.text@ TypeInfo.size count MemberInfo.size * + strbuf_append_zeros b.text!
            b a n _tt_name
            let name in
                b.text@ strbuf_data t + as TypeInfo let r:TypeInfo in
                    form r.form! name t - r.name! bytes r.bytes! align r.align! count r.count!
                end
            end
            form TF_CASE != if b.types@ t 4 strbuf_append_le b.types! end
            t
        end
    end
end

#tt_member! [*, b:TypeBuilder, t:int, i:int, name:ptr, len:int, kind:ptr, kind_len:int, what:int, type:int, count:int, bytes:int | value] -> [*]
# The member i of the type t; type: what tt_add gave for its type (0: none).
word tt_member!
    let b:TypeBuilder t i a n ka kn what type count bytes value in
        b a n _tt_name kn if b ka kn _tt_name else 0 end
        let name kind in
            t TypeInfo.size + i MemberInfo.size * +
            let at in
                b.text@ strbuf_data at + as MemberInfo let m:MemberInfo in
                    name at - m.name! kind if kind at - else 0 end m.kind! type if type at - else 0 end m.type!
                    what m.what! count m.count! bytes m.bytes! value m.value!
                end
            end
        end
    end
end

#tt_done [* | own b:TypeBuilder] -> [* | own table:TypeTable]
# The table (on the heap: hfree it); the builder is freed.
word tt_done
    let b:TypeBuilder in
        b.text@ strbuf_len b.types@ strbuf_len
        let list n in
            b.text@ b.types@ strbuf_str strbuf_append strbuf_detach
            let t:TypeTable len in
                TT_MAGIC t.magic! TT_VERSION t.version! len t.bytes! n 4 / t.count! list t.list!
                b.types@ strbuf_free b hfree
                t
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  A value as text
# ---------------------------------------------------------------------------

# How a value is shown.
struct TypeShow
    field read ptr      # [*, addr | len:int] -> [*, x | ok]: the number in the 1
                        # to 8 bytes there, without a sign; ok 0 when they
                        # cannot be read (no word, 0: @, which must not fail)
    field depth int     # structs in one another shown; one deeper is Vec(...)
    field items int     # an array's elements and a type's fields shown, then ...
    field width int     # bytes of text after which it ends in ... (0: any)
    field text int      # 1: a char* is shown as its text, and a pointer with its length
                        # in the field after it (name and name_len)
    field stop int      # (where width is reached)
end

#type_show [*, sb:ptr, v:any, T:TypeInfo | how:TypeShow] -> [* | sb:ptr]
# v, a value of the type T (a struct's or variant's address, an enum's or bits
# type's number), appended as derive.sl's show writes it: Point(x: 1, y: 2),
# Color.red, Perm.r|Perm.w, Shape.rect(w: 3, h: 4), Point(nil).
word type_show
    let sb v ty how:TypeShow in
        how.width@ if sb strbuf_len how.width@ + else 0x7fffffffffffffff end how.stop!
        sb v ty how 0 _ts_value
    end
end

#_ts_full? [*, sb:ptr | how:TypeShow] -> [* | flag:flag]
word _ts_full? TypeShow.stop@ swap strbuf_len <= end

#_ts_f32 [* | bits:int] -> [* | x:float]
:asm _ts_f32 [* | bits:int:rax] -> [* | x:float:xmm0] {
    movd xmm0, eax
    cvtss2sd xmm0, xmm0
}
;

#_ts_read [*, addr:ptr, bytes:int, what:int | how:TypeShow] -> [*, x | ok:flag]
# A value of the program's.
word _ts_read
    let a n what how:TypeShow in
        how.read@ 0 == if a n what _tt_cell 1 ret end
        a n how.read@ call not if 0 ret end
        what TM_FLOAT == n 4 == and if _ts_f32
        elif what TM_UINT != n 8 < and if 64 n 8 * - shl 64 n 8 * - sar end
        1
    end
end

#_ts_unread [*, sb:ptr | addr:ptr] -> [* | sb:ptr]
word _ts_unread
    let sb a in sb "<cannot read 0x" strbuf_append a as int strbuf_append_hex ">" strbuf_append end
end

#_ts_value [*, sb:ptr, v:any, T:TypeInfo, how:TypeShow | level:int] -> [* | sb:ptr]
# type_show; level: how many structs the value is in.
word _ts_value
    let sb v ty:TypeInfo how level in
        ty type_name let a n in
            ty.form@ TF_ENUM == if
                sb a n strbuf_append
                ty v as int type_member_of dup if member_name let ma mn in "." strbuf_append ma mn strbuf_append end ret end drop
                "(" strbuf_append v as int strbuf_append_int ")" strbuf_append ret
            end
            ty.form@ TF_BITS == if sb v ty _ts_bits ret end
            sb a n strbuf_append sb!
            v 0 == if sb "(nil)" strbuf_append ret end
            ty.form@ TF_CUNION == if sb "(<" strbuf_append ty.bytes@ strbuf_append_int " bytes>)" strbuf_append ret end
            level how TypeShow.depth@ >= if sb "(...)" strbuf_append ret end
            v 1 TM_UINT how _ts_read nip not if sb "(" strbuf_append v _ts_unread ")" strbuf_append ret end
            ty.form@ TF_VARIANT == if
                v 8 TM_INT how _ts_read drop ty swap type_member_of let m in
                    m 0 == if sb "(?)" strbuf_append ret end
                    m member_name let ma mn in sb "." strbuf_append ma mn strbuf_append sb! end
                    m member_type dup if type_len end 0 == if sb ret end
                    m member_type ty!
                end
            end
            sb v ty how level _ts_fields
        end
    end
end

#_ts_bits [*, sb:ptr, v:int | T:TypeInfo] -> [* | sb:ptr]
# The names of v's bits, those without one as a number.
word _ts_bits
    dup type_name 0 let sb v ty:TypeInfo a n some in
        ty.count@ for i in
            ty i type_member let m:MemberInfo in
                v m.value@ band if
                    some if sb "|" strbuf_append sb! end
                    sb a n strbuf_append "." strbuf_append sb!
                    m member_name let ma mn in sb ma mn strbuf_append sb! end
                    1 some! v m.value@ bxor v!
                end
            end
        end
        v some 0 == or if
            some if sb "|" strbuf_append sb! end
            sb a n strbuf_append v if "(0x" strbuf_append v strbuf_append_hex else "(0" strbuf_append end ")" strbuf_append sb!
        end
        sb
    end
end

#_ts_fields [*, sb:ptr, p:ptr, T:TypeInfo, how:TypeShow | level:int] -> [* | sb:ptr]
# "(x: 1, y: 2)".
word _ts_fields
    let sb p ty:TypeInfo how:TypeShow level in
        sb "(" strbuf_append sb!
        ty.count@ for i in
            i if sb ", " strbuf_append sb! end
            i how.items@ >= sb how _ts_full? or if sb "..." strbuf_append sb! break end
            ty i type_member let m:MemberInfo in
                m member_name let a n in sb a n strbuf_append ": " strbuf_append sb! end
                how.text@ m.what@ TM_PTR == and and-if sb p ty i how _ts_counted swap sb! end if
                # (an array of open length: the type does not say how long it is)
                elif m.count@ 0 == if sb "[...]" strbuf_append sb!
                elif m.count@ 0 < m.what@ TM_BYTES == or if sb p m.value@ + m how level _ts_member sb!
                else sb p m.value@ + m how level _ts_array sb! end
            end
        end
        sb ")" strbuf_append
    end
end

#_ts_counted [*, sb:ptr, p:ptr, T:TypeInfo, i:int | how:TypeShow] -> [*, sb:ptr | done:flag]
# The address in the field i as the text there, when the next field is its
# length (name and name_len) and the text can be read.
word _ts_counted
    let sb p ty:TypeInfo i how in
        ty i 1 + type_member ty i type_member let n:MemberInfo m:MemberInfo in
            n 0 == if sb 0 ret end
            n.what@ is? [TM_INT | TM_UINT] if n member_name "_len" strip_suffix else "" 0 end not if 2drop sb 0 ret end
            m member_name streq not if sb 0 ret end
            p m.value@ + 8 TM_PTR how _ts_read p n.value@ + n.bytes@ n.what@ how _ts_read
            let a k1 len k2 in
                k1 k2 and a 0 != and len 0 >= and if sb a len how type_show_text else sb 0 end
            end
        end
    end
end

#_ts_array [*, sb:ptr, p:ptr, m:MemberInfo, how:TypeShow | level:int] -> [* | sb:ptr]
# "[1, 2, 3]", of the array at p.
word _ts_array
    let sb p m:MemberInfo how:TypeShow level in
        sb "[" strbuf_append sb!
        m.count@ for i in
            i if sb ", " strbuf_append sb! end
            i how.items@ >= sb how _ts_full? or if sb "..." strbuf_append sb! break end
            sb p i m.bytes@ * + m how level _ts_member sb!
        end
        sb "]" strbuf_append
    end
end

#_ts_member [*, sb:ptr, p:ptr, m:MemberInfo, how:TypeShow | level:int] -> [* | sb:ptr]
# One value of a field's, which is at p.
word _ts_member
    let sb p m:MemberInfo how:TypeShow level in
        m.what@ TM_BYTES == if
            sb "<" strbuf_append m.bytes@ m.count@ 0 max 1 max * strbuf_append_int " bytes>" strbuf_append ret
        end
        m _tt_in_place? if sb p m member_type how level 1 + _ts_value ret end
        p m.bytes@ m.what@ how _ts_read not if drop sb p _ts_unread ret end
        let x in
            m.what@ match
                [TM_TYPE] => sb x m member_type how level 1 + _ts_value
                [TM_FLOAT] => sb x as float f>str_short strbuf_append
                [TM_UINT] => sb x strbuf_append_uint
                [TM_PTR] =>
                    how.text@ and-if m member_kind "char*" streq x 0 != and end if
                        sb x -1 how type_show_text not if x _ts_unread end
                    else sb "0x" strbuf_append x strbuf_append_hex end
                [_] => sb x strbuf_append_int
            end
        end
    end
end

const _TS_TEXT 60       # the bytes of a text shown

#type_show_text [*, sb:ptr, addr:ptr, len:int | how:TypeShow] -> [*, sb:ptr | ok:flag]
# The text there in quotes (its first 60 bytes); len -1: up to its NUL.  ok 0:
# it cannot be read, and nothing is appended.
word type_show_text
    _TS_TEXT 8 + strbuf_new let sb a n how t in
        n 0 < if _TS_TEXT 1 + else n _TS_TEXT 1 + min end for i in
            a i + 1 TM_UINT how _ts_read not if drop t strbuf_free sb 0 ret end
            dup 0 == n 0 < and if drop break end
            t swap strbuf_append_char t!
        end
        sb t strbuf_str strbuf_append_quoted t strbuf_free 1
    end
end

#strbuf_append_quoted [*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
# The text in quotes as L2 writes it (another byte as \xNN), 60 bytes at most
# (then ... after the quote).
word strbuf_append_quoted
    0 let sb a n i in
        sb 34 strbuf_append_char sb!
        while i n _TS_TEXT min < do
            a i + u8@ let c in
                c 128 >= if a i + n i - utf8_decode nip else 1 end
                let k in
                    k 1 > if sb a i + k strbuf_append
                    elif c 10 == if sb "\\n" strbuf_append
                    elif c 9 == if sb "\\t" strbuf_append
                    elif c is? [34 | 92] if sb 92 strbuf_append_char c strbuf_append_char
                    elif c 32 < c 126 > or if
                        sb "\\x" strbuf_append c 4 shr hex_char strbuf_append_char c 15 band hex_char strbuf_append_char
                    else sb c strbuf_append_char end
                    sb! k i+!
                end
            end
        end
        sb 34 strbuf_append_char
        n _TS_TEXT > if "..." strbuf_append end
    end
end
