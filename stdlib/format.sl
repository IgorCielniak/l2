# format - binary formats: a file's header, a packet or a record described
# once, and the words that read, check, write and show it
#
#   import format.sl
#   import hash.sl                         # for crc32
#
#   format PngChunk big                    # its numbers are big-endian
#       field size u32
#       field kind text 4
#       field data bytes size              # as many bytes as size says
#       field crc  u32 sum crc32 kind .. data
#   end
#
#   file_addr 8 + file_len 8 - PngChunk.parse let c:PngChunk in
#       c 0 == if format_error puts ... end
#       c.kind@ puts  c.data@ ...          # an address in the file and a length
#       c PngChunk.free
#   end
#   PngChunk.new let c:PngChunk in         # and to write one:
#       "tEXt" c.kind!  "Title\0Sun" c.data!
#       sb c PngChunk.write ...            # size and crc are filled in
#   end
#
# `format NAME [big|little]` sets the byte order of its numbers (little when
# it is not given); its lines up to `end` are
#
#   field NAME TYPE ...    TYPE is
#       u8 u16 u24 u32 u64 i8 i16 i32 i64 f32 f64
#                          a number; with be or le at its end (u16be) of that
#                          order; u16:Color of a kind (an enum's or bits
#                          type's names are shown)
#       u16 ( a 1 b 4 c 11 )
#                          its bits by names: NAME.a, ...; the first is the
#                          highest in a big-endian number, the lowest in a
#                          little-endian one (as such formats are drawn)
#       bytes N  text N    N bytes; a text ends at its first 0
#       cstr               a text and the 0 that ends it
#       str8 str16 str32   a text after its length
#       FORMAT             another format, defined before this one
#       TYPE N             N numbers or formats, one after the other (N on the
#                          same line)
#     and after the type
#       = VALUE            always this: a number, a const, a text; bytes also as one
#                          number in hex, the first byte first: = 0x89504e47
#       sum WORD A         a check sum: WORD [*, addr | len] -> [* | x] over the
#       sum WORD A .. B    bytes of the field A, from A to B, from A to the sum
#       sum WORD A ..      itself, or of `self`, the whole (the sum's own bytes
#       sum WORD self      taken as 0)
#       at N               it is not here but N bytes from the format's start
#       within N           it has N bytes, however many it uses
#   pad N                  N bytes nobody reads, written as 0
#   align N                the same up to a multiple of N from the start
#   if E ... else ... end  fields that are there when E is not 0
#   match E [1] => ... [2 3] => ... [_] => ... end
#                          the fields of the clause with E's value; E may be a
#                          text (["IHDR"] =>)
#   check E "message"      E must not be 0
#
# N and E are a number, the name of a field before (flags.a for a part),
# `rest` (all that is left) or L2 code in parentheses with those names:
# `bytes ( size 4 - )`. An N in parentheses may ask the input itself: `here` is
# the address it is at and `left` how many bytes there are, for a word that
# finds an end no format can tell: `bytes ( here left my_size )`.  An N that
# is over 64 bits on the way (n 4 *), or divided by 0, is refused as any that
# is more than there is.
#
# A format whose fields all have a fixed place (no cstr, if, match ..., and
# only numbers for N) is a fixed one, a T is the address of its bytes, and a
# field costs what a struct's does:
#
#   T.at     [*, addr | len] -> [* | v:T]     the bytes there, checked (0: wrong)
#   T.size   T.f.offset   T.f.addr   T.[] [*, v | i] -> [* | v]
#   T.seal   [* | v:T] -> [*]                 its sums, computed in place
#
# Of any other a T is a record of the values, its texts and bytes parts of
# the input, not copied:
#
#   T.parse  [*, addr | len] -> [* | v:T]     0 when it is wrong (format_error)
#   T.used   [* | v:T] -> [* | n]             how many bytes it took
#   T.free   [* | v:T] -> [*]                 what T.parse or T.new made
#
# Both have
#
#   T.new    [*] -> [* | v:T]                 all 0, but for the `=` ones
#   T.f@  T.f!  T.f.a@  T.f.a!                a field, and a part of one; a text or
#                                             bytes are two cells
#   T.f@ [* | v] -> [*, addr | n]  T.f.len  T.f[]  T.f@[]
#                                             an array: where it is and how many,
#                                             element i's address, its value
#   T.write  [*, sb | v:T] -> [*, sb | ok]    appended to a strbuf, lengths,
#                                             counts, offsets and sums filled in
#   T.len    [* | v:T] -> [* | n]             how many bytes that is
#   T.show   [*, sb | v:T] -> [* | sb]        T(size: 4, kind: "tEXt", ...)
#   T.fields [*, addr, len, fn | ctx] -> [* | ok]
#                                             fn [* | f:FormatField] -> [* | in?] for
#                                             each field, of damaged bytes too, as far
#                                             as they can be read
#
# On a `let v:T` they are v.f@, x v.f!, i v.f[], ....  A field that is not there
# (in an `if`) is 0.  An index is not checked, everything read is: a T.parse
# or T.at never looks outside its input, whatever the bytes say.
# format_error says what was wrong last, which field and where:
# "PngFile.chunks[3].data: needs 1024 bytes at 97, 12 are left".

import stdlib.sl
import hma.sl
import str.sl
import strbuf.sl
import float.sl
import ct_store.sl

# ---------------------------------------------------------------------------
#  What went wrong
# ---------------------------------------------------------------------------

# The last error of the thread (at TLS_FORMAT).
struct FormatError
    field why int               # what is wrong (see format_error)
    field at ptr                # where, an address of the input
    field base ptr              # where the input starts
    field want int
    field have int
    field msg ptr
    field msg_len int
    field depth int             # the names, the innermost first: of a field and its
    field path 192              # element's index (-1: none), 3 cells each
end

# (what stands for a size, a count or a place over 64 bits)
const _FORMAT_OVER -9223372036854775808
const FE_SHORT 1
const FE_COUNT 2
const FE_VALUE 3
const FE_TEXT 4
const FE_CHECK 5
const FE_SUM 6
const FE_CSTR 7
const FE_AT 8
const FE_EMPTY 9
const FE_LENGTH 10
const FE_UNSET 11
const FE_NUL 12

#_format_err [*] -> [* | e:FormatError]
inline word _format_err tls TLS_FORMAT + as FormatError end

#_format_name [*, name:str | i:int] -> [*]
# The error is in the field (of the format around the one it was found in).
word _format_name
    _format_err let name:str i e:FormatError in
        e.depth@ let d in
            d 8 >= if ret end
            e.path.addr d 24 * + let p in p name.ptr ! p 8 + name.len ! p 16 + i ! end
            d 1 + e.depth!
        end
    end
end

#_format_fail [*, why:int, at:ptr, want:int, have:int, msg:str, name:str] -> [* | no]
# The error kept: 0.
word _format_fail
    _format_err let why at want have msg:str name:str e:FormatError in
        why e.why! at e.at! want e.want! have e.have! msg.ptr e.msg! msg.len e.msg_len! 0 e.depth!
        name.len if name -1 _format_name end
    end
    0
end
noinline

#_format_num [*, sb:ptr | x:int] -> [* | sb:ptr]
word _format_num let x in x 0 < if " " strbuf_append x strbuf_append_int else " " strbuf_append x strbuf_append_uint end end end

#format_error_at [*] -> [* | offset:int]
# Where in the input the last T.parse, T.at or T.fields of this thread stopped.
word format_error_at _format_err let e:FormatError in e.at@ as int e.base@ as int - end end

#_format_error_path [* | sb:ptr] -> [* | sb:ptr]
word _format_error_path
    _format_err let sb e:FormatError in
        e.depth@ for i in
            e.path.addr e.depth@ 1 - i - 24 * + let p in
                i if sb "." strbuf_append drop end
                sb p @ p 8 + @ strbuf_append drop
                p 16 + @ 0 >= if sb "[" strbuf_append p 16 + @ strbuf_append_int "]" strbuf_append drop end
            end
        end
        sb
    end
end

#format_error_append [* | sb:ptr] -> [* | sb:ptr]
# The last error of this thread appended to a strbuf.
word format_error_append
    _format_err let e:FormatError in
        _format_error_path
        e.want@ _FORMAT_OVER == e.why@ dup FE_COUNT <= swap FE_AT == or and if
            " at" strbuf_append format_error_at _format_num ": its size, count or place is over 64 bits" strbuf_append ret
        end
        e.why@ match
            [1] => e.want@ 0 < if ": a length of" strbuf_append e.want@ _format_num " at" strbuf_append format_error_at _format_num ret end
                   ": needs" strbuf_append e.want@ _format_num " bytes at" strbuf_append format_error_at _format_num "," strbuf_append
                   e.have@ _format_num " are left" strbuf_append
            [2] => ":" strbuf_append e.want@ _format_num " elements at" strbuf_append format_error_at _format_num " do not fit into the" strbuf_append
                   e.have@ _format_num " bytes left" strbuf_append
            [3] => " at" strbuf_append format_error_at _format_num ": is" strbuf_append e.have@ _format_num ", not" strbuf_append e.want@ _format_num
            [4] => " at" strbuf_append format_error_at _format_num ": is not what it always is" strbuf_append
            [5] => ": " strbuf_append e.msg@ e.msg_len@ strbuf_append " (before" strbuf_append format_error_at _format_num ")" strbuf_append
            [6] => " at" strbuf_append format_error_at _format_num ": the check sum is 0x" strbuf_append e.have@ strbuf_append_hex
                   ", the data's 0x" strbuf_append e.want@ strbuf_append_hex
            [7] => " at" strbuf_append format_error_at _format_num ": the text has no 0 at its end" strbuf_append
            [8] => ": it is at" strbuf_append e.want@ _format_num ", outside of the" strbuf_append e.have@ _format_num " bytes" strbuf_append
            [9] => " at" strbuf_append format_error_at _format_num ": an element of no bytes" strbuf_append
            [10] => ": its length is" strbuf_append e.have@ _format_num ", '" strbuf_append e.msg@ e.msg_len@ strbuf_append "' can say" strbuf_append e.want@ _format_num
            [11] => " is not set" strbuf_append
            [12] => ": a cstr has a 0 in it" strbuf_append
            [_] => "no error" strbuf_append
        end
    end
end

#format_error [*] -> [* | tmp s:str]
# What the last T.parse, T.at, T.fields or T.write of this thread that failed
# did not like, in a buffer the next call overwrites.
word format_error
    192 strbuf_new format_error_append let sb in
        sb strbuf_str 255 min let a n in
            _format_err FormatError.size + a n memcpy 2drop
            _format_err FormatError.size + n
        end
        sb strbuf_free
    end
end

# ---------------------------------------------------------------------------
#  What the words of a format call
# ---------------------------------------------------------------------------
# A record of a format that is not fixed (a parsed or a new one): cells
#   [0]  where its bytes start in the input (0: a new one)
#   [8]  how many bytes it took
#   [16] the first step (field) that was not read
#   [24] the next record or table made for the same one (the first one's: the
#        first of them)
#   [32] the fields' values

#_format_le24@ [* | p:ptr] -> [* | x:int]
word _format_le24@ dup u16@ swap 2 + u8@ 16 shl bor end
#_format_be24@ [* | p:ptr] -> [* | x:int]
word _format_be24@ dup be16@ 8 shl swap 2 + u8@ bor end
#_format_le24! [*, p:ptr | x:int] -> [*]
word _format_le24! let p x in p x u16! p 2 + x 16 shr u8! end end
#_format_be24! [*, p:ptr | x:int] -> [*]
word _format_be24! let p x in p x 8 shr be16! p 2 + x u8! end end
#_format_be16s@ [* | p:ptr] -> [* | x:int]
word _format_be16s@ be16@ sext16 end
#_format_be32s@ [* | p:ptr] -> [* | x:int]
word _format_be32s@ be32@ sext32 end
#_format_bef32@ [* | p:ptr] -> [* | x:float]
:asm _format_bef32@ [* | p:ptr:rax] -> [* | x:float:xmm0] {
    mov eax, [rax]
    bswap eax
    movd xmm0, eax
    cvtss2sd xmm0, xmm0
} ;
#_format_bef32! [*, p:ptr | x:float] -> [*]
:asm _format_bef32! [*, p:ptr:rdx | x:float:xmm0] -> [*] {
    cvtsd2ss xmm0, xmm0
    movd eax, xmm0
    bswap eax
    mov [rdx], eax
} ;
#_format_bef64@ [* | p:ptr] -> [* | x:float]
word _format_bef64@ be64@ as float end
#_format_lef64@ [* | p:ptr] -> [* | x:float]
word _format_lef64@ @ as float end

#_format_pair@ [* | at:ptr] -> [*, a:ptr | n:int]
inline word _format_pair@ dup @ as ptr swap 8 + @ end

#_format_pair! [*, a:ptr, n:int | at:ptr] -> [*]
inline word _format_pair! swap over 8 + swap ! swap ! end

#_format_text [*, a:ptr | size:int] -> [*, a:ptr | n:int]
# The text in size bytes: up to its first 0.
word _format_text let a n in a a n 0 index_of_byte dup 0 < if drop n end end end

#_format_set [*, a:ptr, n:int, to:ptr | size:int] -> [*]
# Size bytes made those of a, with 0 after them.
word _format_set
    let a n to size in
        n size min n!
        to a n memcpy 2drop
        to n + size n - memzero
    end
end

#_format_new [* | bytes:int] -> [* | r:ptr]
word _format_new dup halloc swap 2dup memzero drop dup 16 + 1 62 shl ! end

#_format_link [*, r:ptr | root:ptr] -> [* | r:ptr]
# r freed with the root.
word _format_link let r root in r 24 + root 24 + @ ! root 24 + r ! r end end

#_format_rec [*, root:ptr | bytes:int] -> [* | r:ptr]
word _format_rec _format_new swap _format_link end

#_format_free [* | r:ptr] -> [*]
# The record and all that was made for it (0: nothing).
word _format_free while dup do dup 24 + @ swap hfree end drop end

#_format_short [*, r:ptr, k:int, want:int, p:ptr, e:ptr, name:str] -> [* | no]
# Step k needs more bytes than there are from p to e.
word _format_short
    let r k want p e name:str in
        r 16 + k !
        FE_SHORT p want e p - "" name _format_fail
    end
end
noinline

#_format_bad [*, r:ptr, k:int, why:int, p:ptr, want:int, have:int, msg:str, name:str] -> [* | no]
# Step k is wrong; it was read.
word _format_bad
    let r k why p want have msg:str name:str in
        r 16 + k 1 + !
        why p want have msg name _format_fail
    end
end
noinline

#_format_in [*, r:ptr, k:int, i:int, name:str] -> [* | no]
# What was wrong is in step k's field (its element i).
word _format_in
    let r k i name:str in
        r 16 + k 1 + !
        name i _format_name
        0
    end
end
noinline

#_format_outside [*, r:ptr, k:int, off:int, size:int, name:str] -> [* | no]
word _format_outside
    let r k off size name:str in
        r 16 + k !
        FE_AT r @ off size "" name _format_fail
    end
end
noinline

#_format_count? [*, n:int, size:int | left:int] -> [* | flag:flag]
# n elements of so many bytes are more than are left (or n is below 0).
word _format_count? let n size left in n 0 < if 1 else n left size / > end end end

#_format_add? [*, a:int | b:int] -> [*, x:int | over:flag]
# What a length says is not trusted: the sum, and whether it is over 64 bits.
:asm _format_add? [*, a:int:rax | b:int:rcx] -> [*, x:int:rax | over:flag:rdx] {
    xor edx, edx
    add rax, rcx
    seto dl
}
;

#_format_sub? [*, a:int | b:int] -> [*, x:int | over:flag]
:asm _format_sub? [*, a:int:rax | b:int:rcx] -> [*, x:int:rax | over:flag:rdx] {
    xor edx, edx
    sub rax, rcx
    seto dl
}
;

#_format_mul? [*, a:int | b:int] -> [*, x:int | over:flag]
:asm _format_mul? [*, a:int:rax | b:int:rcx] -> [*, x:int:rax | over:flag:rdx] {
    xor edx, edx
    imul rax, rcx
    seto dl
}
;

#_format_shl? [*, a:int | k:int] -> [*, x:int | over:flag]
word _format_shl? let a k in k 0 < k 62 > or if 0 1 else a k shl dup k sar a != end end end
wrapping

#_format_div? [*, a:int | b:int] -> [*, x:int | over:flag]
word _format_div? let a b in b 0 == b -1 == or if 0 a - b 0 == a _FORMAT_OVER == or if drop 0 1 else 0 end else a b / 0 end end end

#_format_mod? [*, a:int | b:int] -> [*, x:int | over:flag]
word _format_mod? let a b in b 0 == if 0 1 elif b -1 == if 0 0 else a b % 0 end end end

#_format_crowd [*, r:ptr, k:int, n:int, p:ptr, e:ptr, name:str] -> [* | no]
word _format_crowd
    let r k n p e name:str in
        r 16 + k !
        FE_COUNT p n e p - "" name _format_fail
    end
end
noinline

#_format_recs [*, root:ptr, e:ptr, p:ptr, n:int, bytes:int, read:ptr | at:ptr] -> [*, next:ptr | i:int]
# n records (n -1: up to e) of so many bytes each read one after the other,
# and the table of them put at `at`: where they end; 0 and the element that is
# wrong, whose table ends with it.
word _format_recs
    let root e p n bytes read at in
        n 0 < if 8 else n end 0 let room i in
            room 8 * 32 + halloc let t in
                while n 0 < if p e < else i n < end do
                    i room == if
                        room 2 * 8 * 32 + halloc let u in
                            u 32 + t 32 + i 8 * memcpy 2drop
                            t hfree u t!
                        end
                        room 2 * room!
                    end
                    root bytes _format_rec let r in
                        t 32 + i 8 * + r !
                        i 1 + i!
                        root r e p read call let q in
                            q p == if FE_EMPTY p 0 0 "" "" _format_fail q! end
                            q 0 == if
                                t root _format_link drop
                                t 32 + i at _format_pair!
                                0 i 1 - ret
                            end
                            q p!
                        end
                    end
                end
                t root _format_link drop
                t 32 + i at _format_pair!
                p i
            end
        end
    end
end

#_format_parse [*, a:ptr, n:int, bytes:int, read:ptr, name:str] -> [*, r:ptr | ok:flag]
# A record read; when that fails, with what was read before the error.
word _format_parse
    let a n bytes read name:str in
        bytes _format_new let r in
            _format_err FormatError.base.addr a !
            r r a n + a read call 0 != let ok in
                ok not if name -1 _format_name end
                r ok
            end
        end
    end
end

#_format_parsed [*, r:ptr | ok:flag] -> [* | r:ptr]
word _format_parsed not if _format_free 0 end end

#_format_range [*, base:any, from:int | to:int] -> [*, a:ptr | n:int]
# A sum's bytes; none when a field at their ends is not there.
word _format_range
    let base:int from:int to:int in from 0 == to from < or if 0 0 else base as ptr from + to from - end end
end

#_format_sum [*, a:ptr, n:int, own:ptr, size:int | word:ptr] -> [* | x:int]
# The word's sum over the n bytes at a, the size bytes at own taken as 0.
word _format_sum
    let a n own size sum in
        own a < own a n + >= or if a n sum call ret end
        n halloc let t in
            t a n memcpy 2drop
            t own a - + size memzero
            t n sum call
            t hfree
        end
    end
end

# Writing

#_format_room [*, sb:ptr | n:int] -> [* | p:ptr]
# n more bytes at the buffer's end: where they are.
word _format_room let sb n in sb n strbuf_append_zeros strbuf_str + n - end end

#_format_put [*, sb:ptr, a:ptr, n:int | size:int] -> [*]
# The n bytes at a, with 0 after them up to size bytes.
word _format_put let sb a n size in sb a n strbuf_append size n - 0 max strbuf_append_zeros drop end end

#_format_lens [*, a:ptr, n:int | len:ptr] -> [* | bytes:int]
word _format_lens let a n len in 0 n for i in a i 8 * + @ len call + end end end

#_format_fixes [*, a:ptr, n:int | fix:ptr] -> [* | i:int]
# Each record's lengths set: the one that cannot be written, or -1.
word _format_fixes let a n fix in n for i in a i 8 * + @ fix call not if i ret end end -1 end end

#_format_puts [*, sb:ptr, a:ptr, n:int | put:ptr] -> [*]
word _format_puts let sb a n put in n for i in sb a i 8 * + @ put call end end end

#_format_seals [*, p:ptr, n:int, size:int | seal:ptr] -> [*]
word _format_seals let p n size seal in n for i in p i size * + seal call end end end

#_format_unequal [*, have:int, want:int, msg:str, name:str] -> [* | no]
word _format_unequal let have want msg:str name:str in FE_LENGTH 0 want have msg name _format_fail end end

#_format_write [*, sb:ptr, r:ptr, fix:ptr, put:ptr, name:str] -> [*, sb:ptr | ok:flag]
word _format_write
    let sb r fix put name:str in
        sb
        r fix call if sb r put call 1 else name -1 _format_name 0 end
    end
end

# ---------------------------------------------------------------------------
#  A field after the other
# ---------------------------------------------------------------------------

# A field, as the word T.fields calls has it.
struct FormatField
    field what int              # an FF_
    field name ptr              # "" for an array's element
    field name_len int
    field index int             # the element's index (-1: none)
    field at ptr                # its bytes in the input (of a new record: 0 or not in it)
    field size int
    field value int             # a number (a float's bits); a text's or bytes' address,
    field value2 int            # and its length; an array's length; a format's T
    field kind ptr              # T.name of a number's kind, or 0; the format's name,
    field kind_len int          # and its length
    field shift int             # a part's place in the number, and its bits
    field width int
    field depth int             # how many formats and arrays it is in
    field ctx int               # what T.fields was given
    field first int             # (T.show's)
    field fn ptr
    field limit ptr             # the input's end
end

# What a field is.
const FF_INT 1                  # a number, not negative (a u64: any)
const FF_SIGNED 2
const FF_FLOAT 3
const FF_BYTES 4
const FF_TEXT 5
const FF_PART 6                 # bits of the number before it
const FF_FORMAT 7               # another format: its fields come next, if fn leaves 1,
const FF_FORMAT_END 8           # and then this
const FF_ARRAY 9                # an array: so too, its elements
const FF_ARRAY_END 10

#_format_ev [*, f:FormatField, what:int, at:ptr, size:int, value, value2, kind:ptr, name:str] -> [* | in:flag]
word _format_ev
    let f:FormatField what at size value value2 kind name:str in
        what f.what! at f.at! size f.size! value f.value! value2 f.value2! kind f.kind!
        name.ptr f.name! name.len f.name_len!
        f f.fn@ call
        -1 f.index!
    end
end
noinline

#_format_ev_part [*, f:FormatField, value:int, shift:int, width:int, kind:ptr, name:str] -> [*]
word _format_ev_part
    let f:FormatField value shift width kind name:str in
        shift f.shift! width f.width!
        f FF_PART f.at@ f.size@ value 0 kind name _format_ev drop
    end
end

#_format_ev_format [*, f:FormatField, at:ptr, size:int, v:ptr, walk:ptr, type:str, name:str] -> [*]
word _format_ev_format
    let f:FormatField at size v walk type:str name:str in
        type.len f.kind_len!
        f FF_FORMAT at size v 0 type.ptr name _format_ev v 0 != and if
            f.depth@ 1 + f.depth!
            v f walk call
            f.depth@ 1 - f.depth!
        end
        f FF_FORMAT_END at size v 0 type.ptr name _format_ev drop
    end
end

#_format_ev_array [*, f:FormatField, at:ptr, size:int, a:ptr, n:int, name:str] -> [* | in:flag]
word _format_ev_array
    let f:FormatField at size a n name:str in
        f FF_ARRAY at size a n 0 name _format_ev
        f.depth@ 1 + f.depth!
    end
end

#_format_ev_array_end [*, f:FormatField, at:ptr, size:int, a:ptr, n:int, name:str] -> [*]
word _format_ev_array_end
    let f:FormatField at size a n name:str in
        f.depth@ 1 - f.depth!
        f FF_ARRAY_END at size a n 0 name _format_ev drop
    end
end

#_format_ev_numbers [*, f:FormatField, a:ptr, n:int, size:int, what:int, load:ptr, kind:ptr, name:str] -> [*]
word _format_ev_numbers
    let f:FormatField a n size what load kind name:str in
        f a n size * a n name _format_ev_array if
            n for i in
                i f.index!
                a i size * + let p in f what p size p load call 0 kind "" _format_ev drop end
            end
        end
        f a n size * a n name _format_ev_array_end
    end
end

#_format_ev_fixed [*, f:FormatField, a:ptr, n:int, size:int, walk:ptr, type:str, name:str] -> [*]
word _format_ev_fixed
    let f:FormatField a n size walk type:str name:str in
        f a n size * a n name _format_ev_array if
            n for i in i f.index! a i size * + let p in f p size p walk type "" _format_ev_format end end
        end
        f a n size * a n name _format_ev_array_end
    end
end

#_format_recs_end [*, p:ptr, a:ptr | n:int] -> [* | p:ptr]
# Where the records that start at p end.
word _format_recs_end let p a n in n if a n 1 - 8 * + @ dup @ as ptr swap 8 + @ + else p end end end

#_format_ev_recs [*, f:FormatField, p:ptr, a:ptr, n:int, walk:ptr, type:str, name:str] -> [*]
word _format_ev_recs
    let f:FormatField p a n walk type:str name:str in
        p a n _format_recs_end p - let size in
            f p size a n name _format_ev_array if
                n for i in i f.index! a i 8 * + @ let r in f r @ r 8 + @ r walk type "" _format_ev_format end end
            end
            f p size a n name _format_ev_array_end
        end
    end
end

#_format_walk [*, v:ptr, limit, walk:ptr, fn:ptr | ctx] -> [*]
word _format_walk
    FormatField.size halloc as FormatField let v limit walk fn ctx f:FormatField in
        f FormatField.size memzero
        fn f.fn! ctx f.ctx! limit f.limit! -1 f.index! 1 f.first!
        v f walk call
        f hfree
    end
end

#_format_fields [*, a:ptr, n:int, fn:ptr, ctx, bytes:int, read:ptr, walk:ptr, name:str] -> [* | ok:flag]
word _format_fields
    let a n fn ctx bytes read walk name:str in
        a n bytes read name _format_parse let r ok in
            r 1 62 shl walk fn ctx _format_walk
            r _format_free
            ok
        end
    end
end

#_format_past? [*, p:ptr, size:int, name:str | f:FormatField] -> [* | flag:flag]
# The input of a fixed format ends in the field: that is the error.
word _format_past?
    let p size name:str f:FormatField in
        p size + f.limit@ <= if 0 ret end
        FE_SHORT p size f.limit@ p - 0 max "" name _format_fail drop
        1
    end
end

#_format_nothing [* | f:FormatField] -> [* | in:flag]
word _format_nothing drop 1 end

#_format_at [*, a:ptr, n:int, size:int, test:ptr, walk:ptr, name:str] -> [* | v:ptr]
# A fixed format's bytes looked at: a, or 0.
word _format_at
    let a n size test walk name:str in
        _format_err FormatError.base.addr a !
        n size < if
            a a n + walk &_format_nothing 0 _format_walk
        else
            a test call if a ret end
        end
        name -1 _format_name
        0
    end
end

#_format_fields_at [*, a:ptr, n:int, fn:ptr, ctx, size:int, test:ptr, walk:ptr, name:str] -> [* | ok:flag]
word _format_fields_at
    let a n fn ctx size test walk name:str in
        a a n + walk fn ctx _format_walk
        a n size test walk name _format_at 0 !=
    end
end

# Showing

#_format_show_text [*, sb:ptr, a:ptr | n:int] -> [*]
word _format_show_text
    let sb a n in
        sb "\"" strbuf_append drop
        n 80 min for i in
            a i + u8@ let c in
                c '"' == c '\\' == or if sb "\\" strbuf_append c strbuf_append_char drop
                elif c 32 >= c 127 != and if sb c strbuf_append_char drop
                else sb "\\x" strbuf_append c 4 shr _format_digit strbuf_append_char c 15 band _format_digit strbuf_append_char drop end
            end
        end
        sb "\"" strbuf_append n 80 > if "... (" strbuf_append n strbuf_append_int " bytes)" strbuf_append end drop
    end
end

#_format_digit [* | x:int] -> [* | c:int]
word _format_digit dup 10 < if '0' else 'a' 10 - end + end

#_format_show_bytes [*, sb:ptr, a:ptr | n:int] -> [*]
word _format_show_bytes
    let sb a n in
        sb "<" strbuf_append drop
        n 16 min for i in a i + u8@ let c in sb c 4 shr _format_digit strbuf_append_char c 15 band _format_digit strbuf_append_char drop end end
        n 16 > if sb "... " strbuf_append n strbuf_append_int " bytes" strbuf_append drop end
        sb ">" strbuf_append drop
    end
end

#format_field_append [*, sb:ptr | f:FormatField] -> [* | sb:ptr]
# The field's value appended to a strbuf: 13, Color.red's name, "text" or
# <89504e47>.
word format_field_append
    let sb f:FormatField in
        f.what@ match
            [3] => sb f.value@ as float f>str_short strbuf_append drop
            [4] => sb f.value@ as ptr f.value2@ _format_show_bytes
            [5] => sb f.value@ as ptr f.value2@ _format_show_text
            [7] => sb f.kind@ f.kind_len@ strbuf_append drop
            [9] => sb "[" strbuf_append f.value2@ strbuf_append_int "]" strbuf_append drop
            [8] =>
            [10] =>
            [_] =>
                f.kind@ dup if f.value@ swap call else drop 0 0 end let name:str in
                    name.len if sb name strbuf_append drop
                    elif f.what@ 2 == if sb f.value@ strbuf_append_int drop
                    else sb f.value@ strbuf_append_uint drop end
                end
        end
        sb
    end
end

#_format_show_field [* | f:FormatField] -> [* | in:flag]
word _format_show_field
    let f:FormatField in
        f.ctx@ as ptr let sb in
            f.what@ FF_FORMAT_END == if sb ")" strbuf_append drop 0 f.first! 1 ret end
            f.what@ FF_ARRAY_END == if sb "]" strbuf_append drop 0 f.first! 1 ret end
            f.first@ not if sb f.what@ FF_PART == if "|" else ", " end strbuf_append drop end
            0 f.first!
            f.name_len@ if sb f.name@ f.name_len@ strbuf_append f.what@ FF_PART == if "=" else ": " end strbuf_append drop end
            f.what@ FF_ARRAY == if sb "[" strbuf_append drop 1 f.first! f.value2@ 64 <= dup not if sb f.value2@ strbuf_append_int " elements" strbuf_append drop end ret end
            sb f format_field_append drop
            f.what@ FF_FORMAT == if sb "(" strbuf_append drop 1 f.first! end
        end
        1
    end
end

#_format_show [*, sb:ptr, v:ptr, walk:ptr, name:str] -> [* | sb:ptr]
word _format_show
    let sb v walk name:str in
        sb name strbuf_append v 0 == if "(nil)" strbuf_append ret end
        "(" strbuf_append drop
        v 1 62 shl walk &_format_show_field sb _format_walk
        sb ")" strbuf_append
    end
end

# ---------------------------------------------------------------------------
#  Reading a format
# ---------------------------------------------------------------------------
# A format being made is a map: name, tok, big?, items, by (its fields by
# name), slots (the record's cells so far), steps, fixed? (its name's error is
# in "why" when it is not), size (of a fixed one, or the fewest bytes one can
# have), sums, out (the texts of its words), toks and i (the lines read).
# An item is a map with "is" (field, pad, align, if, match, check), step and
# tok; a field's has name, value (int, float, bytes, text, cstr, str, ints,
# sub, subs, rec, recs), size (of one number or element), load, store, what,
# kind, slot or off, count, at, within, const, sum and parts.  N and E are
# lists of tokens.

#__fm-join [*, nil, parts ... | last] -> [* | text]
# The strings from the nil on, joined.
word __fm-join
    begin
        swap dup nil? if drop break end
        swap string-append
    again
end
compile-only

#__fm-get [*, map | key] -> [* | value]
word __fm-get map-get drop end
compile-only

#__fm-put [*, map, key | value] -> [*]
word __fm-put map-set drop end
compile-only

#__fm-is? [*, text | words] -> [* | flag]
# The text is one of the words.
word __fm-is? " " string-split swap list-contains? end
compile-only

#__fm-shown [* | name] -> [* | name]
# A name as the source has it: a private one is UNIT:NAME.
word __fm-shown ":" string-split list-last end
compile-only

#__fm-fail [*, message | token] -> [*]
# An error at the token.
word __fm-fail
    let msg tok in
        "error" "format-invalid" "ct_diagnostic" nil msg tok token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

#__fm-peek [* | d] -> [* | lexeme]
# The next token's text ("" at the end).
word __fm-peek
    let d in d "toks" __fm-get d "i" __fm-get over list-length over > if list-get token-lexeme else 2drop "" end end
end
compile-only

#__fm-tok [* | d] -> [* | token]
# The next token, or the last one.
word __fm-tok
    let d in d "toks" __fm-get let l in l d "i" __fm-get l list-length 1 - min dup 0 < if 2drop d "tok" __fm-get else list-get end end end
end
compile-only

#__fm-next [* | d] -> [* | token]
# The next token, read.
word __fm-next dup __fm-tok swap dup "i" __fm-get 1 + "i" swap map-set drop end
compile-only

#__fm-want [*, d | lexeme] -> [*]
word __fm-want
    let d s in
        d __fm-peek s string-equal? if d __fm-next drop ret end
        nil "here a " s " is needed" __fm-join d __fm-tok __fm-fail
    end
end
compile-only

#__fm-int? [* | text] -> [* | flag]
word __fm-int? try-string>int nip end
compile-only

#__fm-find [*, d | name] -> [*, item | part]
# The field of that name; or of `flags.a` the field and its part; nil nil.
word __fm-find
    let d name in
        d "by" __fm-get let by in
            by name map-has? if by name __fm-get nil ret end
            name "." string-split let l in
                l list-length 2 == if
                    by l 0 list-get map-has? if
                        by l 0 list-get __fm-get dup "parts" __fm-get dup nil? if drop list-new end let f ps in
                            ps list-length for i in
                                ps i list-get dup "name" __fm-get l 1 list-get string-equal? if f swap ret end drop
                            end
                        end
                    end
                end
            end
        end
        nil nil
    end
end
compile-only

#__fm-expr [*, d | what] -> [* | tokens]
# An N or E: a number, a name, `rest`, or the tokens in parentheses.
word __fm-expr
    let d what in
        d __fm-peek let s in
            s "(" string-equal? if
                d __fm-next drop list-new 1 let l deep in
                    begin
                        d __fm-peek "" string-equal? if nil what " has no )" __fm-join d __fm-tok __fm-fail end
                        d __fm-next let t in
                            t token-lexeme "(" string-equal? if deep 1 + deep! end
                            t token-lexeme ")" string-equal? if deep 1 - deep! deep 0 == if break end end
                            l t list-append drop
                        end
                    again
                    l list-length 0 == if nil what " is empty" __fm-join d __fm-tok __fm-fail end
                    l ret
                end
            end
            s __fm-int? s "rest" string-equal? or if list-new d __fm-next list-append ret end
            d s __fm-find drop nil? not if list-new d __fm-next list-append ret end
            s identifier? if s ct-definition-exists? if list-new d __fm-next list-append ret end end
            nil what " is a number, a field before this one, `rest` or code in parentheses, " s "" string-equal? if "and is missing" else nil "not '" s __fm-shown "'" __fm-join end __fm-join d __fm-tok __fm-fail
            nil
        end
    end
end
compile-only

#__fm-given [*, d | what] -> [* | tokens]
# An N or E of what is read already.
word __fm-given
    over __fm-tok let at in
        __fm-expr dup __fm-asks? if "`here` and `left` are for the length of bytes, texts and arrays, and for `at` of a single one" at __fm-fail end
    end
end
compile-only

#__fm-rest? [* | expr] -> [* | flag]
word __fm-rest? dup nil? if drop 0 ret end dup list-length 1 == if 0 list-get token-lexeme "rest" string-equal? else drop 0 end end
compile-only

#__fm-number [* | expr] -> [* | n]
# The number an expression is, or nil (a const's too).
word __fm-number
    dup nil? if ret end
    dup list-length 1 == if
        0 list-get token-lexeme dup try-string>int if nip else drop drop nil end
    else drop nil end
end
compile-only

const __fm-SCALARS "u8 u16 u24 u32 u64 i8 i16 i32 i64 f32 f64"

#__fm-scalar [*, d, f | type] -> [* | flag]
# The field's size, load and store when the type is a number's.
word __fm-scalar
    let d f type in
        type ":" string-split let l in
            l 0 list-get d "big?" __fm-get let s big in
                s "be" string-ends-with? if 1 big! s 0 -2 string-slice s! elif s "le" string-ends-with? if 0 big! s 0 -2 string-slice s! end
                __fm-SCALARS " " string-split s list-contains? not if 0 ret end
                s 1 s string-length string-slice try-string>int drop 8 / s 0 1 string-slice let size form in
                    f "size" size __fm-put
                    f "big?" big __fm-put
                    f "value" form "f" string-equal? if "float" else "int" end __fm-put
                    f "what" form "f" string-equal? if "FF_FLOAT" elif form "i" string-equal? if "FF_SIGNED" else "FF_INT" end __fm-put
                    form "f" string-equal? if
                        size 4 == if big if "_format_bef32" else "f32" end else big if "_format_bef64" else "_format_lef64" end end
                        dup f swap "@" string-append "load" swap __fm-put
                        size 8 == if drop big if "be64" else "" end end f swap "!" string-append "store" swap __fm-put
                    else
                        nil size 1 == if form "i" string-equal? if "i8@" else "u8@" end
                        elif size 3 == if big if "_format_be24@" else "_format_le24@" end
                        elif size 8 == if big if "be64@" else "@" end
                        elif big form "i" string-equal? and if "_format_be" size 8 * int>string "s@" __fm-join nil swap
                        else big if "be" else form end size 8 * int>string "@" __fm-join nil swap end
                        __fm-join f swap "load" swap __fm-put
                        nil size 1 == if "u8!" elif size 3 == if big if "_format_be24!" else "_format_le24!" end
                        elif size 8 == if big if "be64!" else "!" end
                        else big if "be" else "u" end size 8 * int>string "!" __fm-join nil swap end
                        __fm-join f swap "store" swap __fm-put
                    end
                    form "f" string-equal? if f "kind" "float" __fm-put end
                    l list-length 2 == if
                        l 1 list-get let k in
                            k ct-kind-info nil? if nil "'" k "' is no kind" __fm-join f "tok" __fm-get __fm-fail end
                            f "kind" k __fm-put
                        end
                    end
                end
                1
            end
        end
    end
end
compile-only

#__fm-kind-name [* | item] -> [* | text]
# Code that gives the address of the word with the names of the kind, or 0.
word __fm-kind-name
    "kind" __fm-get dup nil? if drop "0" ret end
    ".name" string-append dup ct-definition-exists? if "&" swap string-append else drop "0" end
end
compile-only

#__fm-parts [*, d | f] -> [*]
# ( name bits ... ) after a number's type.
word __fm-parts
    let d f in
        f "value" __fm-get "int" string-equal? not if "only an integer has parts" d __fm-tok __fm-fail end
        d __fm-next drop
        list-new 0 let l at in
            while d __fm-peek ")" string-equal? not do
                d __fm-next let t in
                    d __fm-peek try-string>int not if drop 0 end let n in
                        n 1 < if nil "the part '" t token-lexeme "' needs how many bits it has" __fm-join t __fm-fail end
                        d __fm-next drop
                        t token-lexeme ":" string-split let np in
                            np 0 list-get "_" string-equal? not if
                                l list-length for i in
                                    l i list-get "name" __fm-get np 0 list-get string-equal? if nil "the part '" np 0 list-get "' is there already" __fm-join t __fm-fail end
                                end
                            end
                            map-new "name" np 0 list-get map-set "width" n map-set "from" at map-set "tok" t map-set
                            "kind" np list-length 2 == if np 1 list-get else nil end map-set
                            let p in
                                p "kind" __fm-get dup nil? if drop else ct-kind-info nil? if nil "'" p "kind" __fm-get "' is no kind" __fm-join t __fm-fail end end
                                l p list-append drop
                            end
                        end
                        at n + at!
                    end
                end
            end
            d __fm-next drop
            f "size" __fm-get 8 * let bits in
                at bits != if
                    nil "the parts of '" f "name" __fm-get "' have " at int>string " bits, and it has " bits int>string __fm-join f "tok" __fm-get __fm-fail
                end
                l list-length for i in
                    l i list-get let p in
                        p "shift" f "big?" __fm-get if bits p "from" __fm-get - p "width" __fm-get - else p "from" __fm-get end __fm-put
                        p "mask" p "width" __fm-get 64 == if -1 else 1 p "width" __fm-get shl 1 - end __fm-put
                    end
                end
            end
            f "parts" l __fm-put
        end
    end
end
compile-only

#__fm-loose [*, d | why] -> [*]
# The format is not a fixed one.
word __fm-loose let d why in d "fixed?" 0 __fm-put d "why" why __fm-put end end
compile-only

#__fm-type [*, d | f] -> [*]
# A field's type, and how many when it is an array.
word __fm-type
    let d f in
        d __fm-peek d __fm-tok let type tok in
            nil "the field '" f "name" __fm-get "' needs a type" __fm-join let usage in
                " field pad align if else match check end" " " string-split type list-contains? if usage tok __fm-fail end
            end
            d __fm-next drop
            f "type" type __fm-put
            type "bytes" string-equal? type "text" string-equal? or if
                f "value" type __fm-put f "size" 1 __fm-put
                f "count" d nil "the length of '" f "name" __fm-get "'" __fm-join __fm-expr __fm-put
                f "count" __fm-get __fm-number nil? if d "its fields are not all of one size" __fm-loose end
                ret
            end
            type "cstr" string-equal? if f "value" "cstr" __fm-put f "size" 1 __fm-put d "" __fm-loose ret end
            "str8 str16 str32 str16be str32be str16le str32le" " " string-split type list-contains? if
                d f "u" type 3 type string-length string-slice string-append __fm-scalar drop
                f "value" "str" __fm-put d "" __fm-loose ret
            end
            d f type __fm-scalar not if
                "format:" type string-append let key in
                    key ct-store-has? not if
                        nil "'" type __fm-shown "' is no type: u8 to u64, i8 to i64, f32, f64, bytes N, text N, cstr, str8 to str32, or a format defined before this one" __fm-join tok __fm-fail
                    end
                    key ct-store-get drop let sub in
                        f "sub" sub __fm-put f "kind" type __fm-put f "size" sub "size" __fm-get __fm-put
                        f "value" sub "fixed?" __fm-get if "sub" else d "" __fm-loose "rec" end __fm-put
                    end
                end
            end
            d __fm-peek "(" string-equal? if
                # (parts, or a count that is code: parts are pairs of a name and a number)
                1 d "i" __fm-get 2 + let k in
                    d "toks" __fm-get dup list-length k > if k list-get token-lexeme __fm-int? else drop 0 end
                    d "toks" __fm-get dup list-length k 1 - > if k 1 - list-get token-lexeme else drop "" end
                    let n name in n d name __fm-find drop nil? and name __fm-int? not and end
                    f "value" __fm-get "int" string-equal? and nip
                end
                if d f __fm-parts end
            end
            d __fm-peek let s in
                # (a count is on the type's line)
                s "" string-equal? d __fm-tok token-line tok token-line != or " field pad align if else match check end = sum at within [" " " string-split s list-contains? or not if
                    f "count" d nil "the count of '" f "name" __fm-get "'" __fm-join __fm-expr __fm-put
                    f "count" __fm-get __fm-number nil? if d "" __fm-loose end
                    f "parts" __fm-get nil? not if "an array of numbers with parts: make a format of one" tok __fm-fail end
                    f "value" __fm-get let v in
                        f "value" v "sub" string-equal? if "subs" elif v "rec" string-equal? if "recs" else "ints" end __fm-put
                    end
                end
            end
        end
    end
end
compile-only

#__fm-same? [*, a | b] -> [* | flag]
# Two fields of one name, in clauses of which only one is there, can share it.
word __fm-same?
    let a b in
        1 "value size load kind" " " string-split let ok ks in
            ks list-length for i in
                a ks i list-get __fm-get b ks i list-get __fm-get let x y in
                    x nil? y nil? or if x nil? y nil? and else x repr y repr string-equal? end not if 0 ok! end
                end
            end
            ok a "branch" __fm-get b "branch" __fm-get string-equal? not and
        end
    end
end
compile-only

#__fm-text-size [* | lexeme] -> [* | n]
# How many bytes a string literal has.
word __fm-text-size
    8 halloc let c cells_ in
        cells_ c !
        cells_ @ 1 + c string-utf8-length 2 - str_unescape drop
        let a n in a n str_free cells_ hfree n end
    end
end
compile-only

#__fm-check-text [*, f, lexeme | token] -> [*]
# A text that is always there fits: `bytes` all of it, a `text` at most.
word __fm-check-text
    let f c at in
        f "count" __fm-get __fm-number c __fm-text-size let n m in
            n nil? if ret end
            f "value" __fm-get "bytes" string-equal? if m n == else m n <= end not if
                nil "'" f "name" __fm-get "' has " n int>string " bytes, and the text " m int>string __fm-join at __fm-fail
            end
        end
    end
end
compile-only

#__fm-hex [*, d | f] -> [*]
# Bytes that are always the same, written as one number in hex: a word that
# gives them.
word __fm-hex
    let d f in
        f "const" __fm-get f "count" __fm-get dup nil? if drop 0 else __fm-number dup nil? if drop 0 end end let c n in
            c "0x" string-starts-with? c string-length n 2 * 2 + == and not if
                nil "'" f "name" __fm-get "' is " n int>string " bytes: write a text, or 0x and " n 2 * int>string " digits, the first byte first" __fm-join f "tok" __fm-get __fm-fail
            end
            nil d "name" __fm-get "." f "name" __fm-get ".__always" __fm-join "" let w t in
                0 while dup n < do
                    let i in
                        "" 8 for k in i 7 k - + let j in j n < if c j 2 * 2 + dup 2 + string-slice else "00" end string-append end end
                        let x in nil t i if nil w ".buf " i __fm-n "+" __fm-join else w ".buf" string-append end " 0x" x " ! " __fm-join t! end
                        i 8 +
                    end
                end
                drop
                d "out" __fm-get nil "sized_global " w ".buf " n 7 + -8 band __fm-n "\nword " w " " t w ".buf " n __fm-n "end\n" __fm-join list-append drop
                w "[*] -> [*, addr:ptr | len:int]" ct-definition-set-kinds drop
                f "const" w __fm-put
            end
        end
    end
end
compile-only

#__fm-check-int [*, f, text | at] -> [*]
# The number an integer always is must fit in it.
word __fm-check-int
    let f c at in
        c try-string>int let x ok in
            f "size" __fm-get 8 * let bits in
                ok not bits 64 >= or if ret end
                f "what" __fm-get "FF_SIGNED" string-equal? let signed in
                    x signed if 0 1 bits 1 - shl - else 0 end <
                    x 1 bits signed if 1 - end shl >= or if
                        nil c " does not fit in the " bits __fm-n "bits of '" f "name" __fm-get "'" __fm-join at __fm-fail
                    end
                end
            end
        end
    end
end
compile-only

#__fm-field [*, d | branch] -> [* | item]
# After `field`.
word __fm-field
    let d branch in
        d __fm-next let t in
            map-new "is" "field" map-set "name" t token-lexeme map-set "tok" t map-set "branch" branch map-set let f in
                t token-lexeme identifier? not if nil "a field needs a name, not '" t token-lexeme "'" __fm-join t __fm-fail end
                d f __fm-type
                begin
                    d __fm-peek d __fm-tok let s at in
                        s "=" string-equal? if
                            d __fm-next drop f "const" d __fm-next token-lexeme __fm-put
                            f "value" __fm-get f "const" __fm-get let v c in
                                v "bytes text" __fm-is? if
                                    c "\"" string-starts-with? if f c at __fm-check-text else d f __fm-hex end
                                elif v "int" string-equal? not c "\"" string-starts-with? or if "an integer is always a number, `bytes` and `text` always a text or a number in hex" at __fm-fail
                                else f c at __fm-check-int end
                            end
                        elif s "sum" string-equal? if
                            d __fm-next drop d __fm-next let w in
                                f "value" __fm-get "int" string-equal? not if "a sum is an integer" at __fm-fail end
                                w token-lexeme ct-definition-exists? not if nil "the sum's word '" w token-lexeme "' is not defined before this" __fm-join w __fm-fail end
                                map-new "word" w token-lexeme map-set "from" d __fm-next map-set let m in
                                    m "to" m "from" __fm-get __fm-put
                                    d __fm-peek ".." string-equal? if
                                        d __fm-next drop
                                        m "to" d "by" __fm-get d __fm-peek map-has? if d __fm-next else nil end __fm-put
                                    end
                                    f "sum" m __fm-put
                                    m "field" f __fm-put
                                    d "sums" __fm-get m list-append drop
                                end
                            end
                        elif s "at" string-equal? if
                            d __fm-next drop f "at" d "a field's place" __fm-expr __fm-put d "" __fm-loose
                            branch "" string-equal? not if "`at` stands outside of if and match: give the field a count of 0 when it is not there" at __fm-fail end
                        elif s "within" string-equal? if
                            d __fm-next drop f "within" d "the bytes a field is within" __fm-expr __fm-put d "" __fm-loose
                        else break end
                    end
                again
                f "within" __fm-get __fm-asks?
                f "at" __fm-get __fm-asks? f "value" __fm-get "bytes text sub subs ints rec" __fm-is? not and or if
                    "`here` and `left` are for the length of bytes, texts and arrays, and for `at` of a single one" t __fm-fail
                end
                d "by" __fm-get let by in
                    by f "name" __fm-get map-has? if
                        by f "name" __fm-get __fm-get let g in
                            g f __fm-same? not if nil "the field '" f "name" __fm-get "' is there already" __fm-join t __fm-fail end
                            f "slot" g "slot" __fm-get __fm-put
                            f "twin?" 1 __fm-put
                        end
                    else
                        f "slot" d "slots" __fm-get __fm-put
                        d "slots" f "slot" __fm-get "int float sub rec" " " string-split f "value" __fm-get list-contains? if 8 else 16 end + __fm-put
                        d "names" __fm-get f "name" __fm-get list-append drop
                        by f "name" __fm-get f __fm-put
                    end
                end
                f
            end
        end
    end
end
compile-only

#__fm-items [*, d, branch | top?] -> [* | items]
# The lines up to an end, an else or a clause's [ (left to be read).
word __fm-items
    let d branch top in
        list-new let l in
            begin
                d __fm-peek d __fm-tok let s t in
                    s "" string-equal? if top not if "this has no end" t __fm-fail end break end
                    s "end" string-equal? s "else" string-equal? or s "[" string-equal? or if
                        top if nil "'" s "' without an if or match" __fm-join t __fm-fail end
                        break
                    end
                    d __fm-next drop
                    d "steps" d "steps" __fm-get 1 + __fm-put
                    d "steps" __fm-get let k in
                        s let _mv in
                            _mv "field" __fm-is? if d branch __fm-field
                            elif _mv "pad" __fm-is? if map-new "is" "pad" map-set "count" d "a pad's length" __fm-given map-set
                                dup "count" __fm-get __fm-number nil? if d "" __fm-loose end
                            elif _mv "align" __fm-is? if map-new "is" "align" map-set
                                "size" d "an alignment" __fm-expr __fm-number dup nil? if drop 0 end
                                dup 1 < over dup 1 - band 0 != or if "an alignment is 2, 4, 8, ..." t __fm-fail end map-set
                            elif _mv "check" __fm-is? if map-new "is" "check" map-set "test" d "a check" __fm-given map-set
                                "message" d __fm-next dup token-lexeme "\"" string-starts-with? not if "a check needs what to say: check ( size 4 >= ) \"message\"" swap __fm-fail end token-lexeme map-set
                            elif _mv "if" __fm-is? if d "" __fm-loose
                                map-new "is" "if" map-set "test" d "an if" __fm-given map-set
                                nil branch "." k int>string __fm-join let b in
                                    "yes" d b "y" string-append 0 __fm-items map-set
                                    d __fm-peek "else" string-equal? if d __fm-next drop "no" d b "n" string-append 0 __fm-items map-set end
                                end
                                d "end" __fm-want
                            elif _mv "match" __fm-is? if d "" __fm-loose
                                map-new "is" "match" map-set "test" d "what a match looks at" __fm-given map-set
                                list-new let cs in
                                    d __fm-peek "[" string-equal? not if "a match needs clauses: [1] => field ..." d __fm-tok __fm-fail end
                                    while d __fm-peek "[" string-equal? do
                                        d __fm-next drop list-new let vs in
                                            while d __fm-peek "]" string-equal? not do
                                                d __fm-peek "" string-equal? if "a clause has no ]" t __fm-fail end
                                                vs d __fm-next token-lexeme list-append drop
                                            end
                                            d __fm-next drop d "=>" __fm-want
                                            cs map-new "values" vs map-set
                                            "items" d nil branch "." k int>string "c" cs list-length int>string __fm-join 0 __fm-items map-set
                                            list-append drop
                                        end
                                    end
                                    "clauses" cs map-set
                                end
                                d "end" __fm-want
                            else nil "'" s "' starts no line of a format: field, pad, align, if, match or check"
                                s "word const global struct enum bits kind import format macro test" __fm-is? if " (is an `end` missing before it?)" else "" end __fm-join t __fm-fail map-new
                        end end
                        "step" k map-set
                        dup "tok" map-has? not if "tok" t map-set end
                        l swap list-append drop
                    end
                end
            again
            l
        end
    end
end
compile-only

# ---------------------------------------------------------------------------
#  Their code
# ---------------------------------------------------------------------------
# In it _fr is the value (a record, or a fixed one's bytes), _fp where it is
# read, _fe the end, _fo the first record, _fb the strbuf it is written to.

#__fm-pair? [* | f] -> [* | flag]
# The value is two cells.
word __fm-pair? "int float sub rec" " " string-split swap "value" __fm-get list-contains? not end
compile-only

#__fm-place [*, d | f] -> [* | text]
# The address of the field's bytes, or of its cells in the record.
word __fm-place
    let d f in
        d "fixed?" __fm-get if f "off" __fm-get else f "slot" __fm-get end let n in
            n if nil "_fr " n int>string " +" __fm-join else "_fr" end
        end
    end
end
compile-only

#__fm-count [* | f] -> [* | n]
# How many elements or bytes a field of a fixed format has (1: a number).
word __fm-count "count" __fm-get dup nil? if drop 1 else __fm-number end end
compile-only

#__fm-bytes [* | f] -> [* | n]
# And its bytes.
word __fm-bytes dup __fm-count swap "size" __fm-get * end
compile-only

#__fm-val [*, d | f] -> [* | text]
# The field's value, one cell or two.
word __fm-val
    let d f in
        d f __fm-place let at in
            d "fixed?" __fm-get if
                f "value" __fm-get let _mv in
                    _mv "int float" __fm-is? if nil at " " f "load" __fm-get __fm-join
                    elif _mv "sub" __fm-is? if at
                    elif _mv "text" __fm-is? if nil at " " f __fm-count int>string " _format_text" __fm-join
                    else nil at " " f __fm-count int>string __fm-join
                end end
            else nil at f __fm-pair? if " _format_pair@" else " @" end __fm-join end
        end
    end
end
compile-only

#__fm-code [*, d | expr] -> [* | text]
# An N or E as code.
word __fm-code
    let d l in
        "" l list-length for i in
            l i list-get token-lexeme let s in
                d s __fm-find let f p in
                    f nil? if s "here" string-equal? if "_fp" elif s "left" string-equal? if "_fe _fp -" else s end
                    elif p nil? if d f __fm-val
                    else nil d f __fm-val " " p "shift" __fm-get int>string " shr " p "mask" __fm-get int>string " band" __fm-join end
                end
                " " string-append string-append
            end
        end
    end
end
compile-only

#__fm-size-bits [*, d | expr] -> [* | bits]
# More bits than any number on the way to the N has (an upper bound: those of
# all that is in it), when it is made of numbers and fields; else 64.
word __fm-size-bits
    let d l in
        0 l list-length for i in
            l i list-get token-lexeme let s in
                d s __fm-find let f p in
                    f nil? not if
                        p nil? if f "value" __fm-get "int" string-equal? if f "size" __fm-get 8 * else 64 end else p "width" __fm-get end 1 +
                    elif s __fm-int? if
                        # (as the number of a shl it is that many bits)
                        s try-string>int drop
                        l i 1 + dup l list-length < if list-get token-lexeme "shl" string-equal? else 2drop 0 end if
                            dup 0 < over 63 > or if drop 64 end
                        elif dup 0 < if drop 64
                        else 1 swap while dup do 1 shr swap 1 + swap end drop end
                        # (nothing is divided by it when it is 0)
                        l i 1 + dup l list-length < if list-get token-lexeme "/ %" __fm-is? else 2drop 0 end if s try-string>int drop 0 == if drop 64 end end
                    elif s "+ - *" __fm-is? if 1
                    elif s "shl" string-equal? i 0 > and if l i 1 - list-get token-lexeme __fm-int? if 0 else 64 end
                    elif s "/ %" __fm-is? i 0 > and if l i 1 - list-get token-lexeme __fm-int? if 0 else 64 end
                    elif s "shr band" __fm-is? if 0
                    else 64 end
                end
            end
            + 64 min
        end
    end
end
compile-only

#__fm-size-code [*, d | expr] -> [* | text]
# An N as code, for one that reads: a number that is over 64 bits on the way,
# or divided by 0, makes it _FORMAT_OVER, which no input has room for.
word __fm-size-code
    let d l in
        d l __fm-code let plain in
            # (nothing in it can be)
            l list-length 1 == if plain ret end
            d l __fm-size-bits 63 < if plain ret end
            "0 let _fz in " let t in
                l list-length for i in
                    l i list-get let k in
                        d k token-lexeme __fm-find drop nil? k token-lexeme "+ - * shl / %" __fm-is? and if
                            nil t "_format_" "add sub mul shl div mod" " " string-split "+ - * shl / %" " " string-split k token-lexeme list-find drop list-get "? _fz bor _fz! " __fm-join t!
                        else t d list-new k list-append __fm-code string-append t! end
                    end
                end
                t "_fz if drop _FORMAT_OVER end end " string-append
            end
        end
    end
end
compile-only

#__fm-quoted [* | f] -> [* | text]
# Its name as a literal.
word __fm-quoted "name" __fm-get "\"" swap string-append "\"" string-append end
compile-only

#__fm-n [* | n] -> [* | text]
word __fm-n int>string " " string-append end
compile-only

#__fm-mark [*, d, f, which | code] -> [* | text]
# Where the sums' ranges begin ("from") and end ("to"), kept in _fsN: code
# gives the place.
word __fm-mark
    let d f which code in
        d "sums" __fm-get "" let ms t in
            ms list-length for i in
                ms i list-get let m in
                    m which __fm-get dup nil? if drop "" else token-lexeme end f "name" __fm-get string-equal? if
                        nil t code " _fs" i int>string which 0 1 string-slice "! " __fm-join t!
                    end
                    which "from" string-equal? if m "field" __fm-get "step" __fm-get f "step" __fm-get == if nil t code " _fs" i int>string "o! " __fm-join t! end end
                end
            end
            t
        end
    end
end
compile-only

#__fm-marks [* | d] -> [* | text]
# Code that opens a let with those places, all 0.
word __fm-marks
    "sums" __fm-get list-length "" "" let n zeros names in
        n for i in
            zeros "0 0 0 " string-append zeros!
            i int>string let s in nil names "_fs" s "f _fs" s "t _fs" s "o " __fm-join names! end
        end
        n if nil zeros "let " names "in\n" __fm-join else "" end
    end
end
compile-only

#__fm-marks-end [* | d] -> [* | text]
word __fm-marks-end "sums" __fm-get list-length if "end " else "" end end
compile-only

#__fm-bad [*, d, item, why, at, want, have, msg | name] -> [* | text]
# Code that says what is wrong at `at` and returns.
word __fm-bad
    let d f why at want have msg name in
        d "fixed?" __fm-get let fixed in
            nil fixed if "" else nil "_fr " f "step" __fm-get __fm-n __fm-join end
            why " " at " " want " " have " " msg " " name fixed if " _format_fail" else " _format_bad" end " ret " __fm-join
        end
    end
end
compile-only

#__fm-here [*, d | f] -> [* | text]
# Where the field's bytes are as it is read.
word __fm-here let d f in d "fixed?" __fm-get if d f __fm-place else "_fp" end end end
compile-only

#__fm-const-test [*, d | f] -> [* | text]
# Code that fails when a field is not what it always is.
word __fm-const-test
    let d f in
        f "const" __fm-get d f __fm-val d f __fm-here let c val at in
            c nil? if "" ret end
            f __fm-pair? if
                nil val " " c " streq not if " d f "FE_TEXT" at "0" "0" "\"\"" f __fm-quoted __fm-bad "end\n" __fm-join ret
            end
            nil val " " c " != if " d f "FE_VALUE" at c val "\"\"" f __fm-quoted __fm-bad "end\n" __fm-join
        end
    end
end
compile-only

#__fm-check-test [*, d | item] -> [* | text]
word __fm-check-test
    let d it in
        nil d it "test" __fm-get __fm-code "not if "
        d it "FE_CHECK" d "fixed?" __fm-get if nil "_fr " d it __fm-check-at __fm-n "+" __fm-join else "_fp" end "0" "0" it "message" __fm-get "\"\"" __fm-bad
        "end\n" __fm-join
    end
end
compile-only

#__fm-check-at [*, d | item] -> [* | off]
# Where a check of a fixed format stands: the end of the field before it.
word __fm-check-at nip "off" __fm-get end
compile-only

#__fm-sum-code [*, d, i, m | base] -> [* | text]
# Code for the i-th sum's value over its range; base "" with the places as
# they are, else what they are counted from.
word __fm-sum-code
    let d i m base in
        m "field" __fm-get let f in
            nil d i m base __fm-sum-range " " f "size" __fm-get __fm-n m "word" __fm-get
            "&" swap string-append " _format_sum"
            f "size" __fm-get 8 < if nil " " 1 f "size" __fm-get 8 * shl 1 - __fm-n "band" __fm-join else "" end __fm-join
        end
    end
end
compile-only

#__fm-sum-range [*, d, i, m | base] -> [* | text]
# Code for the range's address and length, and the sum's own place.
word __fm-sum-range
    let d i m base in
        i int>string m "from" __fm-get token-lexeme "self" string-equal? let s self in
            d "fixed?" __fm-get if
                self if 0 d "size" __fm-get else
                    d m "from" __fm-get token-lexeme __fm-find drop "off" __fm-get
                    m "to" __fm-get nil? if m "field" __fm-get "off" __fm-get
                    else d m "to" __fm-get token-lexeme __fm-find drop dup "off" __fm-get swap __fm-bytes + end
                end
                let a b in nil "_fr " a __fm-n "+ " b a - __fm-n "_fr " m "field" __fm-get "off" __fm-get __fm-n "+" __fm-join end
            else
                nil self if nil base "_fs_a " base "" string-equal? if "" else "+ " end "_fs_n" __fm-join
                else nil base "" string-equal? if "0 " else base end "_fs" s "f _fs" s m "to" __fm-get nil? if "o" else "t" end " _format_range" __fm-join end
                " " base "_fs" s "o" base "" string-equal? if "" else " +" end __fm-join
            end
        end
    end
end
compile-only

#__fm-sum-tests [* | d] -> [* | text]
# Code that fails when a sum is not the data's.
word __fm-sum-tests
    let d in
        d "sums" __fm-get "" let ms t in
            ms list-length for i in
                ms i list-get let m in
                    m "field" __fm-get let f in
                        nil t
                        # (one that is there: in an `if` it may not be)
                        d "fixed?" __fm-get if "" else nil "_fs" i int>string "o if " __fm-join end
                        d i m "" __fm-sum-code " let _fx in _fx " d f __fm-val " != if "
                        d f "FE_SUM" d "fixed?" __fm-get if d f __fm-place else nil "_fs" i int>string "o" __fm-join end "_fx" d f __fm-val "\"\"" f __fm-quoted __fm-bad
                        "end end" d "fixed?" __fm-get if "\n" else " end\n" end __fm-join t!
                    end
                end
            end
            t
        end
    end
end
compile-only

#__fm-count-test [*, d, f | size] -> [* | text]
# Code [* | n] -> [* | n] that fails when so many elements (of the field's
# size) or bytes are not there.
word __fm-count-test
    let d f size in
        size 1 == if
            nil "dup 0 < over _fe _fp - > or if _fr swap " f "step" __fm-get __fm-n "swap _fp _fe " f __fm-quoted " _format_short ret end "
        else
            nil "dup " size __fm-n "_fe _fp - _format_count? if _fr swap " f "step" __fm-get __fm-n "swap _fp _fe " f __fm-quoted " _format_crowd ret end "
        end
        __fm-join
    end
end
compile-only

#__fm-room-test [*, d, f | size] -> [* | text]
# Code that fails when so many bytes are not there.
word __fm-room-test
    let d f size in
        nil "_fe _fp - " size __fm-n "< if _fr " f "step" __fm-get __fm-n size __fm-n "_fp _fe " f __fm-quoted " _format_short ret end " __fm-join
    end
end
compile-only

#__fm-size-of [* | f] -> [* | text]
# The size of an element (the format's word for it).
word __fm-size-of "size" __fm-get int>string end
compile-only

#__fm-in [*, f | i] -> [* | text]
# Code for an error found inside the field's format.
word __fm-in let f i in nil "_fr " f "step" __fm-get __fm-n i " " f __fm-quoted " _format_in ret " __fm-join end end
compile-only

#__fm-tested? [* | f] -> [* | flag]
# The fixed format of the field has something to check.
word __fm-tested? "sub" __fm-get "tested?" __fm-get end
compile-only

#__fm-read-value [*, d | f] -> [* | text]
# Code that reads the field at _fp and goes past it.
word __fm-read-value
    let d f in
        f "size" __fm-get d f __fm-place f "kind" __fm-get let size at kind in
            f "count" __fm-get dup nil? if drop "" else dup __fm-rest? if
                drop size 1 == if "_fe _fp - " else nil "_fe _fp - " size 1 max __fm-n "/ " __fm-join end
            else d swap __fm-size-code end end let n in
                f "value" __fm-get let _mv in
                    _mv "int float" __fm-is? if
                        nil d f size __fm-room-test at " _fp " f "load" __fm-get " !\n" d f __fm-const-test "_fp " size __fm-n "+ _fp!\n" __fm-join
                    elif _mv "bytes" __fm-is? if
                        nil n d f 1 __fm-count-test "let _fn in _fp _fn " at " _format_pair! " d f __fm-const-test "_fp _fn + _fp! end\n" __fm-join
                    elif _mv "text" __fm-is? if
                        nil n d f 1 __fm-count-test "let _fn in _fp _fn _format_text " at " _format_pair! " d f __fm-const-test "_fp _fn + _fp! end\n" __fm-join
                    elif _mv "cstr" __fm-is? if
                        nil "_fp _fe _fp - 0 index_of_byte let _fn in _fn 0 < if _fr " f "step" __fm-get 1 - __fm-n       # (not even its beginning is one: it is not read)
                        "FE_CSTR _fp 0 0 \"\" " f __fm-quoted " _format_bad ret end _fp _fn " at " _format_pair! _fp _fn + 1 + _fp! end\n" __fm-join
                    elif _mv "str" __fm-is? if
                        nil d f size __fm-room-test "_fp " f "load" __fm-get " _fp " size __fm-n "+ _fp! " d f 1 __fm-count-test
                        "let _fn in _fp _fn " at " _format_pair! _fp _fn + _fp! end\n" __fm-join
                    elif _mv "ints" __fm-is? if
                        nil n d f size __fm-count-test "let _fn in _fp _fn " at " _format_pair! _fp _fn " size __fm-n "* + _fp! end\n" __fm-join
                    elif _mv "sub" __fm-is? if
                        nil d f size __fm-room-test at " _fp !\n"
                        f __fm-tested? if nil "_fp " kind ".__test not if " f "-1" __fm-in "end " __fm-join else "" end
                        "_fp " size __fm-n "+ _fp!\n" __fm-join
                    elif _mv "subs" __fm-is? if
                        nil n d f size __fm-count-test "let _fn in _fp _fn " at " _format_pair!\n"
                        f __fm-tested? if nil "_fn for _fi in _fp _fi " size __fm-n "* + " kind ".__test not if " f "_fi" __fm-in "end end " __fm-join else "" end
                        "_fp _fn " size __fm-n "* + _fp! end\n" __fm-join
                    elif _mv "rec" __fm-is? if
                        nil "_fo " kind ".__cells _format_rec let _fs in " at " _fs ! _fo _fs _fe _fp " kind ".__read dup 0 == if drop "
                        f "-1" __fm-in "end _fp! end\n" __fm-join
                    else
                        f "count" __fm-get __fm-rest? if "-1 " else nil n d f size 1 max __fm-count-test __fm-join end n!
                        nil n "let _fn in _fo _fe _fp _fn " kind ".__cells &" kind ".__read " at " _format_recs let _fq _fi in _fq 0 == if "
                        f "_fi" __fm-in "end _fq _fp! end end\n" __fm-join
                end end
            end
        end
    end
end
compile-only

#__fm-read-field [*, d | f] -> [* | text]
word __fm-read-field
    let d f in
        nil d f "from" "_fp" __fm-mark d f __fm-read-value d f "to" "_fp" __fm-mark __fm-join let t in
            f "within" __fm-get dup nil? if drop else
                nil swap d swap __fm-size-code d f 1 __fm-count-test "_fp + _fe let _fw _fl in _fw _fe!\n" t "_fl _fe! _fw _fp! end\n" __fm-join t!
            end
            f "at" __fm-get dup nil? if drop else
                nil swap d swap __fm-size-code "_fp let _fa _fq in _fa 0 < _fa _fe _fr @ - > or if _fr " f "step" __fm-get __fm-n "_fa _fe _fr @ - " f __fm-quoted
                " _format_outside ret end _fr @ _fa + _fp!\n" t "_fq _fp! end\n" __fm-join t!
            end
            t
        end
    end
end
compile-only

#__fm-branches [*, d, it | gen] -> [* | text]
# The code of an if or a match around that of the items in it (gen
# [*, d | items] -> [* | text]).
word __fm-branches
    let d it gen in
        it "is" __fm-get "if" string-equal? if
            nil d it "test" __fm-get __fm-code "if\n" d it "yes" __fm-get gen call
            it "no" map-has? if nil "else\n" d it "no" __fm-get gen call __fm-join else "" end "end\n" __fm-join ret
        end
        it "clauses" __fm-get 0 "" list-new let cs some t seen in
            cs list-length for i in
                cs i list-get let c in
                    c "values" __fm-get let vs in
                        vs list-length 1 == if vs 0 list-get "_" string-equal? else vs list-length 0 == end if
                            nil t some if "else " else "1 if " end __fm-join t!
                            i cs list-length 1 - != if "[_] is the last clause of a match" it "tok" __fm-get __fm-fail end
                        else
                            nil t some if "elif " else "" end __fm-join t!
                            vs list-length for k in
                                vs k list-get let v in
                                    seen v list-contains? if nil "the match has " v " already" __fm-join it "tok" __fm-get __fm-fail end
                                    seen v list-append drop
                                    nil t "_fm " v v "\"" string-starts-with? if " streq " else " == " end k if "or " else "" end __fm-join t!
                                end
                            end
                            t "if " string-append t!
                        end
                        nil t "\n" d c "items" __fm-get gen call __fm-join t!
                        1 some!
                    end
                end
            end
            nil d it "test" __fm-get __fm-code "let _fm" d it __fm-text-match? if ":str" else "" end " in " t "end end\n" __fm-join
        end
    end
end
compile-only

#__fm-text-match? [*, d | it] -> [* | flag]
# What a match looks at is a text or bytes.
word __fm-text-match?
    "test" __fm-get let d l in
        l list-length 1 == not if 0 ret end
        d l 0 list-get token-lexeme __fm-find let f p in
            f nil? p nil? not or if 0 ret end
            "bytes text cstr str" " " string-split f "value" __fm-get list-contains?
        end
    end
end
compile-only

#__fm-read-items [*, d | items] -> [* | text]
word __fm-read-items
    let d l in
        "" l list-length for i in
            l i list-get let it in
                it "is" __fm-get let _mv in
                    _mv "field" __fm-is? if d it __fm-read-field
                    elif _mv "pad" __fm-is? if it "name" "a pad" map-set "tested" 0 map-set drop
                        nil d it "count" __fm-get __fm-size-code d it 1 __fm-count-test "_fp + _fp!\n" __fm-join
                    elif _mv "align" __fm-is? if it "name" "an align" map-set "count" nil map-set drop
                        nil "_fr @ _fp - " it "size" __fm-get 1 - __fm-n "band " d it 1 __fm-count-test "_fp + _fp!\n" __fm-join
                    elif _mv "check" __fm-is? if d it __fm-check-test
                    else d it &__fm-read-items __fm-branches
                end end
                string-append
            end
        end
    end
end
compile-only

# The lengths (T.__fix), the size (T.__len) and the bytes (T.__put) of a
# record that is written.

#__fm-asks? [* | expr] -> [* | flag]
# The N looks at the input.
word __fm-asks?
    let l in
        l nil? if 0 ret end
        l list-length for i in l i list-get token-lexeme "here left" __fm-is? if 1 ret end end
        0
    end
end
compile-only

#__fm-own-length? [* | expr] -> [* | flag]
# The length is the value's own when it is written: no N says it.
word __fm-own-length? dup __fm-rest? swap __fm-asks? or end
compile-only

#__fm-inverse [*, d, l | n] -> [*, text | root]
# The code [* | n] -> [* | x] for the x that makes the N or E l n, and the
# field (name) x is; nil nil when that cannot be told: l is a name and then
# numbers added, taken off or multiplied.
word __fm-inverse
    drop let d l in
        l list-length 0 == if nil nil ret end
        l 0 list-get token-lexeme let root in
            d root __fm-find drop dup nil? if drop nil nil ret end
            "value" __fm-get "int" string-equal? not l list-length 2 % 0 == or if nil nil ret end
            "" 1 let t i in
                while i l list-length < do
                    l i list-get token-lexeme l i 1 + list-get token-lexeme let k op in
                        k __fm-int? not if nil nil ret end
                        "- + / shr" " " string-split "+ - * shl" " " string-split op list-find if list-get else 2drop "" end let back in
                            back "" string-equal? if nil nil ret end
                            nil k " " back " " t __fm-join t!
                        end
                    end
                    i 2 + i!
                end
                t root
            end
        end
    end
end
compile-only

#__fm-set-root [*, d | root] -> [* | text]
# Code [* | x] -> [*] that makes a number (or a part) x, cut to its size.
word __fm-set-root
    let d root in
        d root __fm-find let f p in
            d f __fm-place let at in
                p nil? if
                    f "size" __fm-get let size in
                        nil size 8 < if nil 1 size 8 * shl 1 - __fm-n "band " __fm-join else "" end at " swap ! " __fm-join
                    end
                else
                    p "mask" __fm-get p "shift" __fm-get let mask shift in
                        nil mask __fm-n "band " shift __fm-n "shl " d f __fm-val " " mask shift shl -1 bxor __fm-n "band bor " at " swap ! " __fm-join
                    end
                end
            end
        end
    end
end
compile-only

#__fm-fit [*, d, f, l | n] -> [* | text]
# Code that makes the N or E l give n (a text of code), and fails when it
# does not then. The first field with a length sets it; the others have to agree.
word __fm-fit
    let d f l n in
        d l "" __fm-inverse let back root in
            root nil? if "" else
                d "done" __fm-get let done in
                    done root list-contains? if "" else
                        done root list-append drop
                        nil n " " back d root __fm-set-root __fm-join
                    end
                end
            end
            nil swap d l __fm-code n " != if " n " " d l __fm-code
            l "" 0 let names k in
                list-length for i in names l i list-get token-lexeme string-append " " string-append names! end
                nil "\"" names string-strip "\" " __fm-join
            end
            f __fm-quoted " _format_unequal ret end\n" __fm-join
        end
    end
end
compile-only

#__fm-fix-field [*, d | f] -> [* | text]
word __fm-fix-field
    let d f in
        f "value" __fm-get f "count" __fm-get d f __fm-place f "kind" __fm-get let v n at kind in
            nil at " 8 + @" __fm-join let have in
                ""
                f "const" __fm-get nil? if
                    v "text" string-equal? if d n "" __fm-inverse nip nil? else 0 end if
                        n __fm-own-length? if else nil swap have " " d n __fm-code "> if " have " " d n __fm-code "\"the format\" " f __fm-quoted " _format_unequal ret end\n" __fm-join end
                    elif n nil? n __fm-own-length? or not if
                        d f n have __fm-fit string-append
                    end
                end
                v let _mv in
                    _mv "cstr" __fm-is? if nil at " _format_pair@ 0 index_of_byte 0 >= if FE_NUL 0 0 0 \"\" " f __fm-quoted " _format_fail ret end\n" __fm-join string-append
                    elif _mv "str" __fm-is? if nil have " " 1 f "size" __fm-get 8 * shl 1 - __fm-n "> if " have " " 1 f "size" __fm-get 8 * shl 1 - __fm-n "\"" f "type" __fm-get "\" " f __fm-quoted
                        " _format_unequal ret end\n" __fm-join string-append
                    elif _mv "rec" __fm-is? if nil at " @ dup not if drop FE_UNSET 0 0 0 \"\" " f __fm-quoted " _format_fail ret end " kind ".__fix not if " f __fm-quoted " -1 _format_name 0 ret end\n" __fm-join string-append
                    elif _mv "recs" __fm-is? if nil at " _format_pair@ &" kind ".__fix _format_fixes let _fi in _fi 0 >= if " f __fm-quoted " _fi _format_name 0 ret end end\n" __fm-join string-append
                    else
                end end
                f "within" __fm-get dup nil? if drop else
                    let w in
                        # (a number of bytes that is more than enough stays)
                        d w "" __fm-inverse nip nil? if
                            nil swap d f __fm-len-value "let _fn in _fn " d w __fm-code "> if _fn " d w __fm-code "\"within\" " f __fm-quoted " _format_unequal ret end end\n" __fm-join
                        else nil swap d f __fm-len-value "let _fn in " d f w "_fn" __fm-fit "end\n" __fm-join end
                    end
                end
            end
        end
    end
end
compile-only

#__fm-len-value [*, d | f] -> [* | text]
# Code for how many bytes the field's value takes.
word __fm-len-value
    let d f in
        d f __fm-place f "size" __fm-get f "kind" __fm-get let at size kind in
            f "value" __fm-get let _mv in
                _mv "int float sub" __fm-is? if size __fm-n
                elif _mv "bytes" __fm-is? if f "count" __fm-get __fm-number nil? if nil at " 8 + @ " __fm-join else d f "count" __fm-get __fm-code end
                elif _mv "text" __fm-is? if f "count" __fm-get __fm-own-length? d f "count" __fm-get "" __fm-inverse nip nil? not or if nil at " 8 + @ " __fm-join else d f "count" __fm-get __fm-code end
                elif _mv "cstr" __fm-is? if nil at " 8 + @ 1 + " __fm-join
                elif _mv "str" __fm-is? if nil at " 8 + @ " size __fm-n "+ " __fm-join
                elif _mv "ints subs" __fm-is? if nil at " 8 + @ " size __fm-n "* " __fm-join
                elif _mv "rec" __fm-is? if nil at " @ dup if " kind ".__len end " __fm-join
                else nil at " _format_pair@ &" kind ".__len _format_lens " __fm-join
            end end
        end
    end
end
compile-only

#__fm-fix-items [*, d | items] -> [* | text]
word __fm-fix-items
    let d l in
        "" l list-length for i in
            l i list-get let it in
                it "is" __fm-get let _mv in
                    _mv "field" __fm-is? if d it __fm-fix-field
                    elif _mv "if match" __fm-is? if
                        # (what one clause sets another may set too)
                        d it &__fm-fix-branch __fm-branches
                    else ""
                end end
                string-append
            end
        end
    end
end
compile-only

#__fm-fix-branch [*, d | items] -> [* | text]
word __fm-fix-branch
    let d l in
        d "done" __fm-get let done in
            d "done" done list-clone __fm-put
            d l __fm-fix-items
            d "done" done __fm-put
        end
    end
end
compile-only

#__fm-len-items [*, d | items] -> [* | text]
# Code that adds the items' bytes to _fn (not those with a place of their own).
word __fm-len-items
    let d l in
        "" 0 let t fixed in
            l list-length for i in
                l i list-get let it in
                    it "is" __fm-get let _mv in
                        _mv "field" __fm-is? if
                            it "at" __fm-get nil? not if ""
                            elif it "within" __fm-get nil? not if nil d it "within" __fm-get __fm-code "_fn + _fn!\n" __fm-join
                            elif "int float sub" " " string-split it "value" __fm-get list-contains? if fixed it "size" __fm-get + fixed! ""
                            else nil d it __fm-len-value "_fn + _fn!\n" __fm-join end
                        elif _mv "pad" __fm-is? if nil d it "count" __fm-get __fm-code "_fn + _fn!\n" __fm-join
                        elif _mv "align" __fm-is? if nil fixed __fm-n "_fn + _fn! _fn " it "size" __fm-get 1 - __fm-n "+ " it "size" __fm-get neg __fm-n "band _fn!\n" __fm-join 0 fixed!
                        elif _mv "check" __fm-is? if ""
                        else d it &__fm-len-items __fm-branches
                    end end
                    t swap string-append t!
                end
            end
            fixed if nil t fixed __fm-n "_fn + _fn!\n" __fm-join else t end
        end
    end
end
compile-only

#__fm-put-value [*, d | f] -> [* | text]
# Code that appends the field's value to _fb.
word __fm-put-value
    let d f in
        d f __fm-place f "size" __fm-get f "kind" __fm-get f "const" __fm-get let at size kind c in
            f "value" __fm-get let _mv in
                _mv "int float" __fm-is? if
                    nil "_fb " size __fm-n "_format_room " c nil? not if c elif f "sum" __fm-get nil? not if "0" else d f __fm-val end " " f "store" __fm-get "\n" __fm-join
                elif _mv "bytes text" __fm-is? if
                    nil "_fb " c nil? if d f __fm-val else c end " "
                    f "count" __fm-get __fm-own-length? if "strbuf_append drop\n" else nil d f "count" __fm-get __fm-code "_format_put\n" __fm-join end __fm-join
                elif _mv "cstr" __fm-is? if nil "_fb " d f __fm-val " strbuf_append 0 strbuf_append_char drop\n" __fm-join
                elif _mv "str" __fm-is? if nil "_fb " size __fm-n "_format_room " at " 8 + @ " f "store" __fm-get " _fb " d f __fm-val " strbuf_append drop\n" __fm-join
                elif _mv "ints" __fm-is? if nil "_fb " d f __fm-val " " size __fm-n "* strbuf_append drop\n" __fm-join
                elif _mv "subs" __fm-is? if nil "_fb " d f __fm-val " " size __fm-n "* strbuf_append drop\n"
                    f "sub" __fm-get "sealed?" __fm-get if
                        nil at " 8 + @ let _fn in _fb strbuf_str + _fn " size __fm-n "* - _fn " size __fm-n "&" kind ".seal _format_seals end\n" __fm-join
                    else "" end __fm-join
                elif _mv "sub" __fm-is? if nil "_fb " size __fm-n "_format_room let _fq in " at " @ dup if _fq swap " size __fm-n "memcpy 2drop else drop _fq " kind ".__init end "
                    f "sub" __fm-get "sealed?" __fm-get if nil "_fq " kind ".seal " __fm-join else "" end "end\n" __fm-join
                elif _mv "rec" __fm-is? if nil "_fb " at " @ " kind ".__put\n" __fm-join
                else nil "_fb " at " _format_pair@ &" kind ".__put _format_puts\n" __fm-join
            end end
        end
    end
end
compile-only

#__fm-put-field [*, d | f] -> [* | text]
word __fm-put-field
    let d f in
        d f __fm-put-value let t in
            f "within" __fm-get dup nil? if drop else
                nil swap "_fb strbuf_len let _fw in\n" swap t swap
                "_fb _fw " swap d swap __fm-code "+ _fb strbuf_len - 0 max strbuf_append_zeros drop end\n" __fm-join t!
            end
            nil d f "from" "_fb strbuf_len 1 +" __fm-mark t d f "to" "_fb strbuf_len 1 +" __fm-mark __fm-join
        end
    end
end
compile-only

#__fm-put-items [*, d | items] -> [* | text]
word __fm-put-items
    let d l in
        "" l list-length for i in
            l i list-get let it in
                it "is" __fm-get let _mv in
                    _mv "field" __fm-is? if it "at" __fm-get nil? if d it __fm-put-field else "" end
                    elif _mv "pad" __fm-is? if nil "_fb " d it "count" __fm-get __fm-code "strbuf_append_zeros drop\n" __fm-join
                    elif _mv "align" __fm-is? if nil "_fb _fs _fb strbuf_len - " it "size" __fm-get 1 - __fm-n "band strbuf_append_zeros drop\n" __fm-join
                    elif _mv "check" __fm-is? if ""
                    else d it &__fm-put-items __fm-branches
                end end
                string-append
            end
        end
    end
end
compile-only

#__fm-placed [* | d] -> [* | fields]
# The fields with a place of their own.
word __fm-placed
    "items" __fm-get list-new let l out in
        l list-length for i in l i list-get let it in it "at" map-has? if out it list-append drop end end end
        out
    end
end
compile-only

#__fm-fix-places [* | d] -> [* | text]
# Code that places them after the rest, each at a multiple of 8, an array of
# none at 0.
word __fm-fix-places
    let d in
        d __fm-placed "" let fs t in
            fs list-length for i in
                fs i list-get let f in
                    nil t d f __fm-len-value "dup if _fn 7 + -8 band _fn! _fn else 0 end let _fl _fa in\n"
                    f "at" __fm-get __fm-asks? if "_fa drop " else d f f "at" __fm-get "_fa" __fm-fit end "_fl _fn + _fn! end\n" __fm-join t!
                end
            end
            fs list-length if nil "_fr " d "name" __fm-get ".__len let _fn in\n" t "end\n" __fm-join else "" end
        end
    end
end
compile-only

#__fm-put-places [* | d] -> [* | text]
word __fm-put-places
    let d in
        d __fm-placed "" let fs t in
            fs list-length for i in
                fs i list-get let f in
                    nil t d f __fm-len-value 
                        f "at" __fm-get __fm-asks? if "if _fb _fs _fb strbuf_len - 7 band"
                        else nil "if _fb _fs " d f "at" __fm-get __fm-code "+ _fb strbuf_len - 0 max" __fm-join end " strbuf_append_zeros drop\n" d f __fm-put-field "end\n" __fm-join t!
                end
            end
            t
        end
    end
end
compile-only

#__fm-put-sums [* | d] -> [* | text]
# Code that fills in the sums of what was written.
word __fm-put-sums
    let d in
        d "sums" __fm-get "" let ms t in
            ms list-length for i in
                ms i list-get i int>string let m s in
                    nil t "_fs" s "o if _fd _fs" s "o + " d i m "_fd " __fm-sum-code " " m "field" __fm-get "store" __fm-get " end\n" __fm-join t!
                end
            end
            ms list-length if nil "_fb strbuf_len _fs - _fs 1 + _fb strbuf_data 1 - let _fs_n _fs_a _fd in\n" t "end\n" __fm-join else "" end
        end
    end
end
compile-only

# T.__walk.

#__fm-walk-value [*, d | f] -> [* | text]
# Code that calls fn for the field at _fp.
word __fm-walk-value
    let d f in
        d f __fm-val f __fm-quoted f "size" __fm-get f "kind" __fm-get f __fm-kind-name d f __fm-len-value let val name size kind names len in
            # (a text parsed ends before the 0s after it)
            f "value" __fm-get "text" string-equal? if f "count" __fm-get __fm-own-length? not if d f "count" __fm-get __fm-code len! end end
            kind nil? if "" else nil "&" kind ".__walk \"" kind __fm-shown "\" " __fm-join end let walk in
                f "value" __fm-get let _mv in
                    _mv "int float" __fm-is? if
                        nil "_fv " f "what" __fm-get " _fp " size __fm-n val " as int 0 " names " " name " _format_ev " __fm-join
                        f "parts" __fm-get dup nil? if drop "drop\n" else
                            "if\n" let ps t in
                                ps list-length for i in
                                    ps i list-get let p in
                                        p "name" __fm-get "_" string-equal? not if
                                            nil t "_fv " val " " p "shift" __fm-get __fm-n "shr " p "mask" __fm-get __fm-n "band "
                                            p "shift" __fm-get __fm-n p "width" __fm-get __fm-n p __fm-kind-name " " p __fm-quoted " _format_ev_part\n" __fm-join t!
                                        end
                                    end
                                end
                                t "end\n" string-append
                            end
                        end
                        string-append
                    elif _mv "bytes text cstr str" __fm-is? if
                        nil "_fv " f "value" __fm-get "bytes" string-equal? if "FF_BYTES" else "FF_TEXT" end " _fp " len val " 0 " name " _format_ev drop\n" __fm-join
                    elif _mv "ints" __fm-is? if nil "_fv " val " " size __fm-n f "what" __fm-get " &" f "load" __fm-get " " names " " name " _format_ev_numbers\n" __fm-join
                    elif _mv "subs" __fm-is? if nil "_fv " val " " size __fm-n walk name " _format_ev_fixed\n" __fm-join
                    elif _mv "sub" __fm-is? if nil "_fv _fp " size __fm-n val " " walk name " _format_ev_format\n" __fm-join
                    elif _mv "rec" __fm-is? if nil val " let _fs in _fs if _fv _fs @ _fs 8 + @ _fs " walk name " _format_ev_format _fs @ _fs 8 + @ + _fp! end end\n" __fm-join
                    else nil "_fv _fp " val " " walk name " _format_ev_recs _fp " val " _format_recs_end _fp!\n" __fm-join
                end end
            end
            # (a fixed one's fields each have their place)
            d "fixed?" __fm-get f "value" __fm-get "rec" string-starts-with? or not if nil swap "_fp " len "+ _fp!\n" __fm-join end
        end
    end
end
compile-only

#__fm-walk-items [*, d | items] -> [* | text]
word __fm-walk-items
    let d l in
        "" d "fixed?" __fm-get let t fixed in
            l list-length for i in
                l i list-get let it in
                    it "is" __fm-get let _mv in
                        _mv "field" __fm-is? if
                            fixed if nil "_fr " it "off" __fm-get __fm-n "+ _fp! _fp " it __fm-bytes __fm-n it __fm-quoted " _fv _format_past? if ret end\n" d it __fm-walk-value __fm-join
                            else
                                d it __fm-walk-value let v in
                                    it "within" __fm-get dup nil? if drop else d swap __fm-code let w in nil "_fp " w "+ let _fw in\n" v "_fw _fp! end\n" __fm-join v! end end
                                    it "at" __fm-get dup nil? if drop else
                                        # (a place found in the input is where the value is)
                                        dup __fm-asks? if drop nil d it __fm-place it "value" __fm-get "rec" string-equal? if " @ dup if @ end " else " @ " end __fm-join
                                        else nil swap d swap __fm-code "_fr @ + " __fm-join end
                                        let w in nil "_fp " w "_fp! let _fw in\n" v "_fw _fp! end\n" __fm-join v! end
                                    end
                                    nil "_fr 16 + @ " it "step" __fm-get __fm-n "<= if ret end\n" v __fm-join
                                end
                            end
                        elif _mv "pad" __fm-is? if fixed if "" else nil "_fr 16 + @ " it "step" __fm-get __fm-n "<= if ret end\n_fp " d it "count" __fm-get __fm-code "+ _fp!\n" __fm-join end
                        elif _mv "align" __fm-is? if fixed if "" else nil "_fr 16 + @ " it "step" __fm-get __fm-n "<= if ret end\n_fr @ _fp - " it "size" __fm-get 1 - __fm-n "band _fp + _fp!\n" __fm-join end
                        elif _mv "check" __fm-is? if fixed if "" else nil "_fr 16 + @ " it "step" __fm-get __fm-n "<= if ret end\n" __fm-join end
                        else d it &__fm-walk-items __fm-branches
                    end end
                    t swap string-append t!
                end
            end
            t
        end
    end
end
compile-only

# The words of the fields.

#__fm-word [*, d, name, code, effect | doc] -> [*]
# A word of the format's, its name given from the format's on.
word __fm-word
    let d name code effect doc in
        d "name" __fm-get name string-append let w in
            w effect "$T" d "name" __fm-get string-replace ct-definition-set-kinds drop
            w doc "$T" d "name" __fm-get string-replace ct-definition-set-doc
            d "out" __fm-get nil name "." string-starts-with? name ".__" string-starts-with? not and code string-length 90 < and if "inline word " else "word " end
            w " " code " end\n" __fm-join list-append drop
        end
    end
end
compile-only

#__fm-named [*, name | kind] -> [* | text]
word __fm-named dup nil? if drop else ":" swap string-append string-append end end
compile-only

#__fm-as [* | kind] -> [* | text]
# ` as KIND`, for a value read.
word __fm-as dup nil? if drop "" else " as " swap string-append end end
compile-only

#__fm-comment [* | token] -> [* | text]
# The comment before a token without its #s, nil when there is none.
word __fm-comment
    token-comment dup nil? if ret end
    "\n" string-split list-new let l out in
        l list-length for i in
            l i list-get string-strip let t in
                out t "# " string-starts-with? if t 2 t string-length string-slice elif t "#" string-starts-with? if t 1 t string-length string-slice else t end list-append drop
            end
        end
        out "\n" string-join
    end
end
compile-only

#__fm-doc [* | f] -> [* | text]
# What the field's comment says, else what it is.
word __fm-doc
    let f in
        f "tok" __fm-get __fm-comment dup nil? if drop else ret end
        nil "The field " f "name" __fm-get "." __fm-join
    end
end
compile-only

#__fm-field-words [*, d | f] -> [*]
word __fm-field-words
    let d f in
        "." f "name" __fm-get string-append f __fm-doc d "fixed?" __fm-get f "value" __fm-get f "size" __fm-get f "kind" __fm-get let w doc fixed v size kind in
            fixed if f "off" __fm-get else f "slot" __fm-get end dup if " +" swap int>string swap string-append else drop "" end
            f "name" __fm-get v "int" string-equal? kind nil? and if "int" else kind end __fm-named
            v "float" string-equal? if "" else kind __fm-as end
            let plus val as in
                fixed if
                    d w ".offset" string-append f "off" __fm-get int>string "[*] -> [* | bytes:int]" "Where the field is in the format." __fm-word
                    d w ".addr" string-append plus "[* | v:$T] -> [* | at:ptr]" "The field's address." __fm-word
                end
                v let _mv in
                    _mv "int float" __fm-is? if
                        d w "@" string-append nil plus " " fixed if f "load" __fm-get else "@" end as __fm-join nil "[* | v:$T] -> [* | " val "]" __fm-join doc __fm-word
                        v "float" string-equal? if "format-float:" d "name" __fm-get string-append w string-append 1 ct-store-set end
                        d w "!" string-append nil "swap " plus " swap " fixed kind nil? not and v "int" string-equal? and if "as int " else "" end fixed if f "store" __fm-get else "!" end __fm-join nil "[*, v:$T | " val "] -> [*]" __fm-join doc __fm-word
                    elif _mv "sub rec" __fm-is? if
                        d w "@" string-append nil plus fixed if "" else " @" end " as " kind __fm-join nil "[* | v:$T] -> [* | " val "]" __fm-join doc __fm-word
                        fixed not if d w "!" string-append nil "swap " plus " swap !" __fm-join nil "[*, v:$T | " val "] -> [*]" __fm-join doc __fm-word end
                    else
                        "ints subs recs" " " string-split v list-contains? let array in
                            d w "@" string-append
                            nil plus fixed if nil " " f __fm-count __fm-n v "text" string-equal? if "_format_text" else "" end __fm-join else " _format_pair@" end __fm-join
                            array if "[* | v:$T] -> [*, addr:ptr | n:int]" else "[* | v:$T] -> [*, addr:ptr | len:int]" end doc __fm-word
                            array fixed and not if
                                d w "!" string-append
                                fixed if nil "rot " plus " " f __fm-count __fm-n "_format_set" __fm-join else nil "rot " plus " _format_pair!" __fm-join end
                                array if "[*, v:$T, addr:ptr | n:int] -> [*]" else "[*, v:$T, addr:ptr | len:int] -> [*]" end doc __fm-word
                                "format-pair:" d "name" __fm-get string-append w string-append "!" string-append 1 ct-store-set
                            end
                            array if
                                d w ".len" string-append fixed if nil "drop " f __fm-count int>string __fm-join else nil plus " 8 + @" __fm-join end "[* | v:$T] -> [* | n:int]" "How many elements." __fm-word
                                nil "swap " plus fixed if "" else " @" end " swap " __fm-join let at in
                                    v let _mv in
                                        _mv "ints" __fm-is? if
                                            d w "[]" string-append nil at size __fm-n "* +" __fm-join "[*, v:$T | i:int] -> [* | at:ptr]" "The address of element i." __fm-word
                                            d w "@[]" string-append nil at size __fm-n "* + " f "load" __fm-get __fm-join nil "[*, v:$T | i:int] -> [* | " "x" kind nil? if "int" else kind end __fm-named "]" __fm-join "Element i." __fm-word
                                        elif _mv "subs" __fm-is? if
                                            d w "[]" string-append nil at size __fm-n "* + as " kind __fm-join nil "[*, v:$T | i:int] -> [* | x:" kind "]" __fm-join "Element i." __fm-word
                                        else
                                            d w "[]" string-append nil at "8 * + @ as " kind __fm-join nil "[*, v:$T | i:int] -> [* | x:" kind "]" __fm-join "Element i." __fm-word
                                    end end
                                end
                            end
                        end
                end end
                f "parts" __fm-get dup nil? if drop else
                    let ps in
                        ps list-length for i in
                            ps i list-get let p in
                                p "name" __fm-get "_" string-equal? not if
                                    nil w "." p "name" __fm-get __fm-join p "shift" __fm-get p "mask" __fm-get p "name" __fm-get p "kind" __fm-get dup nil? if drop "int" end __fm-named let pw shift mask val in
                                        d "name" __fm-get w string-append let whole in
                                            p "tok" __fm-get __fm-comment dup nil? if drop nil "Bits of the field " f "name" __fm-get "." __fm-join end let doc in
                                                d pw "@" string-append nil whole "@ " kind nil? if "" else "as int " end shift __fm-n "shr " mask __fm-n "band" p "kind" __fm-get __fm-as __fm-join nil "[* | v:$T] -> [* | " val "]" __fm-join doc __fm-word
                                                d pw "!" string-append nil "over " whole "@ " kind nil? if "" else "as int " end mask shift shl -1 bxor __fm-n "band swap " p "kind" __fm-get nil? if "" else "as int " end mask __fm-n "band " shift __fm-n "shl bor " whole "!" __fm-join
                                                nil "[*, v:$T | " val "] -> [*]" __fm-join doc __fm-word
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

# The words of the whole.

#__fm-layout [*, d | items] -> [* | n]
# Each field's and check's place in a fixed format, and its size; of another
# one the bytes it has at least.
word __fm-layout
    let d l in
        0 let n in
            l list-length for i in
                l i list-get let it in
                    it "off" n __fm-put
                    it "is" __fm-get let _mv in
                        _mv "field" __fm-is? if
                            it "at" __fm-get it "within" __fm-get nil? swap nil? and if
                                it "count" __fm-get let c in
                                    c nil? if n it "size" __fm-get + n!
                                    elif c __fm-number nil? not if
                                        c __fm-number 0 < if nil "'" it "name" __fm-get "' has a length below 0" __fm-join it "tok" __fm-get __fm-fail end
                                        n it "size" __fm-get c __fm-number * + n!
                                    end
                                end
                            end
                        elif _mv "pad" __fm-is? if it "count" __fm-get __fm-number dup nil? if drop else n + n! end
                        elif _mv "align" __fm-is? if d "fixed?" __fm-get if n it "size" __fm-get 1 - + it "size" __fm-get neg band n! end
                        else
                    end end
                end
            end
            d l __fm-check-rest
            n
        end
    end
end
compile-only

#__fm-check-rest [*, d | items] -> [*]
# No field needs bytes after one that takes all that are left.
word __fm-check-rest
    let d l in
        nil let r in
            l list-length for i in
                l i list-get let it in
                    it "is" __fm-get "field" string-equal? it "at" __fm-get nil? and if
                        r nil? if
                            it "count" __fm-get __fm-rest? if it r! end
                        else
                            nil "nothing is left for '" it "name" __fm-get "': '" r "name" __fm-get "' takes the rest (`rest` is for the last field, or `( left 4 - )`)" __fm-join it "tok" __fm-get __fm-fail
                        end
                    end
                end
            end
        end
    end
end
compile-only

#__fm-fixed-each [*, d, items | gen] -> [* | text]
# The code gen [*, d | f] -> [* | text] gives for each line of a fixed format.
word __fm-fixed-each
    let d l gen in
        "" l list-length for i in d l i list-get gen call string-append end
    end
end
compile-only

#__fm-test-line [*, d | item] -> [* | text]
word __fm-test-line
    let d it in
        it "is" __fm-get "check" string-equal? if d it __fm-check-test ret end
        it "is" __fm-get "field" string-equal? not if "" ret end
        d it __fm-const-test
        it "sub" __fm-get nil? if ret end
        it __fm-tested? not if ret end
        d it __fm-place it "kind" __fm-get it __fm-quoted let at kind name in
            it "count" __fm-get nil? if nil at " " kind ".__test not if " name " -1 _format_name 0 ret end\n"
            else nil it __fm-count __fm-n "for _fi in " at " _fi " it "size" __fm-get __fm-n "* + " kind ".__test not if " name " _fi _format_name 0 ret end end\n" end
            __fm-join string-append
        end
    end
end
compile-only

#__fm-seal-line [*, d | item] -> [* | text]
word __fm-seal-line
    let d it in
        it "sub" __fm-get nil? if "" ret end
        it "sub" __fm-get "sealed?" __fm-get not if "" ret end
        nil d it __fm-place " " it __fm-count __fm-n it "size" __fm-get __fm-n "&" it "kind" __fm-get ".seal _format_seals\n" __fm-join
    end
end
compile-only

#__fm-init-line [*, d | item] -> [* | text]
# Code that gives a field of a new T what it always is.
word __fm-init-line
    let d it in
        it "is" __fm-get "field" string-equal? not if "" ret end
        d it __fm-place it "const" __fm-get d "fixed?" __fm-get let at c fixed in
            c nil? not if
                nil it __fm-pair? if c " " at fixed if nil " " it __fm-bytes __fm-n "_format_set\n" __fm-join else " _format_pair!\n" end
                else at " " c " " fixed if it "store" __fm-get else "!" end "\n" end
                __fm-join ret
            end
            it "sub" __fm-get nil? fixed not or if "" ret end
            nil at " " it __fm-count __fm-n it "size" __fm-get __fm-n "&" it "kind" __fm-get ".__init _format_seals\n" __fm-join
        end
    end
end
compile-only

#__fm-seal-sums [* | d] -> [* | text]
word __fm-seal-sums
    let d in
        d "sums" __fm-get "" let ms t in
            ms list-length for i in
                ms i list-get let m in
                    nil t d m "field" __fm-get __fm-place " " d i m "" __fm-sum-code " " m "field" __fm-get "store" __fm-get "\n" __fm-join t!
                end
            end
            t
        end
    end
end
compile-only

#__fm-common [* | d] -> [*]
word __fm-common
    let d in
        d ".show" nil "&" d "name" __fm-get ".__walk \"" d "name" __fm-get __fm-shown "\" _format_show" __fm-join
        "[*, sb:ptr | v:$T] -> [* | sb:ptr]" "The value appended to a strbuf: $T(field: value, ...)." __fm-word
        d ".__init" nil "let _fr in\n" d d "items" __fm-get &__fm-init-line __fm-fixed-each "end" __fm-join "[* | v:ptr] -> [*]" "" __fm-word
    end
end
compile-only

#__fm-fixed-words [* | d] -> [*]
word __fm-fixed-words
    let d in
        d "name" __fm-get d "size" __fm-get int>string d "items" __fm-get let T n l in
            d ".size" n "[*] -> [* | bytes:int]" "How many bytes one has." __fm-word
            d ".__test" nil "let _fr in\n" d l &__fm-test-line __fm-fixed-each d __fm-sum-tests "1 end" __fm-join "[* | v:ptr] -> [* | ok:int]" "" __fm-word
            d ".__walk" nil "0 let _fr _fv _fp in\n" d l __fm-walk-items "end" __fm-join "[*, v:ptr | f:FormatField] -> [*]" "" __fm-word
            d ".seal" nil "let _fr in\n" d l &__fm-seal-line __fm-fixed-each d __fm-seal-sums "end" __fm-join "[* | v:$T] -> [*]" "Its sums computed, in place." __fm-word
            d ".at" nil n " &" T ".__test &" T ".__walk \"" T __fm-shown "\" _format_at as " T __fm-join "[*, addr:ptr | len:int] -> [* | v:$T]"
            "The bytes at addr as one, when they are: else 0, and format_error says why." __fm-word
            d ".[]" nil n " * + as " T __fm-join "[*, v:$T | i:int] -> [* | w:$T]" "The i-th of some that stand one after the other." __fm-word
            d ".new" nil n " halloc dup " n " memzero dup " T ".__init as " T __fm-join "[*] -> [* | v:$T]" "A new one, all 0 but for what is always the same; $T.free frees it." __fm-word
            d ".free" "hfree" "[* | v:$T] -> [*]" "Frees one of $T.new." __fm-word
            d ".len" nil "drop " n __fm-join "[* | v:$T] -> [* | bytes:int]" "How many bytes $T.write writes." __fm-word
            d ".write" nil "over swap " n " strbuf_append strbuf_str + " n " - " T ".seal 1" __fm-join "[*, sb:ptr | v:$T] -> [*, sb:ptr | ok:flag]" "Appends it to a strbuf, its sums computed." __fm-word
            d ".fields" nil n " &" T ".__test &" T ".__walk \"" T __fm-shown "\" _format_fields_at" __fm-join "[*, addr:ptr, len:int, fn:ptr | ctx] -> [* | ok:flag]"
            "Calls fn [* | f:FormatField] -> [* | in:flag] for each field of the bytes, as far as they go." __fm-word
        end
    end
end
compile-only

#__fm-record-words [* | d] -> [*]
word __fm-record-words
    let d in
        d "name" __fm-get d "items" __fm-get let T l in
            d ".__cells" d "slots" __fm-get int>string "[*] -> [* | bytes:int]" "" __fm-word
            d ".__read" nil "let _fo _fr _fe _fp in _fr _fp !\n" d __fm-marks d l __fm-read-items
            d "sums" __fm-get list-length if nil "_fr @ _fp _fr @ - let _fs_a _fs_n in\n" d __fm-sum-tests "end\n" __fm-join else "" end
            d __fm-marks-end "_fr 8 + _fp _fr @ - ! _fp end" __fm-join "[*, root:ptr, r:ptr, e:ptr | p:ptr] -> [* | next]" "" __fm-word
            d ".__len" nil "0 let _fr _fn in\n" d l __fm-len-items "_fn end" __fm-join "[* | v:ptr] -> [* | bytes:int]" "" __fm-word
            d "done" list-new __fm-put
            d ".__fix" nil "let _fr in\n" d l __fm-fix-items d __fm-fix-places "1 end" __fm-join "[* | v:ptr] -> [* | ok:int]" "" __fm-word
            d ".__put" nil "over strbuf_len let _fb _fr _fs in\n" d __fm-marks d l __fm-put-items d __fm-put-places d __fm-put-sums d __fm-marks-end "end" __fm-join "[*, sb:ptr | v:ptr] -> [*]" "" __fm-word
            d ".__walk" nil "over @ let _fr _fv _fp in\n" d l __fm-walk-items "end" __fm-join "[*, v:ptr | f:FormatField] -> [*]" "" __fm-word
            d ".parse" nil T ".__cells &" T ".__read \"" T __fm-shown "\" _format_parse _format_parsed as " T __fm-join "[*, addr:ptr | len:int] -> [* | v:$T]"
            "The bytes read: a record to give to $T.free, its texts and bytes parts of them; or 0, and format_error says why." __fm-word
            d ".free" "_format_free" "[* | v:$T] -> [*]" "Frees what $T.parse or $T.new made." __fm-word
            d ".used" "8 + @" "[* | v:$T] -> [* | bytes:int]" "How many bytes $T.parse read." __fm-word
            d ".new" nil T ".__cells _format_new dup " T ".__init as " T __fm-join "[*] -> [* | v:$T]" "A new one, all 0 but for what is always the same." __fm-word
            d ".len" d __fm-placed list-length if
                nil "let _fr in _fr " T ".__len let _fn in\n"
                d __fm-placed let fs in "" fs list-length for i in nil swap d fs i list-get __fm-len-value "let _fa in _fa if _fn 7 + -8 band _fa + _fn! end end\n" __fm-join end end
                "_fn end end" __fm-join
            else T ".__len" string-append end
            "[* | v:$T] -> [* | bytes:int]" "How many bytes $T.write writes." __fm-word
            d ".write" nil "&" T ".__fix &" T ".__put \"" T __fm-shown "\" _format_write" __fm-join "[*, sb:ptr | v:$T] -> [*, sb:ptr | ok:flag]"
            "Appends it to a strbuf, the lengths, counts, offsets and sums filled in; 0 when a length does not fit (format_error)." __fm-word
            d ".fields" nil T ".__cells &" T ".__read &" T ".__walk \"" T __fm-shown "\" _format_fields" __fm-join "[*, addr:ptr, len:int, fn:ptr | ctx] -> [* | ok:flag]"
            "Calls fn [* | f:FormatField] -> [* | in:flag] for each field of the bytes, as far as they can be read." __fm-word
        end
    end
end
compile-only

#__fm-any? [*, d | what] -> [* | flag]
# A line of a fixed format has something to check ("tested?") or a sum
# ("sealed?").
word __fm-any?
    let d what in
        d "sums" __fm-get list-length if 1 ret end
        d "items" __fm-get let l in
            l list-length for i in
                l i list-get let it in
                    it "sub" __fm-get dup nil? if drop else what __fm-get if 1 ret end end
                    what "tested?" string-equal? if it "const" map-has? it "is" __fm-get "check" string-equal? or if 1 ret end end
                end
            end
        end
        0
    end
end
compile-only

#__fm-check-sums [* | d] -> [*]
# The sums' ranges are fields.
word __fm-check-sums
    let d in
        d "sums" __fm-get let ms in
            ms list-length for i in
                ms i list-get let m in
                    "from to" " " string-split let ends in
                        2 for k in
                            m ends k list-get __fm-get let t in
                                t nil? if 1 else t token-lexeme "self" string-equal? end not if
                                    d "by" __fm-get t token-lexeme map-has? not if nil "a sum is over fields: '" t token-lexeme "' is none" __fm-join t __fm-fail end
                                end
                            end
                        end
                        d "by" __fm-get m "from" __fm-get token-lexeme m "to" __fm-get dup nil? if drop m "field" __fm-get "name" __fm-get else token-lexeme end let by a b in
                            a "self" string-equal? not if
                                by a __fm-get "step" __fm-get by b __fm-get "step" __fm-get > if nil "a sum's last field comes after its first: '" b "' is before '" a "'" __fm-join m "from" __fm-get __fm-fail end
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

#_format-field [*, name, format | rest] -> [*]
# What `v.f@` on a `let v:T` is (see ct-kind-fields); `n v.f+!` is `v.f@ n + v.f!`.
word _format-field
    ct-parser-current let name T rest at in
        # (of a number: a pair has no sum)
        rest "+!" string-ends-with? if
            T rest 0 -2 string-slice string-append let f in
                f "@" string-append ct-definition-exists? f "!" string-append ct-definition-exists? and
                "format-pair:" f string-append "!" string-append ct-store-has? not and if
                    list-new nil name " " f "@ " "format-float:" f string-append ct-store-has? "f+" ct-definition-exists? and if "f+" else "+" end " " name " swap " f "!" __fm-join " " string-split let new ts in
                        ts list-length for i in new at ts i list-get token-with-lexeme list-append drop end
                        new ct-parser-inject
                    end
                    ret
                end
            end
        end
        T rest string-append let w in
            w ct-definition-exists? not if
                nil "'" name "' is a " T __fm-shown ": it has no word '" w __fm-shown "'" __fm-join at __fm-fail
            end
            list-new at name token-with-lexeme list-append let new in
                rest "!" string-ends-with? if
                    new at "format-pair:" w string-append ct-store-has? if "-rot" else "swap" end token-with-lexeme list-append drop
                elif rest "[]" string-ends-with? if new at "swap" token-with-lexeme list-append drop end
                new at w token-with-lexeme list-append ct-parser-inject
            end
        end
    end
end
immediate
compile-only

#format [*] -> [*]
# format NAME [big|little] ... end: see the top.
word format
    ct-parser-current let at in
        ct-parser-definition nil? not if
            nil "format stands at the top level, not in the definition of '" ct-parser-definition __fm-shown "'" __fm-join at __fm-fail
        end
        ct-parser-eof? if "a format needs a name: format Header ... end" at __fm-fail end
        ct-parser-consume let name in
            ct-parser-collect-block not if nil "format " name token-lexeme __fm-shown " has no end" __fm-join at __fm-fail end
            let toks in
                map-new "toks" toks map-set "i" 0 map-set "tok" name map-set "name" name token-lexeme map-set
                "by" map-new map-set "names" list-new map-set "slots" 32 map-set "steps" -1 map-set "fixed?" 1 map-set
                "sums" list-new map-set "out" list-new map-set "big?" 0 map-set
                let d in
                    d __fm-peek "big" string-equal? if d __fm-next drop d "big?" 1 __fm-put
                    elif d __fm-peek "little" string-equal? if d __fm-next drop end
                    d "items" d "" 1 __fm-items __fm-put
                    d "names" __fm-get list-length 0 == if nil "format " name token-lexeme __fm-shown " has no fields" __fm-join name __fm-fail end
                    d __fm-check-sums
                    d "size" d d "items" __fm-get __fm-layout __fm-put
                    "format:" d "name" __fm-get string-append
                    map-new "fixed?" d "fixed?" __fm-get map-set "size" d "size" __fm-get map-set
                    "tested?" d "tested?" __fm-any? map-set "sealed?" d "sealed?" __fm-any? d "fixed?" __fm-get and map-set
                    ct-store-set
                    d "out" __fm-get nil "kind " d "name" __fm-get " ptr\n" __fm-join list-append drop
                    d "fixed?" __fm-get if d __fm-fixed-words else d __fm-record-words end
                    d __fm-common
                    d "names" __fm-get let ns in ns list-length for i in d d "by" __fm-get ns i list-get __fm-get __fm-field-words end end
                    d "out" __fm-get nil "_format-kind " d "name" __fm-get "\n" __fm-join list-append
                    "" string-join "<format.sl>" ct-tokenizer-run list-new let ts new in
                        ts list-length for i in new name ts i list-get token-lexeme token-with-lexeme list-append drop end
                        new ct-parser-inject
                    end
                end
            end
        end
    end
end
immediate
compile-only

#_format-kind [*] -> [*]
# After a format's words: the fields on a let name of it.
word _format-kind ct-parser-consume token-lexeme "_format-field" ct-kind-fields end
immediate
compile-only

#__fm-forms [*] -> [*]
# `format` defines the name after it, and the blocks in it end in `end` too.
word __fm-forms
    "format NAME" ct-parser-register-definition-form
    "format" ct-parser-register-block-opener
end
compile-only
compile-time __fm-forms
