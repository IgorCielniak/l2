# values - values of a kind: made at random, changed, made smaller, written
# as source
#
#   struct Point field x i32 field y i32 end
#
#   values ( n:int s:str p:Point )      # -> vs: what the values are made from
#   vs vals_case                        # room for one value of each
#   vs c rng vals_draw                  # random ones in it
#   vs c vals_push                      # -> n s p on the stack, the Point real
#   sb vs c vals_source                 # as L2 code: 3 "a" ... Point.size alloc
#
# It is what `l2 fuzz` (fuzz.sl) finds its inputs with.  An item of
# `values ( ... )` is NAME:KIND as in an effect comment, or NAME:LO..HI for an
# integer from LO to HI.  What each kind gives:
#
#   int, byte, flag, a kind over int   0, 1, -1, the limits, numbers of any size
#   float      also NaN, the infinities, -0 and subnormals
#   str        empty, long, UTF-8, broken UTF-8, NULs, digits, repeated parts
#   an enum    its values; a bits type any of its bits together
#   a struct   its address, each field filled by its own kind, structs in it
#              and structs its fields point to (T*: or nil) too
#   a variant  a record of one of its cases
#   Fd         the reading end of a pipe with some bytes in it
#
# An address and a length side by side (`addr:ptr, len:int`, `s_addr s_len`,
# `text:ptr, text_len:int`) are one text, on the stack and in a struct.  A
# plain `ptr` is an error: nobody knows what is there.  A name without a kind
# is an int, with a note.
#
# A case is the values themselves, as numbers and bytes: it can be changed
# (vals_mutate), copied, kept and made smaller (vals_shrink) without the
# memory the program sees.  vals_build makes that memory: each text and each
# struct in pages of its own, its end at a page that no access is allowed to,
# so that reading or writing past it stops the program at once; vals_damage
# tells what was written just before one.  Made again, everything is at the
# same address.

import stdlib.sl
import rand.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import float.sl

const VAL_INT 1
const VAL_FLOAT 2
const VAL_CHOICE 3      # one of its options
const VAL_BITS 4        # some of its options, or'ed
const VAL_TEXT 5
const VAL_BYTES 6       # bytes in a struct
const VAL_STRUCT 7
const VAL_FD 8
const VAL_ANY 9         # not known: only for what a word leaves

struct Vals
    field parts ptr     # a list of ValParts (dyn_arr.sl)
    field max_text i64  # the most bytes of a text
    field cells i64     # the cells on the stack
    field pool i64      # the bytes of the texts of a case
    field memory ptr    # the texts and structs (0: not mapped yet)
    field memory_size i64
    field args ptr      # the cells vals_build made
    field open i64      # the struct being described (-1: none)
    field now_case i64  # its case being described
    field options ptr   # a list: value, name, name's length of each
    field words ptr     # texts to try: address and length of each
    field numbers ptr   # numbers to try
end

struct ValPart
    field kind i64
    field owner i64     # the struct it is in, a part's number (-1: the stack)
    field offset i64    # where in it
    field width i64     # the bytes there (-4: a float of 4)
    field len_at i64    # where a text's length is
    field lo i64
    field hi i64
    field room i64      # a text's most bytes, a struct's size
    field pool i64      # a text's bytes in a case
    field slot ptr      # its end in the memory
    field opts i64      # its first option, and how many
    field nopts i64
    field of_case i64   # the owner's case it belongs to (-1: any)
    field may_nil i64
    field edge i64      # 1: vals_source puts its end at such a page too
    field cases i64     # a variant's
    field index i64     # the element of an array (-1: none)
    field name ptr      # as the user sees it: p.x
    field name_len i64
    field word ptr      # a struct's type, a field's word: Point.x
    field word_len i64
    field type ptr      # a struct's type, the word of a text's length: Point.n
    field type_len i64
    field at ptr        # its address, once built (0: it is not there)
end

# ---------------------------------------------------------------------------
#  What the values are made from
# ---------------------------------------------------------------------------

#vals_new [* | max_text:int] -> [* | vs:Vals]
# Nothing yet; texts will have at most max_text bytes.
word vals_new
    Vals.size halloc dup Vals.size memzero as Vals
    let max vs:Vals in
        8 da_new vs.parts! max vs.max_text! 8 da_new vs.options! 8 da_new vs.words! 8 da_new vs.numbers!
        -1 vs.open! -1 vs.now_case!
        vs
    end
end

#vals_part [*, vs:Vals | i:int] -> [* | part:ValPart]
word vals_part swap Vals.parts@ swap da_get as ValPart end

#vals_len [* | vs:Vals] -> [* | n:int]
# How many parts there are (a struct is one, and each of its fields).
word vals_len Vals.parts@ da_len end

#__vl_add [*, vs:Vals, name:ptr, name_len:int | kind:int] -> [*, vs:Vals | part:ValPart]
# A new part: on the stack, or for vals_in to place.
word __vl_add
    ValPart.size halloc dup ValPart.size memzero as ValPart
    let vs:Vals n nn k t:ValPart in
        k t.kind! -1 t.owner! 8 t.width! n t.name! nn t.name_len!
        vs.now_case@ t.of_case! -1 t.index! 0 t.at!
        vs.parts@ t da_push vs.parts!
        vs t
    end
end

#__vl_pool [*, vs:Vals, part:ValPart | room:int] -> [*]
# Room in a case for the part's bytes, room at most.
word __vl_pool
    let vs:Vals t:ValPart room in
        room t.room! vs.pool@ t.pool! vs.pool@ room + 7 + -8 band vs.pool!
    end
end

#vals_int [*, vs:Vals, name:str, lo:int | hi:int] -> [* | vs:Vals]
word vals_int
    let vs:Vals n nn lo hi in
        vs n nn VAL_INT __vl_add let t:ValPart in lo t.lo! hi t.hi! end
    end
end

#vals_float [*, vs:Vals | name:str] -> [* | vs:Vals]
word vals_float VAL_FLOAT __vl_add drop end

#vals_any [*, vs:Vals | name:str] -> [* | vs:Vals]
word vals_any VAL_ANY __vl_add drop end

#vals_choice [*, vs:Vals | name:str] -> [* | vs:Vals]
# One of the options vals_option adds after it.
word vals_choice VAL_CHOICE __vl_add let vs:Vals t:ValPart in vs.options@ da_len t.opts! vs end end

#vals_bits [*, vs:Vals | name:str] -> [* | vs:Vals]
# Any of the options vals_option adds after it, or'ed.
word vals_bits VAL_BITS __vl_add let vs:Vals t:ValPart in vs.options@ da_len t.opts! vs end end

#vals_option [*, vs:Vals, value:int | name:str] -> [* | vs:Vals]
word vals_option
    let vs:Vals v n nn in
        vs.options@ v da_push n da_push nn da_push vs.options!
        vs vs vals_len 1 - vals_part let t:ValPart in t.nopts@ 1 + t.nopts! end
        vs
    end
end

#vals_text [*, vs:Vals | name:str] -> [* | vs:Vals]
word vals_text VAL_TEXT __vl_add over Vals.max_text@ let vs:Vals t room in vs t room __vl_pool vs end end

#vals_fd [*, vs:Vals | name:str] -> [* | vs:Vals]
word vals_fd VAL_FD __vl_add over Vals.max_text@ let vs:Vals t room in vs t room __vl_pool vs end end

#vals_bytes [*, vs:Vals, name:str | size:int] -> [* | vs:Vals]
# Bytes in a struct, always size of them.
word vals_bytes
    let vs:Vals n nn size in
        vs n nn VAL_BYTES __vl_add size __vl_pool vs
    end
end

#vals_struct [*, vs:Vals, name:str, type:str, size:int | may_nil:flag] -> [* | vs:Vals]
# A struct's address; the parts up to vals_end are its fields.
word vals_struct
    let vs:Vals n nn ty tn size mnil in
        vs n nn VAL_STRUCT __vl_add
        let t:ValPart in
            ty t.type! tn t.type_len! size t.room! mnil t.may_nil!
        end
    end
end

#vals_open [* | vs:Vals] -> [* | vs:Vals]
# What follows is in the struct added last.
word vals_open
    let vs:Vals in
        vs vals_len 1 - vs.open! -1 vs.now_case! vs
    end
end

#vals_end [* | vs:Vals] -> [* | vs:Vals]
# The struct has no more fields.
word vals_end
    let vs:Vals in
        vs vs.open@ vals_part let t:ValPart in t.owner@ vs.open! t.of_case@ vs.now_case! end
        vs
    end
end

#vals_case_of [*, vs:Vals | n:int] -> [* | vs:Vals]
# What follows belongs to case n of the open variant.
word vals_case_of
    let vs:Vals n in
        n vs.now_case!
        vs vs.open@ vals_part let t:ValPart in t.cases@ n 1 + max t.cases! end
        vs
    end
end

#vals_in [*, vs:Vals, offset:int, width:int | word:str] -> [* | vs:Vals]
# The part added last is in the open struct, at the offset; word is its
# field's: Point.x.
word vals_in
    let vs:Vals off width w wn in
        vs vs vals_len 1 - vals_part let t:ValPart in
            vs.open@ t.owner! off t.offset! width t.width! w t.word! wn t.word_len!
        end
        vs
    end
end

#vals_elem [*, vs:Vals | i:int] -> [* | vs:Vals]
# It is element i of the array its word names.
word vals_elem let vs:Vals i in vs vs vals_len 1 - vals_part i ValPart.index! vs end end

#vals_len_at [*, vs:Vals, offset:int | word:str] -> [* | vs:Vals]
# Its length (a text's) is there in the struct; word is that field's.
word vals_len_at
    let vs:Vals off w wn in
        vs vs vals_len 1 - vals_part let t:ValPart in off t.len_at! w t.type! wn t.type_len! end
        vs
    end
end

#vals_try_text [*, vs:Vals | s:str] -> [* | vs:Vals]
# A text to put into texts: one the program compares with.
word vals_try_text let vs:Vals a n in vs.words@ a da_push n da_push vs.words! vs end end

#__vl_known [*, list:ptr | rng:ptr] -> [*, list:ptr | i:int]
# One of the list's numbers or texts: half the time one of the first 8, which
# are the word's own when `l2 fuzz` gives them.
word __vl_known
    let list rng in
        list rng list da_len rng 2 rng_below if 8 min end rng_below
    end
end

#vals_try_number [*, vs:Vals | n:int] -> [* | vs:Vals]
word vals_try_number let vs:Vals n in vs.numbers@ n da_push vs.numbers! vs end end

#vals_find [*, vs:Vals | name:str] -> [* | i:int]
# The part of that name, -1 when there is none.
word vals_find
    let vs:Vals n nn in
        vs vals_len for i in
            vs i vals_part let t:ValPart in t.name@ t.name_len@ n nn streq if i ret end end
        end
        -1
    end
end

#vals_free [* | vs:Vals] -> [*]
word vals_free
    let vs:Vals in
        vs vals_len for i in vs i vals_part hfree end
        vs.parts@ da_free vs.options@ da_free vs.words@ da_free vs.numbers@ da_free
        vs.memory@ if vs.memory@ vs.memory_size@ map_free end
        vs hfree
    end
end

# ---------------------------------------------------------------------------
#  Cases
# ---------------------------------------------------------------------------
# A case is a cell for each part (a number's value, a float's bits, an
# option's number, a text's length, a struct's case, or for one that may be
# nil 0 and the case + 1), then the texts' bytes.

#vals_case_size [* | vs:Vals] -> [* | bytes:int]
word vals_case_size dup vals_len 8 * swap Vals.pool@ + end

#vals_case [* | vs:Vals] -> [* | c:ptr]
# Room for a case, all of it 0 (free it with hfree).
word vals_case vals_case_size dup halloc dup rot memzero end

#_vals_cell [*, c:ptr | i:int] -> [* | p:ptr]
word _vals_cell 8 * + end

#vals_bytes_at [*, vs:Vals, c:ptr | i:int] -> [* | s:str]
# The bytes of part i, a text, in the case.
word vals_bytes_at
    let vs:Vals c i in
        c vs vals_len 8 * + vs i vals_part ValPart.pool@ + c i _vals_cell @
    end
end

#__vl_textual? [* | part:ValPart] -> [* | flag:flag]
word __vl_textual? ValPart.kind@ dup VAL_TEXT == over VAL_BYTES == or swap VAL_FD == or end

#vals_copy [*, vs:Vals, to:ptr | from:ptr] -> [*]
# The case FROM in the room of another one.
word vals_copy
    let vs:Vals to from in
        to from vs vals_len 8 * memcpy 2drop
        vs vals_len for i in
            vs i vals_part __vl_textual? if
                vs from i vals_bytes_at let a n in
                    n if a vs to i vals_bytes_at drop swap n memcpy 2drop end
                end
            end
        end
    end
end

#vals_there? [*, vs:Vals, c:ptr | i:int] -> [* | flag:flag]
# Whether part i is used in the case: not in a struct that is nil, nor a
# field of another case than the variant has.
word vals_there?
    let vs:Vals c i in
        begin
            vs i vals_part let t:ValPart in
                t.owner@ dup 0 < if drop 1 ret end
                let o in
                    c o _vals_cell @ let v in
                        vs o vals_part ValPart.may_nil@ if
                            v 0 == if 0 ret end
                            v 1 - v!
                        end
                        t.of_case@ dup 0 < swap v == or not if 0 ret end
                    end
                    o i!
                end
            end
        again
    end
end

# ---------------------------------------------------------------------------
#  Random values
# ---------------------------------------------------------------------------

#__vl_odds [*, rng:ptr | n:int] -> [* | flag:flag]
# Once in n times 1.
word __vl_odds rng_below 0 == end

#__vl_fit [*, x:int, lo:int, hi:int | rng:ptr] -> [* | x:int]
# x when it is from lo to hi, else a random one that is.
word __vl_fit
    let x lo hi rng in
        x lo >= x hi <= and if x else rng lo hi rng_range end
    end
end

#__vl_number [*, vs:Vals | rng:ptr] -> [* | x:int]
# Any number: a special one, one to try, or one of random size.
word __vl_number
    let vs:Vals rng in
        rng 8 rng_below let k in
            k 3 < if
                rng 16 rng_below match
                    [0] => 0 [1] => 1 [2] => -1 [3] => 2
                    [4] => 0x7fffffffffffffff [5] => 0x8000000000000000
                    [6] => 0x7fffffff [7] => -0x80000000 [8] => 0xffffffff
                    [9] => 127 [10] => 128 [11] => 255 [12] => 256 [13] => 65535
                    [14] => 10 [_] => 0x100000000
                end
                ret
            end
            k 5 < vs.numbers@ da_len and if
                vs.numbers@ rng __vl_known da_get
                # (now and then the one before or after it)
                rng 3 __vl_odds if rng 2 rng_below 2 * 1 - + end ret
            end
            k 5 == if rng -16 16 rng_range ret end
            rng rng_next rng 63 rng_below shr rng 3 __vl_odds if neg end
        end
    end
end
wrapping

#__vl_real [*, vs:Vals | rng:ptr] -> [* | bits]
# Any double.
word __vl_real
    let vs:Vals rng in
        rng 4 rng_below let k in
            k 0 == if
                rng 16 rng_below match
                    [0] => 0 [1] => 0x8000000000000000 [2] => 1.0 [3] => -1.0
                    [4] => 0x7ff8000000000000 [5] => 0x7ff0000000000000 [6] => 0xfff0000000000000
                    [7] => 1 [8] => 0x000fffffffffffff [9] => 0x0010000000000000
                    [10] => 0x7fefffffffffffff [11] => 0.5 [12] => 0.1
                    [13] => 9007199254740992.0 [14] => 9223372036854775808.0 [_] => 1e-7
                end
                ret
            end
            k 1 == if vs rng __vl_number int>float ret end
            k 2 == if rng -100000 100000 rng_range int>float rng 1 1000 rng_range int>float f/ ret end
            rng rng_next
        end
    end
end

#__vl_rune [*, rng:ptr | to:ptr] -> [* | n:int]
# A character of 1 to 4 bytes of UTF-8 written there, or bytes that are none:
# n of them.
word __vl_rune
    let rng to in
        rng 12 rng_below match
            [0] => to 0xc3 c! to 1 + 0xa9 c! 2                              # e with an accent
            [1] => to 0xe2 c! to 1 + 0x82 c! to 2 + 0xac c! 3               # the euro sign
            [2] => to 0xf0 c! to 1 + 0x9f c! to 2 + 0x98 c! to 3 + 0x80 c! 4    # an emoji
            [3] => to 0xcc c! to 1 + 0x81 c! 2                              # a combining accent
            [4] => to 0xed c! to 1 + 0xa0 c! to 2 + 0x80 c! 3               # a surrogate
            [5] => to 0xc0 c! to 1 + 0x80 c! 2                              # too long a form
            [6] => to 0xf4 c! to 1 + 0x90 c! to 2 + 0x80 c! to 3 + 0x80 c! 4    # past the last
            [7] => to 0xe2 c! to 1 + 0x82 c! 2                              # cut short
            [8] => to 0xef c! to 1 + 0xbb c! to 2 + 0xbf c! 3               # a byte order mark
            [9] => to rng 0x80 0xff rng_range c! 1
            [10] => to 0xff c! 1
            [_] => to 0xc4 c! to 1 + 0xb0 c! 2                              # I with a dot
        end
    end
end

#__vl_piece [*, vs:Vals, rng:ptr, to:ptr | room:int] -> [* | n:int]
# Some bytes to put into a text, written at to (room of them, 32 or more): n.
word __vl_piece
    let vs:Vals rng to room in
        rng 10 rng_below let k in
            k 4 < vs.words@ da_len and if
                vs.words@ da_len 2 / rng 2 rng_below if 8 min end rng swap rng_below 2 * let j in
                    vs.words@ j da_get vs.words@ j 1 + da_get room min let a n in
                        to a n memcpy 2drop n ret
                    end
                end
            end
            k 5 < vs.numbers@ da_len and if
                # (a character the program compares with, or a number)
                vs.numbers@ rng __vl_known da_get let v in
                    v 0 >= v 256 < and if to v c! 1 ret end
                    v int>str room min let a n in to a n memcpy 2drop n ret end
                end
            end
            k 6 == if rng to __vl_rune ret end
            k 7 == if vs rng __vl_number int>str let a n in to a n memcpy 2drop n ret end end
            k 8 == if to rng 256 rng_below c! 1 ret end
            rng 1 8 rng_range let n in
                n for i in to i + rng 32 126 rng_range c! end
                n
            end
        end
    end
end

#__vl_write [*, vs:Vals, rng:ptr, to:ptr | room:int] -> [* | n:int]
# A random text of at most room bytes at to: its length.
word __vl_write
    let vs:Vals rng to room in
        room 0 == rng 10 __vl_odds or if 0 ret end
        rng 12 __vl_odds if room else room rng 6 __vl_odds if 256 else 24 end min end
        rng swap 1 swap rng_range 0
        let want n in
            # (one that repeats a part)
            rng 10 __vl_odds want 32 >= and if
                vs rng to want __vl_piece n!
                n 0 == if to 'a' c! 1 n! end
                while n want < do to n + to c@ c! to 1 + to! want 1 - want! room 1 - room! end
                n ret
            end
            rng 4 __vl_odds if want for i in to i + rng rng_next c! end want ret end
            # (of the characters and numbers the program compares with)
            vs.numbers@ da_len if rng 4 __vl_odds else 0 end if
                want for i in to i + vs.numbers@ rng __vl_known da_get c! end want ret
            end
            begin
                n want >= if want ret end
                want n - 32 < if
                    while n want < do to n + rng 32 126 rng_range c! n 1 + n! end want ret
                end
                n vs rng to n + want n - __vl_piece + n!
                rng 8 __vl_odds if n ret end
            again
        end
    end
end

#__vl_draw_part [*, vs:Vals, c:ptr, rng:ptr | i:int] -> [*]
# A new value for part i.
word __vl_draw_part
    let vs:Vals cs rng i in
        vs i vals_part cs i _vals_cell let t:ValPart p in
            t.kind@ match
                [1] => p vs rng __vl_number t.lo@ t.hi@ rng __vl_fit !
                [2] => p vs rng __vl_real !
                [3] => p rng t.nopts@ rng_below !
                [4] => p rng rng_next rng 4 __vl_odds if rng rng_next band end 1 t.nopts@ 62 min shl 1 - band !
                [7] => p
                    rng t.cases@ 1 max rng_below
                    t.may_nil@ if rng 3 __vl_odds if drop 0 else 1 + end end !
                [_] =>
                    t __vl_textual? if
                        t.kind@ VAL_BYTES == if
                            p t.room@ !
                            vs cs i vals_bytes_at let a n in
                                rng 4 __vl_odds if a n memzero else n for j in a j + rng rng_next c! end end
                            end
                        else
                            p vs rng vs cs i vals_bytes_at drop t.room@ __vl_write !
                        end
                    end
            end
        end
    end
end

#vals_draw [*, vs:Vals, c:ptr | rng:ptr] -> [*]
# A new random case.
word vals_draw
    let vs:Vals c rng in
        vs vals_len for i in vs c rng i __vl_draw_part end
    end
end

#__vl_edit [*, vs:Vals, rng:ptr, a:ptr, n:int, room:int, o:ptr | on:int] -> [* | n:int]
# The text of n bytes at a changed in one place; o (on bytes) is another
# text to take a part from: its new length.
word __vl_edit
    let vs:Vals rng a n room o on in
        n 0 == if vs rng a room __vl_write ret end
        rng n rng_below let at in
            rng 14 rng_below match
                [0] => # a bit
                    a at + dup c@ 1 rng 8 rng_below shl bxor c! n
                [1] => # a byte
                    a at + rng rng_next c! n
                [2] => a at + dup c@ rng 3 rng_below 1 - + c! n
                [3 | 4] => # a part taken away
                    rng 1 n at - rng 2 rng_below if 4 min end rng_range let k in
                        a at + a at + k + n at - k - memmove n k -
                    end
                [5] => # a part twice
                    rng 1 n at - 32 min rng_range room n - min let k in
                        a at + k + a at + n at - memmove n k +
                    end
                [6] => # the same byte many times
                    rng 1 rng 8 __vl_odds if room else 64 end rng_range room n - min let k in
                        a at + c@ let b in
                            a at + k + a at + n at - memmove
                            k for i in a at + i + b c! end
                        end
                        n k +
                    end
                [7] => # cut off
                    at
                [8] => # a part of another text over it
                    on 0 == if n ret end
                    rng on rng_below let from in
                        rng 1 on from - rng_range room at - min let k in
                            a at + o from + k memmove n at k + max
                        end
                    end
                [9] => # two bytes changed over
                    rng n rng_below let q in
                        a at + c@ a q + c@ a at + swap c! a q + swap c!
                    end
                    n
                [_] => # something put in, or over what is there
                    64 halloc let b in
                        vs rng b 64 __vl_piece room n - min let k in
                            rng 3 __vl_odds if k n at - min k! else
                                a at + k + a at + n at - memmove n k + n!
                            end
                            a at + b k memcpy 2drop
                        end
                        b hfree
                    end
                    n
            end
        end
    end
end

#__vl_near [*, vs:Vals, c:ptr, rng:ptr | v:int] -> [* | v:int]
# A number near v, or a length of a text of the case.
word __vl_near
    let vs:Vals c rng v in
        rng 6 rng_below match
            [0] => v 1 +
            [1] => v 1 -
            [2] => v 1 rng 63 rng_below shl bxor
            [3] => v neg
            [4] => v rng -64 64 rng_range +
            [_] =>
                rng vs vals_len rng_below let i in
                    vs i vals_part __vl_textual? if c i _vals_cell @ rng 3 rng_below + 1 - else vs rng __vl_number end
                end
        end
    end
end
wrapping

#vals_mutate [*, vs:Vals, c:ptr, rng:ptr | other:ptr] -> [*]
# The case changed in one place or a few; other is a case to take parts from.
word vals_mutate
    let vs:Vals cs rng other in
        vs vals_len 0 == if ret end
        rng 2 rng_below 1 + for
            rng vs vals_len rng_below let i in
                # (one that is used, when it is easily found)
                4 for vs cs i vals_there? if break end rng vs vals_len rng_below i! end
                vs i vals_part cs i _vals_cell let t:ValPart p in
                    t.kind@ VAL_TEXT == t.kind@ VAL_FD == or if
                        rng 32 __vl_odds if
                            vs cs rng i __vl_draw_part
                        else
                            rng 2 rng_below 1 + for
                                vs cs i vals_bytes_at
                                # (the other text: this one's in the other case, or another part's)
                                vs other i vals_bytes_at
                                rng 2 rng_below if
                                    2drop rng vs vals_len rng_below let k in
                                        vs k vals_part __vl_textual? if vs cs k vals_bytes_at else vs other i vals_bytes_at end
                                    end
                                end
                                let a n o on in p vs rng a n t.room@ o on __vl_edit ! end
                            end
                        end
                    elif t.kind@ VAL_BYTES == if
                        vs cs i vals_bytes_at let a n in a rng n rng_below + rng rng_next c! end
                    elif t.kind@ VAL_INT == rng 2 rng_below and if
                        p vs cs rng p @ __vl_near t.lo@ t.hi@ rng __vl_fit !
                    else
                        vs cs rng i __vl_draw_part
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The memory
# ---------------------------------------------------------------------------

const __VL_PAGE 4096
const __VL_CANARY 0xa5a5a5a5a5a5a5a5

#_vals_map [* | vs:Vals] -> [*]
# The pages of the texts and structs: for each its room and a page no access
# is allowed to.  They are shared with the processes forked from this one.
word _vals_map
    let vs:Vals in
        __VL_PAGE
        vs vals_len for i in
            vs i vals_part let t:ValPart in
                t.kind@ VAL_TEXT == t.kind@ VAL_STRUCT == or if
                    # (the canary before it too)
                    t.room@ 16 + __VL_PAGE 1 - + __VL_PAGE / __VL_PAGE * + dup as ptr t.slot!
                    __VL_PAGE +
                end
            end
        end
        let size in
            0 size 3 0x21 -1 0 mmap dup 0 < if "values: no memory for the values" die end
            vs.memory! size vs.memory_size!
            vs.memory@ __VL_PAGE 0 syscall.mprotect drop
            vs vals_len for i in
                vs i vals_part let t:ValPart in
                    t.slot@ if
                        t.slot@ as int vs.memory@ + t.slot!
                        t.slot@ __VL_PAGE 0 syscall.mprotect drop
                    end
                end
            end
        end
        vs vals_len 2 * 1 + 8 * halloc vs.args!
    end
end

#__vl_pipe [*, addr:ptr | len:int] -> [* | fd:Fd]
# The reading end of a pipe with the bytes in it, its writing end closed.
word __vl_pipe
    let a n in
        open_pipe let r w in
            r 0 < if r ret end
            w a n syscall.write drop w close ignore r
        end
    end
end

#vals_pipe [* | s:str] -> [* | fd:Fd]
# A descriptor to read the text from (a pipe, whose other end is closed).
word vals_pipe __vl_pipe end

#__vl_store [*, at:ptr, width:int | v] -> [*]
word __vl_store
    let at w v in
        w match
            [8] => at v ! [4] => at v u32! [2] => at v u16! [1] => at v c!
            [_] => at v as float f32!
        end
    end
end

#vals_value [*, vs:Vals, c:ptr | i:int] -> [* | v]
# The number of part i, a number or some options.
word vals_value
    let vs:Vals c i in
        vs i vals_part c i _vals_cell @ let t:ValPart v in
            t.kind@ VAL_CHOICE == if vs.options@ t.opts@ v 3 * + da_get ret end
            t.kind@ VAL_BITS == if
                0 t.nopts@ for k in v k shr 1 band if vs.options@ t.opts@ k 3 * + da_get bor end end ret
            end
            v
        end
    end
end

#vals_place [*, vs:Vals | c:ptr] -> [*]
# Where the case's texts and structs are once built (at@), without writing
# anything.
word vals_place
    let vs:Vals c in
        vs.memory@ 0 == if vs _vals_map end
        vs vals_len for i in
            vs i vals_part c i _vals_cell @ let t:ValPart v in
                0 t.at!
                t.kind@ VAL_TEXT == t.kind@ VAL_STRUCT == or if vs c i vals_there? else 0 end if
                    t.kind@ VAL_TEXT == if t.slot@ v - t.at!
                    elif t.may_nil@ v 0 == and not if t.slot@ t.room@ 7 + -8 band - t.at! end
                end
            end
        end
    end
end

#vals_build [*, vs:Vals | c:ptr] -> [*]
# The case's texts and structs made in the memory, and the cells of the values
# (vs.args@, vs.cells@ of them, the first one first).
word vals_build
    let vs:Vals c in
        vs c vals_place
        vs.args@ vs vals_len
        let args n in
            n for i in
                vs i vals_part c i _vals_cell @ let t:ValPart v in
                    vs c i vals_there? not if continue end
                    0 0 let x xn in
                        t.kind@ match
                            [5] =>
                                t.at@ x! v xn!
                                x 16 - __VL_CANARY ! x 8 - __VL_CANARY !
                                v if x vs c i vals_bytes_at memcpy 2drop end
                            [6] => vs t.owner@ vals_part ValPart.at@ t.offset@ + vs c i vals_bytes_at memcpy 2drop continue
                            [7] =>
                                t.at@ if
                                    t.at@ x!
                                    x 8 - __VL_CANARY ! x 16 - __VL_CANARY !
                                    x t.slot@ over - memzero
                                    t.cases@ if x v t.may_nil@ if 1 - end ! end
                                end
                            [8] => vs c i vals_bytes_at __vl_pipe x! x t.at!
                            [_] => vs c i vals_value x!
                        end
                        t.owner@ 0 < if
                            args x ! args 8 + args!
                            t.kind@ VAL_TEXT == if args xn ! args 8 + args! end
                        else
                            vs t.owner@ vals_part ValPart.at@ let base in
                                base t.offset@ + t.width@ x __vl_store
                                t.kind@ VAL_TEXT == if base t.len_at@ + xn ! end
                            end
                        end
                    end
                end
            end
            args vs.args@ - 8 / vs.cells!
        end
    end
end

#vals_close [* | vs:Vals] -> [*]
# Closes the pipes vals_build opened.
word vals_close
    let vs:Vals in
        vs vals_len for i in
            vs i vals_part let t:ValPart in
                t.kind@ VAL_FD == t.at@ 0 != and if t.at@ as int as Fd close ignore 0 t.at! end
            end
        end
    end
end

#vals_damage [* | vs:Vals] -> [* | i:int]
# The part before whose start something was written since vals_build (-1:
# none).
word vals_damage
    let vs:Vals in
        vs vals_len for i in
            vs i vals_part let t:ValPart in
                t.slot@ t.at@ 0 != and if
                    t.at@ 8 - @ __VL_CANARY != t.at@ 16 - @ __VL_CANARY != or if i ret end
                end
            end
        end
        -1
    end
end

#vals_changed? [*, vs:Vals, c:ptr | i:int] -> [* | flag:flag]
# Whether the bytes of part i, a text, are not the case's any more.
word vals_changed?
    let vs:Vals c i in
        vs i vals_part ValPart.at@ let at in
            at 0 == if 0 ret end
            vs c i vals_bytes_at let a n in at a n memeq not end
        end
    end
end

#vals_push [*, vs:Vals | c:ptr] -> [*, values ...]
# The values themselves on the stack, their memory made.
word vals_push
    let vs:Vals c in
        vs c vals_build
        vs.args@ vs.cells@ let p n in n for i in p i 8 * + @ end end
    end
end

#vals_owner [*, vs:Vals | addr] -> [* | i:int]
# The part an address belongs to: in it, or in the page after its end or
# before its start (-1: none).
word vals_owner
    let vs:Vals a in
        vs vals_len for i in
            vs i vals_part let t:ValPart in
                t.slot@ t.at@ 0 != and if
                    a t.slot@ __VL_PAGE + < a t.slot@ t.room@ 16 + __VL_PAGE 1 - + __VL_PAGE / __VL_PAGE * - >= and if i ret end
                end
            end
        end
        -1
    end
end

# ---------------------------------------------------------------------------
#  Making a case smaller
# ---------------------------------------------------------------------------

# What one vals_shrink has: the case kept, the one tried, the word that says
# whether it still fails, and how often it was asked.
struct __VlShrink
    field vs Vals*
    field best ptr
    field cand ptr
    field fails ptr
    field tries i64
end

#__vl_try [* | s:__VlShrink] -> [* | kept:flag]
# Asks for the case tried: when it fails too, it is the case from now on;
# else it is made as that one again.
word __vl_try
    let s:__VlShrink in
        s.tries@ 1 + s.tries!
        s.cand@ s.fails@ call if
            s.vs@ s.best@ s.cand@ vals_copy 1
        else
            s.vs@ s.cand@ s.best@ vals_copy 0
        end
    end
end

#__vl_shrink_int [*, s:__VlShrink, i:int | to:int] -> [* | better:flag]
# Part i nearer to a number: that one, else half the way, a quarter ...
word __vl_shrink_int
    let s:__VlShrink i to in
        s.best@ i _vals_cell @ to - 0 let d better in
            begin
                d 0 == if better ret end
                s.cand@ i _vals_cell dup @ d - !
                s __vl_try if 1 better! end
                # (half of it, and never past `to`)
                d 2 / s.best@ i _vals_cell @ to - let half left in
                    d 0 < if half left max else half left min end d!
                end
            again
        end
    end
end
wrapping

#__vl_shrink_text [*, s:__VlShrink | i:int] -> [* | better:flag]
# Text i without parts of it, the large ones first, then with plainer bytes.
word __vl_shrink_text
    let s:__VlShrink i in
        s.vs@ s.cand@ i vals_bytes_at drop s.best@ i _vals_cell @ 0
        let a k better in
            while k 0 > do
                0 let at in
                    while at s.best@ i _vals_cell @ < do
                        s.cand@ i _vals_cell let p in
                            p @ at - k min let gone in
                                a at + a at + gone + p @ at - gone - memmove
                                p dup @ gone - !
                            end
                        end
                        s __vl_try if 1 better! else at k + at! end
                    end
                end
                k 1 > if k 2 / else 0 end k!
            end
            s.best@ i _vals_cell @ 64 min for j in
                "a 0bz~" let plain pn in
                    pn for q in
                        a j + c@ plain q + c@ == if break end
                        a j + c@ 128 < plain q + c@ ' ' == plain q + c@ '~' == or and if continue end
                        a j + plain q + c@ c!
                        s __vl_try if 1 better! break end
                    end
                end
            end
            better
        end
    end
end

#__vl_shrink_part [*, s:__VlShrink | i:int] -> [* | better:flag]
word __vl_shrink_part
    let s:__VlShrink i in
        s.vs@ i vals_part s.best@ i _vals_cell @ s.cand@ i _vals_cell
        let t:ValPart v p in
            s.vs@ s.best@ i vals_there? not if 0 ret end
            t.kind@ VAL_INT == if s i 0 t.lo@ t.hi@ clamp __vl_shrink_int ret end
            t.kind@ VAL_TEXT == t.kind@ VAL_FD == or if s i __vl_shrink_text ret end
            t.kind@ VAL_BYTES == if
                s.vs@ s.best@ i vals_bytes_at 0 let a n better in
                    s.vs@ s.cand@ i vals_bytes_at memzero
                    0 n for j in a j + c@ bor end 0 == if s.vs@ s.cand@ s.best@ vals_copy 0 ret end
                    s __vl_try if 1 ret end
                    n 256 min for j in
                        a j + c@ if
                            s.vs@ s.cand@ i vals_bytes_at drop j + 0 c!
                            s __vl_try if 1 better! end
                        end
                    end
                    better
                end
                ret
            end
            t.kind@ VAL_FLOAT == if
                # (0, 1, then without what is after the point)
                3 for k in
                    k 0 == if 0 elif k 1 == if 1.0 else v as float ftrunc end
                    let w in
                        v as int w as int == if break end
                        v fnan? v finf? or k 2 == and if break end
                        p w ! s __vl_try if 1 ret end
                    end
                end
                0 ret
            end
            # (an option, a case, some bits: a smaller number)
            0 let better in
                t.kind@ VAL_BITS == if
                    t.nopts@ for k in
                        s.best@ i _vals_cell @ 1 k shl band if
                            p dup @ 1 k shl bxor ! s __vl_try if 1 better! end
                        end
                    end
                    better ret
                end
                v 0 > if
                    v for k in p k ! s __vl_try if 1 ret end end
                end
                better
            end
        end
    end
end

#vals_shrink [*, vs:Vals, c:ptr | fails:ptr] -> [* | tries:int]
# Makes the case smaller while `fails` ([* | c:ptr] -> [* | flag:flag]) says
# 1 for a smaller one; how often it was asked.
word vals_shrink
    let vs:Vals c fails in
        __VlShrink.size halloc as __VlShrink vs vals_case
        let s:__VlShrink cand in
            vs s.vs! c s.best! cand s.cand! fails s.fails! 0 s.tries!
            vs cand c vals_copy
            begin
                0 vs vals_len for i in s i __vl_shrink_part bor end
                not if break end
            again
            s.tries@ cand hfree s hfree
        end
    end
end

# ---------------------------------------------------------------------------
#  Values as text
# ---------------------------------------------------------------------------

#__vl_plain? [*, addr:ptr | len:int] -> [* | flag:flag]
# Whether a string literal can hold the bytes: UTF-8 without control bytes
# other than \n \t \r \0 \e.
word __vl_plain?
    let a n in
        a n utf8_valid? not if 0 ret end
        n for i in
            a i + c@ let b in
                b 32 < b 127 == or if b 10 == b 9 == or b 13 == or b 0 == or b 27 == or not if 0 ret end end
            end
        end
        1
    end
end

#vals_quote [*, sb:ptr | s:str] -> [* | sb:ptr]
# The text as L2 source: a string literal, or one for str_unescape when it
# has bytes a literal cannot hold.
word vals_quote
    let sb a n in
        a n __vl_plain? let plain in
            sb '"' strbuf_append_char drop
            n for i in
                a i + c@ let b in
                    plain b 32 < b 127 >= or not or if
                        b match
                            [10] => "\\n" [9] => "\\t" [13] => "\\r" [0] => "\\0" [27] => "\\e"
                            ['"'] => plain if "\\\"" else "\\\\x22" end
                            ['\\'] => plain if "\\\\" else "\\\\\\\\" end
                            [_] => sb b strbuf_append_char drop "" end
                        # (\n and the like need no second backslash: the literal's own)
                        let e en in sb e en strbuf_append drop end
                    else
                        sb "\\\\x" strbuf_append b 4 shr hex_char strbuf_append_char b 15 band hex_char strbuf_append_char drop
                    end
                end
            end
            sb '"' strbuf_append_char
            plain not if " str_unescape drop" strbuf_append end
        end
    end
end

#__vl_real_text [*, sb:ptr | bits] -> [* | sb:ptr]
# A double as source: its bits for one no literal gives.
word __vl_real_text
    let sb x in
        x fnan? x finf? or x 0x8000000000000000 == or if sb "0x" strbuf_append x strbuf_append_hex ret end
        sb x as float f>str_short strbuf_append
        x as float f>str_short "." contains? x as float f>str_short "e" contains? or not if ".0" strbuf_append end
    end
end

#__vl_name [*, sb:ptr | part:ValPart] -> [* | sb:ptr]
# The name of a struct's local: p.next is p_next.
word __vl_name
    let sb t:ValPart in
        t.name_len@ for i in t.name@ i + c@ dup is_alnum? not if drop '_' end sb swap strbuf_append_char drop end
        sb
    end
end

#__vl_value_text [*, sb:ptr, vs:Vals, c:ptr | i:int] -> [* | sb:ptr]
# One value as source.
word __vl_value_text
    let sb vs:Vals c i in
        vs i vals_part c i _vals_cell @ let t:ValPart v in
            t.kind@ match
                [1] => sb v strbuf_append_int
                [2] => sb v __vl_real_text
                [3] => sb vs.options@ t.opts@ v 3 * + 1 + da_get vs.options@ t.opts@ v 3 * + 2 + da_get strbuf_append
                [4] =>
                    0 t.nopts@ for k in
                        v k shr 1 band if
                            dup if sb " " strbuf_append drop end
                            sb vs.options@ t.opts@ k 3 * + 1 + da_get vs.options@ t.opts@ k 3 * + 2 + da_get strbuf_append drop
                            dup if sb " bor" strbuf_append drop end
                            1 +
                        end
                    end
                    0 == if sb "0" strbuf_append drop end
                    sb
                [8] => sb vs c i vals_bytes_at vals_quote " vals_pipe" strbuf_append
                [_] =>
                    sb vs c i vals_bytes_at vals_quote
                    t.edge@ if " edge_copy" strbuf_append ret end
                    t.kind@ VAL_TEXT == if vs c i vals_changed? else 0 end if " str_copy" strbuf_append end
            end
        end
    end
end

#__vl_shown? [*, vs:Vals, c:ptr | i:int] -> [* | flag:flag]
# A struct of the case that is there and not nil.
word __vl_shown?
    let vs:Vals c i in
        vs i vals_part let t:ValPart in
            t.kind@ VAL_STRUCT != if 0 ret end
            vs c i vals_there? not if 0 ret end
            t.may_nil@ c i _vals_cell @ 0 == and not
        end
    end
end

#__vl_zero? [*, vs:Vals, c:ptr | i:int] -> [* | flag:flag]
# A field that is 0, as new memory has it.
word __vl_zero?
    let vs:Vals c i in
        vs i vals_part ValPart.kind@ let k in
            k VAL_TEXT == k VAL_FD == or if 0 ret end
            k VAL_BYTES == if 0 vs c i vals_bytes_at let a n in n for j in a j + c@ bor end end 0 == ret end
            k VAL_STRUCT == if vs c i __vl_shown? not ret end
            vs c i vals_value 0 ==
        end
    end
end

#__vl_break [* | sb:ptr] -> [* | sb:ptr]
# What is written next goes on a line of its own.
word __vl_break "\n        " strbuf_append end

#__vl_field_text [*, sb:ptr, vs:Vals, c:ptr | i:int] -> [* | sb:ptr]
# The code that writes a field: `p 3 Point.x!`.
word __vl_field_text
    let sb vs:Vals c i in
        vs i vals_part let t:ValPart in
            vs t.owner@ vals_part let o:ValPart in
                sb o __vl_name " " strbuf_append drop
                t.kind@ VAL_BYTES == if
                    sb t.word@ t.word_len@ strbuf_append ".addr " strbuf_append vs c i __vl_value_text " memcpy 2drop" strbuf_append ret
                end
                t.index@ 0 >= if sb t.index@ strbuf_append_int " " strbuf_append drop end
                sb t.kind@ VAL_STRUCT == if t __vl_name else vs c i __vl_value_text end drop
                t.kind@ VAL_TEXT == if
                    sb " let _s:str in " strbuf_append o __vl_name " _s.ptr " strbuf_append t.word@ t.word_len@ strbuf_append "! " strbuf_append
                    o __vl_name " _s.len " strbuf_append t.type@ t.type_len@ strbuf_append "! end" strbuf_append ret
                end
                sb " " strbuf_append t.word@ t.word_len@ strbuf_append t.index@ 0 >= if "![]" else "!" end strbuf_append
            end
        end
    end
end

#vals_source [*, sb:ptr, vs:Vals, c:ptr | call:str] -> [* | sb:ptr]
# The case as source, then CALL (the words that take the values):
# `"ab" 3 find`, and for a struct
#   Point.size alloc as Point let p in
#           p 3 Point.x!
#           p find
#       end
# Fields that are 0 are not written.  When the case is built and the word ran,
# a text it changed is given as a copy (`str_copy`); a part with edge@ 1
# ends where a page starts that no access is allowed to (edge_copy).
word vals_source
    let sb vs:Vals c w wn in
        0 vs vals_len for i in
            vs c i __vl_shown? if
                1 +
                vs i vals_part let t:ValPart in
                    sb t.type@ t.type_len@ strbuf_append t.edge@ if ".size edge_alloc as " else ".size alloc as " end strbuf_append t.type@ t.type_len@ strbuf_append " " strbuf_append drop
                end
            end
        end
        let structs in
            structs if
                sb "let" strbuf_append drop
                vs vals_len for i in vs c i __vl_shown? if sb " " strbuf_append vs i vals_part __vl_name drop end end
                sb " in" strbuf_append drop
            end
            vs vals_len for i in
                vs i vals_part let t:ValPart in
                    vs c i __vl_shown? t.cases@ and if
                        # (a variant's case)
                        c i _vals_cell @ t.may_nil@ if 1 - end dup if
                            sb __vl_break swap let k in t __vl_name " " strbuf_append k strbuf_append_int " !" strbuf_append drop end
                        else drop end
                    end
                    t.owner@ 0 >= if vs c i vals_there? else 0 end if vs c i __vl_zero? not else 0 end if
                        sb __vl_break vs c i __vl_field_text drop
                    end
                end
            end
            structs if sb __vl_break drop end
            vs vals_len for i in
                vs i vals_part let t:ValPart in
                    t.owner@ 0 < if
                        t.kind@ VAL_STRUCT == if vs c i __vl_shown? if sb t __vl_name drop else sb "0" strbuf_append drop end
                        else sb vs c i __vl_value_text drop end
                        sb " " strbuf_append drop
                    end
                end
            end
            sb w wn strbuf_append drop
            structs if sb "\n    end" strbuf_append drop end
        end
        sb
    end
end

#vals_show [*, sb:ptr, vs:Vals, cells:ptr | from:Vals] -> [* | sb:ptr]
# The values the cells are, read from the memory they lead to:
# `rest = "b", n = 3`.  An address in the memory of from's values (0: none)
# is told by their name; another one is no more than "an address".
word vals_show
    let sb vs:Vals cells from in
        0 let k in
            vs vals_len for i in
                vs i vals_part 0 0 let t:ValPart p x in
                    0 t.at!
                    t.owner@ 0 < if
                        cells p! cells 8 + cells!
                        t.kind@ VAL_TEXT == if cells 8 + cells! end
                    else
                        vs t.owner@ vals_part let o:ValPart in
                            o.at@ 0 == if continue end
                            t.of_case@ dup 0 < if drop 1 else o.at@ @ == end not if continue end
                            o.at@ t.offset@ + p!
                        end
                    end
                    k if sb ", " strbuf_append drop end 1 k!
                    sb t.name@ t.name_len@ strbuf_append " = " strbuf_append drop
                    t.kind@ VAL_BYTES == if sb p t.room@ vals_quote drop continue end
                    t.width@ match
                        [8] => p @ [4] => t.lo@ 0 < if p i32@ else p u32@ end [2] => t.lo@ 0 < if p i16@ else p u16@ end
                        [1] => t.lo@ 0 < if p i8@ else p c@ end [_] => p f32@ as int
                    end x!
                    t.kind@ match
                        [2] => sb x __vl_real_text drop
                        [3] =>
                            t.nopts@ for j in
                                vs.options@ t.opts@ j 3 * + da_get x == if
                                    sb vs.options@ t.opts@ j 3 * + 1 + da_get vs.options@ t.opts@ j 3 * + 2 + da_get strbuf_append drop
                                    break
                                end
                                j 1 + t.nopts@ == if sb x strbuf_append_int drop end
                            end
                        [5] =>
                            t.owner@ 0 < if p 8 + else p t.offset@ - t.len_at@ + end @ let n in
                                x 0 == n 0 == and if sb "0 0" strbuf_append drop
                                elif n 0 < if sb "an address " strbuf_append n strbuf_append_int drop
                                else sb x n vals_quote drop end
                            end
                        [7] =>
                            x 0 == if sb "0" else sb t.type@ t.type_len@ end strbuf_append drop
                            x t.at!
                        [9] =>
                            from if from x vals_owner else -1 end let w in
                                w 0 >= if
                                    from w vals_part let u:ValPart in
                                        sb u.name@ u.name_len@ strbuf_append "+" strbuf_append x u.at@ - strbuf_append_int drop
                                    end
                                elif x 0x100000000 >= x 0x800000000000 < and if sb "an address" strbuf_append drop
                                else sb x strbuf_append_int drop end
                            end
                        [_] => sb x strbuf_append_int drop
                    end
                end
            end
        end
        sb
    end
end

#edge_alloc [* | size:int] -> [* | p:ptr]
# Zeroed bytes that end (but for up to 7) where a page starts that no access
# is allowed to, for a test: what reads or writes past them crashes.
word edge_alloc
    let n in
        n __VL_PAGE 1 - + __VL_PAGE / __VL_PAGE * dup __VL_PAGE + map_alloc let room p in
            p room + __VL_PAGE 0 syscall.mprotect drop
            p room + n 7 + -8 band -
        end
    end
end

#edge_copy [* | s:str] -> [* | s:str]
# A copy of the text that ends right there.
word edge_copy
    let a n in
        n 7 + -8 band edge_alloc n 7 + -8 band + n - let p in
            n if p a n memcpy 2drop end
            p n
        end
    end
end

# ---------------------------------------------------------------------------
#  From kinds (at compile time)
# ---------------------------------------------------------------------------
# What is being described is a map: "text" the source so far, "types" the
# program's types by name, "for" who takes the values (a name, for messages),
# "notes" a list of notes, "count" the parts so far, "lenient" (what a word
# leaves: a cell nobody knows is no error), "error" the first error (nil:
# none).

#_vals-get [*, map | key] -> [* | value]
word _vals-get map-get drop end
compile-only

#__vl-emit [*, ctx | text] -> [*]
word __vl-emit let c t in c "text" c "text" _vals-get t string-append " " string-append map-set drop end end
compile-only

#__vl-fail [*, ctx | message] -> [*]
word __vl-fail let c m in c "error" _vals-get nil? if c "error" m map-set drop end end end
compile-only

#_vals-quote [* | text] -> [* | literal]
# The text as a string literal.
word _vals-quote
    "\\" "\\\\" string-replace "\"" "\\\"" string-replace "\n" "\\n" string-replace "\t" "\\t" string-replace
    "\r" "\\r" string-replace "\0" "\\0" string-replace "\e" "\\e" string-replace
    "\"" swap string-append "\"" string-append
end
compile-only

#__vl-put [*, ctx, name, args, word | place] -> [*]
# One part: `"name" args word place`.
word __vl-put
    let c name args w place in
        c "count" c "count" _vals-get 1 + map-set drop
        c "count" _vals-get 1000 > if c "the values of " c "for" _vals-get string-append " have too many parts" string-append __vl-fail ret end
        c name _vals-quote " " string-append args string-append w string-append " " string-append place string-append __vl-emit
    end
end
compile-only

#__vl-address? [* | name] -> [* | flag]
# A name that says address, for one without a kind.
word __vl-address?
    let n in
        "addr ptr buf p" " " string-split n list-contains?
        n "_addr" string-ends-with? or n "_ptr" string-ends-with? or n "_buf" string-ends-with? or
    end
end
compile-only

#__vl-form [* | kind] -> [* | form]
# "int", "ptr", "float", "text", "fd", "tuple", "enum", "bits", "pointer",
# "any" or "" (there is no such kind), through the kinds a kind is over.
word __vl-form
    let k in
        begin
            k nil? if "any" ret end
            k "str" string-equal? if "text" ret end
            k "Fd" string-equal? if "fd" ret end
            k ct-kind-info let i in
                i nil? if "" ret end
                i "form" _vals-get "distinct" string-equal? not if i "form" _vals-get ret end
                i "base" _vals-get k!
            end
        again
    end
end
compile-only

#_vals-pair? [*, first | second] -> [* | flag]
# Whether two items or fields ([name, kind] each) are an address and the
# length of a text there: `addr len`, `addr2 len2`, `s_addr s_len`, `s s_len`,
# `a alen`, `text len`.
word _vals-pair?
    let a b in
        a 1 list-get __vl-form let f in
            f "ptr" string-equal? f "any" string-equal? or not if 0 ret end
        end
        b 1 list-get __vl-form let f in
            f "int" string-equal? f "any" string-equal? or not if 0 ret end
        end
        b 1 list-get dup nil? if drop 0 else dup "flag" string-equal? swap "byte" string-equal? or end if 0 ret end
        a 0 list-get b 0 list-get let n m in
            n "addr" string-starts-with? if
                m "len" n 4 n string-length string-slice string-append string-equal? if 1 ret end
            end
            n "_addr" string-ends-with? if n 0 n string-length 5 - string-slice else n end
            let stem in
                m stem "_len" string-append string-equal? if 1 ret end
                m stem "len" string-append string-equal? if 1 ret end
            end
            m "len" string-equal? "buf src dst data s str text bytes ptr p" " " string-split n list-contains? and
        end
    end
end
compile-only

#__vl-options [*, ctx | type] -> [*]
# The members of an enum or a bits type.
word __vl-options
    let c t in
        t "fields" _vals-get let fs in
            fs list-length for i in
                fs i list-get let f in
                    c f "value" _vals-get int>string " " string-append
                    t "name" _vals-get "." string-append f "name" _vals-get string-append _vals-quote string-append " vals_option" string-append __vl-emit
                end
            end
        end
    end
end
compile-only

#__vl-untyped [*, ctx | name] -> [*]
# The note about a cell without a kind.
word __vl-untyped
    let c name in
        c "notes" _vals-get "`" name string-append "` has no kind: it is given integers (write `" string-append name string-append ":int`, or its kind)" string-append list-append drop
    end
end
compile-only

#__vl-kind [*, ctx, name, kind, place | chain] -> [*]
# The part (or parts) of a value of the kind; chain is a list of the structs
# it is in.
word __vl-kind
    let c name kind place chain in
        kind __vl-form let form in
            form "text" string-equal? if c name "" "vals_text" place __vl-put ret end
            form "fd" string-equal? if c name "" c "lenient" _vals-get if "vals_any" else "vals_fd" end place __vl-put ret end
            form "int" string-equal? if
                kind "flag" string-equal? if "0 1 " elif kind "byte" string-equal? if "0 255 " else "-9223372036854775808 9223372036854775807 " end
                let limits in c name limits "vals_int" place __vl-put end
                ret
            end
            form "float" string-equal? if c name "" "vals_float" place __vl-put ret end
            form "any" string-equal? if
                c "lenient" _vals-get if c name "" "vals_any" place __vl-put ret end
                name "." string-split list-last __vl-address? if c name "a cell without a kind that is named as an address" __vl-refuse ret end
                c name "-9223372036854775808 9223372036854775807 " "vals_int" place __vl-put
                c name __vl-untyped
                ret
            end
            form "tuple" string-equal? if
                kind ct-kind-info "parts" _vals-get let ks in
                    ks list-length for i in c name "." string-append i int>string string-append ks i list-get place chain __vl-kind end
                end
                ret
            end
            # (a type of the program's)
            kind let k in
                begin
                    c "types" _vals-get k map-get if
                        c name rot place chain __vl-type ret
                    end drop
                    k ct-kind-info let i in
                        i nil? if break end
                        i "form" _vals-get "distinct" string-equal? not if break end
                        i "base" _vals-get k!
                    end
                again
            end
            c "lenient" _vals-get if c name "" "vals_any" place __vl-put ret end
            kind "WordAddr" string-equal? kind "Quot" string-equal? or if
                c "cannot make values for `" name string-append "` of " string-append c "for" _vals-get string-append ": it is a word to call. Write a word that takes the rest, gives a word of yours for `" string-append name string-append "` and calls this one" string-append __vl-fail ret
            end
            form "ptr" string-equal? if c name "a plain ptr" __vl-refuse ret end
            kind "*" string-ends-with? if c name "a " kind string-append ", the address of a cell with an address" string-append __vl-refuse ret end
            c name "a " kind string-append ", whose fields are not known" string-append __vl-refuse
        end
    end
end
compile-only

#__vl-refuse [*, ctx, name | what] -> [*]
# The error for an address nobody knows the size of.
word __vl-refuse
    let c name what in
        c "cannot make values for `" name string-append "` of " string-append c "for" _vals-get string-append ": it is " string-append what string-append
        name "." string-contains? if
            ", and nobody knows how many bytes are there. Give the field its type (`Point*`), or write a word that takes the parts (`s:str`), makes the struct and calls this one"
        else
            ", and nobody knows how many bytes are there. Write `" name string-append ":str` for a text or a buffer with its length, a struct's name (`" string-append name string-append ":Point`), or a word that takes those and calls this one" string-append
        end
        string-append __vl-fail
    end
end
compile-only

#__vl-type [*, ctx, name, type, place | chain] -> [*]
# A value of a struct, variant, union, enum or bits type.
word __vl-type
    let c name t place chain in
        t "form" _vals-get t "name" _vals-get let form ty in
            form "enum" string-equal? if c name "" "vals_choice" place __vl-put c t __vl-options ret end
            form "bits" string-equal? if c name "" "vals_bits" place __vl-put c t __vl-options ret end
            # (a list of itself: some long, then nil)
            0 chain list-length for i in chain i list-get ty string-equal? + end let seen in
                seen 3 >= if ret end
                c name ty _vals-quote " " string-append t "size" _vals-get int>string string-append " " string-append
                place "" string-equal? c "lenient" _vals-get not and if "0" else "1" end string-append " " string-append "vals_struct" place __vl-put
            end
            chain list-clone ty list-append let inner in
                c "vals_open" __vl-emit
                form "cunion" string-equal? if
                    # (its bytes: nothing says which field it holds)
                    c name ".bytes" string-append t "size" _vals-get int>string " " string-append "vals_bytes"
                    "0 1 " ty "." string-append t "fields" _vals-get 0 list-get "name" _vals-get string-append _vals-quote string-append " vals_in" string-append __vl-put
                elif form "variant" string-equal? if
                    t "fields" _vals-get let cs in
                        cs list-length for i in
                            cs i list-get let k in
                                c i int>string " vals_case_of" string-append __vl-emit
                                k "fields" map-get not if drop list-new end let fs in
                                    fs list-length for j in
                                        fs j list-get let f in
                                            c name "." string-append f "name" _vals-get string-append f "kind" map-get not if drop nil end
                                            dup nil? not if dup "" string-equal? if drop nil end end
                                            j 1 + 8 * int>string " 8 " string-append
                                            ty "." string-append k "name" _vals-get string-append "." string-append f "name" _vals-get string-append _vals-quote string-append " vals_in" string-append
                                            inner __vl-kind
                                        end
                                    end
                                end
                            end
                        end
                    end
                else
                    c t name ty 0 inner __vl-fields
                end
                c "vals_end" __vl-emit
            end
        end
    end
end
compile-only

#__vl-item [* | field] -> [* | item]
# A field as [name, kind].
word __vl-item
    let f in
        list-new f "name" _vals-get list-append
        f "holds" map-get if "value" string-equal? else drop 1 end if f "kind" map-get not if drop nil end else "bytes" end
        dup nil? not if dup "" string-equal? if drop nil end end
        list-append
    end
end
compile-only

#__vl-range [* | field] -> [* | text]
# The numbers an integer field holds.
word __vl-range
    let f in
        f "size" _vals-get f "count" map-get not if drop 1 end 1 max / let size in
            f "signed?" map-get not if drop 1 end
            size 8 >= if drop "-9223372036854775808 9223372036854775807 " ret end
            1 size 8 * shl let all in
                if 0 all 2 / - int>string " " string-append all 2 / 1 - else "0 " all 1 - end
                int>string string-append " " string-append
            end
        end
    end
end
compile-only

#__vl-field [*, ctx, field, name, word, offset, size | chain] -> [*]
# A field that is one value, or one element of an array.
word __vl-field
    let c f name w off size chain in
        off int>string " " string-append
        f "type" map-get not if drop "" end "f32" string-equal? if "-4" else size int>string end string-append " " string-append
        w _vals-quote string-append " vals_in " string-append
        let place in
            f "type" map-get not if drop "" end string-strip "*" string-ends-with? if
                # (T*)
                f "type" _vals-get string-strip dup 0 swap string-length 1 - string-slice string-strip let ty in
                    c "types" _vals-get ty map-get if let t in c name t place chain __vl-type end ret end drop
                    c name "ptr" place chain __vl-kind
                end
                ret
            end
            f __vl-item 1 list-get let kind in
                kind nil? c "lenient" _vals-get not and if
                    name "." string-split list-last __vl-address? if c name "a cell without a type that is named as an address" __vl-refuse ret end
                    c name __vl-untyped "int" kind!
                end
                kind __vl-form "int" string-equal? kind nil? if 0 else kind "flag" string-equal? end not and if
                    c name f __vl-range "vals_int" place __vl-put ret
                end
                c name kind place chain __vl-kind
            end
        end
    end
end
compile-only

#__vl-fields [*, ctx, type, name, word, base | chain] -> [*]
# The fields of a struct at offset base of the open one.
word __vl-fields
    let c t name w base chain in
        t "fields" _vals-get 0 let fs i in
            while i fs list-length < do
                fs i list-get let f in
                    name "." string-append f "name" _vals-get string-append w "." string-append f "name" _vals-get string-append
                    base f "offset" _vals-get + f "size" _vals-get
                    f "array?" map-get not if drop 0 end if f "count" _vals-get else -1 end
                    f "holds" map-get not if drop "value" end
                    let n fw off size count holds in
                        # (an address and a length)
                        count 0 < i 1 + fs list-length < and if
                            f __vl-item fs i 1 + list-get __vl-item _vals-pair? if
                                fs i 1 + list-get let g in
                                    c n "" "vals_text"
                                    off int>string " 8 " string-append fw _vals-quote string-append " vals_in " string-append
                                    base g "offset" _vals-get + int>string string-append " " string-append
                                    w "." string-append g "name" _vals-get string-append _vals-quote string-append " vals_len_at" string-append
                                    __vl-put
                                end
                                i 2 + i! continue
                            end
                        end
                        count 0 >= f __vl-item 1 list-get __vl-form "int" string-equal? f __vl-item 1 list-get __vl-form "float" string-equal? or and count 4 > and
                        holds "bytes" string-equal? or if
                            size 0 > if
                                c n size int>string " " string-append "vals_bytes" off int>string " 1 " string-append fw _vals-quote string-append " vals_in" string-append __vl-put
                            end
                        elif holds "struct" string-equal? if
                            c "types" _vals-get f "type" _vals-get string-strip map-get not if
                                drop c n "a struct that is not known" __vl-refuse
                            else
                                let u in
                                    u "form" _vals-get "cunion" string-equal? count 0 >= or if
                                        c n size int>string " " string-append "vals_bytes" off int>string " 1 " string-append fw _vals-quote string-append " vals_in" string-append __vl-put
                                    else
                                        c u n fw off chain __vl-fields
                                    end
                                end
                            end
                        elif count 0 >= if
                            count for j in
                                c f n "[" string-append j int>string string-append "]" string-append fw off size count / j * + size count / chain __vl-field
                                c j int>string " vals_elem" string-append __vl-emit
                            end
                        else
                            c f n fw off size chain __vl-field
                        end
                    end
                end
                i 1 + i!
            end
        end
    end
end
compile-only

#_vals-side [* | text] -> [* | items]
# The items of one side of an effect, `[*, a:int | b]`: [name, kind] each
# (kind nil: none); nil when their number varies (`args ...`).
word _vals-side
    string-strip let s in
        s "[" string-starts-with? s "]" string-ends-with? and not if nil ret end
        s "..." string-contains? if nil ret end
        s 1 -1 string-slice "|" "," string-replace "," string-split list-new let parts out in
            parts list-length for i in
                parts i list-get string-strip let item in
                    item "" string-equal? item "*" string-equal? or if continue end
                    item ":" string-split let p in
                        out list-new p 0 list-get string-strip list-append
                        p list-length 1 > if p 1 p list-length list-slice ":" string-join string-strip else nil end list-append
                        list-append drop
                    end
                end
            end
            out
        end
    end
end
compile-only

#_vals-describe [*, items, who | lenient] -> [* | ctx]
# The source that describes values of the items ("text", starting with
# "MAX vals_new"), the "error" (nil: none) and the "notes".  lenient is for
# what a word leaves.
word _vals-describe
    let items who lenient in
        map-new ct-program-types let ts l in
            l list-length for i in ts l i list-get dup "name" _vals-get swap map-set drop end
            map-new "types" ts map-set
        end
        "text" "" map-set "for" who map-set "notes" list-new map-set "count" 0 map-set "lenient" lenient map-set "error" nil map-set
        let c in
            0 let i in
                while i items list-length < do
                    items i list-get let it in
                        i 1 + items list-length < if it items i 1 + list-get _vals-pair? else 0 end if
                            c it 0 list-get "" "vals_text" "" __vl-put
                            i 1 + i!
                        else
                            it 1 list-get dup nil? if drop 0 else ".." string-contains? end if
                                # (NAME:LO..HI)
                                it 1 list-get ".." string-split let r in
                                    c it 0 list-get r 0 list-get " " string-append r 1 list-get string-append " " string-append "vals_int" "" __vl-put
                                end
                            else
                                c it 0 list-get it 1 list-get "" list-new __vl-kind
                            end
                        end
                    end
                    i 1 + i!
                end
            end
            c
        end
    end
end
compile-only

#values [*] -> [* | vs:Vals]
# `values ( NAME:KIND ... )`: what makes values of the kinds, for texts of at
# most 256 bytes (vs.max_text@).
word values
    ct-parser-consume let tok in
        tok token-lexeme "(" string-equal? not if "values: ( expected: values ( n:int s:str )" ct-parser-error end
        "[*" let text in
            begin
                ct-parser-eof? if "values: the list has no )" ct-parser-error end
                ct-parser-consume token-lexeme let t in
                    t ")" string-equal? if break end
                    t "," string-equal? not if text "," string-append t string-append text! end
                end
            again
            text "]" string-append _vals-side "values ( ... )" 0 _vals-describe let c in
                c "error" _vals-get nil? not if c "error" _vals-get ct-parser-error end
                c "notes" _vals-get let ns in ns list-length for i in ns i list-get ct-diagnostic-note end end
                "256 vals_new " c "text" _vals-get string-append "<values.sl>" ct-tokenizer-run ct-parser-inject
            end
        end
    end
end
immediate compile-only
