# web/hpack - the headers of HTTP/2, packed and unpacked (RFC 7541)
#
#   4096 hpack_new let t:HpackTable in      # one for each direction of a connection
#       t sb ":status" "200" HpackKeep.keep hpack_put    # a header at the end of a string buffer
#   end
#
#   r hpack_begin                           # an HpackReader: its table, text, memory and
#   while r hpack_next do r.name@ r.value@ ... end      # most are set before
#   r.wrong@                                # 1: this was no HPACK, the connection is of no more use
#
# Both sides keep the headers sent before in a table, and say only which one they
# mean when it comes again.  Texts are in a Huffman code when that is shorter.
#
# What a client sends is not trusted: a table is never larger than it may be, a
# number too large ends the reading, and what a few bytes stand for is not copied
# once it is more than `most`.

import ../stdlib.sl
import ../lang/enum.sl
import ../hma.sl
import ../arena.sl
import ../str.sl
import ../strbuf.sl
import ../lang/short_circuit.sl

# ---------------------------------------------------------------------------
#  The Huffman code
# ---------------------------------------------------------------------------

# How many bits the code of each byte has, and of the end's (256): 'A' is 5.  The
# codes follow from that: the shorter ones first, those of one length in order.
const __HPACK_BITS "ISXXXXXXXTZXXZXXXXXXXXZXXXXXXXXXBFFHIBDGFFDGDBBBAAABBBBBBBCDKBHFIBCCCCCCCCCCCCCCCCCCCCCCDCDIOIJBKABABABBBACCBBBABCBAABCCCCCKGJIXPRPPRRRSRSSSSSTSTTRSTSSSSQRSRSSTRQPRRSSQSRRTQRSSQQRQSRSSPRRRSRRSVVPORSRUVVVWWVTUOQVWWVWTQQVVXWWWPTPQRQQSRRUUTTVSVWVVWWWWWXWWWWWVZ"
const __HPACK_END 256

struct __Huffman
    field codes u32 257
    field bits u8 257
    field symbols u16 257       # in the order of their codes
    field first i64 32          # of each length: the first code,
    field from i64 32           # where its symbol is,
    field limit i64 32          # and the first code after them, as if it had 32 bits
    field short u16 256         # by the next 8 bits: the symbol whose code they begin with, and
                                # 256 times its bits; 0 when it has more than 8
end

global __huffman_made:__Huffman

[*] -> [* | h:__Huffman]
word __huffman
    __huffman_made@ dup if ret end drop
    __Huffman.size halloc as __Huffman 0 0 let h:__Huffman code n in
        32 for bits in
            bits code h.first![]
            bits n h.from![]
            257 for c in
                __HPACK_BITS drop c + u8@ 'A' - 5 + bits == if
                    c code h.codes![]  c bits h.bits![]  n c h.symbols![]
                    bits 8 <= if 1 8 bits - shl for k in code 8 bits - shl k + bits 256 * c + h.short![] end end
                    1 code+!  1 n+!
                end
            end
            bits code 32 bits - shl h.limit![]
            code 2 * code!
        end
        h __huffman_made!
        h
    end
end

# How many bytes the text has in the code.
[* | text:str] -> [* | n:int]
word __huffman_len
    __huffman 0 let text:str h:__Huffman bits in
        text.len for i in text.ptr i + u8@ h.bits@[] bits+! end
        bits 7 + 8 /
    end
end

# The text in the code at the end of the buffer; coded: how many bytes that makes.
[*, sb:ptr, text:str | coded:int] -> [* | sb:ptr]
word __huffman_put
    __huffman 0 0 let sb text:str coded h:__Huffman have n in
        # (four bytes at a time are written, the last ones too)
        sb coded 8 + strbuf_reserve strbuf_str + let to in
            text.len for i in
                text.ptr i + u8@ let c in
                    c h.bits@[] let bits in have bits shl c h.codes@[] bor have!  bits n+! end
                end
                n 32 >= if -32 n+!  to have n shr 0xffffffff band be32!  4 to+! end
            end
            # (the rest of the last byte is ones, as the end's code begins)
            n if to have 32 n - shl 1 32 n - shl 1 - bor 0xffffffff band be32! end
        end
        sb 8 + coded +!
        sb
    end
end
wrapping

# The text that the bytes stand for, at the end of the buffer; 0 when they are none.
[*, sb:ptr | text:str] -> [*, sb:ptr | ok:bool]
word __huffman_get
    __huffman 0 0 let sb text:str h:__Huffman have n in
        # (no code has less than 5 bits)
        sb text.len 2 * strbuf_reserve strbuf_str + text.ptr text.ptr text.len + let to p e in
            begin
                # (`have` holds n bits not used yet, and used ones above them)
                while n 30 < p e < and do have 8 shl p u8@ bor have!  8 n+!  1 p+! end
                while n 8 >= do
                    have n 8 - shr 255 band h.short@[] let x in
                        x 0 == if break end
                        to x u8!  1 to+!
                        x 8 shr neg n+!
                    end
                end
                n 30 < p e < and if continue end
                n 5 < if break end
                # (one with more bits, or what is left; what is not there is taken as ones: the
                # end's code, which fits nothing)
                n 32 >= if have n 32 - shr else have 32 n - shl 1 32 n - shl 1 - bor end 0xffffffff band let next in
                    5 let bits in
                        while next bits h.limit@[] >= and-if bits 30 < end do 1 bits+! end
                        bits n > if break end
                        next 32 bits - shr bits h.first@[] - bits h.from@[] + h.symbols@[] let c in
                            c __HPACK_END == if sb 0 ret end
                            to c u8!  1 to+!
                        end
                        bits neg n+!
                    end
                end
            again
            sb 8 + to sb strbuf_data - !
        end
        # (less than a byte is left, and all of it ones)
        1 n shl 1 - let rest in sb n 8 < have rest band rest == and end
    end
end
wrapping

# ---------------------------------------------------------------------------
#  The tables
# ---------------------------------------------------------------------------

# The headers both sides know from the start, 1 to 61.
const __HPACK_KNOWN ":authority
:method GET
:method POST
:path /
:path /index.html
:scheme http
:scheme https
:status 200
:status 204
:status 206
:status 304
:status 400
:status 404
:status 500
accept-charset
accept-encoding gzip, deflate
accept-language
accept-ranges
accept
access-control-allow-origin
age
allow
authorization
cache-control
content-disposition
content-encoding
content-language
content-length
content-location
content-range
content-type
cookie
date
etag
expect
expires
from
host
if-match
if-modified-since
if-none-match
if-range
if-unmodified-since
last-modified
link
location
max-forwards
proxy-authenticate
proxy-authorization
range
referer
refresh
retry-after
server
set-cookie
strict-transport-security
transfer-encoding
user-agent
vary
via
www-authenticate"
const __HPACK_KNOWN_N 61

struct HpackField
    field name str
    field value str
end

global __hpack_known_made

# Where the headers of a name are looked for, of 64 places.
[* | name:str] -> [* | i:int]
inline word __hpack_place
    let name:str in name.len if name.ptr name.len + 1 - u8@ 24 * name.len + 63 band else 0 end end
end

# The n headers that a text has a line each of, and behind them 64 bytes, for each place the
# number (from 1) of the first one that is there, and for each of them the number of the next (0:
# none).
[*, lines:str | n:int] -> [* | all:ptr]
word __hpack_known_read
    dup HpackField.size * 65 + over + halloc let lines:str n all in
        n for k in
            lines '\n' cut_char lines! ' ' cut_char
            all k HpackField.size * + as HpackField let f:HpackField in f.value! f.name! end
        end
        all n HpackField.size * + let first in
            first 65 n + memzero
            # (from the last to the first, so that they come in order)
            n for i in
                n i - let k in
                    all k 1 - HpackField.size * + as HpackField HpackField.name@ __hpack_place first + let at in
                        first 64 + k + at u8@ u8!
                        at k u8!
                    end
                end
            end
        end
        all
    end
end

# The i-th (from 0) of n headers that a text has a line each of; `made` is a global where
# they are kept once they are made.  qpack.sl has others.
[*, i:int, lines:str, n:int | made:ptr] -> [* | f:HpackField]
word _hpack_known
    let i lines:str n made in
        made @ 0 == if made lines n __hpack_known_read ! end
        made @ i HpackField.size * + as HpackField
    end
end

# The number (from 1) of the header among them and 1, or of the first with its name and 0; 0 and
# 0 without any.
[*, name:str, value:str, lines:str, n:int | made:ptr] -> [*, i:int | whole:bool]
word _hpack_known_find
    0 let name:str value:str lines:str n made same in
        made @ 0 == if made lines n __hpack_known_read ! end
        made @ dup n HpackField.size * + let all first in
            first name __hpack_place + u8@ let i in
                while i do
                    all i 1 - HpackField.size * + as HpackField let f:HpackField in
                        f.name@ name streq if
                            f.value@ value streq if i 1 ret end
                            same 0 == if i same! end
                        end
                    end
                    first 64 + i + u8@ i!
                end
            end
        end
        same 0
    end
end

[* | i:int] -> [* | f:HpackField]
inline word __hpack_known __HPACK_KNOWN __HPACK_KNOWN_N __hpack_known_made _hpack_known end

# What an entry counts beside its texts.
const __HPACK_ENTRY 32
# A table has no more than this, whatever the other side would allow.
const HPACK_TABLE_MOST 4096
const __HPACK_ROOM 128          # HPACK_TABLE_MOST / __HPACK_ENTRY

struct HpackTable
    field most i64              # how large it may be now,
    field limit i64             # and may be made
    field size i64
    field count i64
    field newest i64            # its place in the ring
    field ring HpackField 128   # each in a block of its own, the name first
    field told i64              # for the side that packs: the size to tell first, -1: none,
    field least i64             # and the smallest it had since the last one told
end

# most: how large the table may be, at most HPACK_TABLE_MOST.
[* | most:int] -> [* | own t:HpackTable]
word hpack_new
    0 max HPACK_TABLE_MOST min HpackTable.size halloc as HpackTable let most t:HpackTable in
        t HpackTable.size memzero
        most t.most! most t.limit! -1 t.told!
        t
    end
end

# The entry i of the table, 0 the newest.
[*, t:HpackTable | i:int] -> [* | f:HpackField]
word __hpack_entry let t:HpackTable i in t.newest@ i - __HPACK_ROOM 1 - band t.ring[] end end

[* | f:HpackField] -> [* | n:int]
word __hpack_counts let f:HpackField in f.name@ nip f.value@ nip + __HPACK_ENTRY + end end

# Takes the oldest out until so much is free below `most`.
[*, t:HpackTable | n:int] -> [*]
word __hpack_evict
    let t:HpackTable n in
        while t.count@ 0 > t.size@ n + t.most@ > and do
            t t.count@ 1 - __hpack_entry let f:HpackField in
                t.size@ f __hpack_counts - t.size!
                f.name@ drop hfree
            end
            t.count@ 1 - t.count!
        end
    end
end

[* | own t:HpackTable] -> [*]
word hpack_free
    let t:HpackTable in
        t.count@ for i in t i __hpack_entry HpackField.name@ drop hfree end
        t hfree
    end
end

[*, t:HpackTable | most:int] -> [*]
word __hpack_resize let t:HpackTable most in most t.most! t 0 __hpack_evict end end

# The header as the newest one.  One that is too large for the table empties it.
[*, t:HpackTable, name:str | value:str] -> [*]
word __hpack_add
    let t:HpackTable name:str value:str in
        name.len value.len + __HPACK_ENTRY + let n in
            # (its name may be of an entry that goes now: it is copied first)
            name.len value.len + 1 max halloc let text in
                text name memcpy 2drop
                text name.len + value memcpy 2drop
                t n __hpack_evict
                n t.most@ > if text hfree ret end
                t.newest@ 1 + __HPACK_ROOM 1 - band t.newest!
                t.newest@ t.ring[] let f:HpackField in
                    text name.len f.name!  text name.len + value.len f.value!
                end
                t.count@ 1 + t.count!  t.size@ n + t.size!
            end
        end
    end
end

# The header a number stands for, 0 when there is none.
[*, t:HpackTable | i:int] -> [* | f:HpackField|0]
word __hpack_at
    let t:HpackTable i in
        i 1 < if 0 as HpackField ret end
        i __HPACK_KNOWN_N <= if i 1 - __hpack_known ret end
        i __HPACK_KNOWN_N - 1 - let k in
            k t.count@ >= if 0 as HpackField else t k __hpack_entry end
        end
    end
end

# ---------------------------------------------------------------------------
#  Unpacking
# ---------------------------------------------------------------------------

struct HpackReader
    field table HpackTable*
    field text str              # what is still to be read
    field memory ptr            # an arena: where names and values go
    field most i64              # how much they may be in all, each with 32 bytes more
    field name str              # hpack_next's
    field value str
    field taken i64             # so much they were
    field much bool             # it was more than `most`: what came after is not told
    field wrong bool
    field begun bool            # a header was read: no table size may come any more
    field work ptr              # a string buffer
end

# Gives back what the reader needed; what it told stays.
[* | r:HpackReader] -> [*]
word hpack_end let r:HpackReader in r.work@ if r.work@ strbuf_free 0 as ptr r.work! end end end

# A number whose first `bits` bits are in the byte that comes next; -1 when it is none.
[*, r:HpackReader | bits:int] -> [* | n:int]
word _hpack_number
    let r:HpackReader bits in
        r.text@ let s:str in
            s.len 0 == if -1 ret end
            1 bits shl 1 - let mask in
                s.ptr u8@ mask band let n in
                    1 s.ptr+! -1 s.len+!
                    n mask == if
                        0 let shift in
                            begin
                                s.len 0 == shift 28 > or if -1 ret end
                                s.ptr u8@ let c in
                                    1 s.ptr+! -1 s.len+!
                                    c 127 band shift shl n+!
                                    7 shift+!
                                    c 128 < if break end
                                end
                            again
                        end
                    end
                    s r.text!
                    n
                end
            end
        end
    end
end

# A text whose length begins with `bits` bits, behind the one that says whether it is
# in the code: 0 when it is none.  It is good until the next one is read, or, if that is
# asked for as the `second`, the one after.
[*, r:HpackReader, bits:int | second:bool] -> [*, text:str | ok:bool]
word _hpack_text
    let r:HpackReader bits second in
        r.text@ nip 0 == if "" 0 ret end
        r.text@ drop u8@ 1 bits shl band let coded in
            r bits _hpack_number r.text@ let n s:str in
                n 0 < n s.len > or if "" 0 ret end
                s.ptr n + s.len n - r.text!
                s.ptr n coded not if 1 ret end
                r.work@ 0 == if 512 strbuf_new r.work! end
                # (the name before it stays in the buffer)
                second not if r.work@ strbuf_reset drop end
                r.work@ strbuf_len let from in
                    r.work@ rot rot __huffman_get let ok in
                        r.work!
                        r.work@ strbuf_data from + r.work@ strbuf_len from - ok
                    end
                end
            end
        end
    end
end

# The header is the one to tell; 1.
[*, r:HpackReader, name:str | value:str] -> [* | more:bool]
word _hpack_tell
    let r:HpackReader name:str value:str in
        name.len value.len + __HPACK_ENTRY + r.taken@ + r.taken!
        r.taken@ r.most@ > if 1 r.much! end
        r.much@ if "" r.name! "" r.value!
        else r.memory@ name arena_strdup r.name!  r.memory@ value arena_strdup r.value! end
        1
    end
end

# Reads the next header: 0 when there is no more, or it is wrong.  When `much` is
# set it goes on (the table has to be kept), with empty names.
[* | r:HpackReader] -> [* | more:bool]
word hpack_next
    let r:HpackReader in
        begin
            r.wrong@ r.text@ nip 0 == or if r hpack_end 0 ret end
            r.text@ drop u8@ let c in
                c 128 band if
                    1 r.begun!
                    r.table@ r 7 _hpack_number __hpack_at let f:HpackField in
                        f 0 == if 1 r.wrong! continue end
                        r f.name@ f.value@ _hpack_tell ret
                    end
                end
                c 0xe0 band 0x20 == if
                    # (a new size: only before the headers)
                    r 5 _hpack_number let n in
                        n 0 < n r.table@ HpackTable.limit@ > or r.begun@ or if 1 r.wrong! continue end
                        r.table@ n __hpack_resize
                    end
                    continue
                end
                1 r.begun!
                r c 64 band if 6 else 4 end _hpack_number let i in
                    i 0 < if 1 r.wrong! continue end
                    "" let name:str in
                        0 let coded_name in
                            i if
                                r.table@ i __hpack_at let f:HpackField in
                                    f 0 == if 1 r.wrong! continue end
                                    f.name@ name!
                                end
                            else
                                r 7 0 _hpack_text not if 2drop 1 r.wrong! continue end name!
                                r.work@ and-if name.ptr r.work@ strbuf_data == end coded_name!
                            end
                            r 7 coded_name _hpack_text not if 2drop 1 r.wrong! continue end let value:str in
                                # (the buffer may have moved when the value came behind the name)
                                coded_name if r.work@ strbuf_data name.ptr! end
                                c 64 band if
                                    r.table@ name value __hpack_add
                                    # (the name may have been of an entry that is gone now)
                                    r.table@ HpackTable.count@ if
                                        i if r.table@ 0 __hpack_entry HpackField.name@ name! end
                                    end
                                end
                                r name value _hpack_tell ret
                            end
                        end
                    end
                end
            end
        again
    end
end

# ---------------------------------------------------------------------------
#  Packing
# ---------------------------------------------------------------------------

# The other side allows a table of this size: ours is made as large, up to
# HPACK_TABLE_MOST, and it is told so with the next header.
[*, t:HpackTable | most:int] -> [*]
word hpack_limit
    0 max HPACK_TABLE_MOST min let t:HpackTable most in
        most t.most@ != if
            t most __hpack_resize
            # (made smaller and larger again, both have to be told)
            t.told@ 0 >= if t.least@ most min else most end t.least!
            most t.told!
        end
    end
end

# A number of which the first `bits` bits go into a byte that has `first` in the others.
[*, sb:ptr, first:int, bits:int | n:int] -> [* | sb:ptr]
word _hpack_put_number
    1 2 pick shl 1 - let sb first bits n mask in
        n mask < if sb first n bor strbuf_append_char ret end
        sb first mask bor strbuf_append_char sb!
        mask neg n+!
        while n 128 >= do
            sb n 127 band 128 bor strbuf_append_char sb!
            n 7 shr n!
        end
        sb n strbuf_append_char
    end
end

# A text whose length has `bits` bits in the first byte, which has `first` in the others.
[*, sb:ptr, first:int, bits:int | text:str] -> [* | sb:ptr]
word _hpack_put_text
    2dup __huffman_len let sb first bits text:str coded in
        coded text.len < if sb first 1 bits shl bor bits coded _hpack_put_number text coded __huffman_put
        else sb first bits text.len _hpack_put_number text strbuf_append end
    end
end

# The number of the header in the tables and 1, or of one with its name and 0;
# 0 and 0 without any.
[*, t:HpackTable, name:str | value:str] -> [*, i:int | whole:bool]
word __hpack_find
    0 let t:HpackTable name:str value:str same in
        name value __HPACK_KNOWN __HPACK_KNOWN_N __hpack_known_made _hpack_known_find if 1 ret end same!
        t.count@ for i in
            t i __hpack_entry let f:HpackField in
                f.name@ nip name.len == and-if f.name@ name streq end if
                    f.value@ value streq if i __HPACK_KNOWN_N + 1 + 1 ret end
                    same 0 == if i __HPACK_KNOWN_N + 1 + same! end
                end
            end
        end
        same 0
    end
end

# What hpack_put may do with a header:
enum HpackKeep
    keep        # both sides remember it, for the next time
    once        # no, it will be another one then (a length, a date)
    secret      # nor may anyone on the way (a cookie's value, say, which could be
                # guessed from how short it gets)
end

# The header at the end of the buffer; its name is in small letters.
[*, t:HpackTable, sb:ptr, name:str, value:str | how:HpackKeep] -> [* | sb:ptr]
word hpack_put
    let t:HpackTable sb name:str value:str how:HpackKeep in
        t.told@ 0 >= if
            t.least@ t.told@ < if sb 0x20 5 t.least@ _hpack_put_number sb! end
            sb 0x20 5 t.told@ _hpack_put_number sb!
            -1 t.told!
        end
        t name value __hpack_find let i whole in
            whole how HpackKeep.secret != and if sb 128 7 i _hpack_put_number ret end
            # (one that would empty half the table is not worth it)
            name.len value.len + __HPACK_ENTRY + t.most@ 2 / <= how HpackKeep.keep == and let keep in
                sb
                how HpackKeep.secret == if 0x10 4 elif keep if 0x40 6 else 0 4 end
                i _hpack_put_number sb!
                i 0 == if sb 0 7 name _hpack_put_text sb! end
                sb 0 7 value _hpack_put_text
                keep if t name value __hpack_add end
            end
        end
    end
end
