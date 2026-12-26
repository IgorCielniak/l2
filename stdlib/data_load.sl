# data_load - data files (JSON, CSV, INI) read into structs and written back
#
# What the words import_data.sl makes for a type call: use these, T.load and
# the others.  A table says what the struct's fields are (see DataRow); the
# file's text is read once, straight into the struct, with no tree between.
#
# The first part, up to "A field's value", is what looks at the text.  It runs
# in the program, and in the compiler when import-json guesses the types of a
# file: it has no string literals and no match, which are other things there.

import stdlib.sl
import mem.sl
import arena.sl
import strbuf.sl
import float.sl
import json.sl
import fs.sl

const DATA_JSON 1
const DATA_CSV 2
const DATA_INI 3

# A field's tag: what it holds, and so what its a and b are.
const DATA_TAG_INT 1        # an int of width bytes, from a to b
const DATA_TAG_U64 2
const DATA_TAG_FLOAT 3      # of width bytes
const DATA_TAG_FLAG 4
const DATA_TAG_STR 5
const DATA_TAG_NODE 6       # any value, a json.sl node
const DATA_TAG_STRUCT 7     # a: its table
const DATA_TAG_LIST 8       # a: its elements' row, b: the bytes of one
const DATA_TAG_ENUM 9       # a: its names (their count, then value, place and length each)

# A field in a type's table.  Places in it are counted from its start.
struct DataRow
    field key i64
    field key_len i64
    field offset i64
    field tag i64
    field a i64
    field b i64
    field there i64         # the offset of its flag FIELD?, -1: it must be there
    field null i64          # when it is not there it is written as null
    field width i64
end

# A struct in a type's table; its rows follow.
struct DataTable
    field count i64
    field size i64
    field bare i64          # written as an array: its one field's
end

# A text being read.
struct DataText
    field p ptr             # the next byte
    field end ptr
    field start ptr
    field err int           # what is wrong with it (0: nothing): DATA_ERR_...
    field at ptr            # where
    field line int          # its line, 0: count up to `at`, -1: it is the whole file
    field depth int
    field arena ptr
    field table ptr
    field strict int        # a field the type does not have is an error
    field seen ptr          # a byte for each field of the structs being read
    field seen_n int
    field seen_cap int
    field msg ptr           # a strbuf: what is wrong with a value (0: nothing)
    field path ptr          # a strbuf: where it is, the last step first
end

const DATA_ERR_END 1
const DATA_ERR_BYTE 2
const DATA_ERR_STRING 3
const DATA_ERR_CONTROL 4
const DATA_ERR_ESCAPE 5
const DATA_ERR_NUMBER 6
const DATA_ERR_COLON 7
const DATA_ERR_OBJECT 8
const DATA_ERR_ARRAY 9
const DATA_ERR_KEY 10
const DATA_ERR_DEEP 11
const DATA_ERR_MORE 12
const DATA_ERR_QUOTE 13
const DATA_ERR_CELLS 14
const DATA_ERR_SECTION 15
const DATA_ERR_PAIR 16

const DATA_MAX_DEPTH 256

# ---------------------------------------------------------------------------
#  The text
# ---------------------------------------------------------------------------

#_data_err [*, d:DataText, at:ptr | code:int] -> [*]
# Notes the first thing wrong with the text.
word _data_err
    let d:DataText at code in d.err@ 0 == if at d.at! code d.err! end end
end

#_data_open [*, d:DataText, text:ptr | len:int] -> [*]
# The text from its start, past a byte order mark.
word _data_open
    let d:DataText a n in
        d DataText.size memzero
        a d.start! a n + d.end!
        n 3 >= if a c@ 0xef == a 1 + c@ 0xbb == and a 2 + c@ 0xbf == and if a 3 + a! end end
        a d.p!
    end
end

#_data_ws [* | d:DataText] -> [* | byte:int]
# Past blanks and newlines: the byte there, -1 at the end.
:asm _data_ws [* | d:DataText:rdi] -> [* | byte:int:rax] {
    ; (its first two cells: p and end)
    mov rsi, [rdi]
    mov rdx, [rdi + 8]
    mov rcx, 0x100002600        ; the bits 9, 10, 13 and 32
.next:
    cmp rsi, rdx
    jae .end
    movzx eax, byte [rsi]
    cmp eax, 32
    ja .done
    bt rcx, rax
    jnc .done
    inc rsi
    jmp .next
.end:
    mov rax, -1
.done:
    mov [rdi], rsi
}
;

#_data_hex4 [*, p:ptr | e:ptr] -> [* | n:int]
# The four hexadecimal digits there, -1 when they are not.
word _data_hex4
    let p e in
        p 4 + e > if -1 ret end
        0 4 for i in
            p i + c@ let ch in
                ch '0' >= ch '9' <= and if ch '0' - elif
                ch 32 bor dup 'a' >= swap 'f' <= and if ch 32 bor 'a' - 10 + else drop -1 ret end
            end
            swap 4 shl bor
        end
    end
end

#_data_utf8 [*, to:ptr | cp:int] -> [* | to:ptr]
# The code point's bytes written: past them.
word _data_utf8
    let q ch in
        ch 0x80 < if q ch c! q 1 + ret end
        ch 0x800 < if
            q ch 6 shr 0xc0 bor c!
        else
            ch 0x10000 < if
                q ch 12 shr 0xe0 bor c!
            else
                q ch 18 shr 0xf0 bor c!
                q 1 + q!
                q ch 12 shr 63 band 0x80 bor c!
            end
            q 1 + q!
            q ch 6 shr 63 band 0x80 bor c!
        end
        q 1 + ch 63 band 0x80 bor c!
        q 2 +
    end
end

#_data_escape [*, d:DataText | q:ptr] -> [* | q:ptr]
# The escape at the next byte (its \) written at q: past it; 0: it is wrong.
word _data_escape
    let d:DataText q in
        d.p@ let p in
            p 2 + d.end@ > if d p DATA_ERR_STRING _data_err 0 ret end
            p 1 + c@ let ch in
                ch 'u' == if
                    p 2 + d.end@ _data_hex4 let u in
                        p 6 + d.p!
                        u 0xd800 >= u 0xdfff <= and if
                            # (the second half of a pair after the first)
                            u 0xdc00 < if p 8 + d.end@ <= if p 6 + c@ 92 == p 7 + c@ 'u' == and else 0 end else 0 end
                            if p 8 + d.end@ _data_hex4 else -1 end
                            let v in
                                v 0xdc00 >= v 0xdfff <= and if
                                    u 0xd800 - 10 shl v 0xdc00 - + 0x10000 + u!
                                    p 12 + d.p!
                                else -1 u! end
                            end
                        end
                        u 0 < if d p DATA_ERR_ESCAPE _data_err 0 ret end
                        q u _data_utf8 ret
                    end
                end
                p 2 + d.p!
                ch '"' == ch 92 == or ch '/' == or if ch elif ch 'n' == if 10 elif ch 't' == if 9 elif ch 'r' == if 13
                elif ch 'b' == if 8 elif ch 'f' == if 12 else d p DATA_ERR_ESCAPE _data_err 0 ret end
                q swap c!
                q 1 +
            end
        end
    end
end

#_data_string [* | d:DataText] -> [*, addr:ptr | len:int]
# The string at the next byte (its quote), decoded where it stands, a NUL
# after it; -1 for a length when it is wrong.
word _data_string
    let d:DataText in
        d.p@ 1 + dup let s q in
            s d.p!
            begin
                d.p@ d.end@ over - _plain_len let n in
                    q d.p@ != if q d.p@ n memmove end
                    q n + q!
                    d.p@ n + d.p!
                end
                d.p@ d.end@ >= if d s 1 - DATA_ERR_STRING _data_err 0 -1 ret end
                d.p@ c@ let ch in
                    ch '"' == if
                        q 0 c!
                        d.p@ 1 + d.p!
                        s q s - ret
                    end
                    ch 92 != if d d.p@ DATA_ERR_CONTROL _data_err 0 -1 ret end
                end
                d q _data_escape q!
                q 0 == if 0 -1 ret end
            again
        end
    end
end

#_data_digits [*, p:ptr | e:ptr] -> [* | p:ptr]
# Past the digits there.
:asm _data_digits [*, p:ptr:rax | e:ptr:rdx] -> [* | p:ptr:rax] {
.next:
    cmp rax, rdx
    jae .done
    movzx ecx, byte [rax]
    sub ecx, 48
    cmp ecx, 9
    ja .done
    inc rax
    jmp .next
.done:
}
;

#_data_number [*, p:ptr | e:ptr] -> [*, p:ptr | whole:flag]
# Past the number there as JSON writes them, and whether it has neither a
# fraction nor an exponent; 0 0 when it is none.
word _data_number
    let p e in
        p e < if p c@ '-' == if p 1 + p! end end
        p e _data_digits let q in
            q p == if 0 0 ret end
            # (no digits after a first 0)
            p c@ '0' == q p - 1 > and if 0 0 ret end
            1 let whole in
                q e < if q c@ '.' == if
                    0 whole!
                    q 1 + e _data_digits dup q 1 + == if drop 0 0 ret end
                    q!
                end end
                q e < if q c@ 32 bor 'e' == if
                    0 whole!
                    q 1 + q!
                    q e < if q c@ dup '+' == swap '-' == or if q 1 + q! end end
                    q e _data_digits dup q == if drop 0 0 ret end
                    q!
                end end
                q whole
            end
        end
    end
end

#_data_int [*, addr:ptr | len:int] -> [*, n:int | ok:flag]
# The integer the text is, as _data_number has them; ok 0 past an int's
# range too.
word _data_int
    let a n in
        n 0 == if 0 0 ret end
        a a n + _data_number let q whole in
            whole not q a n + != or if 0 0 ret end
        end
        a c@ '-' == let neg in
            0 n neg - for i in
                # (down from 0: the least int has no positive)
                a neg + i + c@ '0' - let v ch in
                    v -922337203685477580 < v -922337203685477580 == ch 8 > and or if 0 0 ret end
                    v 10 * ch -
                end
            end
            let v in
                neg if v 1 ret end
                v 1 63 shl == if 0 0 ret end
                0 v - 1
            end
        end
    end
end
wrapping

#_data_flag [*, addr:ptr | len:int] -> [* | flag:int]
# 1 for true, 0 for false, -1 for another text.
word _data_flag
    let a n in
        n 4 == if a u32@ 0x65757274 == if 1 ret end end
        n 5 == if a u32@ 0x736c6166 == a 4 + c@ 'e' == and if 0 ret end end
        -1
    end
end

#_data_word [* | d:DataText] -> [* | code:int]
# Past true, false or null, 1, 0 or 2; -1 when it is none of them.
word _data_word
    let d:DataText in
        d.end@ d.p@ - let n in
            n 4 >= if
                d.p@ 4 _data_flag 1 == if d.p@ 4 + d.p! 1 ret end
                d.p@ u32@ 0x6c6c756e == if d.p@ 4 + d.p! 2 ret end
            end
            n 5 >= if d.p@ 5 _data_flag 0 == if d.p@ 5 + d.p! 0 ret end end
            -1
        end
    end
end

#_data_deeper [* | d:DataText] -> [* | ok:flag]
word _data_deeper
    let d:DataText in
        d.depth@ 1 + d.depth!
        d.depth@ DATA_MAX_DEPTH > if d d.p@ DATA_ERR_DEEP _data_err 0 else 1 end
    end
end

#_data_next [*, d:DataText, close:int | code:int] -> [* | more:int]
# After a value of an array or object: past a comma 1, past what closes it 0,
# -1 and the error at another byte.
word _data_next
    let d:DataText close code in
        d _data_ws let ch in
            ch ',' == if d.p@ 1 + d.p! 1 ret end
            ch close == if d.p@ 1 + d.p! d.depth@ 1 - d.depth! 0 ret end
            d d.p@ ch 0 < if DATA_ERR_END else code end _data_err -1
        end
    end
end

#_data_key [* | d:DataText] -> [*, addr:ptr | len:int]
# The key there and the colon after it (len -1: they are not).
word _data_key
    let d:DataText in
        d _data_ws '"' != if d d.p@ DATA_ERR_KEY _data_err 0 -1 ret end
        d _data_string let a n in
            n 0 < if 0 -1 ret end
            d _data_ws ':' != if d d.p@ DATA_ERR_COLON _data_err 0 -1 ret end
            d.p@ 1 + d.p!
            a n
        end
    end
end

#_data_skip [* | d:DataText] -> [* | ok:flag]
# Past the value there, looked at but not kept.  (Its strings stay as they
# are: json.sl may read the text again.)
word _data_skip
    let d:DataText in
        d _data_ws let ch in
            ch 0 < if d d.p@ DATA_ERR_END _data_err 0 ret end
            ch '"' == if
                d.p@ let s in
                    s 1 + d.p!
                    begin
                        d.p@ d.end@ over - _plain_len d.p@ + d.p!
                        d.p@ d.end@ >= if d s DATA_ERR_STRING _data_err 0 ret end
                        d.p@ c@ let b in
                            b '"' == if d.p@ 1 + d.p! 1 ret end
                            b 92 != if d d.p@ DATA_ERR_CONTROL _data_err 0 ret end
                        end
                        d.p@ 2 + d.p!
                    again
                end
            end
            ch '{' == ch '[' == or if
                d _data_deeper not if 0 ret end
                d.p@ 1 + d.p!
                ch 2 + let close in
                    d _data_ws close == if d.p@ 1 + d.p! d.depth@ 1 - d.depth! 1 ret end
                    begin
                        ch '{' == if
                            d _data_ws '"' != if d d.p@ DATA_ERR_KEY _data_err 0 ret end
                            d _data_skip not if 0 ret end
                            d _data_ws ':' != if d d.p@ DATA_ERR_COLON _data_err 0 ret end
                            d.p@ 1 + d.p!
                        end
                        d _data_skip not if 0 ret end
                        d close ch '{' == if DATA_ERR_OBJECT else DATA_ERR_ARRAY end _data_next let more in
                            more 0 < if 0 ret end
                            more 0 == if 1 ret end
                        end
                    again
                end
            end
            ch '-' == ch '0' >= ch '9' <= and or if
                d.p@ d.end@ _data_number drop let q in
                    q 0 == if d d.p@ DATA_ERR_NUMBER _data_err 0 ret end
                    q d.p!
                    1 ret
                end
            end
            d _data_word 0 < if d d.p@ DATA_ERR_BYTE _data_err 0 else 1 end
        end
    end
end

#_data_plain [*, p:ptr | e:ptr] -> [* | p:ptr]
# The first comma, newline or carriage return from p on (e: none).
:asm _data_plain [*, p:ptr:rax | e:ptr:rdx] -> [* | p:ptr:rax] {
    ; (most bytes are over the comma, so one test each)
    jmp .check
.byte:
    movzx ecx, byte [rax]
    cmp ecx, 44
    ja .next
    je .done
    cmp ecx, 10
    je .done
    cmp ecx, 13
    je .done
.next:
    inc rax
.check:
    cmp rax, rdx
    jb .byte
.done:
}
;

#_data_cell [* | d:DataText] -> [*, addr:ptr, len:int | more:int]
# The field of a CSV text there, and past what ends it: more 1 a comma, 0 the
# line or the text, -1 a quote with no end.  d.line counts the lines.
word _data_cell
    let d:DataText in
        d.p@ let s in
            s d.end@ < if s c@ '"' == else 0 end if
                s 1 + dup let p q in
                    begin
                        p d.end@ >= if d s DATA_ERR_QUOTE _data_err 0 0 -1 ret end
                        p c@ let ch in
                            ch '"' == if
                                p 1 + p!
                                p d.end@ < if p c@ '"' != else 1 end if break end
                            end
                            ch 10 == if d.line@ 1 + d.line! end
                            q ch c!
                        end
                        q 1 + q! p 1 + p!
                    again
                    # (what follows the quote up to the comma is the field's too)
                    begin
                        p d.end@ >= if break end
                        p c@ let ch in
                            ch ',' == ch 10 == or ch 13 == or if break end
                            q ch c!
                        end
                        q 1 + q! p 1 + p!
                    again
                    p d.p!
                    s 1 + q over -
                end
            else
                s d.end@ _data_plain s - let n in s n + d.p! s n end
            end
            d.p@ d.end@ >= if 0 ret end
            d.p@ c@ let ch in
                d.p@ 1 + d.p!
                ch ',' == if 1 ret end
                ch 13 == d.p@ d.end@ < and if d.p@ c@ 10 == if d.p@ 1 + d.p! end end
                0
            end
        end
    end
end

#_data_trim [*, from:ptr | to:ptr] -> [*, addr:ptr | len:int]
# The text between without the blanks around it.
word _data_trim
    let s e in
        while s e < if s c@ 32 <= else 0 end do s 1 + s! end
        while s e < if e 1 - c@ 32 <= else 0 end do e 1 - e! end
        s e s -
    end
end

#_data_line [* | d:DataText] -> [*, addr:ptr, len:int | indent:int]
# The next line of an INI text, trimmed, how many blanks it began with, and
# past it; the empty lines and the comments are passed over.  indent -1 at the
# end.
word _data_line
    let d:DataText in
        begin
            d.p@ d.end@ >= if 0 0 -1 ret end
            d.p@ let s in
                s d.end@ s - 10 index_of_byte let k in
                    d.line@ 1 + d.line!
                    k 0 < if d.end@ else s k + end let e in
                        e k 0 < if 0 else 1 end + d.p!
                        s e _data_trim let a n in
                            n 0 > if a c@ dup ';' == swap '#' == or not else 0 end if a n a s - ret end
                        end
                    end
                end
            end
        again
    end
end

#_data_pair [*, d:DataText, a:ptr | n:int] -> [*, key:ptr, key_len:int, value:ptr | value_len:int]
# An INI line's key and value, with the indented lines after it that go on
# with the value; key_len -1 when the line has no = and no colon.
word _data_pair
    let d:DataText a n in
        0 let k in
            begin
                k n >= if 0 -1 0 0 ret end
                a k + c@ dup '=' == swap ':' == or if break end
                k 1 + k!
            again
            a a k + _data_trim
            a k + 1 + a n + _data_trim let v vn in
                begin
                    d.p@ d.line@ d _data_line let p line b bn indent in
                        indent 0 > not if p d.p! line d.line! break end
                        v vn + 10 c!
                        v vn + 1 + b bn memmove
                        vn bn + 1 + vn!
                    end
                again
                v vn
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  What is wrong with a value
# ---------------------------------------------------------------------------

#_data_err_text [* | code:int] -> [* | s:str]
word _data_err_text
    match
        [DATA_ERR_END] => "the text ends in the middle of a value"
        [DATA_ERR_BYTE] => "expected a value"
        [DATA_ERR_STRING] => "a string with no end"
        [DATA_ERR_CONTROL] => "a control character in a string: write it as an escape"
        [DATA_ERR_ESCAPE] => "a bad escape in a string"
        [DATA_ERR_NUMBER] => "a malformed number"
        [DATA_ERR_COLON] => "expected ':' after the key"
        [DATA_ERR_OBJECT] => "expected ',' or '}'"
        [DATA_ERR_ARRAY] => "expected ',' or ']'"
        [DATA_ERR_KEY] => "expected a key in quotes"
        [DATA_ERR_DEEP] => "nested too deep"
        [DATA_ERR_MORE] => "something after the end of the value"
        [DATA_ERR_QUOTE] => "a quoted field with no end"
        [DATA_ERR_CELLS] => "more fields than the header names"
        [DATA_ERR_SECTION] => "a section with no ]"
        [_] => "expected KEY = VALUE"
    end
end

#__dl_fail [*, d:DataText, at:ptr | s:str] -> [*]
# The first thing wrong with a value, at a place of the text; more can be put
# after it.
word __dl_fail
    let d:DataText at s:str in
        at d.at!
        d.msg@ 0 == if 64 strbuf_new d.msg! end
        d.msg@ s strbuf_append drop
    end
end

#__dl_step [*, d:DataText, name:ptr | n:int] -> [*]
# The place of what is wrong, from inside to outside: in a field of that name;
# name 0: in the element n.
word __dl_step
    let d:DataText a n in
        d.path@ 0 == if 64 strbuf_new d.path! end
        d.path@ a 8 strbuf_append_le n 8 strbuf_append_le drop
    end
end

#__dl_expected [*, sb:ptr, row:DataRow | table:ptr] -> [* | sb:ptr]
# "expected an int from 0 to 255".
word __dl_expected
    let sb row:DataRow table in
        sb "expected " strbuf_append drop
        row.tag@ match
            [DATA_TAG_INT] =>
                sb "an int" strbuf_append drop
                row.width@ 8 < if
                    sb " from " strbuf_append row.a@ strbuf_append_int " to " strbuf_append row.b@ strbuf_append_int drop
                end
            [DATA_TAG_U64] => sb "an int from 0 to 18446744073709551615" strbuf_append drop
            [DATA_TAG_FLOAT] => sb "a number" strbuf_append drop
            [DATA_TAG_FLAG] => sb "true or false" strbuf_append drop
            [DATA_TAG_STR] => sb "a string" strbuf_append drop
            [DATA_TAG_STRUCT] => sb table row.a@ + DataTable.bare@ if "an array" else "an object" end strbuf_append drop
            [DATA_TAG_LIST] => sb "an array" strbuf_append drop
            [DATA_TAG_ENUM] =>
                table row.a@ + let names in
                    names @ for i in
                        names 8 + i 24 * + let e in
                            sb i if i 1 + names @ == if " or " else ", " end strbuf_append end
                            table e 8 + @ + e 16 + @ strbuf_append drop
                        end
                    end
                end
            [_] => sb "a value" strbuf_append drop
        end
        sb
    end
end

#__dl_got_text [*, sb:ptr, addr:ptr | len:int] -> [*]
# , got "TEXT", a long one cut.
word __dl_got_text
    let sb a n in
        n 0 == if sb ", got nothing" strbuf_append drop ret end
        sb ", got \"" strbuf_append a n 40 min strbuf_append n 40 > if "..." strbuf_append end 34 strbuf_append_char drop
    end
end

#__dl_wrong [*, d:DataText | row:DataRow] -> [* | ok:flag]
# The value there is not what the field holds: 0.
word __dl_wrong
    let d:DataText row:DataRow in
        d _data_ws d.p@ let ch at in
            ch 0 < if d at DATA_ERR_END _data_err 0 ret end
            # (a value that is none: that is the error)
            d _data_skip not if 0 ret end
            d at "" __dl_fail
            d.msg@ row d.table@ __dl_expected let sb in
                ch match
                    ['{'] => sb ", got an object" strbuf_append drop
                    ['['] => sb ", got an array" strbuf_append drop
                    [_] => sb ", got " strbuf_append at d.p@ at - 40 min strbuf_append d.p@ at - 40 > if "..." strbuf_append end drop
                end
            end
        end
        0
    end
end

# ---------------------------------------------------------------------------
#  A field's value
# ---------------------------------------------------------------------------

#__dl_store_int [*, dest:ptr, width:int | n:int] -> [*]
word __dl_store_int
    swap match
        [1] => c!
        [2] => u16!
        [4] => u32!
        [_] => !
    end
end

#__dl_name [*, table:ptr, row:DataRow, addr:ptr | len:int] -> [*, value:int | found:flag]
# An enum's member of that name.
word __dl_name
    let table row:DataRow a n in
        table row.a@ + let names in
            names @ for i in
                names 8 + i 24 * + let e in
                    table e 8 + @ + e 16 + @ a n streq if e @ 1 ret end
                end
            end
        end
        0 0
    end
end

#__dl_number_at [*, row:DataRow, dest:ptr, addr:ptr | len:int] -> [* | ok:flag]
# The text, a number, put in a field that holds one.
word __dl_number_at
    let row:DataRow dest a n in
        row.tag@ match
            [DATA_TAG_INT] =>
                a n _data_int let v ok in
                    ok not if 0 ret end
                    v row.a@ < v row.b@ > or if 0 ret end
                    dest row.width@ v __dl_store_int
                end
            [DATA_TAG_U64] =>
                a n _data_int if dup 0 < if drop 0 ret end dest swap ! else
                    # (one past 2^63 - 1: digits that give it again)
                    drop
                    a c@ '-' == n 20 > or if 0 ret end
                    0 n for i in 10 * a i + c@ '0' - dup 0 < over 9 > or if 2drop 0 ret end + end
                    dup uint>str a n streq not if drop 0 ret end
                    dest swap !
                end
            [DATA_TAG_FLOAT] =>
                a n str>float not if drop 0 ret end
                dest swap row.width@ 4 == if f32! else ! end
            [_] => 0 ret
        end
        1
    end
end
wrapping

#__dl_reseen [*, d:DataText | n:int] -> [* | at:int]
# A byte for each of n fields, not seen yet: where they are in d.seen.
word __dl_reseen
    let d:DataText n in
        d.seen_n@ let at in
            at n + d.seen_n!
            d.seen_n@ d.seen_cap@ > if
                d.seen_n@ 2 * 64 max d.seen_cap!
                d.seen@ dup if d.seen_cap@ hrealloc else drop d.seen_cap@ halloc end d.seen!
            end
            d.seen@ at + n memzero
            at
        end
    end
end

#__dl_field [*, table:DataTable, base:ptr, a:ptr, n:int | guess:int] -> [* | i:int]
# The number of the field with the key, looked for from the guess on, -1: none.
word __dl_field
    let table:DataTable base a n guess in
        table.count@ let ch in
            ch for k in
                guess k + dup ch >= if ch - end let i in
                    table DataTable.size + i DataRow.[] let r:DataRow in
                        r.key_len@ n == if base r.key@ + n a n streq if i ret end end
                    end
                end
            end
        end
        -1
    end
end

#__dl_missing [*, d:DataText, table:DataTable, at:ptr | seen:int] -> [* | ok:flag]
# Whether each field that must be there was: the first that was not is an
# error at the place.
word __dl_missing
    let d:DataText table:DataTable at seen in
        table.count@ for i in
            table DataTable.size + i DataRow.[] let r:DataRow in
                r.there@ 0 < d.seen@ seen + i + c@ 0 == and if
                    d at "the field '" __dl_fail
                    d.msg@ d.table@ r.key@ + r.key_len@ strbuf_append "' is missing: " strbuf_append r d.table@ __dl_expected drop
                    0 ret
                end
            end
        end
        1
    end
end

#__dl_unknown [*, d:DataText, table:DataTable, at:ptr, a:ptr | n:int] -> [*]
# An error at the place: the type has no field of that name.
word __dl_unknown
    let d:DataText table:DataTable at a n in
        d at "there is no field '" __dl_fail
        d.msg@ a n strbuf_append "'; the fields are " strbuf_append drop
        table.count@ for i in
            table DataTable.size + i DataRow.[] let r:DataRow in
                d.msg@ i if ", " strbuf_append end d.table@ r.key@ + r.key_len@ strbuf_append drop
            end
        end
    end
end

#__dl_object [*, d:DataText, table:DataTable | dest:ptr] -> [* | ok:flag]
# An object's fields read into the struct, the next byte its {.
word __dl_object
    let d:DataText table:DataTable dest in
        d _data_deeper not if 0 ret end
        d.p@ d table.count@ __dl_reseen 0 let open seen next in
            open 1 + d.p!
            d _data_ws '}' == if d.p@ 1 + d.p! d.depth@ 1 - d.depth! else
                begin
                    d _data_ws drop
                    d.p@ let at in
                        d _data_key let a n in
                            n 0 < if 0 ret end
                            table d.table@ a n next __dl_field let i in
                                i 0 < if
                                    d.strict@ if d table at a n __dl_unknown 0 ret end
                                    d _data_skip not if 0 ret end
                                else
                                    i 1 + next!
                                    next table.count@ == if 0 next! end
                                    d.seen@ seen + i + 1 c!
                                    d table DataTable.size + i DataRow.[] dest __dl_there not if d a n __dl_step 0 ret end
                                end
                            end
                        end
                    end
                    d '}' DATA_ERR_OBJECT _data_next let more in
                        more 0 < if 0 ret end
                        more 0 == if break end
                    end
                again
            end
            d table open seen __dl_missing
            seen d.seen_n!
        end
    end
end

#__dl_there [*, d:DataText, row:DataRow | struct:ptr] -> [* | ok:flag]
# A field's value read into the struct, and its flag when it may be missing.
word __dl_there
    let d:DataText row:DataRow st in
        row.there@ 0 >= if
            d _data_ws 'n' == if d _data_word 2 == if st row.there@ + 0 ! 1 ret end d row __dl_wrong ret end
            st row.there@ + 1 !
        end
        d row st row.offset@ + __dl_value
    end
end

#__dl_list [*, d:DataText, row:DataRow | dest:ptr] -> [* | ok:flag]
# An array's elements, one after the other in the arena: their address and
# their number at dest.  The next byte is its [.
word __dl_list
    let d:DataText row:DataRow dest in
        d _data_deeper not if 0 ret end
        d.p@ 1 + d.p!
        d _data_ws ']' == if d.p@ 1 + d.p! d.depth@ 1 - d.depth! dest 0 ! dest 8 + 0 ! 1 ret end
        row.b@ d.table@ row.a@ + 0 8 let size el n cap in
            cap size * halloc let buf in
                begin
                    n cap == if cap 2 * cap! buf cap size * hrealloc buf! end
                    buf n size * + dup size memzero
                    d el rot __dl_value not if buf hfree d 0 n __dl_step 0 ret end
                    n 1 + n!
                    d ']' DATA_ERR_ARRAY _data_next let more in
                        more 0 < if buf hfree 0 ret end
                        more 0 == if break end
                    end
                again
                d buf n size dest __dl_keep
                1
            end
        end
    end
end

#__dl_keep [*, d:DataText, buf:ptr, n:int, size:int | dest:ptr] -> [*]
# n elements moved from the heap to the arena; their address and number at dest.
word __dl_keep
    let d:DataText buf n size dest in
        d.arena@ n size * arena_alloc let to in
            to buf n size * memcpy 2drop
            buf hfree
            dest to ! dest 8 + n !
        end
    end
end

#__dl_node [*, d:DataText | dest:ptr] -> [* | ok:flag]
# Any value, as json.sl reads it.
word __dl_node
    let d:DataText dest in
        d _data_ws drop
        d.p@ let s in
            d _data_skip not if 0 ret end
            d.arena@ s d.p@ s - json_parse_in dup 0 == if drop d s json_error __dl_fail 0 ret end
            dest swap ! 1
        end
    end
end

#__dl_value [*, d:DataText, row:DataRow | dest:ptr] -> [* | ok:flag]
# The value there read into the field at dest.
word __dl_value
    let d:DataText row:DataRow dest in
        d _data_ws let ch in
            row.tag@ match
                [DATA_TAG_STR] =>
                    ch '"' == if
                        d _data_string let a n in n 0 < if 0 ret end dest a ! dest 8 + n ! 1 end
                    else d row __dl_wrong end
                [DATA_TAG_STRUCT] =>
                    d.table@ row.a@ + let t:DataTable in
                        t.bare@ if
                            ch '[' == if d t DataTable.size + dest __dl_list else d row __dl_wrong end
                        else
                            ch '{' == if d t dest __dl_object else d row __dl_wrong end
                        end
                    end
                [DATA_TAG_LIST] => ch '[' == if d row dest __dl_list else d row __dl_wrong end
                [DATA_TAG_FLAG] =>
                    d.p@ let s in
                        ch 't' == ch 'f' == or if d _data_word else -1 end let v in
                            v 0 < if s d.p! d row __dl_wrong else dest v ! 1 end
                        end
                    end
                [DATA_TAG_NODE] => d dest __dl_node
                [DATA_TAG_ENUM] =>
                    ch '"' == if
                        d.p@ d _data_string let at a n in
                            n 0 < if 0 ret end
                            d.table@ row a n __dl_name if dest swap ! 1 else
                                drop
                                d at "" __dl_fail
                                d.msg@ row d.table@ __dl_expected a n __dl_got_text
                                0
                            end
                        end
                    else d row __dl_wrong end
                [_] =>
                    d.p@ dup d.end@ _data_number drop let s e in
                        e 0 == if d row __dl_wrong ret end
                        row dest s e s - __dl_number_at if e d.p! 1 else d row __dl_wrong end
                    end
            end
        end
    end
end

#__dl_text [*, d:DataText, row:DataRow, st:ptr, addr:ptr | len:int] -> [* | ok:flag]
# A CSV or INI text read into a field of the struct: none (len 0) is a field
# that is not there, and a string's "".
word __dl_text
    let d:DataText row:DataRow st a n in
        row.there@ 0 >= if
            n 0 == if st row.there@ + 0 ! 1 ret end
            st row.there@ + 1 !
        end
        st row.offset@ + let dest in
            row.tag@ match
                [DATA_TAG_STR] =>
                    n 0 == if "" n! a! else a n + 0 c! end
                    dest a ! dest 8 + n ! 1
                [DATA_TAG_FLAG] =>
                    a n _data_flag dup 0 < if
                        drop a n match
                            ["yes"] => 1 ["on"] => 1 ["1"] => 1
                            ["no"] => 0 ["off"] => 0 ["0"] => 0
                            [_] => -1
                        end
                    end
                    dup 0 < if drop 0 else dest swap ! 1 end
                [DATA_TAG_ENUM] => d.table@ row a n __dl_name if dest swap ! 1 end
                [_] =>
                    a dup n + _data_number drop a n + == if row dest a n __dl_number_at else 0 end
            end
            dup not if
                d d.p@ "" __dl_fail
                d.msg@ row d.table@ __dl_expected a n __dl_got_text
                d d.table@ row.key@ + row.key_len@ __dl_step
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  CSV and INI
# ---------------------------------------------------------------------------

#__dl_csv_head [*, d:DataText | t:DataTable] -> [*, cols:ptr | n:int]
# The header: the row of the field each column is for, 0 when the type has
# none.  n -1: something is wrong with it.
word __dl_csv_head
    let d:DataText t:DataTable in
        d t.count@ __dl_reseen t.count@ 8 + d.arena@ over 8 * arena_alloc 0 let seen room cols n in
            1 d.line!
            begin
                d.p@ d _data_cell let at a m more in
                    more 0 < if 0 -1 ret end
                    n room == if
                        d.arena@ room 16 * arena_alloc dup cols room 8 * memcpy 2drop cols!
                        room 2 * room!
                    end
                    t d.table@ a m n t.count@ % __dl_field let i in
                        i 0 < if
                            d.strict@ if d t at a m __dl_unknown 0 -1 ret end
                            cols n 8 * + 0 !
                        else
                            d.seen@ seen + i + 1 c!
                            cols n 8 * + t DataTable.size + i DataRow.[] !
                        end
                    end
                    n 1 + n!
                    more 0 == if break end
                end
            again
            d t d.start@ seen __dl_missing not if 0 -1 ret end
            cols n
        end
    end
end

#__dl_csv_row [*, d:DataText, st:ptr, cols:ptr | n:int] -> [* | got:int]
# The next line read into the struct: 1, 0 when nothing is on it, -1 when
# something is wrong.
word __dl_csv_row
    let d:DataText st cols n in
        d.line@ 1 + dup d.line! 0 1 let line k more in
            begin
                more if
                    d _data_cell more! else "" end let a m in
                    more 0 < if -1 ret end
                    k 0 == m 0 == and more 0 == and n 1 > and if 0 ret end
                    k n >= if d d.p@ DATA_ERR_CELLS _data_err line d.line! -1 ret end
                    cols k 8 * + @ let row in
                        row if d row st a m __dl_text not if line d.line! -1 ret end end
                    end
                end
                k 1 + k!
                # (the fields a short line leaves out are read as empty)
                more 0 == k n >= and if break end
            again
        end
        1
    end
end

#__dl_csv [*, d:DataText | root:ptr] -> [* | ok:flag]
# The rows below the header read into the list that is the root's one field.
word __dl_csv
    let d:DataText root in
        d.table@ DataTable.size + let list:DataRow in
            d.table@ d.table@ list.a@ + DataRow.a@ + let t in
                d t __dl_csv_head let cols ncols in
                    ncols 0 < if 0 ret end
                    list.b@ 0 64 let size n cap in
                        cap size * halloc let buf in
                            while d.p@ d.end@ < do
                                n cap == if cap 2 * cap! buf cap size * hrealloc buf! end
                                buf n size * + dup size memzero
                                d swap cols ncols __dl_csv_row let got in
                                    got 0 < if buf hfree 0 ret end
                                    n got + n!
                                end
                            end
                            d buf n size root list.offset@ + __dl_keep
                        end
                    end
                end
            end
        end
        1
    end
end

#__dl_ini [*, d:DataText | root:ptr] -> [* | ok:flag]
# The keys before the first section are the root's fields, a section's those of
# the struct the root has under its name.
word __dl_ini
    let d:DataText root in
        d.table@ d.table@ root d d.table@ DataTable.count@ __dl_reseen
        # (where each section's fields are in d.seen: the first of all, by the
        #  number of its field, after a byte for each of the root's)
        let top:DataTable t:DataTable st seen in
            0 top.count@ for i in
                top DataTable.size + i DataRow.[] let r:DataRow in r.tag@ DATA_TAG_STRUCT == if d.table@ r.a@ + DataTable.count@ + end end
            end
            d swap __dl_reseen drop
            0 1 let sect known in
                begin
                    d.p@ d _data_line let from a n indent in
                        indent 0 < if break end
                        d.line@ let line in
                            a c@ '[' == if
                                a n + 1 - c@ ']' != if d a DATA_ERR_SECTION _data_err 0 ret end
                                a 1 + a n + 1 - _data_trim let name m in
                                    top d.table@ name m 0 __dl_field let i in
                                        i 0 >= if top DataTable.size + i DataRow.[] else 0 end let r:DataRow in
                                            r if r.tag@ DATA_TAG_STRUCT == else 0 end known!
                                            known if
                                                r sect!
                                                d.seen@ i + 1 c!
                                                r.there@ 0 >= if root r.there@ + 1 ! end
                                                d.table@ r.a@ + t! root r.offset@ + st!
                                                top d.table@ i __dl_ini_seen seen!
                                            elif d.strict@ if d top from name m __dl_unknown 0 ret end
                                        end
                                    end
                                end
                            else
                                d a n _data_pair let k kn v vn in
                                    kn 0 < if d a DATA_ERR_PAIR _data_err line d.line! 0 ret end
                                    known if
                                        t d.table@ k kn 0 __dl_field let i in
                                            i 0 >= if t DataTable.size + i DataRow.[] DataRow.tag@ DATA_TAG_STRUCT == if -1 i! end end
                                            i 0 >= if
                                                d.seen@ seen + i + 1 c!
                                                d t DataTable.size + i DataRow.[] st v vn __dl_text not if
                                                    line d.line!
                                                    sect if d d.table@ sect DataRow.key@ + sect DataRow.key_len@ __dl_step end
                                                    0 ret
                                                end
                                            elif d.strict@ if
                                                d t from k kn __dl_unknown line d.line!
                                                sect if d d.table@ sect DataRow.key@ + sect DataRow.key_len@ __dl_step end
                                                0 ret
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                again
            end
            -1 d.line!
            d top d.end@ 0 __dl_missing not if 0 ret end
            top.count@ for i in
                top DataTable.size + i DataRow.[] let r:DataRow in
                    r.tag@ DATA_TAG_STRUCT == d.seen@ i + c@ and if
                        d d.table@ r.a@ + d.end@ top d.table@ i __dl_ini_seen __dl_missing not if
                            d d.table@ r.key@ + r.key_len@ __dl_step 0 ret
                        end
                    end
                end
            end
            1
        end
    end
end

#__dl_ini_seen [*, top:DataTable, base:ptr | i:int] -> [* | at:int]
# Where the bytes for the fields of section i (the root's field) are in d.seen.
word __dl_ini_seen
    let top:DataTable base i in
        top.count@
        i for k in
            top DataTable.size + k DataRow.[] let r:DataRow in r.tag@ DATA_TAG_STRUCT == if base r.a@ + DataTable.count@ + end end
        end
    end
end

# ---------------------------------------------------------------------------
#  Reading a text or a file
# ---------------------------------------------------------------------------

#__dl_message [*, d:DataText, name:ptr | name_len:int] -> [* | s:str]
# What is wrong: NAME:LINE:COLUMN: FIELD: MESSAGE (a column only in JSON, no
# line for what an INI file does not have).
word __dl_message
    let d:DataText name:str in
        96 strbuf_new let sb in
            sb name strbuf_append drop
            d.line@ 0 >= if sb name nip if ":" else "line " end strbuf_append drop end
            d.line@ if d.line@ 0 > if sb d.line@ strbuf_append_int drop end else
                d.start@ 1 let p line in
                    begin
                        p d.at@ over - 10 index_of_byte let k in
                            k 0 < if break end
                            p k 1 + + p!
                            line 1 + line!
                        end
                    again
                    sb line strbuf_append_int ":" strbuf_append d.at@ p - 1 + strbuf_append_int drop
                end
            end
            sb strbuf_len if sb ": " strbuf_append drop end
            d.path@ dup if strbuf_len end 16 / let n in
                n for i in
                    d.path@ strbuf_data n 1 - i - 16 * + dup @ swap 8 + @ let a k in
                        a if sb i if "." strbuf_append end a k strbuf_append drop
                        else sb "[" strbuf_append k strbuf_append_int "]" strbuf_append drop end
                    end
                end
                n if sb ": " strbuf_append drop end
            end
            d.msg@ if d.msg@ strbuf_str else d.err@ _data_err_text end sb -rot strbuf_append drop
            sb strbuf_detach
        end
    end
end

#__dl_close [* | d:DataText] -> [*]
word __dl_close
    let d:DataText in
        d.seen@ if d.seen@ hfree end
        d.msg@ if d.msg@ strbuf_free end
        d.path@ if d.path@ strbuf_free end
    end
end

#_data_parse [*, text:str, name:str, table:ptr, format:int | strict:flag] -> [*, v:ptr | err:str]
# The text read into a new struct of the table's type, and an empty err; or 0
# and what is wrong, a new string, with the name before it (a file's; none:
# "line N").
word _data_parse
    let text:str name:str table:DataTable format strict in
        # (a copy: the strings are left where they stand in it)
        text.len table.size@ + 256 + 1048576 min arena_new_heap DataText.size halloc
        let arena d:DataText in
            arena text arena_strdup d -rot _data_open
            arena d.arena! table d.table! strict d.strict!
            arena table.size@ 8 + arena_zalloc dup arena ! 8 +
            let v in
                format match
                    [DATA_CSV] => d v __dl_csv
                    [DATA_INI] => d v __dl_ini
                    [_] =>
                        table.bare@ let bare in
                            d _data_ws bare if '[' else '{' end == if
                                bare if d table DataTable.size + v __dl_list else d table v __dl_object end
                            else
                                d d.p@ DATA_ERR_BYTE _data_err
                                d.msg@ 0 == if d d.p@ bare if "expected an array" else "expected an object" end __dl_fail end
                                0
                            end
                            dup if d _data_ws 0 >= if drop d d.p@ DATA_ERR_MORE _data_err 0 end end
                        end
                end
                if v "" else 0 d name __dl_message arena arena_free end
                d __dl_close d hfree
            end
        end
    end
end

#_data_load [*, path:str, table:ptr, format:int | strict:flag] -> [*, v:ptr | err:str]
# The same for a file.
word _data_load
    let path:str table format strict in
        path file_read let text:str ok in
            ok not if
                0 path ": cannot be read" str_cat ret
            end
            text path table format strict _data_parse
            text str_free
        end
    end
end

#_data_free [* | v:ptr] -> [*]
# Gives back all a parse or a load made.
word _data_free dup if 8 - @ arena_free else drop end end

#exit_if_error [*, err:ptr | len:int] -> [*]
# Nothing for an empty text (what T.load leaves when all went well), else the
# text on stderr and the end of the program, status 1.
word exit_if_error
    dup 0 == if 2drop ret end
    "error: " ewrite_buf ewrite_buf ecr 1 exit
end

# ---------------------------------------------------------------------------
#  Writing
# ---------------------------------------------------------------------------

#__dl_get_int [*, row:DataRow | at:ptr] -> [* | n:int]
word __dl_get_int
    let row:DataRow at in
        row.a@ 0 < let signed in
            row.width@ match
                [1] => at signed if i8@ else c@ end
                [2] => at signed if i16@ else u16@ end
                [4] => at signed if i32@ else u32@ end
                [_] => at @
            end
        end
    end
end

#__dl_put [*, sb:ptr, row:DataRow, base:ptr | at:ptr] -> [* | text?:flag]
# A field's value as CSV and INI have it: a string or a name 1 (it may need
# quotes in JSON), a number or a flag 0.
word __dl_put
    let sb row:DataRow base at in
        row.tag@ match
            [DATA_TAG_INT] => sb row at __dl_get_int strbuf_append_int drop 0
            [DATA_TAG_U64] => sb at @ strbuf_append_uint drop 0
            [DATA_TAG_FLOAT] =>
                at row.width@ 4 == if f32@ else @ end let x in
                    # (JSON has no text for the others)
                    x fnan? x finf? or if sb "null" strbuf_append drop else sb x f>str_short strbuf_append drop end
                end
                0
            [DATA_TAG_FLAG] => sb at @ if "true" else "false" end strbuf_append drop 0
            [DATA_TAG_STR] => sb at @ at 8 + @ strbuf_append drop 1
            [_] =>
                at @ base row.a@ + let v names in
                    names @ for i in
                        names 8 + i 24 * + let e in
                            e @ v == if sb base e 8 + @ + e 16 + @ strbuf_append drop 1 ret end
                        end
                    end
                    sb v strbuf_append_int drop 0
                end
        end
    end
end

#__dl_newline [*, sb:ptr | depth:int] -> [*]
word __dl_newline
    let sb depth in
        sb 10 strbuf_append_char drop
        depth 2 * for sb 32 strbuf_append_char drop end
    end
end

#__dl_json_object [*, sb:ptr, t:DataTable, base:ptr, at:ptr | depth:int] -> [*]
word __dl_json_object
    let sb t:DataTable base at depth in
        sb '{' strbuf_append_char drop
        0 let some in
            t.count@ for i in
                t DataTable.size + i DataRow.[] let r:DataRow in
                    r.there@ 0 < if 1 else at r.there@ + @ end let there in
                        there r.null@ or if
                            some if sb ',' strbuf_append_char drop end
                            1 some!
                            sb depth 1 + __dl_newline
                            sb base r.key@ + r.key_len@ json_emit_string ": " strbuf_append drop
                            there if sb r base at r.offset@ + depth 1 + __dl_json else sb "null" strbuf_append drop end
                        end
                    end
                end
            end
            some if sb depth __dl_newline end
        end
        sb '}' strbuf_append_char drop
    end
end

#__dl_json [*, sb:ptr, row:DataRow, base:ptr, at:ptr | depth:int] -> [*]
# A field's value as JSON; arrays of structs a line an element, the others on
# one line.
word __dl_json
    let sb row:DataRow base at depth in
        row.tag@ match
            [DATA_TAG_STRUCT] =>
                base row.a@ + let t:DataTable in
                    t.bare@ if sb t DataTable.size + base at depth __dl_json else sb t base at depth __dl_json_object end
                end
            [DATA_TAG_LIST] =>
                base row.a@ + dup DataRow.tag@ DATA_TAG_STRUCT == at 8 + @ 0 > and let el lines in
                    sb '[' strbuf_append_char drop
                    at 8 + @ for i in
                        i if sb lines if "," else ", " end strbuf_append drop end
                        lines if sb depth 1 + __dl_newline end
                        sb el base at @ i row.b@ * + depth 1 + __dl_json
                    end
                    lines if sb depth __dl_newline end
                    sb ']' strbuf_append_char drop
                end
            [DATA_TAG_NODE] => at @ dup if sb swap json_emit drop else drop sb "null" strbuf_append drop end
            [DATA_TAG_STR] => sb at @ at 8 + @ json_emit_string drop
            [DATA_TAG_ENUM] =>
                sb strbuf_len sb '"' strbuf_append_char row base at __dl_put let from text in
                    text if sb '"' strbuf_append_char drop
                    else
                        # (a value with no name: its number, without the quote)
                        sb from strbuf_truncate row at __dl_get_int strbuf_append_int drop
                    end
                end
            [_] => sb row base at __dl_put drop
        end
    end
end

#__dl_csv_field [*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
# The text as a CSV field: in double quotes, each " doubled, when it has a
# comma, a quote or a newline.
word __dl_csv_field
    let sb a n in
        a a n + _data_plain a n + == a n '"' index_of_byte 0 < and if sb a n strbuf_append ret end
        sb '"' strbuf_append_char drop
        n for i in
            sb a i + c@ dup '"' == if swap 34 strbuf_append_char swap end strbuf_append_char drop
        end
        sb '"' strbuf_append_char
    end
end

#__dl_csv_text [*, sb:ptr, base:DataTable | v:ptr] -> [*]
word __dl_csv_text
    let sb base:DataTable v in
        base DataTable.size + let list:DataRow in
            base base list.a@ + DataRow.a@ + v list.offset@ + let t:DataTable data in
                t.count@ for i in
                    sb i if ',' strbuf_append_char end
                    t DataTable.size + i DataRow.[] let r:DataRow in base r.key@ + r.key_len@ end
                    __dl_csv_field drop
                end
                sb 10 strbuf_append_char drop
                32 strbuf_new let one in
                    data 8 + @ for k in
                        data @ k list.b@ * + let at in
                            t.count@ for i in
                                i if sb ',' strbuf_append_char drop end
                                t DataTable.size + i DataRow.[] let r:DataRow in
                                    r.there@ 0 < if 1 else at r.there@ + @ end if
                                        one strbuf_reset r base at r.offset@ + __dl_put drop
                                        sb one strbuf_str __dl_csv_field drop
                                    end
                                end
                            end
                        end
                        sb 10 strbuf_append_char drop
                    end
                    one strbuf_free
                end
            end
        end
    end
end

#__dl_ini_pairs [*, sb:ptr, t:DataTable, base:ptr | at:ptr] -> [*]
# KEY = VALUE for each field of the struct but the sections; a value's further
# lines are indented.
word __dl_ini_pairs
    let sb t:DataTable base at in
        t.count@ for i in
            t DataTable.size + i DataRow.[] let r:DataRow in
                r.tag@ DATA_TAG_STRUCT != r.there@ 0 < if 1 else at r.there@ + @ end and if
                    sb base r.key@ + r.key_len@ strbuf_append " = " strbuf_append strbuf_len
                    sb r base at r.offset@ + __dl_put drop
                    let from in
                        begin
                            sb strbuf_str from - swap from + swap 10 index_of_byte let k in
                                k 0 < if break end
                                from k + 1 + from!
                                sb from "\t" strbuf_insert drop
                            end
                        again
                    end
                    sb 10 strbuf_append_char drop
                end
            end
        end
    end
end

#__dl_ini_text [*, sb:ptr, base:DataTable | v:ptr] -> [*]
word __dl_ini_text
    let sb base:DataTable v in
        sb base base v __dl_ini_pairs
        base.count@ for i in
            base DataTable.size + i DataRow.[] let r:DataRow in
                r.tag@ DATA_TAG_STRUCT == r.there@ 0 < if 1 else v r.there@ + @ end and if
                    sb sb strbuf_len if 10 strbuf_append_char end
                    "[" strbuf_append base r.key@ + r.key_len@ strbuf_append "]\n" strbuf_append drop
                    sb base r.a@ + base v r.offset@ + __dl_ini_pairs
                end
            end
        end
    end
end

#_data_text [*, sb:ptr, v:ptr, table:ptr | format:int] -> [* | sb:ptr]
# The struct appended as the format writes it.
word _data_text
    let sb v table:DataTable format in
        format match
            [DATA_CSV] => sb table v __dl_csv_text
            [DATA_INI] => sb table v __dl_ini_text
            [_] =>
                table.bare@ if sb table DataTable.size + table v 0 __dl_json else sb table table v 0 __dl_json_object end
                sb 10 strbuf_append_char drop
        end
        sb
    end
end

#_data_save [*, v:ptr, path:str, table:ptr | format:int] -> [* | res:int]
# The struct written to a file, whole or not at all: 0, or the negative errno.
word _data_save
    let v path:str table format in
        1024 strbuf_new v table format _data_text let sb in
            path sb strbuf_str file_write_atomic
            sb strbuf_free
        end
    end
end

# ---------------------------------------------------------------------------
#  Strings in structs, and arrays
# ---------------------------------------------------------------------------

#str@ [* | p:ptr] -> [* | s:str]
# The string whose address and length are at p: what a struct's `field NAME
# str` is read with.
inline word str@ let p in p @ p 8 + @ end end

#str! [*, p:ptr | s:str] -> [*]
inline word str! let p s:str in p s.ptr ! p 8 + s.len ! end end

# An array of a data file: its elements one after the other, and how many
# there are.  An array of structs S is an S.List, whose data is an S*.
struct IntList field data ptr field count int end
struct FloatList field data ptr field count int end
struct FlagList field data ptr field count int end
struct StrList field data ptr field count int end
struct JsonList field data ptr field count int end

# Any JSON value: a json.sl node (0: none).
kind JsonNode ptr
