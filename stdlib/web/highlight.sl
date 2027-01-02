# web/highlight - source code to HTML, its parts marked
#
#   import web/highlight.sl
#
#   code "python" highlight_html                # the code as HTML; str_free
#   path code language_of                       # "python" for "a/b.py", "" when unknown
#
#   code path code language_of highlight_lines let html:str rows in
#       rows foreach let row:str in row puts end end      # each line's HTML
#       rows strlist_free html str_free
#   end
#
#   code "l2" &linked highlight_html_with       # a word of the program writes the names
#
#   [*, sb:ptr, name:str | defined:bool] -> [* | written:bool]
#   word linked ...     # appends HTML of its own for the name and says 1, or says 0
#
# The parts are <span class="..."> with one of these classes; what has none is plain:
#
#   k   a keyword                   n     a number
#   t   a built-in type             d     a name where it is defined, a key
#   s   a string                    m     a directive, an attribute, a stack effect
#   c   a comment                   add, del   an added, a removed line (diff)
#
# No span goes over a line end: a comment of five lines is five spans, so the
# result can be cut into lines.  Nothing else is added, and & < > " of the code
# are written as names of characters, so the result is safe in a page whatever the
# code is; it may have any bytes, also zeros and wrong UTF-8.  Without the spans it is
# the code.  The time grows with the code's length, never faster.
#
# Known: l2, c, cpp, python, shell, javascript, typescript, go, rust, java, csharp,
# zig, lua, ruby, php, sql, json, yaml, toml, ini, html (and XML), css, make,
# dockerfile, nasm, diff, markdown, forth, haskell, nix, jai.  A program adds one:
#
#   language tiny
#       also ty                             # other names of it
#       files .tiny Tinyfile                # endings and whole names of its files
#       runs tiny                           # programs of a #! line
#       keywords if else end
#       types int text
#       defines def                         # keywords with a name after them
#       line comment //
#       quote text " " \
#   end
#
# (without what stands behind a # here: the lines have no comments.)  It is made into
# a table while the program is compiled, with a slot of its own for each
# word.  `language` takes the name first, so one that is there already is replaced.
#
# A line has a word and what belongs to it, with blanks between.  A { is
# written {{ when a letter or a sign follows it.  Words:
#
#   keywords, types, marks W ...    these have the class k, t, m
#   defines W ...       keywords (or what they are already) before a name
#   past-parens         a ( ) may stand between the two: func (r *T) Name
#   capitals            a word with a capital letter first is a type
#   any-case            words are the same in capitals (first of all lines)
#   letters C ...       in words beside a-z A-Z 0-9 _ and all that is not ASCII;
#                       `letters all`: words go from blank to blank, but for
#   separators C ...    these
#   digits C            may stand in a number: 1'000
#   no-numbers          numbers are plain
#   keys TEXT FLAGS     a word or string before it is a name: `keys :`
#
# What starts with a text OPEN has a CLASS, by the name keyword, type, mark, name,
# text, comment, number, add, del or plain (not marked, and nothing starts in it).
# Of two that fit the longer OPEN is taken.  A text has 8 bytes at most.
#
#   line CLASS OPEN             to the end of the line
#   block CLASS OPEN CLOSE      may go over lines
#   quote CLASS OPEN CLOSE      ends at the line's end at the latest
#   char CLASS OPEN             one character, or an escape, and OPEN again
#   prefix CLASS OPEN           OPEN and the word right after it: @name
#   fixed CLASS OPEN            OPEN alone
#   fence CLASS OPEN C O2 C1 C2     OPEN, C any number of times and O2, up to C1, as
#                               many C and C2 (may be left out): r##"..."##.
#                               C may be `any`: up to 16 bytes of any kind
#   heredoc CLASS OPEN          OPEN and a word: to the line that has the word
#   regex CLASS OPEN            /.../, where no value stands before it
#   code CLASS OPEN             ```NAME, lines of the language NAME, ```
#   inside W OPEN CLOSE NAME    after the word W what is between OPEN and CLOSE is in
#                               the language NAME: <script > </script javascript
#
# Flags, after these:
#
#   \            a \ takes away what the byte after it means
#   unless CC    CLOSE is none before one of these bytes, and both are passed
#   nested       it can stand in itself
#   closed       only where CLOSE comes
#   holes OPEN   in the text code stands between OPEN and }: `a ${b}`
#   first, start     only blanks, or nothing, stands before it in its line
#   apart        a blank or a line's start stands before it
#   word         and a blank or the line's end after it
#   after C      only right behind that byte

import ../stdlib.sl
import ../hma.sl
import ../str.sl
import ../strbuf.sl
import ../dyn_arr.sl
import ../lang/ct_store.sl
import ../lang/short_circuit.sl
import ../lang/is.sl

# ---------------------------------------------------------------------------
#  A language's table
# ---------------------------------------------------------------------------
#
# `language` makes a word NAME.language that gives the address of its table, one
# block of read-only data: this head, then its parts.  A part's place is counted
# from the head's start.

struct _HlTable
    field name i64              # texts: place and length
    field name_len i64
    field also i64              # names, one blank between them
    field also_len i64
    field files i64
    field files_len i64
    field runs i64
    field runs_len i64
    field classes i64           # 256 bytes: what a byte is, bits of __HL_LETTER ...
    field heads i64             # 256 bytes: the first rule that starts with the byte, from 1 on
    field rules i64             # __HlRule, each the longest of its byte first
    field keys i64              # __HlKey
    field keys_n i64
    field insides i64           # __HlInside
    field insides_n i64
    field flags i64
    field case i64              # or'ed to 8 bytes of a word before it is looked up
    field quote i64             # a character that may stand in a number, or 0
    field buckets i64           # bytes: how far a bucket's words are moved
    field buckets_mask i64
    field slots i64             # 16 bits each: the word's number from 1 on, 0 none
    field slots_mask i64
    field words i64             # __HlWord
    field bytes i64             # the table's size
end

const __HL_LETTER 1
const __HL_DIGIT 2
const __HL_OPENS 4              # a rule may start here
const __HL_DOT 8                # with a digit after it, it starts a number

const __HL_ALL 1                # words go from blank to blank
const __HL_PAST 2               # a ( ) may stand between a word of `defines` and the name
const __HL_CAPITALS 4           # a word with a capital first is a type

# A word that has a meaning: its first and last 8 bytes (the last of a longer one
# than 8), so one longer than 16 is known by its ends and its length.
struct __HlWord
    field head i64
    field tail i64
    field length i64
    field info i64              # its class, + 256: a name is defined after it
end

struct __HlRule
    field open i64              # texts of 8 bytes at most
    field close i64
    field unless i64            # after `close`: it is none before one of these bytes
    field hole i64
    field open_len u8
    field close_len u8
    field hole_len u8
    field kind u8
    field class u8
    field after u8              # only behind this byte
    field fill u8               # a fence's: the byte that is repeated, 1: any
    field next u8               # the next rule for the same first byte
    field flags i64
end

struct __HlKey
    field text i64
    field len i64
    field flags i64
end

struct __HlInside
    field token i64
    field token_len i64
    field open i64
    field open_len i64
    field close i64
    field close_len i64
    field name i64              # the language's: place and length
    field name_len i64
end

# Kinds of rules.
const __HL_LINE 0
const __HL_BLOCK 1
const __HL_QUOTE 2
const __HL_CHAR 3
const __HL_FENCE 4
const __HL_PREFIX 5
const __HL_FIXED 6
const __HL_HEREDOC 7
const __HL_REGEX 8
const __HL_CODE 9

# Flags of rules and keys.
const __HL_ESCAPE 1
const __HL_NESTED 2
const __HL_FIRST 4
const __HL_START 8
const __HL_APART 16
const __HL_WORD 32
const __HL_CLOSED 64

# Classes.
const __HL_PLAIN 0
const __HL_KEYWORD 1
const __HL_TYPE 2
const __HL_MARK 3
const __HL_NAME 4
const __HL_TEXT 5
const __HL_COMMENT 6
const __HL_NUMBER 7
const __HL_ADD 8
const __HL_DEL 9

# ---------------------------------------------------------------------------
#  What is written
# ---------------------------------------------------------------------------

# For each class the start of its span in 24 bytes, then its length.
[*] -> [* | tags:ptr:rax]
:asm __hl_tags {
    lea rax, [rel .tags]
    jmp .out
    align 8
.tags:
    db '                        '
    dq 0
    db '<span class="k">        '
    dq 16
    db '<span class="t">        '
    dq 16
    db '<span class="m">        '
    dq 16
    db '<span class="d">        '
    dq 16
    db '<span class="s">        '
    dq 16
    db '<span class="c">        '
    dq 16
    db '<span class="n">        '
    dq 16
    db '<span class="add">      '
    dq 18
    db '<span class="del">      '
    dq 18
.out:
}
;

# Copies n bytes, & < > and " as names of characters.  Needs room for 6 times
# as many and 16 more.
[*, from:ptr:rsi, to:ptr:rdi | n:int:rcx] -> [* | end:ptr:rdi]
:asm __hl_escape {
    ; 16 bytes at a time.  With 4 or'ed to them " and & are the same byte, with 2 < and >.
    test rcx, rcx
    jle .done
    mov edx, 0x04040404
    movd xmm1, edx
    pshufd xmm1, xmm1, 0
    mov edx, 0x26262626
    movd xmm2, edx
    pshufd xmm2, xmm2, 0
    mov edx, 0x02020202
    movd xmm3, edx
    pshufd xmm3, xmm3, 0
    mov edx, 0x3e3e3e3e
    movd xmm4, edx
    pshufd xmm4, xmm4, 0
.block:
    cmp rcx, 16
    jae .load
    ; the last ones: 16 bytes are read all the same, but not into the next page
    mov eax, esi
    and eax, 4095
    cmp eax, 4080
    ja .byte
.load:
    movdqu xmm0, [rsi]
    movdqu [rdi], xmm0
    movdqa xmm5, xmm0
    por xmm5, xmm1
    pcmpeqb xmm5, xmm2
    por xmm0, xmm3
    pcmpeqb xmm0, xmm4
    por xmm0, xmm5
    pmovmskb eax, xmm0
    test eax, eax
    jnz .special
    cmp rcx, 16
    jbe .rest
    add rsi, 16
    add rdi, 16
    sub rcx, 16
    jmp .block
.rest:
    add rdi, rcx
    jmp .done
.special:
    bsf eax, eax
    cmp rax, rcx
    jae .rest
    add rsi, rax
    add rdi, rax
    sub rcx, rax
    movzx eax, byte [rsi]
.name:
    cmp eax, '<'
    je .less
    cmp eax, '>'
    je .more
    cmp eax, '&'
    je .and
    mov rax, 0x3b746f757126     ; &quot;
    mov [rdi], rax
    add rdi, 6
    jmp .next
.less:
    mov dword [rdi], 0x3b746c26 ; &lt;
    add rdi, 4
    jmp .next
.more:
    mov dword [rdi], 0x3b746726 ; &gt;
    add rdi, 4
    jmp .next
.and:
    mov rax, 0x3b706d6126       ; &amp;
    mov [rdi], rax
    add rdi, 5
.next:
    inc rsi
    dec rcx
    jnz .block
    jmp .done
.byte:
    movzx eax, byte [rsi]
    cmp eax, '<'
    je .name
    cmp eax, '>'
    je .name
    cmp eax, '&'
    je .name
    cmp eax, '"'
    je .name
    mov [rdi], al
    inc rdi
    inc rsi
    dec rcx
    jnz .block
.done:
}
;

# How many bytes are escaped at once: a buffer has to have room for 6 times as many.
const __HL_CHUNK 65536

# Appends the n bytes at p, which have no line end when class is not 0, in a
# span of that class.
[*, sb:ptr, class:int, p:ptr | n:int] -> [*]
word __hl_write
    let sb class p n in
        sb n __HL_CHUNK min 6 * 64 + strbuf_reserve drop
        sb @ sb 8 + @ + let to in
            class if
                __hl_tags class 32 * + let tag in
                    to tag @ ! to 8 + tag 8 + @ ! to 16 + tag 16 + @ !
                    tag 24 + @ to+!
                end
            end
            while n __HL_CHUNK > do
                p to __HL_CHUNK __hl_escape sb @ - sb 8 + swap !
                __HL_CHUNK p+! __HL_CHUNK n-!
                sb n __HL_CHUNK min 6 * 64 + strbuf_reserve drop
                sb @ sb 8 + @ + to!
            end
            p to n __hl_escape to!
            # (</span>)
            class if to 0x3e6e6170732f3c ! 7 to+! end
            sb 8 + to sb @ - !
        end
    end
end

# ---------------------------------------------------------------------------
#  A text being read
# ---------------------------------------------------------------------------

const __HL_NEVER 0x7fffffffffffffff
const __HL_HOLES 16             # how deep code may stand in strings in code
const __HL_DEPTH 4              # and languages in languages
const __HL_FAR 4096             # how far is looked for what an `inside` starts with

# All places are counted from the text's start.
struct __Hl
    field text ptr
    field begin int             # the part that is read, of one language
    field end int
    field at int                # what comes next
    field from int              # what is not written yet starts here
    field table _HlTable*
    field sb ptr
    field depth int
    field define int            # a word here is a name that is defined
    field value int             # the last value ended here: a / after it divides
    field jump int              # what is read in another way starts here, else __HL_NEVER
    field jump_to __HlInside*   # an `inside`, or 0: the lines up to the word at
    field until int             #  `until`, of the class `until_class`
    field until_len int
    field until_class int
    field holes int             # the strings that wait for the } of code in them:
    field hole_rules __HlRule* 16
    field hole_depths int 16    # and how many { of that code are open
    field names ptr(ptr ptr int int -> int) # the program's word for names (highlight_html_with), or 0
    field failed int 64         # by rule: up to here nothing ends it
end

# The part from a to b has the class.  What is before a is plain.
[*, s:__Hl, class:int, a:int | b:int] -> [*]
word __hl_put
    let s:__Hl class a b in
        class 0 == a b >= or if ret end
        s.from@ let from in
            a from > if s.sb@ 0 s.text@ from + a from - __hl_write end
        end
        s.sb@ class s.text@ a + b a - __hl_write
        b s.from!
    end
end

# As __hl_put, for a part that may have line ends: a span for each line.
[*, s:__Hl, class:int, a:int | b:int] -> [*]
word __hl_put_lines
    let s:__Hl class a b in
        while a b < do
            s.text@ a + b a - 10 index_of_byte let n in
                n 0 < if s class a b __hl_put ret end
                s class a a n + __hl_put
                n 1 + a+!
            end
        end
    end
end

# The 8 bytes at i, zeros for those past the end.
[*, s:__Hl | i:int] -> [* | bytes:int]
word __hl_load
    let s:__Hl i in
        i 8 + s.end@ <= if s.text@ i + @ ret end
        0 s.end@ i - let bytes n in
            while n 0 > do
                -1 n+!
                bytes 8 shl s.text@ i + n + u8@ bor bytes!
            end
            bytes
        end
    end
end

# Whether the text of n bytes (1 to 8) stands at i.
[*, s:__Hl, i:int, text:int | n:int] -> [* | bool]
word __hl_at?
    let s i text n in
        s i __hl_load text bxor 64 n 8 * - shl 0 ==
    end
end wrapping

[*, s:__Hl | i:int] -> [* | c:int]
inline word __hl_byte let s:__Hl i in s.text@ i + u8@ end end

# What the byte at i is; 0 past the end.
[*, s:__Hl | i:int] -> [* | bits:int]
word __hl_bits
    let s:__Hl i in
        i s.end@ >= if 0 ret end
        s.table@ dup _HlTable.classes@ + s i __hl_byte + u8@
    end
end

[* | c:int] -> [* | bool]
inline word __hl_blank? is? [' ' | '\t'] end

# The first place from i on, up to to, that has no blank.
[*, s:__Hl, i:int | to:int] -> [* | i:int]
word __hl_past_blanks
    let s i to in
        while i to < and-if s i __hl_byte __hl_blank? end do 1 i+! end
        i
    end
end

# The end of the letters from i on.
[*, s:__Hl | i:int] -> [* | i:int]
word __hl_past_letters
    let s i in
        while s i __hl_bits __HL_LETTER band do 1 i+! end
        i
    end
end

# The end of i's line.
[*, s:__Hl | i:int] -> [* | i:int]
word __hl_line_end
    let s:__Hl i in
        s.text@ i + s.end@ i - 10 index_of_byte let n in
            n 0 < if s.end@ else i n + end
        end
    end
end

# Only blanks stand before i in its line.
[*, s:__Hl | i:int] -> [* | bool]
word __hl_first?
    let s:__Hl i in
        begin
            i s.begin@ <= if 1 ret end
            -1 i+!
            s i __hl_byte let c in
                c 10 == if 1 ret end
                c __hl_blank? not if 0 ret end
            end
        again
    end
end

# Whether what starts at i and has n bytes stands where the flags want it.
[*, s:__Hl, flags:int, i:int | n:int] -> [* | bool]
word __hl_placed?
    let s:__Hl flags i n in
        i s.begin@ == if 10 else s i 1 - __hl_byte end let before in
            flags __HL_START band if before 10 != if 0 ret end end
            flags __HL_APART __HL_WORD bor band if before 32 > if 0 ret end end
            flags __HL_WORD band if
                i n + s.end@ < and-if s i n + __hl_byte 32 > end if 0 ret end
            end
            flags __HL_FIRST band if s i __hl_first? ret end
            1
        end
    end
end

# ---------------------------------------------------------------------------
#  Words
# ---------------------------------------------------------------------------

# A number made of a word's ends and its length.
[*, head:int, tail:int | n:int] -> [* | h:int]
inline word __hl_mix
    swap 0x2545f4914f6cdd1d * + bxor 0x9e3779b97f4a7c15 * dup 32 shr bxor
end
wrapping

# The only slot such a word can be in, by the number kept for its bucket.
[*, h:int, moved:int | mask:int] -> [* | slot:int]
inline word __hl_slot
    let h moved mask in h 40 shr 1 bor moved * h 12 shr + mask band end
end
wrapping

# What the word of n bytes with these ends is: __HlWord's info, or 0.
[*, t:_HlTable, head:int, tail:int | n:int] -> [* | info:int]
word __hl_look
    let t:_HlTable head tail n in
        head tail n __hl_mix let h in
            h t t.buckets@ + h t.buckets_mask@ band + u8@ t.slots_mask@ __hl_slot
            2 * t t.slots@ + + u16@
            let k in
                k 0 == if 0 ret end
                t t.words@ + k 1 - __HlWord.size * + let w:__HlWord in
                    w.head@ head == w.tail@ tail == and w.length@ n == and if w.info@ else 0 end
                end
            end
        end
    end
end

# What the word at i with n bytes is.
[*, s:__Hl, i:int | n:int] -> [* | info:int]
word __hl_info
    let s:__Hl i n in
        s.table@ let t:_HlTable in
            s i __hl_load t.case@ bor
            n 8 > if s.text@ i + n + 8 - @ t.case@ bor else
                -1 64 n 8 * - shr band 0
            end
            let head tail in t head tail n __hl_look end
        end
    end
end

# A name to be defined starts here, behind blanks from i on.
[*, s:__Hl | i:int] -> [*]
word __hl_defines
    let s:__Hl i in
        s i s.end@ __hl_past_blanks i!
        i s.end@ >= if ret end
        s i __hl_byte let c in
            c '(' == and-if s.table@ _HlTable.flags@ __HL_PAST band end if
                s.text@ i + s.end@ i - 256 min ')' index_of_byte let n in
                    n 0 < if ret end
                    s i n + 1 + s.end@ __hl_past_blanks i!
                end
            elif c is? ['*' | '&'] if s i 1 + s.end@ __hl_past_blanks i! end
        end
        i s.define!
    end
end

# Whether what ends at i, and started at a, is a key: `name: value`.
[*, s:__Hl, a:int | i:int] -> [* | bool]
word __hl_key?
    let s:__Hl a i in
        s i s.end@ __hl_past_blanks let j in
            j s.end@ >= if 0 ret end
            s j __hl_load s.table@ let have t:_HlTable in
                t t.keys@ + let k:__HlKey in
                    t.keys_n@ for
                        have k.text@ bxor 64 k.len@ 8 * - shl 0 == if
                            j k.len@ + s.end@ >= if 10 else s j k.len@ + __hl_byte end let next in
                                k.flags@ __HL_APART band if next 32 <= else next is? ['=' | ':'] not end
                                k.flags@ __HL_FIRST band if s a __hl_first? and end
                                if 1 ret end
                            end
                        end
                        __HlKey.size k+!
                    end
                end
            end
        end
        0
    end
end wrapping

# The token from a to b may be one that code of another language follows.
[*, s:__Hl, a:int | b:int] -> [*]
word __hl_inside
    let s:__Hl a b in
        s.jump@ __HL_NEVER != if ret end
        s.table@ let t:_HlTable in
            t t.insides@ + let e:__HlInside in
                t.insides_n@ for
                    e.token_len@ b a - == and-if s a __hl_load 0x2020202020202020 bor e.token@ 0x2020202020202020 bor bxor 64 e.token_len@ 8 * - shl 0 == end if
                        s.text@ b + s.end@ b - __HL_FAR min e.open.addr e.open_len@ index_of let n in
                            n 0 < if ret end
                            b n + e.open_len@ + s.jump!
                            e s.jump_to!
                        end
                        ret
                    end
                    __HlInside.size e+!
                end
            end
        end
    end
end wrapping

# What each token of the class k, w or m is asked for beside its class.
[*, s:__Hl, info:int, a:int | b:int] -> [*]
word __hl_follow
    let s:__Hl info a b in
        info 256 band if s b __hl_defines end
        s.table@ _HlTable.insides_n@ if s a b __hl_inside end
    end
end

# The end of the number at i, a digit or the point before one.
[*, s:__Hl | i:int] -> [* | end:int]
word __hl_number
    let s:__Hl i in
        i 1 + s i __hl_load 0xffff band 0x2030 bor 0x7830 == s.table@ let j hex t:_HlTable in
            while j s.end@ < do
                s j __hl_bits __HL_LETTER band if 1 j+! continue end
                # (what else may stand in it has a digit or letter after it)
                s j __hl_byte s j 1 + __hl_bits let c next in
                    c is? ['+' | '-'] if
                        s j 1 - __hl_byte 32 bor hex if 'p' else 'e' end == next __HL_DIGIT band and
                    elif c '.' == if next __HL_DIGIT band
                    else c t.quote@ == next __HL_LETTER band and end
                    not if break end
                end
                1 j+!
            end
            j
        end
    end
end

# Whether the word from a to b is a number, in a language whose words go from
# blank to blank: `-5` and `0x1f` are, `1+` and `2dup` are words.
[*, s:__Hl, a:int | b:int] -> [* | bool]
word __hl_number?
    let s:__Hl a b in
        a s a __hl_byte is? ['+' | '-'] if 1 + end let i in
            i b >= if 0 ret end
            i 1 + b < s i __hl_byte '.' == and if s i 1 + __hl_byte else s i __hl_byte end is? ['0'..'9'] not if 0 ret end
            while i b < do
                s i __hl_byte let c in
                    c is? ['0'..'9' | 'a'..'f' | 'A'..'F' | '_' | '.' | 'x' | 'X' | 'o'] not if
                        c is? ['+' | '-'] i 1 + b < and and-if s i 1 - __hl_byte 32 bor 'e' == end not if 0 ret end
                    end
                end
                1 i+!
            end
            1
        end
    end
end

# ---------------------------------------------------------------------------
#  Rules
# ---------------------------------------------------------------------------

[*, s:__Hl | r:__HlRule] -> [* | failed:ptr]
word __hl_failed
    let s:__Hl r in
        s.failed.addr r s.table@ dup _HlTable.rules@ + - __HlRule.size / 8 * +
    end
end

# The first place from i on that has one of the four bytes of `stops`, or one of the last
# 16 before n (i is less than n, and so is the place).
[*, text:ptr:rsi, i:int:rcx, n:int:rdx | stops:int:r8] -> [* | i:int:rcx]
:asm __hl_to_stop {
    movd xmm1, r8d
    punpcklbw xmm1, xmm1           ; each byte twice, then these pairs four and eight times
    punpcklwd xmm1, xmm1
    pshufd xmm2, xmm1, 0x55
    pshufd xmm3, xmm1, 0xaa
    pshufd xmm4, xmm1, 0xff
    pshufd xmm1, xmm1, 0
.block:
    lea rax, [rcx + 16]
    cmp rax, rdx
    jge .end
    movdqu xmm0, [rsi + rcx]
    movdqa xmm5, xmm0
    movdqa xmm6, xmm0
    movdqa xmm7, xmm0
    pcmpeqb xmm0, xmm1
    pcmpeqb xmm5, xmm2
    pcmpeqb xmm6, xmm3
    pcmpeqb xmm7, xmm4
    por xmm0, xmm5
    por xmm6, xmm7
    por xmm0, xmm6
    pmovmskb eax, xmm0
    add rcx, 16
    test eax, eax
    jz .block
    bsf eax, eax
    lea rcx, [rcx + rax - 16]
.end:
}
;

# The bytes that matter in what the rule opened, four of them for __hl_to_stop (less: one is
# there more than once); 0 when they are more.
[*, flags:int, c0:int, h0:int | r:__HlRule] -> [* | stops:int]
word __hl_stops
    let flags c0 h0 r:__HlRule in
        flags __HL_NESTED band h0 256 < and if 0 ret end
        c0
        flags __HL_ESCAPE band if '\\' else c0 end 8 shl bor
        r.kind@ __HL_QUOTE == if 10 else c0 end 16 shl bor
        flags __HL_NESTED band if r.open@ 255 band elif h0 256 < if h0 else c0 end 24 shl bor
    end
end

# The end of what the rule opened, looked for from i on: behind its close, or
# where its line or the text ends.  closed says whether it is the close.
# When code starts in it, that is where it does, and the string waits for the code's end.
[*, s:__Hl, r:__HlRule | i:int] -> [*, end:int | closed:bool]
word __hl_close
    let s:__Hl r:__HlRule i in
        s.text@ s.end@ r.flags@ r.close@ 255 band r.hole_len@ if r.hole@ 255 band else 256 end 1 0
        let t n flags c0 h0 depth stops in
            flags c0 h0 r __hl_stops stops!
            while i n < do
                stops if t i n stops __hl_to_stop i! end
                t i + u8@ let c in
                    c c0 == and-if s i r.close@ r.close_len@ __hl_at? end if
                        i r.close_len@ + let j in
                            r.unless@ 0 != j n < and and-if r.unless.addr 8 t j + u8@ index_of_byte 0 >= end if
                                j 1 + i! continue
                            end
                            -1 depth+!
                            depth 0 == if j 1 ret end
                            j i! continue
                        end
                    end
                    c '\\' == flags __HL_ESCAPE band and if 2 i+! continue end
                    c 10 == r.kind@ __HL_QUOTE == and if i 0 ret end
                    c h0 == and-if s i r.hole@ r.hole_len@ __hl_at? end and-if s.holes@ __HL_HOLES < end if
                        s.holes@ let k in
                            k s.hole_rules[] r ! k s.hole_depths[] 0 !
                            1 s.holes+!
                        end
                        i r.hole_len@ + 1 ret
                    end
                    flags __HL_NESTED band and-if s i r.open@ r.open_len@ __hl_at? end if
                        1 depth+! r.open_len@ i+! continue
                    end
                end
                1 i+!
            end
            n 0
        end
    end
end

# After a token that is a value.
[*, s:__Hl, class:int, a:int | b:int] -> [*]
word __hl_text_put
    let s:__Hl class a b in
        class __HL_TEXT == if
            b s.value!
            s.table@ _HlTable.keys_n@ if s a b __hl_key? if __HL_NAME class! end end
        end
        s class a b __hl_put_lines
        b s.at!
    end
end

# A character: one, or an escape, and the quote again.
[*, s:__Hl, r:__HlRule | i:int] -> [* | done:bool]
word __hl_char
    let s:__Hl r:__HlRule i in
        i r.open_len@ + let j in
            j 1 + s.end@ >= if 0 ret end
            s j __hl_byte let c in
                c 10 == c r.close@ 255 band == or if 0 ret end
                c '\\' == if
                    2 j+!
                    12 while dup 0 > j s.end@ < and and-if s j __hl_byte is? ['0'..'9' | 'a'..'z' | 'A'..'Z' | '{' | '}' | '^'] end do 1 j+! 1 - end drop
                else
                    1 c 0xc0 >= if 1 + c 0xe0 >= if 1 + end c 0xf0 >= if 1 + end end j+!
                end
            end
            j s.end@ >= or-if s j __hl_byte r.close@ 255 band != end if 0 ret end
            s r.class@ i j 1 + __hl_text_put
            1
        end
    end
end

# r#"..."#: the rule's `open`, its byte any number of times, and `hole`; it ends
# with the first byte of `close`, those bytes again, and the second.
[*, s:__Hl, r:__HlRule | i:int] -> [* | done:bool]
word __hl_fence
    let s:__Hl r:__HlRule i in
        i r.open_len@ + dup let from j in
            r.fill@ 1 == if
                while j s.end@ < j from - 16 < and and-if s j __hl_byte dup 32 > swap r.hole@ 255 band != and end do 1 j+! end
            else
                while j s.end@ < and-if s j __hl_byte r.fill@ == end do 1 j+! end
            end
            s j r.hole@ r.hole_len@ __hl_at? not if 0 ret end
            j from - j r.hole_len@ + let n k in
                begin
                    s.text@ k + s.end@ k - r.close@ 255 band index_of_byte let step in
                        step 0 < if s.end@ k! break end
                        step 1 + k+!
                    end
                    k n + s.end@ > if continue end
                    s.text@ from + n s.text@ k + n streq not if continue end
                    r.close_len@ 2 == if
                        k n + s.end@ >= or-if s k n + __hl_byte r.close@ 8 shr != end if continue end
                        k n + 1 + k!
                    else n k+! end
                    break
                again
                s r.class@ i k __hl_text_put
            end
            1
        end
    end
end

# `open` and the letters after it.
[*, s:__Hl, r:__HlRule | i:int] -> [* | done:bool]
word __hl_prefix
    let s:__Hl r:__HlRule i in
        i r.open_len@ + let from in
            r.flags@ __HL_FIRST band if s from s.end@ __hl_past_blanks from! end
            s from __hl_past_letters let to in
                to from == if 0 ret end
                s i to i - __hl_info let info in
                    s info 255 band dup 0 == if drop r.class@ end i to __hl_put
                    to s.at! to s.value!
                    s info i to __hl_follow
                end
            end
            1
        end
    end
end

# <<WORD: from the next line to the one with the word it is text.
[*, s:__Hl, r:__HlRule | i:int] -> [* | done:bool]
word __hl_heredoc
    let s:__Hl r:__HlRule i in
        i r.open_len@ + let from in
            s from s.end@ __hl_past_blanks from!
            from s.end@ >= if 0 ret end
            s from __hl_byte is? ['"' | '\''] let quoted in
                quoted if 1 from+! end
                s from __hl_past_letters let to in
                    to from == or-if s from __hl_byte is? ['0'..'9'] end if 0 ret end
                    s.jump@ __HL_NEVER == if
                        from s.until! to from - s.until_len! r.class@ s.until_class!
                        s to __hl_line_end 1 + s.jump!
                        0 s.jump_to!
                    end
                    quoted if to 1 + s.end@ min to! end
                    s r.class@ i to __hl_put
                    to s.at!
                end
            end
            1
        end
    end
end

# /.../ where no value stands before it.
[*, s:__Hl, r:__HlRule | i:int] -> [* | done:bool]
word __hl_regex
    let s:__Hl r:__HlRule i in
        i let j in
            while j s.begin@ > and-if s j 1 - __hl_byte __hl_blank? end do -1 j+! end
            j s.value@ == j s.begin@ > and if 0 ret end
            j s.begin@ > and-if s j 1 - __hl_byte is? [')' | ']' | '}' | '<'] end if 0 ret end
            i 1 + j!
            0 let set in
                while j s.end@ < do
                    s j __hl_byte let c in
                        c 10 == if break end
                        c '\\' == if 1 j+!
                        elif c '[' == if 1 set!
                        elif c ']' == if 0 set!
                        elif c '/' == set not and if
                            j i 1 + == if 0 ret end
                            s r.class@ i s j 1 + __hl_past_letters __hl_text_put
                            1 ret
                        end
                    end
                    1 j+!
                end
            end
            s r __hl_failed j !
            0
        end
    end
end

# A reader of the text's part from a to b; from: what is not written yet.
[*, text:ptr, from:int, sb:ptr, table:_HlTable, a:int, b:int | s:__Hl] -> [*]
word __hl_begin
    let text from sb table a b s:__Hl in
        s __Hl.size memzero
        text s.text! from s.from! sb s.sb! table s.table!
        a s.begin! b s.end! a s.at!
        -1 s.define! -1 s.value! __HL_NEVER s.jump!
    end
end

# A part of another language, or plain when there is no such one: from a to b.
[*, s:__Hl, name:str, a:int | b:int] -> [*]
word __hl_region
    let s:__Hl name:str a b in
        name _hl_find s.depth@ __HL_DEPTH < a b < and if else drop 0 end let table in
            table 0 == if ret end
            __Hl.size halloc let in_:__Hl in
                s.text@ s.from@ s.sb@ table a b in_ __hl_begin
                s.depth@ 1 + in_.depth! s.names@ in_.names!
                in_ __hl_scan
                in_.from@ s.from!
                in_ hfree
            end
        end
    end
end

# ```NAME, and the lines up to the next ```.
[*, s:__Hl, r:__HlRule | i:int] -> [* | done:bool]
word __hl_code
    let s:__Hl r:__HlRule i in
        s i __hl_line_end i r.open_len@ + s i __hl_byte let e from c in
            while from e < and-if s from __hl_byte c == end do 1 from+! end
            from i - let n in
                s from e __hl_past_blanks from!
                from let to in
                    while to e < and-if s to __hl_byte dup 32 > swap is? ['{' | '}' | ',' | '`'] not and end do 1 to+! end
                    e let line in
                        while line s.end@ < do
                            # (line is the end of the one before)
                            s line 1 + s.end@ __hl_past_blanks dup let at_ k in
                                while k s.end@ < and-if s k __hl_byte c == end do 1 k+! end
                                k at_ - n >= and-if s k __hl_line_end s k 2 pick __hl_past_blanks <= end if
                                    s __HL_MARK i e __hl_put
                                    s s.text@ from + to from - e 1 + line 1 + __hl_region
                                    s __HL_MARK at_ k __hl_put
                                    k s.at!
                                    1 ret
                                end
                                s k __hl_line_end line!
                            end
                        end
                    end
                    s __HL_MARK i e __hl_put
                    s s.text@ from + to from - e 1 + s.end@ __hl_region
                    s.end@ s.at!
                end
            end
        end
        1
    end
end

# Whether the rule takes what stands at i; then `at` is behind it.
[*, s:__Hl, r:__HlRule | i:int] -> [* | done:bool]
word __hl_try
    let s:__Hl r:__HlRule i in
        s i r.open@ r.open_len@ __hl_at? not if 0 ret end
        r.flags@ if s r.flags@ i r.open_len@ __hl_placed? not if 0 ret end end
        r.after@ if i s.begin@ == or-if s i 1 - __hl_byte r.after@ != end if 0 ret end end
        i r.open_len@ + let from in
            r.kind@ match
                [__HL_LINE] => s r.class@ i s i __hl_line_end __hl_put s i __hl_line_end s.at! 1
                [__HL_CHAR] => s r i __hl_char
                [__HL_FENCE] => s r i __hl_fence
                [__HL_PREFIX] => s r i __hl_prefix
                [__HL_FIXED] => s r.class@ i from __hl_put from s.at! 1
                [__HL_HEREDOC] => s r i __hl_heredoc
                [__HL_REGEX] => s r __hl_failed @ i > if 0 else s r i __hl_regex end
                [__HL_CODE] => s r i __hl_code
                [_] =>
                    r.flags@ __HL_CLOSED band and-if s r __hl_failed @ i > end if 0 ret end
                    s r from __hl_close let to closed in
                        closed not r.flags@ __HL_CLOSED band and if s r __hl_failed to ! 0 ret end
                        s r.class@ i to __hl_text_put
                    end
                    1
            end
        end
    end
end

# A byte with which something may start, at i: whether something did.
[*, s:__Hl | i:int] -> [* | done:bool]
word __hl_open
    let s:__Hl i in
        s i __hl_byte s.table@ let c t:_HlTable in
            s.holes@ let k in
                k if
                    k 1 - s.hole_depths[] let depth in
                        c '{' == if depth 1 +! i 1 + s.at! 1 ret end
                        c '}' == if
                            i 1 + s.at!
                            depth @ if depth -1 +! 1 ret end
                            # (the string goes on)
                            -1 s.holes+!
                            k 1 - s.hole_rules@[] let r:__HlRule in
                                s r i 1 + __hl_close drop let to in s r.class@ i to __hl_text_put end
                            end
                            1 ret
                        end
                    end
                end
            end
            t t.heads@ + c + u8@ let n in
                while n do
                    t t.rules@ + n 1 - __HlRule.size * + let r:__HlRule in
                        s r i __hl_try if 1 ret end
                        r.next@ n!
                    end
                end
            end
        end
        0
    end
end

# What is read in another way starts at `jump`.
[* | s:__Hl] -> [*]
word __hl_jump
    let s:__Hl in
        s.jump@ s.jump_to@ let i e:__HlInside in
            __HL_NEVER s.jump!
            # (something that started before it goes on behind it)
            s.from@ i > if ret end
            e if
                i let to in
                    begin
                        s.text@ to + s.end@ to - e.close@ 255 band index_of_byte let step in
                            step 0 < if s.end@ to! break end
                            step to+!
                        end
                        to e.close_len@ + s.end@ <= and-if s.text@ to + e.close_len@ e.close.addr e.close_len@ streq_ci end if break end
                        1 to+!
                    again
                    s s.table@ e.name@ + e.name_len@ i to __hl_region
                    to s.at!
                end
                ret
            end
            # the lines up to the word
            i let line in
                while line s.end@ < do
                    s line s.end@ __hl_past_blanks let a in
                        a s.until_len@ + let b in
                            b s.end@ <= and-if s.text@ a + s.until_len@ s.text@ s.until@ + s.until_len@ streq end
                            and-if s b __hl_bits __HL_LETTER band 0 == end if
                                s s.until_class@ i b __hl_put_lines
                                b s.at!
                                ret
                            end
                        end
                        s a __hl_line_end 1 + line!
                    end
                end
            end
            s s.until_class@ i s.end@ __hl_put_lines
            s.end@ s.at!
        end
    end
end

# A name from i to j, as the program's word writes it: whether it did.
[*, s:__Hl, class:int, i:int | j:int] -> [* | written:bool]
word __hl_named
    let s:__Hl class i j in
        # (what is before it stands in the page already when it is asked)
        s.from@ let from in i from > if s.sb@ 0 s.text@ from + i from - __hl_write i s.from! end end
        s.sb@ s.text@ i + j i - class __HL_NAME == s.names@ call as bool let written in
            written if j s.from! end
            written
        end
    end
end

# The word from i to j: what it is, and what follows from it.
[*, s:__Hl, i:int | j:int] -> [*]
word __hl_word
    let s:__Hl i j in
        s i j i - __hl_info s.table@ let info t:_HlTable in
            info 255 band let class in
                class 0 == if
                    i s.define@ == if __HL_NAME class!
                    elif t.flags@ __HL_CAPITALS band and-if s i __hl_byte is? ['A'..'Z'] end if __HL_TYPE class! end
                    j s.value!
                end
                t.keys_n@ if s i j __hl_key? if __HL_NAME class! end end
                s.names@ if class 0 == class __HL_NAME == or and-if s class i j __hl_named end if 0 class! end end
                class if s class i j __hl_put end
                info t.insides_n@ or if s info i j __hl_follow end
            end
        end
    end
end

# Reads the part.
[* | s:__Hl] -> [*]
word __hl_scan
    dup __Hl.table@ let s:__Hl t:_HlTable in
        s.text@ s.at@ s.end@ t t.classes@ + s.jump@ t.flags@ __HL_ALL band
        let text i end_ classes jump all in
            begin
                # what means nothing
                0 let bits in
                    while i end_ < and-if classes text i + u8@ + u8@ dup bits! 0 == end do 1 i+! end
                    i jump >= if
                        i s.at! s __hl_jump s.at@ i! s.jump@ jump!
                        continue
                    end
                    i end_ >= if break end
                    bits __HL_DOT __HL_OPENS bor band if
                        bits __HL_DOT band and-if s i 1 + __hl_bits __HL_DIGIT band end
                        and-if i s.begin@ == or-if s i 1 - __hl_bits __HL_LETTER __HL_DOT bor band 0 == end or-if s i 1 - __hl_byte '-' == end end if
                            s i __hl_number let j in s __HL_NUMBER i j __hl_put j i! end
                            continue
                        end
                        bits __HL_OPENS band and-if s i __hl_open end if
                            s.at@ i! s.jump@ jump!
                            continue
                        end
                        bits __HL_LETTER band not if 1 i+! continue end
                    end
                    bits __HL_DIGIT band all not and if
                        s i __hl_number let j in s __HL_NUMBER i j __hl_put j s.value! j i! end
                        continue
                    end
                    i 1 + let j in
                        while j end_ < and-if classes text j + u8@ + u8@ __HL_LETTER band end do 1 j+! end
                        all and-if s i j __hl_number? end if s __HL_NUMBER i j __hl_put
                        else
                            s i j __hl_word
                            s.jump@ jump!
                        end
                        j i!
                    end
                end
            again
        end
    end
end

# ---------------------------------------------------------------------------
#  Finding a language
# ---------------------------------------------------------------------------

# Whether the word is one of those in the text, with one blank between them.
[*, words:str | w:str] -> [* | bool]
word __hl_one_of?
    let words:str w:str in
        while words.len 0 > do
            words ' ' cut_char words! w streq_ci if 1 ret end
        end
        0
    end
end

# The i-th language, the program's own first; 0 behind the last.
[* | i:int] -> [* | table:_HlTable]
word __hl_language
    let i in
        i _hl_more dup if ret end drop
        0 while dup _hl_more do 1 + end
        i swap - _hl_own
    end
end

const __HL_BY_NAME 0
const __HL_BY_END 1             # `c` for a file ending in .c
const __HL_BY_FILE 2
const __HL_BY_RUN 3             # a #! line's program

# The first language that is known by the text in that way; 0: none.
[*, way:int | text:str] -> [* | table:_HlTable]
word __hl_by
    let way text:str in
        text.len 0 == text.len 64 > or if 0 ret end
        0 let i in
            begin
                i __hl_language let t:_HlTable in
                    t not if 0 ret end
                    way match
                        [__HL_BY_NAME] => t t.name@ + t.name_len@ text streq_ci or-if t t.also@ + t.also_len@ text __hl_one_of? end
                        [__HL_BY_END] =>
                            t t.files@ + t.files_len@ let files:str in
                                0 while files.len 0 > do
                                    files ' ' cut_char files! let file:str in
                                        file.len text.len 1 + == and-if file.ptr u8@ '.' == file.ptr 1 + text.len text streq_ci and end if drop 1 break end
                                    end
                                end
                            end
                        [__HL_BY_FILE] => t t.files@ + t.files_len@ text __hl_one_of?
                        [_] => t t.runs@ + t.runs_len@ text __hl_one_of?
                    end if t ret end
                end
                1 i+!
            again
        end
    end
end

# The language of that name, other name or files' ending; 0: none.
[* | name:str] -> [* | table:_HlTable]
word _hl_find
    let name:str in
        __HL_BY_NAME name __hl_by dup if ret end drop
        __HL_BY_END name __hl_by
    end
end

# ---------------------------------------------------------------------------
#  For programs
# ---------------------------------------------------------------------------

# The code as HTML, its parts in spans; no span has a line end in it.  Free it with
# str_free.  language is a name ("python"), another name of it or a file's ending
# ("py"), in any case; when it is unknown the code is only escaped.
[*, code:str | language:str] -> [* | own html:str]
word highlight_html 0 as ptr highlight_html_with end

# The same, and the program writes the names itself: what is no keyword, number or
# string of the language, and is no plain sign.  Its word gets the strbuf, the name and
# whether it is defined there; it appends HTML and gives 1, or gives 0 and the name stays
# as it is.  What it appends has no line end, and it escapes the name itself (html.sl).
[*, code:str, language:str | names:ptr] -> [* | own html:str]
word highlight_html_with
    let code:str language:str names in
        code.len 3 * 256 + strbuf_new __Hl.size halloc let sb s:__Hl in
            language _hl_find let table in
                table if
                    code.ptr 0 sb table 0 code.len s __hl_begin names s.names!
                    s __hl_scan
                    s.from@
                else 0 end
            end let from in
                sb 0 code.ptr from + code.len from - __hl_write
            end
            s hfree
            sb strbuf_detach
        end
    end
end

# The same, and its lines without their ends, which are parts of it: a page
# that numbers them goes through the list.  "" has no lines.  Free html with
# str_free, lines with strlist_free.
[*, code:str | language:str] -> [*, own html:str | own lines:List(str)]
word highlight_lines
    highlight_html let html:str in html html lines end
end

# The name of the language a file is in, "" when it is not known: by the file's
# name, its ending or, with neither, the program its #! line names.  first_line may
# be more of the file, or "".
[*, path:str | first_line:str] -> [* | language:str]
word language_of
    let path:str line:str in
        path '/' __hl_after_last path!
        __HL_BY_FILE path __hl_by
        # (the longest ending first)
        path let rest:str in
            while dup 0 == rest.len 0 > and do
                rest '.' cut_char rest! 2drop
                drop __HL_BY_END rest __hl_by
            end
        end
        dup 0 == if drop __HL_BY_FILE path '.' cut_char 2drop __hl_by end
        dup 0 == line "#!" starts_with? and if drop __HL_BY_RUN line __hl_program __hl_by end
        let t:_HlTable in t if t t.name@ + t.name_len@ else "" end end
    end
end

[*, s:str | c:int] -> [* | s:str]
word __hl_after_last
    let s:str c in
        s.len for i in
            s.ptr s.len i - 1 - + let p in p u8@ c == if p 1 + i ret end end
        end
        s
    end
end

# The program of a #! line, without its place and version: `python` of
# "#!/usr/bin/env -S python3.12 -u".
[* | line:str] -> [* | name:str]
word __hl_program
    2 - swap 2 + swap 10 cut_char 2drop let rest:str in
        begin
            rest trim ' ' cut_char rest! '/' __hl_after_last trim let name:str in
                name.len 0 == if name ret end
                name "env" streq if continue end
                name.ptr u8@ '-' == or-if name '=' index_of_byte 0 >= end if continue end
                while name.len 1 > and-if name.ptr name.len + 1 - u8@ is? ['0'..'9' | '.'] end do name.len 1 - name.len! end
                name ret
            end
        again
    end
end

# ---------------------------------------------------------------------------
#  Declaring a language
# ---------------------------------------------------------------------------

# An error at the token.
[*, msg:any | tok:any] -> [*]
word __hl-fail
    let msg tok in
        "error" "language-invalid" "ct_diagnostic" nil msg tok token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

[*, map:any | key:any] -> [* | value:any]
word __hl-get map-get drop end
compile-only

[*, map:any, key:any | value:any] -> [*]
word __hl-put map-set drop end
compile-only

[*, list:any | value:any] -> [*]
word __hl-add list-append drop end
compile-only

# The strings from the nil on, joined.
[*, nil:any, parts ... | last:any] -> [* | text:any]
word __hl-join
    begin
        swap dup nil? if drop break end
        swap string-append
    again
end
compile-only

# The place of the text among those with blanks between them, -1: none.
[*, text:any | names:any] -> [* | i:int]
word __hl-which " " string-split swap list-find drop end
compile-only

# A string's bytes.
[* | text:any] -> [*, addr:ptr | len:int]
word __hl-cells
    8 halloc let s p in
        p s !
        p @ s string-utf8-length
        p hfree
    end
end
compile-only

# The first 8 bytes at p of n, as a number.
[*, p:ptr | n:int] -> [* | bytes:int]
word __hl-packed let p n in 0 n 8 min for i in p i + u8@ i 8 * shl bor end end end
compile-only

# A text of 1 to 8 bytes as a number, and its length.
[*, text:any | tok:any] -> [*, bytes:int | n:int]
word __hl-short
    let text tok in
        text __hl-cells let p n in
            n 8 > if nil "'" text "' is too long here: 8 bytes at most" __hl-join tok __hl-fail end
            p n __hl-packed n
        end
    end
end
compile-only

# The line's words.
[* | line:any] -> [* | words:any]
word __hl-split
    "\t" " " string-replace " " string-split list-new let ws out in
        ws list-length for i in ws i list-get dup "" string-equal? if drop else out swap __hl-add end end
        out
    end
end
compile-only

# The class of that name.
[*, name:any | tok:any] -> [* | class:int]
word __hl-class
    let name tok in
        name "plain keyword type mark name text comment number add del" __hl-which let i in
            i 0 < if
                nil "'" name "' is no class: plain, keyword, type, mark, name, text, comment, number, add or del" __hl-join tok __hl-fail
            end
            i
        end
    end
end
compile-only

# The flags at the end of a line, from the word at i on, put in the rule.
[*, rule:any, ws:any, i:int | tok:any] -> [*]
word __hl-flags
    0 let rule ws i tok flags in
        while i ws list-length < do
            ws i list-get let w in
                w "\\ nested first start apart word closed" __hl-which let k in
                    k 0 >= if flags 1 k shl bor flags!
                    else
                        w "unless after holes" __hl-which 0 < if nil "'" w "' says nothing here: \\, unless, nested, first, start, apart, word, closed, after or holes" __hl-join tok __hl-fail end
                        1 i+!
                        i ws list-length >= if nil "a text is missing after `" w "`" __hl-join tok __hl-fail end
                        rule w ws i list-get __hl-put
                    end
                end
            end
            1 i+!
        end
        rule "flags" flags __hl-put
    end
end
compile-only

# How many words each kind of rule has after its class, by its number.
[*] -> [* | counts:any]
word __hl-counts "1 2 2 1 5 1 1 1 1 1" end
compile-only

# One line of the declaration.
[*, m:any, ws:any | tok:any] -> [*]
word __hl-line
    let m ws tok in
        ws 0 list-get ws list-length let what n in
            what "line block quote char fence prefix fixed heredoc regex code" __hl-which let kind in
                kind 0 >= if
                    __hl-counts " " string-split kind list-get try-string>int drop let count in
                        n count 2 + < and-if kind __HL_FENCE == n 6 == and not end if
                            nil "`" what "` has a class and " count int>string " text" count 1 == if "" else "s" end " after it" __hl-join tok __hl-fail
                        end
                        map-new "kind" kind map-set "class" ws 1 list-get tok __hl-class map-set "open" ws 2 list-get map-set let r in
                            kind __HL_BLOCK == kind __HL_QUOTE == or if r "close" ws 3 list-get __hl-put
                            elif kind __HL_FENCE == if
                                r "fill" ws 3 list-get __hl-put r "holes" ws 4 list-get __hl-put
                                r "close" n 6 > if ws 5 list-get ws 6 list-get string-append else ws 5 list-get end __hl-put
                            else r "close" ws 2 list-get __hl-put end
                            r ws count 2 + tok __hl-flags
                            m "rules" __hl-get r __hl-add
                        end
                    end
                    ret
                end
            end
            what "also files runs" __hl-which 0 >= if
                m what __hl-get ws 1 n list-slice list-extend drop ret
            end
            what "keywords types marks defines" __hl-which let k in
                k 0 >= if
                    n 1 - for i in
                        ws i 1 + list-get let w in
                            m "case" __hl-get if w string-lower w! end
                            m "words" __hl-get w k 3 == if m "words" __hl-get w map-get if 255 band else drop __HL_KEYWORD end 256 bor
                            else k 1 + end __hl-put
                        end
                    end
                    ret
                end
            end
            what "letters" string-equal? if
                n 1 - for i in
                    ws i 1 + list-get let w in
                        w "all" string-equal? if m "all" 1 __hl-put else m "letters" m "letters" __hl-get w string-append __hl-put end
                    end
                end ret
            end
            what "separators" string-equal? if m "separators" ws 1 n list-slice "" string-join __hl-put ret end
            what "any-case" string-equal? if
                m "words" __hl-get map-length if "`any-case` stands before the words" tok __hl-fail end
                m "case" 1 __hl-put ret
            end
            what "no-numbers" string-equal? if m "numbers" 0 __hl-put ret end
            what "capitals" string-equal? if m "flags" m "flags" __hl-get __HL_CAPITALS bor __hl-put ret end
            what "past-parens" string-equal? if m "flags" m "flags" __hl-get __HL_PAST bor __hl-put ret end
            what "digits" string-equal? n 2 == and if m "quote" ws 1 list-get tok __hl-short drop __hl-put ret end
            what "keys" string-equal? n 1 > and if
                map-new "text" ws 1 list-get map-set let k in k ws 2 tok __hl-flags m "keys" __hl-get k __hl-add end ret
            end
            what "inside" string-equal? n 5 == and if m "insides" __hl-get ws 1 5 list-slice __hl-add ret end
            nil "'" what "' says nothing of a language here (the top of highlight.sl has what does)" __hl-join tok __hl-fail
        end
    end
end
compile-only

# The declaration's text (a string literal's token) read into a map.
[* | tok:any] -> [* | m:any]
word __hl-read
    map-new "also" list-new map-set "files" list-new map-set "runs" list-new map-set
    "words" map-new map-set "rules" list-new map-set "keys" list-new map-set "insides" list-new map-set
    "letters" "" map-set "separators" "" map-set "all" 0 map-set "case" 0 map-set "numbers" 1 map-set
    "flags" 0 map-set "quote" 0 map-set
    let tok m in
        tok nil? if m ret end
        tok token-lexeme 1 -1 string-slice "\n" string-split 1 let lines at in
            lines list-length for i in
                lines i list-get let line in
                    # (a \ and a " have a \ before them)
                    line "\\\\" "\x01" string-replace "\\\"" "\"" string-replace "\x01" "\\" string-replace
                    "{{" "{" string-replace __hl-split let ws in
                        ws list-empty? not if m ws tok at line string-length line string-strip string-length - + at line string-length + token-slice __hl-line end
                    end
                    at line string-length + 1 + at!
                end
            end
        end
        m
    end
end
compile-only

# A part of n bytes more in the table: its place, a multiple of 8.
[*, t:_HlTable | n:int] -> [* | at:int]
word __hl-room
    let t:_HlTable n in
        t.bytes@ n 7 + -8 band t.bytes+!
    end
end
compile-only

# The text in the table: its place and length.
[*, t:ptr | text:any] -> [*, at:int | n:int]
word __hl-text
    __hl-cells let t p n in
        t n __hl-room let at in t at + p n memcpy 2drop at n end
    end
end
compile-only

# The words with the only slots they can be in: the fullest buckets first, each
# moved until all of its words have a free one.
[*, t:_HlTable, m:any | tok:any] -> [*]
word __hl-words
    list-new 1 1 let t:_HlTable m tok hashes buckets slots in
        m "words" __hl-get map-keys let ws in
            ws list-length let n in
                t n __HlWord.size * __hl-room t.words!
                n for i in
                    ws i list-get __hl-cells t t.words@ + i __HlWord.size * + let p len w:__HlWord in
                        p len __hl-packed w.head!
                        len 8 > if p len + 8 - 8 __hl-packed else 0 end w.tail!
                        t.case@ if
                            w.head@ t.case@ -1 64 len 8 min 8 * - shr band bor w.head!
                            len 8 > if w.tail@ t.case@ bor w.tail! end
                        end
                        len w.length!
                        m "words" __hl-get ws i list-get __hl-get w.info!
                        hashes w.head@ w.tail@ len __hl_mix __hl-add
                    end
                end
                while buckets n < do buckets 2 * buckets! end
                while slots n 3 * 2 / <= do slots 2 * slots! end
                list-new let by in
                    buckets for by list-new __hl-add end
                    n for i in by hashes i list-get buckets 1 - band list-get i __hl-add end
                    0 let fullest in
                        buckets for i in by i list-get list-length fullest max fullest! end
                        t buckets __hl-room t.buckets! buckets 1 - t.buckets_mask!
                        t slots 2 * __hl-room t.slots! slots 1 - t.slots_mask!
                        while fullest 0 > do
                            buckets for b in
                                by b list-get list-length fullest == if t b by b list-get hashes tok __hl-place end
                            end
                            -1 fullest+!
                        end
                    end
                end
            end
        end
    end
end
compile-only

# One bucket's words put in their slots.
[*, t:_HlTable, b:int, ws:any, hashes:any | tok:any] -> [*]
word __hl-place
    0 let t:_HlTable b ws hashes tok moved in
        begin
            0 let done in
                while done ws list-length < do
                    hashes ws done list-get list-get moved t.slots_mask@ __hl_slot 2 * t t.slots@ + + let slot in
                        slot u16@ if break end
                        slot ws done list-get 1 + u16!
                    end
                    1 done+!
                end
                done ws list-length == if t t.buckets@ + b + moved u8! ret end
                done for i in
                    hashes ws i list-get list-get moved t.slots_mask@ __hl_slot 2 * t t.slots@ + + 0 u16!
                end
            end
            1 moved+!
            moved 255 > if "two words of this language are too much alike for its table" tok __hl-fail end
        again
    end
end
compile-only

# What each byte is.
[*, t:_HlTable | m:any] -> [*]
word __hl-classes
    let t:_HlTable m in
        t t.classes@ + m "letters" __hl-get __hl-cells m "separators" __hl-get __hl-cells let c letters:str separators:str in
            256 for i in
                m "all" __hl-get if i 32 > separators i index_of_byte 0 < and
                else i is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '_' | 128..255] or-if letters i index_of_byte 0 >= end end
                if __HL_LETTER else 0 end
                i is? ['0'..'9'] m "numbers" __hl-get and if __HL_DIGIT bor end
                i '.' == m "numbers" __hl-get and m "all" __hl-get not and if __HL_DOT bor end
                t t.heads@ + i + u8@ if __HL_OPENS bor end
                i is? ['{' | '}'] m "holes?" map-has? and if __HL_OPENS bor end
                c i + swap u8!
            end
        end
    end
end
compile-only

# The rules, and the first one for each byte: a longer one before a shorter.
[*, t:_HlTable, m:any | tok:any] -> [*]
word __hl-rules
    let t:_HlTable m tok in
        m "rules" __hl-get dup list-length let rs n in
            n 64 > if "a language has 64 rules at most" tok __hl-fail end
            t n __HlRule.size * __hl-room t.rules!
            n for i in
                rs i list-get t t.rules@ + i __HlRule.size * + let r e:__HlRule in
                    r "kind" __hl-get e.kind! r "class" __hl-get e.class! r "flags" __hl-get e.flags!
                    r "open" __hl-get tok __hl-short e.open_len! e.open!
                    r "close" __hl-get tok __hl-short e.close_len! e.close!
                    r "unless" map-get if tok __hl-short 0 > if e.unless! else drop end else drop end
                    r "holes" map-get if tok __hl-short e.hole_len! e.hole! m "holes?" 1 __hl-put else drop end
                    r "after" map-get if tok __hl-short drop e.after! else drop end
                    r "fill" map-get if dup "any" string-equal? if drop 1 else tok __hl-short drop end e.fill! else drop end
                end
            end
            8 for len in
                n for i in
                    n i - let k in
                        t t.rules@ + k 1 - __HlRule.size * + let e:__HlRule in
                            e.open_len@ len 1 + == if
                                t t.heads@ + e.open@ 255 band + let head in head u8@ e.next! head k u8! end
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

# The table of the language, in memory of its own.
[*, name:any, m:any | tok:any] -> [* | t:_HlTable]
word __hl-table
    let name m tok in
        m "words" __hl-get map-length 64 * m "rules" __hl-get list-length __HlRule.size * + 16384 + let size in
            size halloc let t:_HlTable in
                t size memzero
                _HlTable.size t.bytes!
                t name token-lexeme ":" string-split list-last __hl-text t.name_len! t.name!
                t m "also" __hl-get " " string-join __hl-text t.also_len! t.also!
                t m "files" __hl-get " " string-join __hl-text t.files_len! t.files!
                t m "runs" __hl-get " " string-join __hl-text t.runs_len! t.runs!
                t.name_len@ t.also_len@ + t.files_len@ + t.runs_len@ + 8192 > if "this language has too many names" tok __hl-fail end
                m "case" __hl-get if 0x2020202020202020 t.case! end
                m "flags" __hl-get m "all" __hl-get bor t.flags!
                m "quote" __hl-get t.quote!
                t 256 __hl-room t.classes! t 256 __hl-room t.heads!
                t m tok __hl-rules
                t m __hl-classes
                m "keys" __hl-get let ks in
                    ks list-length t.keys_n!
                    t ks list-length __HlKey.size * __hl-room t.keys!
                    ks list-length for i in
                        ks i list-get t t.keys@ + i __HlKey.size * + let k e:__HlKey in
                            k "text" __hl-get tok __hl-short e.len! e.text! k "flags" __hl-get e.flags!
                        end
                    end
                end
                m "insides" __hl-get let is_ in
                    is_ list-length t.insides_n!
                    t is_ list-length __HlInside.size * __hl-room t.insides!
                    is_ list-length for i in
                        is_ i list-get t t.insides@ + i __HlInside.size * + let k e:__HlInside in
                            k 0 list-get tok __hl-short e.token_len! e.token!
                            k 1 list-get tok __hl-short e.open_len! e.open!
                            k 2 list-get tok __hl-short e.close_len! e.close!
                            t k 3 list-get __hl-text e.name_len! e.name!
                        end
                    end
                end
                t m tok __hl-words
                t
            end
        end
    end
end
compile-only

# The table as the body of an :asm word that gives its address.
[* | t:_HlTable] -> [* | text:any]
word __hl-asm
    list-new let t:_HlTable out in
        out "    lea rax, [rel .t]\n    sub r12, 8\n    mov [r12], rax\n    ret\n    align 8\n.t:" __hl-add
        t.bytes@ 8 / for i in
            out i 16 % if ", " else "\n    dq " end __hl-add
            out t i 8 * + @ int>string __hl-add
        end
        out "\n" __hl-add
        out "" string-join
    end
end
compile-only

# The text read as source, placed at the token.
[*, text:any | at:any] -> [*]
word __hl-emit ct-tokens-at list>syntax emit end
compile-only

# The word that gives the i-th of the languages, 0 behind the last.
[*, word:any, names:any | at:any] -> [*]
word __hl-list
    list-new let w names at out in
        out nil "word " w " match " __hl-join __hl-add
        names list-length for i in out nil "[" i int>string "] => " names i list-get ".language " __hl-join __hl-add end
        out "[_] => 0 end end" __hl-add
        out "" string-join at __hl-emit
        w "[* | i:int] -> [* | table:ptr]" ct-def-set-kinds drop
    end
end
compile-only

# The languages declared up to here are the library's own.
[*] -> [*]
word __hl-own
    ct-parser-current `_hl_own` syntax>list 0 list-get token-lexeme `_hl_more` syntax>list 0 list-get token-lexeme let at own more in
        own "highlight:names" list-new ct-store-get-or at __hl-list
        more list-new at __hl-list
        "highlight:names" list-new ct-store-set
        "highlight:more" 1 ct-store-set
    end
end
immediate
compile-only

# language NAME ... end: see the top.
[*] -> [*]
word language
    ct-parser-current let at in
        ct-parser-definition nil? not if "language stands at the top level" at __hl-fail end
        ct-parser-eof? if "language needs a name" at __hl-fail end
        ct-parser-consume nil let name body in
            begin
                ct-parser-eof? if "this language has no end" name __hl-fail end
                ct-parser-consume let t in
                    t token-lexeme "end" string-equal? if break end
                    t token-lexeme "\"" string-starts-with? not body nil? not or if "a { that is only a character is written {{ here" t __hl-fail end
                    t body!
                end
            again
            name body __hl-read name __hl-table __hl-asm name token-lexeme let asm n in
                name n ".language" string-append token-with-lexeme name asm token-with-lexeme
                let table text in `:asm $(table) { $(text) } ;` emit end
                n ".language" string-append "[*] -> [* | table:ptr]" ct-def-set-kinds drop
                "highlight:names" list-new ct-store-get-or let names in
                    names n __hl-add
                    "highlight:names" names ct-store-set
                    "highlight:more" ct-store-has? if
                        `_hl_more` syntax>list 0 list-get token-lexeme let more in
                            more ct-def-unregister
                            more names at __hl-list
                        end
                    end
                end
            end
        end
    end
end
immediate
compile-only

[*] -> [*]
word __hl-forms-on
    "language NAME text" ct-parser-register-definition-form
    "language" ct-parser-register-block-opener
end
compile-only
compile-time __hl-forms-on

# ---------------------------------------------------------------------------
#  The languages
# ---------------------------------------------------------------------------

language l2
    files .sl
    runs l2 l2s
    letters all
    separators ( ) [ ] { } ; , " # `
    keywords if elif else end for while do begin again break continue ret let in match when => and-if or-if is?
    keywords foreach range defer on-failure arena-scope try catch finally throw import as only from private inline
    keywords immediate compile-only runtime-only compile-time priority must-use wrapping noinline preserve pure
    keywords noreturn ifdef ifndef endif test nil call
    defines word :asm struct cstruct cunion field cfield const global enum variant bits type macro extern
    defines page routes hook language grammar rule stack query table
    types int str ptr bool any float i8 i16 i32 i64 u8 u16 u32 u64 f32 f64
    marks -> R: --
    line comment #
    block text " " \
    char text '
    block mark [* ]
    fixed keyword q(
    inside :asm { } nasm
end

language c
    files .c .h
    keywords auto break case const constexpr continue default do else extern for goto if inline register
    keywords restrict return sizeof static static_assert switch typedef typeof volatile while _Alignas _Alignof
    keywords _Atomic _Generic _Noreturn _Static_assert _Thread_local alignas alignof thread_local true false
    keywords nullptr NULL asm __asm__ __attribute__
    marks #define
    defines struct union enum #define
    types void char short int long float double signed unsigned bool _Bool _Complex size_t ssize_t ptrdiff_t
    types int8_t int16_t int32_t int64_t uint8_t uint16_t uint32_t uint64_t intptr_t uintptr_t wchar_t off_t
    types pid_t time_t va_list FILE
    digits '
    line comment //
    block comment /* */
    quote text " " \
    quote text ' ' \
    prefix mark # first
end

language cpp
    also c++ cxx
    files .cpp .cc .cxx .hpp .hh .hxx .ipp .inl .ino
    keywords alignas alignof and asm auto break case catch concept const consteval constexpr constinit const_cast
    keywords continue co_await co_return co_yield decltype default delete do dynamic_cast else explicit export
    keywords extern false final for friend goto if import inline module mutable new noexcept not NULL nullptr
    keywords operator or override private protected public register reinterpret_cast requires return sizeof
    keywords static static_assert static_cast switch template this thread_local throw true try typedef typeid
    keywords typename using virtual volatile while xor
    marks #define
    defines class struct union enum namespace #define
    types void char short int long float double signed unsigned bool wchar_t char8_t char16_t char32_t size_t
    types ssize_t ptrdiff_t int8_t int16_t int32_t int64_t uint8_t uint16_t uint32_t uint64_t intptr_t uintptr_t
    types string string_view vector map set unordered_map unordered_set array optional variant pair tuple
    types unique_ptr shared_ptr weak_ptr function
    digits '
    line comment //
    block comment /* */
    quote text " " \
    quote text ' ' \
    fence text R" any ( ) "
    prefix mark # first
    prefix mark [[
end

language python
    also python3
    files .py .pyi .pyw .bzl SConstruct wscript
    runs python pypy
    keywords False None True and as assert async await break case continue del elif else except finally for from
    keywords global if import in is lambda nonlocal not or pass raise return self try while with yield
    defines def class
    types bool bytearray bytes complex dict float frozenset int list memoryview object range set str tuple type
    line comment #
    block text """ """ \
    block text ''' ''' \
    quote text " " \
    quote text ' ' \
    prefix mark @ first
    prefix plain .
end

language shell
    also bash zsh ksh console
    files .sh .bash .zsh .ksh .bashrc .bash_profile .profile .zshrc .envrc PKGBUILD configure
    runs sh bash dash zsh ksh ash
    letters - .
    keywords if then elif else fi for while until do done case esac in select time return exit break continue
    keywords local export readonly declare typeset unset alias source eval exec set shift trap true false
    keywords echo printf read test cd
    defines function
    keys () first
    line comment # apart
    block text " " \
    block text ' '
    block text $' ' \
    heredoc text << apart
    heredoc text <<- apart
    fixed plain <<<
    fixed plain \"
    fixed plain \'
    fixed plain \\
    prefix type $
    quote type ${ } closed
    fixed type $@
    fixed type $*
    fixed type $#
    fixed type $?
    fixed type $!
    fixed type $$
end

language javascript
    also node ecmascript
    files .js .mjs .cjs .jsx
    runs node deno bun
    letters $
    keywords as async await break case catch const continue debugger default delete do else export extends false
    keywords finally for if import in instanceof let new null of return static super switch this
    keywords throw true try typeof undefined var void while with yield NaN Infinity
    defines function class
    types Array ArrayBuffer BigInt Boolean Date Error Function JSON Map Math Number Object Promise Proxy Reflect
    types RegExp Set String Symbol Uint8Array WeakMap WeakSet
    line comment //
    block comment /* */
    quote text " " \
    quote text ' ' \
    block text ` ` \ holes ${
    regex text /
    prefix plain .
    fixed plain ...
    prefix mark @
end

language typescript
    files .ts .mts .cts .tsx
    runs ts-node tsx
    letters $
    keywords abstract as asserts async await break case catch const continue debugger declare default delete do
    keywords else export extends false finally for if implements import in infer instanceof is keyof let
    keywords new null of override private protected public readonly return satisfies static super switch this
    keywords throw true try typeof undefined unique var void while with yield NaN Infinity
    defines function class interface type enum namespace module
    types any bigint boolean never number object string symbol unknown Array ArrayBuffer Date Error Map Math
    types Object Partial Pick Omit Promise Readonly Record RegExp Set Uint8Array WeakMap
    line comment //
    block comment /* */
    quote text " " \
    quote text ' ' \
    block text ` ` \ holes ${
    regex text /
    prefix plain .
    fixed plain ...
    prefix mark @
end

language go
    also golang
    files .go
    keywords break case chan const continue default defer else fallthrough for go goto if import interface map
    keywords range return select struct switch var true false nil iota
    defines func type package
    past-parens
    types any bool byte comparable complex64 complex128 error float32 float64 int int8 int16 int32 int64 rune
    types string uint uint8 uint16 uint32 uint64 uintptr
    line comment //
    block comment /* */
    quote text " " \
    quote text ' ' \
    block text ` `
    prefix plain .
    fixed plain ...
end

language rust
    files .rs
    keywords as async await break const continue crate dyn else extern false for if impl in let loop match move
    keywords mut pub ref return self static super true unsafe use where while yield
    defines fn struct enum trait type mod union
    types bool char f32 f64 i8 i16 i32 i64 i128 isize str u8 u16 u32 u64 u128 usize Self String Vec Option Result
    types Box Rc Arc Cell RefCell HashMap HashSet BTreeMap Some None Ok Err
    line comment //
    block comment /* */ nested
    block text " " \
    fence text r # " "
    fence text br # " "
    char text '
    prefix type '
    quote mark #[ ] closed
    quote mark #![ ] closed
    prefix plain .
    fixed plain ..
end

language java
    files .java
    keywords abstract assert break case catch const continue default do else exports extends false final finally
    keywords for goto if implements import instanceof module native new non-sealed null open opens permits private
    keywords protected provides public requires return sealed static strictfp super switch synchronized this throw
    keywords throws to transient true try uses var volatile when while with yield
    defines class interface enum record package
    types boolean byte char double float int long short void Boolean Byte Character Double Float Integer List Long
    types Map Object Optional Set Short String
    line comment //
    block comment /* */
    block text """ """ \
    quote text " " \
    quote text ' ' \
    prefix mark @
    prefix plain .
end

language csharp
    also c# cs
    files .cs .csx
    keywords abstract as async await base break case catch checked const continue default delegate do else event
    keywords explicit extern false finally fixed for foreach get goto if implicit in init internal is lock new null
    keywords operator out override params partial private protected public readonly ref required return sealed set
    keywords sizeof stackalloc static switch this throw true try typeof unchecked unsafe using var virtual
    keywords volatile when where while with yield
    defines class struct interface enum record namespace
    types bool byte char decimal double dynamic float int long nint nuint object sbyte short string uint ulong
    types ushort void String Task List Dictionary
    line comment //
    block comment /* */
    block text """ """
    quote text " " \
    quote text $" " \
    block text @" " unless "
    block text $@" " unless "
    quote text ' ' \
    prefix mark # first
    prefix plain .
    fixed plain ..
end

language zig
    files .zig .zon
    keywords addrspace align allowzero and asm async await break callconv catch comptime const continue defer else
    keywords errdefer error export extern false for if inline linksection noalias noinline nosuspend null or orelse
    keywords packed pub resume return struct enum union opaque suspend switch test threadlocal true try undefined
    keywords unreachable usingnamespace var volatile while
    defines fn
    types anyerror anyframe anyopaque anytype bool c_char c_int c_long c_uint c_ulong comptime_float comptime_int
    types f16 f32 f64 f80 f128 i8 i16 i32 i64 i128 isize noreturn type u1 u2 u3 u4 u5 u6 u7 u8 u16 u32 u64 u128
    types usize void
    line comment //
    line text \\
    quote text " " \
    char text '
    prefix mark @
    prefix plain .
    fixed plain ..
end

language lua
    files .lua .rockspec
    runs lua luajit
    keywords and break do else elseif end false for goto if in local nil not or repeat return self then true until
    keywords while
    defines function
    types coroutine debug io math os package string table utf8
    line comment --
    fence comment --[ = [ ] ]
    fence text [ = [ ] ]
    quote text " " \
    quote text ' ' \
    prefix plain .
    prefix plain :
    fixed plain ..
end

language ruby
    also jruby
    files .rb .rake .gemspec .ru Rakefile Gemfile Vagrantfile
    runs ruby jruby
    letters ? !
    keywords BEGIN END alias and begin break case defined? do else elsif end ensure false for if in loop next nil
    keywords not or redo require require_relative rescue retry return self super then true undef unless until when
    keywords while yield private protected public attr_reader attr_writer attr_accessor include extend raise
    defines def class module
    types Array Float Hash Integer Module Object Proc Range Regexp String Struct Symbol Time
    line comment #
    block comment =begin =end start
    block text " " \ holes #{
    block text ' ' \
    block text ` ` \ holes #{
    quote text %w[ ]
    quote text %i[ ]
    heredoc text <<~
    heredoc text <<-
    regex text /
    prefix text :
    fixed plain ::
    prefix plain @
    prefix plain @@
    prefix plain $
    prefix plain .
    fixed plain ..
end

language php
    files .php .phtml .php5
    runs php
    any-case
    keywords abstract and as break case catch clone const continue declare default do echo else elseif empty
    keywords endfor endforeach endif endswitch endwhile extends final finally fn for foreach global goto if
    keywords implements include include_once instanceof insteadof isset list match new null or parent print private
    keywords protected public readonly require require_once return self static switch throw true false try unset use
    keywords var while xor yield
    defines function class interface trait enum namespace
    types array bool callable float int iterable mixed never object string void
    line comment //
    line comment #
    quote mark #[ ] closed
    block comment /* */
    block text " " \
    block text ' ' \
    heredoc text <<<
    prefix plain $
    prefix plain ->
    prefix plain ::
    fixed mark <?php
    fixed mark <?=
    fixed mark ?>
end

language sql
    also sqlite mysql postgresql postgres plsql
    files .sql .ddl
    any-case
    keywords add all alter analyze and any as asc attach autoincrement before after begin between by cascade case
    keywords cast check collate column commit conflict constraint create cross current_date current_time
    keywords current_timestamp declare default deferred delete desc distinct do drop each else end escape except
    keywords execute exists explain false fetch filter following for foreign from full generated glob grant group
    keywords having if ignore immediate in inner insert instead intersect into is isnull join key lateral left like
    keywords limit loop materialized natural no not nothing notnull null of offset on only or order outer over
    keywords partition plan pragma preceding primary range recursive references regexp release rename replace
    keywords restrict return returning returns revoke right rollback row rows savepoint select set some temp
    keywords temporary then to transaction true truncate unbounded union unique update using vacuum values when
    keywords where window with without
    defines table view index trigger function procedure database schema sequence
    types bigint bigserial binary blob boolean bytea char date datetime decimal double enum float int integer
    types interval json jsonb money numeric real serial smallint text time timestamp timestamptz tinyint uuid
    types varbinary varchar varying xml
    line comment --
    block comment /* */
    block text ' ' unless '
    block name " " unless "
    block name ` `
    prefix plain .
end

language json
    also jsonc json5 webmanifest
    files .json .jsonc .json5 .geojson .webmanifest .babelrc .eslintrc .ipynb composer.lock
    keywords true false null
    keys :
    quote text " " \
    line comment //
    block comment /* */
end

language yaml
    files .yaml .yml .clang-format .clang-tidy
    letters - . /
    keywords true false null yes no on off True False
    keys : apart
    line comment # apart
    block text " " \
    quote text ' ' unless ' apart
    quote text ' ' unless ' after [
    quote text ' ' unless ' after ,
    quote text ' ' unless ' after {{
    fixed mark - word
    fixed mark --- start
    fixed mark ... start
    prefix type & apart
    prefix type * apart
    prefix type ! apart
    prefix type !! apart
end

language toml
    files .toml Cargo.lock poetry.lock Pipfile
    letters -
    keywords true false inf nan
    keys =
    line comment #
    quote name [ ] first
    quote name [[ ]] first
    block text """ """ \
    block text ''' '''
    quote text " " \
    quote text ' '
end

language ini
    also conf properties desktop
    files .ini .cfg .conf .properties .editorconfig .gitconfig .gitmodules .desktop .service .socket .timer .inf
    letters - .
    keywords true false yes no on off
    keys = first
    keys : first apart
    line comment ; first
    line comment # first
    quote name [ ] first
    quote text " " \ closed
end

language html
    also xml svg xhtml vue svelte
    files .html .htm .xhtml .xml .svg .xsd .xsl .xslt .rss .atom .plist .vue .svelte .csproj .ui
    letters - :
    no-numbers
    keys =
    block comment <!-- -->
    prefix keyword <
    prefix keyword </
    prefix mark <!
    prefix mark <?
    block text " " after =
    block text ' ' after =
    prefix number &
    prefix number &#
    inside <script > </script javascript
    inside <style > </style css
end

language css
    also scss sass less
    files .css .scss .less
    letters -
    keywords and or not only from to
    keys : apart
    block comment /* */
    line comment // apart
    quote text " " \
    quote text ' ' \
    prefix mark @
    prefix type .
    prefix number #
    prefix keyword !
end

language make
    also makefile mk
    files Makefile makefile GNUmakefile .mk .mak
    runs make
    letters - . / %
    keywords ifeq ifneq ifdef ifndef else endif include -include sinclude define endef export unexport override
    keywords undefine vpath
    keys : first
    keys :: first
    keys = first
    keys := first
    keys ::= first
    keys ?= first
    keys += first
    keys != first
    line comment #
    quote type $( ) closed
    quote type ${ } closed
    fixed type $@
    fixed type $<
    fixed type $^
    fixed type $?
    fixed type $*
    fixed type $%
    fixed plain $$
    fixed plain \#
    quote text " " \ closed
    quote text ' ' closed
end

language dockerfile
    also docker containerfile
    files Dockerfile Containerfile .dockerfile
    letters - .
    keywords FROM AS as RUN CMD LABEL MAINTAINER EXPOSE ENV ADD COPY ENTRYPOINT VOLUME USER WORKDIR ARG ONBUILD
    keywords STOPSIGNAL HEALTHCHECK SHELL
    keys = apart
    line comment # first
    quote text " " \
    quote text ' ' \ closed
    prefix type $
    quote type ${ } closed
    heredoc text <<
    heredoc text <<-
end

language nasm
    also asm assembler assembly gas
    files .asm .nasm .s .inc
    any-case
    letters . $ ?
    keywords mov movzx movsx movsxd movabs lea push pop xchg cmpxchg xadd bswap add adc sub sbb inc dec neg not and
    keywords or xor test cmp mul imul div idiv shl shr sal sar rol ror rcl rcr shld shrd bt bts btr btc bsf bsr
    keywords popcnt lzcnt tzcnt jmp je jne jz jnz ja jae jb jbe jg jge jl jle jc jnc jo jno js jns jp jnp jrcxz jecxz
    keywords call ret syscall sysenter int iret leave enter nop pause hlt ud2 int3 cpuid rdtsc rdtscp rdrand
    keywords sete setne setz setnz seta setae setb setbe setg setge setl setle setc setnc sets setns
    keywords cmove cmovne cmovz cmovnz cmova cmovae cmovb cmovbe cmovg cmovge cmovl cmovle cmovs cmovns
    keywords cbw cwde cdqe cwd cdq cqo cld std clc stc cli sti rep repe repne repz repnz lock movsb movsw movsd movsq
    keywords stosb stosw stosd stosq lodsb lodsq scasb scasq cmpsb cmpsq mfence lfence sfence prefetcht0
    keywords movd movq movss movaps movups movapd movupd movdqa movdqu movntdq movhlps movlhps
    keywords addss addsd subss subsd mulss mulsd divss divsd sqrtss sqrtsd minsd maxsd ucomisd comisd cvtsi2sd
    keywords cvttsd2si cvtss2sd cvtsd2ss addps addpd subps subpd mulps mulpd divps divpd xorps xorpd andps andpd
    keywords pxor por pand pandn paddb paddw paddd paddq psubb psubw psubd psubq pmuludq pmulld pcmpeqb pcmpeqw
    keywords pcmpeqd pcmpgtb pmovmskb pshufb pshufd punpcklbw punpckldq punpcklqdq psrldq pslldq psrlq psllq pminub
    keywords pmaxub ptest vzeroupper vmovdqa vmovdqu vpxor vpaddd aesenc pclmulqdq crc32
    marks section segment global extern default bits org align alignb db dw dd dq dt resb resw resd resq times equ
    marks %macro %define %assign incbin struc endstruc istruc iend rel abs byte word dword qword tword oword xmmword ptr
    defines %macro %define %assign
    types rax rbx rcx rdx rsi rdi rbp rsp rip r8 r9 r10 r11 r12 r13 r14 r15 eax ebx ecx edx esi edi ebp esp
    types r8d r9d r10d r11d r12d r13d r14d r15d ax bx cx dx si di bp sp r8w r9w r10w r11w r12w r13w r14w r15w
    types al bl cl dl ah bh ch dh sil dil bpl spl r8b r9b r10b r11b r12b r13b r14b r15b cs ds es fs gs ss
    types xmm0 xmm1 xmm2 xmm3 xmm4 xmm5 xmm6 xmm7 xmm8 xmm9 xmm10 xmm11 xmm12 xmm13 xmm14 xmm15
    types ymm0 ymm1 ymm2 ymm3 ymm4 ymm5 ymm6 ymm7 ymm8 ymm9 ymm10 ymm11 ymm12 ymm13 ymm14 ymm15
    keys : first
    line comment ;
    line comment # first
    line comment //
    block comment /* */
    quote text " "
    quote text ' '
    quote text ` ` \
    prefix mark %
end

language diff
    also patch udiff
    files .diff .patch .rej
    no-numbers
    line add + start
    line del - start
    line mark +++ start word
    line mark --- start word
    line type @@ start
    line mark diff start word
    line mark index start word
    line mark Index: start word
    line mark new start word
    line mark deleted start word
    line mark old start word
    line mark rename start word
    line mark Binary start word
end

language markdown
    also md commonmark
    files .md .markdown .mkd .mdx
    no-numbers
    line keyword # start word
    line keyword ## start word
    line keyword ### start word
    line keyword #### start word
    line keyword ##### start word
    line keyword ###### start word
    line comment > first
    block comment <!-- -->
    code mark ``` first
    code mark ~~~ first
    quote text ` ` closed
    quote text `` `` closed
    quote type ** ** closed
    quote text ]( ) closed
    fixed mark - first word
    fixed mark * first word
    fixed mark + first word
    fixed plain \`
    fixed plain \*
end

language forth
    also gforth
    files .fth .4th .fs .forth
    runs gforth pforth
    letters all
    any-case
    keywords ; if else then do ?do loop +loop i j leave unloop begin until while repeat again case of endof endcase
    keywords exit recurse does> immediate postpone literal ['] ' char [char] to is [ ] execute allot
    keywords dup drop swap over rot nip tuck 2dup 2drop >r r> r@ @ ! c@ c! , c, cells cell+
    defines : variable constant create value defer 2variable 2constant fvariable fconstant marker
    line comment \ word
    block comment ( ) word
    block text s" " word
    block text c" " word
    block text ." " word
    block text abort" " word
    block text .( ) word
end

language haskell
    also hs
    files .hs .lhs .hsc
    runs runhaskell runghc stack
    letters '
    capitals
    keywords as case deriving do else family forall foreign hiding if import in infix infixl infixr instance let mdo
    keywords of qualified then where
    defines class data newtype type module
    keys :: first
    line comment --
    block comment {{- -} nested
    block mark {{-# #-}
    quote text " " \
    char text '
end

language nix
    files .nix flake.lock
    letters - '
    keywords assert else false if in inherit let null or rec then true with
    types builtins derivation import map throw abort toString
    keys =
    line comment #
    block comment /* */
    block text " " \ holes ${
    block text '' '' unless '$\ holes ${
    prefix plain .
    fixed plain ...
end

language jai
    files .jai
    keywords break case cast continue defer else false for if ifx inline interface no_inline null operator
    keywords push_context remove return struct enum enum_flags union then true using while xx context it it_index
    types Any bool float float32 float64 int s8 s16 s32 s64 string Type u8 u16 u32 u64 void Code
    keys ::
    line comment //
    block comment /* */ nested
    quote text " " \
    heredoc text #string
    prefix mark #
    prefix mark @
    prefix plain .
    fixed plain ..
end

compile-time __hl-own
