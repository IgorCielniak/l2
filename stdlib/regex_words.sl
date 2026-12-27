# regex_words - regular expressions known when the program is compiled: each
# pattern becomes words with code for it alone
#
#   import regex_words.sl
#
#   regex Date "(?P<year>\\d{4})-(?P<month>\\d\\d)-(?P<day>\\d\\d)"
#
#   word main
#       "due 2026-12-24, paid" Date.search let d:Date in
#           d if d.year@ puts d.all@ puts end           # 2026, 2026-12-24
#       end
#       "no date" Date.matches? puti cr                 # 0
#       0
#   end
#
# `regex NAME "PATTERN"`, at the top level, makes a struct NAME, whose fields
# are the texts a match took (kind str, parts of the text searched; "" at
# address 0 for a group that took no part in the match), and words:
#
#   m.all@              the whole match
#   m.year@             the group (?P<year>...)
#   m.g1@  m.g2@  ...   a group without a name, by its number
#
#   NAME.matches?       [*, text | len] -> [* | flag]
#                       whether it matches somewhere in the text
#   NAME.search         [*, text | len] -> [* | m:NAME]
#                       the first match, 0 for none.  m is one place for each
#                       pattern and is written by the next NAME.search
#   NAME.search_from    [*, m:NAME, text, len | start] -> [* | found:flag]
#                       the first match from the position start on, into an m
#                       of the caller's (NAME.size bytes)
#   NAME.next           [*, m:NAME, text | len] -> [* | found:flag]
#                       the match after the one in m, or the first when m.all
#                       is "" at address 0 (`NAME.size` zero bytes).  It gives
#                       the matches regex_find_all gives:
#                           m NAME.size memzero
#                           while m text NAME.next do m.all@ puts end
#   NAME.count          [*, text | len] -> [* | n:int]    how many those are
#   NAME.replace        [*, text, len, repl | repl_len] -> [*, addr | len]
#                       regex_replace: a new string, with \1 and \g<N> in repl
#   NAME.find_all       [*, text | len] -> [* | sl:ptr]   regex_find_all
#   NAME.split          [*, text | len] -> [* | sl:ptr]   regex_split
#
# Only the words used are in the program.  They keep no state but
# NAME.search's place: all others can run in several threads at once.
#
# The patterns are regex.sl's, and so are the matches, groups included: see
# there for the syntax.  REGEX_ICASE and the like are written in the pattern,
# (?i) (?m) (?s) at its start.  Several strings in a row are one pattern.  A
# wrong pattern is an error where it is wrong.
#
# How long a search takes.  The code looks for the place where a match can
# start with vector instructions, 16 bytes at a time, when the pattern begins
# with bytes that are rare enough.  A repetition of one byte or set that can
# only end in one place (`\w+=`, `"[^"]*"`) and a choice between ways that
# start with other bytes are taken without going back.  Where a pattern has to
# go back, a long search notes the choices that failed and takes none twice:
# the time grows with the length of the text, not faster.  With a
# back-reference, or a look-around that has a choice or a group in it, it
# cannot, and gives up (finds nothing) where regex.sl does.
#
# There is no table and no interpreter in the program.  The choices to go
# back to are on the native stack, 1 KB of it, and in memory from the system
# when there are more.

import stdlib.sl
import regex.sl
import str.sl
import strbuf.sl
import hma.sl
import gvars.sl

# ---------------------------------------------------------------------------
#  What the words of all patterns share
# ---------------------------------------------------------------------------

# (A search is NAME.__run, [*, m, text, len, start | must] -> [* | found]: m may
# be 0; must: a match of nothing at start does not count.)

#_rxw_next [*, run:WordAddr, m:ptr, text:ptr | len:int] -> [* | found:flag]
# The match after the one in m, as regex_find_all has them.
word _rxw_next
    let run m t n in
        # (address 0 is "no match yet": an empty text there is looked for in m)
        t 0 == if m t! end
        m @ 0 == if m t n 0 0 run call ret end
        m 8 + @ let len in m t n m @ t - len + len 0 == run call end
    end
end

#_rxw_count [*, run:WordAddr, size:int, text:ptr | len:int] -> [* | count:int]
word _rxw_count
    2 pick halloc 0 let run size t n m count in
        m 16 memzero
        while run m t n _rxw_next do count 1 + count! end
        m hfree
        count
    end
end

#_rxw_find_all [*, run:WordAddr, size:int, text:ptr | len:int] -> [* | sl:ptr]
word _rxw_find_all
    2 pick halloc strlist_new let run size t n m sl in
        m 16 memzero
        while run m t n _rxw_next do sl m @ m 8 + @ strlist_push sl! end
        m hfree
        sl
    end
end

#_rxw_split [*, run:WordAddr, size:int, text:ptr | len:int] -> [* | sl:ptr]
word _rxw_split
    2 pick halloc strlist_new 0 let run size t n m sl last in
        t 0 == if m t! end
        m 16 memzero
        while run m t n _rxw_next do
            m @ t - let at in
                sl t last + at last - strlist_push sl!
                at m 8 + @ + last!
            end
        end
        sl t last + n last - strlist_push
        m hfree
    end
end

#__rxw_group [*, sb:ptr, m:ptr, size:int | g:int] -> [*]
# Appends group g of the match.
word __rxw_group
    let sb m size g in
        g 16 * size < if sb m g 16 * + dup @ swap 8 + @ strbuf_append drop end
    end
end

#__rxw_expand [*, sb:ptr, m:ptr, size:int, repl:ptr | repl_len:int] -> [*]
# Appends the replacement of the match (see regex_replace).
word __rxw_expand
    0 0 let sb m size r rn i c in
        while i rn < do
            r i + u8@ c! i 1 + i!
            c '\\' == i rn < and not if sb c strbuf_append_char drop continue end
            r i + u8@ c! i 1 + i!
            c '0' >= c '9' <= and if sb m size c '0' - __rxw_group continue end
            c 'g' == if
                0 let g in
                    i rn < if r i + u8@ '<' == else 0 end if
                        i 1 + i!
                        while i rn < if r i + u8@ dup '0' >= swap '9' <= and else 0 end do
                            g 10 * r i + u8@ '0' - + g! i 1 + i!
                        end
                        i rn < if i 1 + i! end
                    end
                    sb m size g __rxw_group
                end
                continue
            end
            sb c 'n' == if 10 elif c 't' == if 9 else c end strbuf_append_char drop
        end
    end
end

#_rxw_replace [*, run:WordAddr, size:int, text:ptr, len:int, repl:ptr | repl_len:int] -> [*, addr:ptr | len:int]
word _rxw_replace
    4 pick halloc 3 pick 16 + strbuf_new 0 let run size t n r rn m sb pos in
        t 0 == if m t! end
        while pos n <= if m t n pos 0 run call else 0 end do
            m @ t - m 8 + @ let at len in
                sb t pos + at pos - strbuf_append drop
                sb m size r rn __rxw_expand
                at len + pos!
                len 0 == if
                    pos n < if sb t pos + u8@ strbuf_append_char drop end
                    pos 1 + pos!
                end
            end
        end
        pos n < if sb t pos + n pos - strbuf_append drop end
        m hfree
        sb strbuf_detach
    end
end

# ---------------------------------------------------------------------------
#  Compile time: text
# ---------------------------------------------------------------------------

#__rg-join [*, nil, parts ... | last] -> [* | text]
# The strings from the nil on, joined.
word __rg-join
    begin
        swap dup nil? if drop break end
        swap string-append
    again
end
compile-only

#__rg-n [* | n:int] -> [* | text]
word __rg-n int>string end
compile-only

#__rg-get [*, map | key] -> [* | value]
word __rg-get map-get drop end
compile-only

#__rg-put [*, m, nil, parts ... | last] -> [*]
# A line of the code (its parts from the nil on; a label begins with a dot).
word __rg-put
    __rg-join let m s in
        m "code" __rg-get s "." string-starts-with? if s else "    " s string-append end list-append drop
    end
end
compile-only

#__rg-label [*] -> [* | text]
# A label of its own.
global __rg_labels
word __rg-label __rg_labels 1 +! ".l" __rg_labels @ __rg-n string-append end
compile-only

#__rg-at [* | pc:int] -> [* | text]
# The label of an instruction of regex.sl's.
word __rg-at ".i" swap __rg-n string-append end
compile-only

# ---------------------------------------------------------------------------
#  Compile time: what the pattern's instructions can do
# ---------------------------------------------------------------------------

# regex.sl's compiler parses the pattern and makes its instructions (3 cells
# each); the words below read them where they are.
const __RG_CHAR 0
const __RG_ANY 1
const __RG_ANYNL 2
const __RG_CLASS 3
const __RG_SPLIT 4
const __RG_JMP 5
const __RG_SAVE 6
const __RG_MATCH 7
const __RG_BOL 8
const __RG_EOL 9
const __RG_WORDB 10
const __RG_NWORDB 11
const __RG_STRBEG 12
const __RG_STREND 13
const __RG_PROGRESS 14
const __RG_LOOKI 15
const __RG_LOOKEND 16
const __RG_BREF 17

global __rg_prog        # the instructions
global __rg_np
global __rg_ng          # groups, the whole match included
global __rg_nreg        # repetitions that check their progress
global __rg_kind        # regex.sl's way to look for a start (0 to 4)
global __rg_hard        # a back-reference, or a look-around with a choice or a
                        # group: every choice counts, and none is noted
global __rg_pushed      # the code so far may have left a choice
global __rg_marks       # a byte an instruction: 1 jumped to, 2 not on every way, 4 a
                        # loop goes back to it
global __rg_quiet       # __rg-first: no choice is on the way
global __rg_choices     # the choices that are counted (and noted in a long search)
global __rg_slots       # the frame's cells so far
global __rg_looks       # a look-around with a choice or a group
global __rg_head        # the loop the pattern begins with, or -1

#__rg-op [* | pc:int] -> [* | op:int]
word __rg-op 24 * __rg_prog @ + u32@ end
compile-only

#__rg-a [* | pc:int] -> [* | a]
word __rg-a 24 * __rg_prog @ + 8 + @ end
compile-only

#__rg-b [* | pc:int] -> [* | b]
word __rg-b 24 * __rg_prog @ + 16 + @ end
compile-only

#__rg-mark [*, pc:int | bit:int] -> [*]
word __rg-mark let pc bit in __rg_marks @ pc + dup u8@ bit bor u8! end end
compile-only

#__rg-mark? [*, pc:int | bit:int] -> [* | flag:flag]
word __rg-mark? let pc bit in __rg_marks @ pc + u8@ bit band 0 != end end
compile-only

#__rg-back? [* | pc:int] -> [* | flag:flag]
# The end of a loop: regex.sl has a copy of the loop's choice there.
word __rg-back?
    let pc in
        pc __rg-op dup __RG_SPLIT == if drop pc __rg-a pc <= pc __rg-b pc <= or
        elif __RG_JMP == if pc __rg-a pc <=
        else 0 end
    end
end
compile-only

#__rg-head [* | pc:int] -> [* | head:int]
# Where the loop that ends at pc begins.
word __rg-head
    let pc in
        pc __rg-op __RG_JMP == if pc __rg-a ret end
        pc __rg-a pc __rg-b min 1 -
    end
end
compile-only

#__rg-byte? [* | pc:int] -> [* | flag:flag]
# It takes a byte.
word __rg-byte? __rg-op __RG_CLASS <= end
compile-only

#__rg-loop? [* | pc:int] -> [* | flag:flag]
# The choice at pc is a loop over one byte or set: pc, the byte, the end.
word __rg-loop?
    let pc in
        pc __rg-op __RG_SPLIT == if else 0 ret end
        pc 3 + __rg_np @ < if else 0 ret end
        pc 1 + __rg-byte? if pc 2 + __rg-back? if pc 2 + __rg-head pc == else 0 end else 0 end
    end
end
compile-only

#__rg-lazy? [* | pc:int] -> [* | flag:flag]
# The choice goes on after the repetition first.
word __rg-lazy? let pc in pc __rg-b pc 1 + == end end
compile-only

# A set is 257 bytes, each 0 or 1: one for each byte a text can go on with and
# one for its end.  (The loops over them are in assembly: a pattern has many.)

#__rg-set [*] -> [* | set:ptr]
word __rg-set 264 halloc dup 264 memzero end
compile-only

#__rg-until [*, set:ptr, from:int | v:int] -> [* | to:int]
# The first one from `from` on that is v, or 257.
:asm __rg-until [*, set:ptr:rdi, from:int:rcx | v:int:rax] -> [* | to:int:rcx] {
.next:
    cmp rcx, 257
    jge .end
    cmp [rdi + rcx], al
    je .end
    inc rcx
    jmp .next
.end:
}
;
compile-only

#__rg-both [*, set:ptr, set2:ptr | flip:int] -> [* | flag:flag]
# Whether one is in the set and in the other (flip 1: not in the other).
:asm __rg-both [*, set:ptr:rdi, set2:ptr:rsi | flip:int:rdx] -> [* | flag:flag:rcx] {
    mov ecx, 256
.next:
    movzx eax, byte [rsi + rcx]
    xor eax, edx
    test [rdi + rcx], al
    jnz .yes
    dec rcx
    jns .next
    xor ecx, ecx
    jmp .end
.yes:
    mov ecx, 1
.end:
}
;
compile-only

#__rg-join-set [*, to:ptr, from:ptr | flip:int] -> [*]
# Adds the first 256 of a set (flip 1: those not in it).
:asm __rg-join-set [*, to:ptr:rdi, from:ptr:rsi | flip:int:rdx] -> [*] {
    mov ecx, 255
.next:
    movzx eax, byte [rsi + rcx]
    xor eax, edx
    or [rdi + rcx], al
    dec rcx
    jns .next
}
;
compile-only

#__rg-add [*, set:ptr | pc:int] -> [*]
# The bytes an instruction takes.
word __rg-add
    let s pc in
        pc __rg-op let op in
            op __RG_CHAR == if s pc __rg-a + 1 u8! ret end
            op __RG_CLASS == if s pc __rg-a 0 __rg-join-set ret end
            __rg-set let none in
                op __RG_ANY == if none 10 + 1 u8! end
                s none 1 __rg-join-set
                none hfree
            end
        end
    end
end
compile-only

#__rg-bytes [* | pc:int] -> [* | set:ptr]
word __rg-bytes __rg-set dup rot __rg-add end
compile-only

#__rg-walk [*, set:ptr, seen:ptr | pc:int] -> [*]
word __rg-walk
    let s seen pc in
        begin
            pc __rg_np @ >= if ret end
            seen pc + u8@ if ret end
            seen pc + 1 u8!
            pc __rg-op let op in
                pc __rg-byte? if s pc __rg-add ret end
                op __RG_SPLIT == if 0 __rg_quiet! s seen pc __rg-a __rg-walk pc __rg-b pc!
                elif op __RG_JMP == if pc __rg-a pc!
                elif op __RG_PROGRESS == if s seen pc __rg-b __rg-walk pc 1 + pc!
                elif op __RG_LOOKI == if 0 __rg_quiet! pc __rg-a pc!
                elif op __RG_EOL == if s 10 + 1 u8! s 256 + 1 u8! ret
                elif op __RG_STREND == if s 256 + 1 u8! ret
                elif op __RG_MATCH == op __RG_LOOKEND == or op __RG_BREF == or if
                    s s 1 __rg-join-set s 256 + 1 u8! ret
                else pc 1 + pc! end
            end
        again
    end
end
compile-only

#__rg-first [* | pc:int] -> [* | set:ptr]
# What the text has to go on with for a match to go on from pc: another byte,
# or an end that is not in the set, and it fails.
word __rg-first
    __rg-set __rg_np @ 1 + halloc let pc s seen in
        seen __rg_np @ 1 + memzero
        1 __rg_quiet!
        s seen pc __rg-walk
        seen hfree
        s
    end
end
compile-only

#__rg-share? [*, set:ptr | set2:ptr] -> [* | flag:flag]
word __rg-share? 0 __rg-both end
compile-only

#__rg-in? [*, set:ptr | set2:ptr] -> [* | flag:flag]
# Whether the first is a part of the second.
word __rg-in? 1 __rg-both not end
compile-only

#__rg-all? [*, set:ptr | n:int] -> [* | flag:flag]
# The first n are all in it (256: every byte, 257: the end too).
word __rg-all? swap 0 0 __rg-until <= end
compile-only

#__rg-ranges [*, set:ptr | in:flag] -> [* | list]
# The ranges of bytes in the set (or not in it), as lo, hi, lo, hi, ...
word __rg-ranges
    list-new 0 let s want out at in
        begin
            s at want __rg-until at!
            at 256 >= if break end
            out at list-append drop
            s at want 1 bxor __rg-until 256 min at!
            out at 1 - list-append drop
        again
        out
    end
end
compile-only

#__rg-usable? [* | set:ptr] -> [* | flag:flag]
# Right after __rg-first: whether going on only with a byte of the set changes
# nothing.  With a look-around or a back-reference the choices on the way have
# to be counted, as regex.sl's do.
word __rg-usable?
    let s in
        __rg_hard @ __rg_quiet @ 0 == and if 0 ret end
        s 257 __rg-all? not
    end
end
compile-only

# ---------------------------------------------------------------------------
#  Compile time: the code
# ---------------------------------------------------------------------------
#
# In the code of a pattern
#   rsi  the text               rdi  the place in it
#   r8   its end                r9   the choices left before .note looks at them
#   r10  the next free entry of the choices to go back to (an address of code and
#        a place or a cell's old value, 16 bytes), r11 the last where two fit
#   rax rcx rdx xmm1 to xmm3  scratch; xmm4 to xmm15 hold a byte 16 times each
# A failure takes the last entry: .fail jumps to its code with its value in rdi.
# The first entry of all is .popped, which goes on to the next start.
#
# The cells of its frame:
const __RG_M 0          # the caller's m, or 0
const __RG_FROM 1       # where the search starts
const __RG_MUST 2       # where a match of nothing does not count, or -1
const __RG_START 3      # where the match being tried starts
const __RG_NEXT 4       # where the next one would (a pattern with a head loop)
const __RG_BASE 5       # the entries
const __RG_SIZE 6       # their bytes from the system, or 0
const __RG_BITS 7       # the bits of the choices noted, or 0
const __RG_BYTES 8      # how many bytes these are
const __RG_MODE 9       # 0 not noted yet, 1 noted, 2 cannot be: only counted
const __RG_GIVE 10      # the code to go on with when the search gives up
const __RG_T 11         # 11 cells of the shared parts of the code
const __RG_CELLS 22     # the captures, and the repetitions' cells

const __RG_ROOM 1024    # the entries that are in the frame, in bytes

#__rg-slot [* | n:int] -> [* | text]
# A cell of the frame.
word __rg-slot 8 * __rg-n "[rsp + " swap string-append "]" string-append end
compile-only

#__rg-cell [* | c:int] -> [* | text]
# A capture cell.
word __rg-cell __RG_CELLS + __rg-slot end
compile-only

#__rg-xmm [*, m | byte:int] -> [* | text]
# The register that holds the byte 16 times, "" when all are taken.
word __rg-xmm
    let m b in
        m "xmm" __rg-get let x in
            b __rg-n let k in
                x k map-get if ret end drop
                x map-length 12 >= if "" ret end
                nil "xmm" x map-length 4 + __rg-n __rg-join let r in x k r map-set drop r end
            end
        end
    end
end
compile-only

#__rg-fold? [*, lo:int, hi:int, lo2:int | hi2:int] -> [* | flag:flag]
# Whether the second range is the first with the bit that makes a letter small.
word __rg-fold?
    let lo hi lo2 hi2 in
        lo2 lo - 32 == hi2 hi - 32 == and lo 32 band 0 == and hi 32 band 0 == and lo 5 shr hi 5 shr == and
    end
end
compile-only

#__rg-word [*, set:ptr | q:int] -> [* | bits:int]
# The set's bytes from 64 * q on, a bit each.
:asm __rg-word [*, set:ptr:rdi | q:int:rcx] -> [* | bits:int:rax] {
    shl rcx, 6
    add rdi, rcx
    xor eax, eax
    mov ecx, 63
.next:
    movzx edx, byte [rdi + rcx]
    lea rax, [rdx + 2 * rax]
    dec rcx
    jns .next
}
;
compile-only

#__rg-range [*, m, lo:int, hi:int | to] -> [*]
# Jumps to the label when the byte in eax is one of the range.  Takes rcx.
word __rg-range
    let m lo hi to in
        lo hi == if m nil "cmp eax, " lo __rg-n __rg-put m nil "je " to __rg-put ret end
        m nil "lea ecx, [rax - " lo __rg-n "]" __rg-put
        m nil "cmp ecx, " hi lo - __rg-n __rg-put
        m nil "jbe " to __rg-put
    end
end
compile-only

#__rg-part [*, m, set:ptr, want:flag, q:int, to | out] -> [*]
# The test of a byte that is known to be in the set's quarter q; out nil: goes
# on instead.
word __rg-part
    let m s want q to out in
        s q __rg-word let w in
            w 0 == w -1 == or if
                w 0 != want == if to else out end let there in there nil? not if m nil "jmp " there __rg-put end end
                ret
            end
            m nil "mov rcx, " w __rg-n __rg-put
            m nil "bt rcx, rax" __rg-put
            want if m nil "jc " to __rg-put else m nil "jnc " to __rg-put end
            out nil? not if m nil "jmp " out __rg-put end
        end
    end
end
compile-only

#__rg-bits [*, m, set:ptr, want:flag, to | out] -> [*]
# __rg-test for a set of many ranges: 64 bytes of it are a number, a bit each.
# out is the label that follows.
word __rg-bits
    __rg-label __rg-label __rg-label let m s want to out q1 q2 q3 in
        s 2 __rg-word s 3 __rg-word let w2 w3 in
            w2 w3 == w2 0 == w2 -1 == or and if
                m nil "cmp eax, 128" __rg-put
                m nil "jae " w2 0 != want == if to else out end __rg-put
            else
                m nil "cmp eax, 192" __rg-put
                m nil "jae " q3 __rg-put
                m nil "cmp eax, 128" __rg-put
                m nil "jae " q2 __rg-put
            end
            m nil "cmp eax, 64" __rg-put
            m nil "jae " q1 __rg-put
            m s want 0 to out __rg-part
            w2 w3 == w2 0 == w2 -1 == or and not if
                m nil q3 ":" __rg-put
                m s want 3 to out __rg-part
                m nil q2 ":" __rg-put
                m s want 2 to out __rg-part
            end
            m nil q1 ":" __rg-put
            m s want 1 to nil __rg-part
        end
    end
end
compile-only

#__rg-test [*, m, set:ptr, in:flag | to] -> [*]
# Jumps to the label when the byte in eax is in the set (or is not), goes on
# when not.  Takes rcx.
word __rg-test
    let m s want to in
        s 1 __rg-ranges s 0 __rg-ranges 1 let yes no pos in
            no list-length yes list-length < if no yes! 0 pos! end
            # (yes: the ranges to look for; w: jump when it is in one)
            want pos == yes list-length 2 / let w n in
                n 0 == if
                    w not if m nil "jmp " to __rg-put end
                    ret
                end
                n 1 == if
                    yes 0 list-get yes 1 list-get let lo hi in
                        lo hi == if m nil "cmp eax, " lo __rg-n __rg-put m nil w if "je " else "jne " end to __rg-put ret end
                        lo 0 == if m nil "cmp eax, " hi __rg-n __rg-put m nil w if "jbe " else "ja " end to __rg-put ret end
                        hi 255 == if m nil "cmp eax, " lo __rg-n __rg-put m nil w if "jae " else "jb " end to __rg-put ret end
                        m nil "lea ecx, [rax - " lo __rg-n "]" __rg-put
                        m nil "cmp ecx, " hi lo - __rg-n __rg-put
                        m nil w if "jbe " else "ja " end to __rg-put
                        ret
                    end
                end
                n 2 == if yes 0 list-get yes 1 list-get yes 2 list-get yes 3 list-get __rg-fold? else 0 end if
                    yes 2 list-get yes 3 list-get let lo hi in
                        m nil "mov ecx, eax" __rg-put m nil "or ecx, 32" __rg-put
                        lo hi == if
                            m nil "cmp ecx, " lo __rg-n __rg-put
                            m nil w if "je " else "jne " end to __rg-put
                            ret
                        end
                        m nil "sub ecx, " lo __rg-n __rg-put
                        m nil "cmp ecx, " hi lo - __rg-n __rg-put
                        m nil w if "jbe " else "ja " end to __rg-put
                        ret
                    end
                end
                __rg-label let out in
                    n 3 <= if
                        n for i in
                            m yes i 2 * list-get yes i 2 * 1 + list-get w if to else out end __rg-range
                        end
                        w not if m nil "jmp " to __rg-put end
                        m nil out ":" __rg-put
                        ret
                    end
                    m s want to out __rg-bits
                    m nil out ":" __rg-put
                end
            end
        end
    end
end
compile-only

#__rg-swap [* | m] -> [*]
# Lines go to the part after the code (see __rg-put), or back to the code.
word __rg-swap
    let m in
        m "code" __rg-get m "late" __rg-get let code late in
            m "code" late map-set "late" code map-set drop
        end
    end
end
compile-only

#__rg-fail [* | m] -> [* | text]
# Where to go on when the match fails here.
word __rg-fail
    "fail" __rg-get dup nil? if drop __rg_pushed @ if ".fail" else ".next" end end
end
compile-only

#__rg-vectors? [*, m | set:ptr] -> [* | flag:flag]
# Whether a scan looks for the bytes that are not in the set 16 at a time: when
# they are few enough, and the set large, so that a scan is long.  Their
# registers are taken.
word __rg-vectors?
    0 let m s size in
        256 for b in s b + u8@ size + size! end
        size 128 < if 0 ret end
        s 0 __rg-ranges let r in
            r list-length 6 > if 0 ret end
            r list-length 2 / for i in
                r i 2 * list-get r i 2 * 1 + list-get let lo hi in
                    m lo __rg-xmm "" string-equal? if 0 ret end
                    lo hi != if m hi lo - __rg-xmm "" string-equal? if 0 ret end end
                end
            end
        end
        1
    end
end
compile-only

#__rg-load [*, m | to:text] -> [*]
# The byte here in eax; to the label when there is none.
word __rg-load
    let m to in
        m nil "cmp rdi, r8" __rg-put
        m nil "jae " to __rg-put
        m nil "movzx eax, byte [rdi]" __rg-put
    end
end
compile-only

#__rg-scan [*, m | set:ptr] -> [*]
# Goes on to the first byte that is not in the set, or to the end.  Takes rax,
# rcx and xmm1 to xmm3.
word __rg-scan
    __rg-label __rg-label __rg-label __rg-label let m s next scalar found done in
        s 256 __rg-all? if m nil "mov rdi, r8" __rg-put ret end
        s 0 __rg-ranges list-length 2 == if s 0 __rg-ranges 1 list-get 255 == s u8@ 0 == and else 0 end if ret end
        m s __rg-vectors? if
            m nil next ":" __rg-put
            m nil "lea rax, [rdi + 16]" __rg-put
            m nil "cmp rax, r8" __rg-put
            m nil "ja " scalar __rg-put
            s 0 __rg-ranges let r in
                r list-length 2 / for i in
                    r i 2 * list-get r i 2 * 1 + list-get let lo hi in
                        i 0 == if "xmm2" else "xmm3" end let x in
                            m nil "movdqu " x ", [rdi]" __rg-put
                            lo hi == if
                                m nil "pcmpeqb " x ", " m lo __rg-xmm __rg-put
                            else
                                # (in the range: the least of it and the range's length is itself)
                                m nil "psubb " x ", " m lo __rg-xmm __rg-put
                                m nil "movdqa xmm1, " x __rg-put
                                m nil "pminub xmm1, " m hi lo - __rg-xmm __rg-put
                                m nil "pcmpeqb " x ", xmm1" __rg-put
                            end
                        end
                        i 0 != if m nil "por xmm2, xmm3" __rg-put end
                    end
                end
            end
            m nil "pmovmskb ecx, xmm2" __rg-put
            m nil "test ecx, ecx" __rg-put
            m nil "jnz " found __rg-put
            m nil "mov rdi, rax" __rg-put
            m nil "jmp " next __rg-put
            m nil found ":" __rg-put
            m nil "bsf ecx, ecx" __rg-put
            m nil "add rdi, rcx" __rg-put
            m nil "jmp " done __rg-put
        end
        m nil scalar ":" __rg-put
        m nil "cmp rdi, r8" __rg-put
        m nil "jae " done __rg-put
        __rg-label __rg-label let more look in
            m nil "jmp " look __rg-put
            m nil more ":" __rg-put
            m nil "inc rdi" __rg-put
            m nil "cmp rdi, r8" __rg-put
            m nil "jae " done __rg-put
            m nil look ":" __rg-put
            m nil "movzx eax, byte [rdi]" __rg-put
            m s 1 more __rg-test
        end
        m nil done ":" __rg-put
    end
end
compile-only

#__rg-less [* | set:ptr] -> [* | set:ptr]
# The bytes that are not in the set (and the end).
word __rg-less
    __rg-set let s t in
        257 for b in s b + u8@ 0 == if t b + 1 u8! end end
        t
    end
end
compile-only

#__rg-count [* | m] -> [* | n:text]
# One more choice that is counted: its number.
word __rg-count drop __rg_choices @ __rg-n __rg_choices 1 +! end
compile-only

#__rg-choice [*, m | number:text] -> [*]
# Counts a choice.  In a long search it is noted, and fails when it was before.
word __rg-choice
    __rg-label __rg-label __rg-label let m n on late back in
        m nil "sub r9, 1" __rg-put
        __rg_hard @ if m nil "js .giveup" __rg-put ret end
        m nil "js " late __rg-put
        m nil on ":" __rg-put
        m __rg-swap
        m nil late ":" __rg-put
        m nil "lea rcx, [rel " back "]" __rg-put
        m nil "mov eax, " n __rg-put
        m nil "jmp .note" __rg-put
        m nil back ":" __rg-put
        m nil "test eax, eax" __rg-put
        m nil "jz " on __rg-put
        m nil "jmp " m __rg-fail __rg-put
        m __rg-swap
    end
end
compile-only

#__rg-room [* | m] -> [*]
# Room for two entries.
word __rg-room
    __rg-label __rg-label let m go late in
        m nil go ":" __rg-put
        m nil "cmp r10, r11" __rg-put
        m nil "ja " late __rg-put
        m __rg-swap
        m nil late ":" __rg-put
        m nil "lea rcx, [rel " go "]" __rg-put
        m nil "jmp .grow" __rg-put
        m __rg-swap
    end
end
compile-only

#__rg-push [*, m | to] -> [*]
# A choice to go back to: the code at the label, with rdi as it is.
word __rg-push
    let m to in
        m __rg-room
        m nil "lea rax, [rel " to "]" __rg-put
        m nil "mov [r10], rax" __rg-put
        m nil "mov [r10 + 8], rdi" __rg-put
        m nil "add r10, 16" __rg-put
        1 __rg_pushed!
    end
end
compile-only

#__rg-goto [*, m, pc:int | next:int] -> [*]
# To the code of an instruction, unless it is the one that follows.
word __rg-goto
    let m pc next in
        pc next != if m nil "jmp " pc __rg-at __rg-put end
    end
end
compile-only

#__rg-tried [* | m] -> [*]
# In the loop the pattern begins with, at its end: a match that starts at a
# byte it took would go on as this one, so the next start is after here.
word __rg-tried
    let m in
        m nil "lea rax, [rdi + 1]" __rg-put
        m nil "mov " __RG_NEXT __rg-slot ", rax" __rg-put
    end
end
compile-only

#__rg-greedy [*, m | pc:int] -> [*]
# A greedy loop over one byte or set.
word __rg-greedy
    dup 1 + __rg-bytes over 3 + __rg-first 0 let m pc s f tells in
        # (tells: a place to go on from has a byte of f, or it is the end)
        f __rg-usable? tells!
        s 256 + 0 u8!
        # (when a byte of the loop cannot follow it, it can only end at its end)
        s f __rg-share? not tells and
        m __rg-count pc 3 + __rg-at
        __rg-label __rg-label __rg-label __rg-label let once n on exits note noted back in
            __rg_hard @ not if
                m nil "test r9, r9" __rg-put
                m nil "jz " note __rg-put
            end
            m nil "mov rdx, rdi" __rg-put
            m s __rg-scan
            __rg_head @ pc == if m __rg-tried end
            # (a choice for each byte and one more)
            m nil "mov rax, rdx" __rg-put
            m nil "sub rax, rdi" __rg-put
            m nil "lea r9, [r9 + rax - 1]" __rg-put
            m nil "test r9, r9" __rg-put
            __rg_hard @ if
                m nil "js .giveup" __rg-put
            else
                __rg-label __rg-label let late ok in
                    m nil "js " late __rg-put
                    m nil ok ":" __rg-put
                    m __rg-swap
                    m nil late ":" __rg-put
                    m nil "lea rcx, [rel " ok "]" __rg-put
                    m nil "jmp .begin" __rg-put
                    m __rg-swap
                end
            end
            once not if
                m nil exits ":" __rg-put
                m nil "cmp rdi, rdx" __rg-put
                m nil "je " on __rg-put
                m __rg-room
                m nil "mov [r10], rdx" __rg-put
                m nil "lea rax, [rel " back "]" __rg-put
                m nil "mov [r10 + 16], rax" __rg-put
                m nil "mov [r10 + 24], rdi" __rg-put
                m nil "add r10, 32" __rg-put
                m __rg-swap
                # back: a byte less, or as many as it takes to go on with a byte of f
                __rg-label __rg-label __rg-label let again_ last here in
                    m nil back ":" __rg-put
                    m nil "mov rdx, [r10 - 16]" __rg-put
                    m nil "dec rdi" __rg-put
                    tells if
                        m nil again_ ":" __rg-put
                        m nil "movzx eax, byte [rdi]" __rg-put
                        m f 1 here __rg-test
                        m nil "cmp rdi, rdx" __rg-put
                        m nil "jbe " last __rg-put
                        m nil "dec rdi" __rg-put
                        m nil "jmp " again_ __rg-put
                        m nil last ":" __rg-put
                        m nil "sub r10, 16" __rg-put
                        m nil "jmp .fail" __rg-put
                        m nil here ":" __rg-put
                    end
                    __rg-label let gone in
                        m nil "cmp rdi, rdx" __rg-put
                        m nil "jbe " gone __rg-put
                        m nil "mov [r10 + 8], rdi" __rg-put
                        m nil "add r10, 16" __rg-put
                        m nil "jmp " on __rg-put
                        m nil gone ":" __rg-put
                        m nil "sub r10, 16" __rg-put
                        m nil "jmp " on __rg-put
                    end
                end
                m __rg-swap
            end
            __rg_hard @ not if
                # in a long search: a byte at a time, each place noted
                m __rg-swap
                __rg-label __rg-label let seen end_ in
                    m nil note ":" __rg-put
                    m nil "mov " __RG_T 9 + __rg-slot ", rdi" __rg-put
                    __rg-label let next in
                        m nil next ":" __rg-put
                        m nil "lea rcx, [rel " noted "]" __rg-put
                        m nil "mov eax, " n __rg-put
                        m nil "jmp .note" __rg-put
                        m nil noted ":" __rg-put
                        m nil "test eax, eax" __rg-put
                        m nil "jnz " seen __rg-put
                        m end_ __rg-load
                        m s 0 end_ __rg-test
                        m nil "inc rdi" __rg-put
                        m nil "jmp " next __rg-put
                    end
                    m nil end_ ":" __rg-put
                    __rg_head @ pc == if m __rg-tried end
                    once if
                        m nil "jmp " on __rg-put
                        m nil seen ":" __rg-put
                        m nil "jmp " m __rg-fail __rg-put
                    else
                        m nil "mov rdx, " __RG_T 9 + __rg-slot __rg-put
                        m nil "jmp " exits __rg-put
                        m nil seen ":" __rg-put
                        m nil "mov rdx, " __RG_T 9 + __rg-slot __rg-put
                        m nil "cmp rdi, rdx" __rg-put
                        m nil "je " m __rg-fail __rg-put
                        m nil "dec rdi" __rg-put
                        m nil "jmp " exits __rg-put
                    end
                end
                m __rg-swap
            end
            once not if 1 __rg_pushed! end
        end
    end
end
compile-only

#__rg-lazy [*, m | pc:int] -> [*]
# A lazy loop over one byte or set.
word __rg-lazy
    dup 1 + __rg-bytes over 3 + __rg-first 0 __rg-set let m pc s f tells stop in
        f __rg-usable? tells!
        s 256 + 0 u8!
        # (stop: the bytes where it may go on, or can take no more)
        257 for b in
            tells if f b + u8@ else 1 end s b + u8@ 0 == or if stop b + 1 u8! end
        end
        m __rg-count pc 3 + __rg-at
        __rg-label __rg-label __rg-label __rg-label __rg-label
        let n on again_ here note noted back in
            m nil again_ ":" __rg-put
            __rg_hard @ not if
                m nil "test r9, r9" __rg-put
                m nil "jz " note __rg-put
            end
            m nil "mov rdx, rdi" __rg-put
            m stop __rg-less __rg-scan
            m nil "mov rax, rdx" __rg-put
            m nil "sub rax, rdi" __rg-put
            m nil "lea r9, [r9 + rax - 1]" __rg-put
            m nil "test r9, r9" __rg-put
            __rg_hard @ if
                m nil "js .giveup" __rg-put
            else
                __rg-label let late in
                    m nil "js " late __rg-put
                    m __rg-swap
                    m nil late ":" __rg-put
                    m nil "lea rcx, [rel " here "]" __rg-put
                    m nil "jmp .begin" __rg-put
                    m __rg-swap
                end
            end
            m nil here ":" __rg-put
            __rg-label let end_ in
                m end_ __rg-load
                tells if
                    __rg-label let go in
                        m f 1 go __rg-test
                        __rg_head @ pc == if m __rg-tried end
                        m nil "jmp " m __rg-fail __rg-put
                        m nil go ":" __rg-put
                    end
                end
                m back __rg-push
                m nil "jmp " on __rg-put
                m nil end_ ":" __rg-put
                # (at the text's end)
                __rg_head @ pc == if m __rg-tried end
                tells if f 256 + u8@ else 1 end if
                    m nil "jmp " on __rg-put
                else
                    m nil "jmp " m __rg-fail __rg-put
                end
            end
            m __rg-swap
            __rg-label let taken in
                m nil back ":" __rg-put
                m nil "movzx eax, byte [rdi]" __rg-put
                m s 1 taken __rg-test
                __rg_head @ pc == if m __rg-tried end
                m nil "jmp .fail" __rg-put
                m nil taken ":" __rg-put
                m nil "inc rdi" __rg-put
                m nil "jmp " again_ __rg-put
                __rg_hard @ not if
                    m nil note ":" __rg-put
                    m nil "lea rcx, [rel " noted "]" __rg-put
                    m nil "mov eax, " n __rg-put
                    m nil "jmp .note" __rg-put
                    m nil noted ":" __rg-put
                    m nil "test eax, eax" __rg-put
                    m nil "jnz .fail" __rg-put
                    m nil "cmp rdi, r8" __rg-put
                    m nil "jae " here __rg-put
                    m nil "movzx eax, byte [rdi]" __rg-put
                    m stop 1 here __rg-test
                    m nil "inc rdi" __rg-put
                    m nil "jmp " note __rg-put
                end
            end
            m __rg-swap
        end
    end
end
compile-only

#__rg-split [*, m | pc:int] -> [*]
# A choice.
word __rg-split
    dup __rg-a over __rg-b let m pc a b in
        a __rg-first dup __rg-usable? b __rg-first dup __rg-usable? let fa ta fb tb in
            # (one of the two at most can go on: which is told by the byte here)
            ta tb and if fa fb __rg-share? not else 0 end let one in
                fa fb __rg-in? if 0 tb! end
                one not pc 4 __rg-mark? or __rg_hard @ or if m m __rg-count __rg-choice end
                ta tb or one or if
                    __rg-label let end_ in
                        m end_ __rg-load
                        ta if m fa 0 b __rg-at __rg-test end
                        one if
                            m a pc 1 + __rg-goto
                            m __rg-swap
                            m nil end_ ":" __rg-put
                            m nil "jmp " fa 256 + u8@ if a else b end __rg-at __rg-put
                            m __rg-swap
                            ret
                        end
                        tb if m fb 0 a __rg-at __rg-test end
                        ta if fa 256 + u8@ else 1 end tb if fb 256 + u8@ else 1 end let ea eb in
                            ea eb and if
                                m nil end_ ":" __rg-put
                            else
                                m __rg-swap
                                m nil end_ ":" __rg-put
                                m nil "jmp " ea if a else b end __rg-at __rg-put
                                m __rg-swap
                            end
                        end
                    end
                end
                m b __rg-at __rg-push
                m a pc 1 + __rg-goto
            end
        end
    end
end
compile-only

#__rg-bytes-run [* | pc:int] -> [* | n:int]
# How many instructions from pc on take a byte each and are only reached in
# order.
word __rg-bytes-run
    1 let pc n in
        while pc n + __rg_np @ < if pc n + __rg-byte? pc n + 1 __rg-mark? not and else 0 end do n 1 + n! end
        n
    end
end
compile-only

#__rg-literal [*, pc:int | n:int] -> [* | n:int]
# How many of the n instructions from pc on are bytes.
word __rg-literal
    0 let pc n k in
        while k n < if pc k + __rg-op __RG_CHAR == else 0 end do k 1 + k! end
        k
    end
end
compile-only

#__rg-little [*, pc:int | n:int] -> [* | value:int]
# n bytes as a number, as a load of a cell or a part of one has them.
word __rg-little
    0 let pc n v in
        n for k in pc k + __rg-a k 8 * shl v bor v! end
        n 4 == if v 0x7fffffff > if v 0x100000000 - ret end end
        v
    end
end
compile-only

#__rg-take [*, m, pc:int | n:int] -> [*]
# The n instructions from pc on that take a byte each.
word __rg-take
    0 let m pc n i in
        m __rg-fail let to in
            n 1 == if
                m nil "cmp rdi, r8" __rg-put
                m nil "jae " to __rg-put
            else
                m nil "lea rax, [rdi + " n __rg-n "]" __rg-put
                m nil "cmp rax, r8" __rg-put
                m nil "ja " to __rg-put
            end
            while i n < do
                pc i + n i - __rg-literal nil "[rdi + " i __rg-n "]" __rg-join let k at in
                    k 8 >= if
                        m nil "mov rax, " pc i + 8 __rg-little __rg-n __rg-put
                        m nil "cmp rax, " at __rg-put
                        8
                    elif k 4 >= if
                        m nil "cmp dword " at ", " pc i + 4 __rg-little __rg-n __rg-put
                        4
                    elif k 2 >= if
                        m nil "cmp word " at ", " pc i + 2 __rg-little __rg-n __rg-put
                        2
                    elif k 1 == if
                        m nil "cmp byte " at ", " pc i + 1 __rg-little __rg-n __rg-put
                        1
                    else
                        pc i + __rg-op __RG_ANYNL != if
                            m nil "movzx eax, byte " at __rg-put
                            m pc i + __rg-bytes 0 to __rg-test
                        end
                        0
                    end
                    dup if m nil "jne " to __rg-put else drop 1 end
                    i + i!
                end
            end
            m nil "add rdi, " n __rg-n __rg-put
        end
    end
end
compile-only

#__rg-plain? [*, c:int | pc:int] -> [* | flag:flag]
# Whether the capture cell c is written by the instruction at pc alone, by
# every match and before it is read, so that its old value is not needed after
# a failure.
word __rg-plain?
    let c pc in
        pc 2 __rg-mark? if 0 ret end
        __rg_np @ for i in
            i __rg-op __RG_SAVE == i pc != and if i __rg-a c == if 0 ret end end
            i __rg-op __RG_BREF == i pc < and if i __rg-a 2 * c 1 bor 1 - == if 0 ret end end
        end
        1
    end
end
compile-only

#__rg-save [*, m | pc:int] -> [*]
# The place is noted in a capture cell.
word __rg-save
    dup __rg-a let m pc c in
        # (the whole match's: .start and .match have them)
        c 2 < if ret end
        c pc __rg-plain? not if
            m "undo" __rg-get c __rg-n 1 map-set drop
            m __rg-room
            m nil "mov rax, " c __rg-cell __rg-put
            m nil "mov [r10 + 8], rax" __rg-put
            m nil "lea rax, [rel .u" c __rg-n "]" __rg-put
            m nil "mov [r10], rax" __rg-put
            m nil "add r10, 16" __rg-put
            1 __rg_pushed!
        end
        m nil "mov " c __rg-cell ", rdi" __rg-put
    end
end
compile-only

#__rg-word-set [*] -> [* | set:ptr]
# The bytes of a word (\w).
word __rg-word-set
    __rg-set let s in
        256 for b in
            b 'a' >= b 'z' <= and b 'A' >= b 'Z' <= and or b '0' >= b '9' <= and or b '_' == or if s b + 1 u8! end
        end
        s
    end
end
compile-only

#__rg-boundary [*, m | is:flag] -> [*]
# \b, or \B.
word __rg-boundary
    __rg-label __rg-label __rg-word-set let m is one two s in
        m nil "xor edx, edx" __rg-put
        m nil "cmp rdi, rsi" __rg-put
        m nil "je " one __rg-put
        m nil "movzx eax, byte [rdi - 1]" __rg-put
        m s 0 one __rg-test
        m nil "inc edx" __rg-put
        m nil one ":" __rg-put
        m two __rg-load
        m s 0 two __rg-test
        m nil "xor edx, 1" __rg-put
        m nil two ":" __rg-put
        m nil "test edx, edx" __rg-put
        is if m nil "jz " m __rg-fail __rg-put else m nil "jnz " m __rg-fail __rg-put end
    end
end
compile-only

#__rg-anchor [*, m | pc:int] -> [*]
# ^ $ \A \Z.
word __rg-anchor
    dup __rg-op over __rg-a __rg-label let m pc op lines ok in
        op __RG_STRBEG == op __RG_BOL == or if
            m nil "cmp rdi, rsi" __rg-put
            op __RG_BOL == lines 0 != and if
                m nil "je " ok __rg-put
                m nil "cmp byte [rdi - 1], 10" __rg-put
            end
        else
            m nil "cmp rdi, r8" __rg-put
            op __RG_EOL == if
                m nil "je " ok __rg-put
                lines 0 == if
                    m nil "lea rax, [rdi + 1]" __rg-put
                    m nil "cmp rax, r8" __rg-put
                    m nil "jne " m __rg-fail __rg-put
                end
                m nil "cmp byte [rdi], 10" __rg-put
            end
        end
        m nil "jne " m __rg-fail __rg-put
        m nil ok ":" __rg-put
    end
end
compile-only

#__rg-back-reference [*, m | pc:int] -> [*]
# The text of a group again.
word __rg-back-reference
    dup __rg-a over __rg-b __rg-label __rg-label let m pc g small next done in
        m nil "mov rdx, " g 2 * __rg-cell __rg-put
        m nil "mov rcx, " g 2 * 1 + __rg-cell __rg-put
        m nil "cmp rdx, -1" __rg-put
        m nil "je " m __rg-fail __rg-put
        m nil "sub rcx, rdx" __rg-put
        m nil "jl " m __rg-fail __rg-put
        m nil "lea rax, [rdi + rcx]" __rg-put
        m nil "cmp rax, r8" __rg-put
        m nil "ja " m __rg-fail __rg-put
        # (rcx: the group's end)
        m nil "add rcx, rdx" __rg-put
        m nil next ":" __rg-put
        m nil "cmp rdx, rcx" __rg-put
        m nil "jae " done __rg-put
        m nil "movzx eax, byte [rdx]" __rg-put
        small if
            __rg-label let one in
                # (alike, or the same letter: they differ in the bit 32 alone)
                m nil "xor al, [rdi]" __rg-put
                m nil "jz " one __rg-put
                m nil "cmp al, 32" __rg-put
                m nil "jne " m __rg-fail __rg-put
                m nil "movzx eax, byte [rdx]" __rg-put
                m nil "or al, 32" __rg-put
                m nil "sub al, 97" __rg-put
                m nil "cmp al, 25" __rg-put
                m nil "ja " m __rg-fail __rg-put
                m nil one ":" __rg-put
            end
        else
            m nil "cmp al, [rdi]" __rg-put
            m nil "jne " m __rg-fail __rg-put
        end
        m nil "inc rdx" __rg-put
        m nil "inc rdi" __rg-put
        m nil "jmp " next __rg-put
        m nil done ":" __rg-put
    end
end
compile-only

#__rg-slots [* | n:int] -> [* | first:int]
# Cells of the frame.
word __rg-slots __rg_slots @ swap __rg_slots @ + __rg_slots! end
compile-only

#__rg-simple? [* | pc:int] -> [* | flag:flag]
# A look-around that has no choice and no group in it.
word __rg-simple?
    dup __rg-a 1 - let pc last in
        begin
            pc 1 + pc!
            pc last >= if 1 ret end
            pc __rg-op dup __RG_SPLIT == over __RG_SAVE == or over __RG_LOOKI == or swap __RG_BREF == or if 0 ret end
        again
    end
end
compile-only

#__rg-look-end [*, m | look] -> [*]
# The state from before the look-around.
word __rg-look-end
    dup "at" __rg-get let m k at in
        k "simple" __rg-get not if
            m nil "mov r10, " at 1 + __rg-slot __rg-put
            m nil "add r10, " __RG_BASE __rg-slot __rg-put
            m nil "mov rax, " at 2 + __rg-slot __rg-put
            m nil "mov " __RG_GIVE __rg-slot ", rax" __rg-put
            k "cells" __rg-get let cs in
                cs list-length for i in
                    m nil "mov rax, " at 3 + i + __rg-slot __rg-put
                    m nil "mov " cs i list-get __rg-cell ", rax" __rg-put
                end
            end
        end
        m nil "mov rdi, " at __rg-slot __rg-put
    end
end
compile-only

#__rg-look [*, m | pc:int] -> [*]
# The start of a look-around; its instructions follow, up to its end.
word __rg-look
    dup __rg-a over __rg-b dup 3 band swap 4 / list-new 0 __rg-label let m pc after kind width cs at no in
        pc __rg-simple? let simple in
            simple not if
                after pc - for i in
                    pc i + __rg-op __RG_SAVE == if
                        pc i + __rg-a let c in cs c list-contains? not if cs c list-append drop end end
                    end
                end
            end
            cs list-length 3 + __rg-slots at!
            map-new "at" at map-set "cells" cs map-set "simple" simple map-set "kind" kind map-set
            "after" after map-set "outer" m "fail" __rg-get map-set let k in
                m "looks" __rg-get k list-append drop
                m nil "mov " at __rg-slot ", rdi" __rg-put
                kind 2 >= width 0 > and if
                    m nil "mov rax, rdi" __rg-put
                    m nil "sub rax, rsi" __rg-put
                    m nil "cmp rax, " width __rg-n __rg-put
                    kind 2 == if m nil "jl " m __rg-fail __rg-put else m nil "jl " after __rg-at __rg-put end
                end
                simple not if
                    m __rg-room
                    m nil "mov rax, r10" __rg-put
                    m nil "sub rax, " __RG_BASE __rg-slot __rg-put
                    m nil "mov " at 1 + __rg-slot ", rax" __rg-put
                    m nil "mov rax, " __RG_GIVE __rg-slot __rg-put
                    m nil "mov " at 2 + __rg-slot ", rax" __rg-put
                    m nil "lea rax, [rel " no "]" __rg-put
                    m nil "mov " __RG_GIVE __rg-slot ", rax" __rg-put
                    m nil "mov [r10], rax" __rg-put
                    m nil "add r10, 16" __rg-put
                    cs list-length for i in
                        m nil "mov rax, " cs i list-get __rg-cell __rg-put
                        m nil "mov " at 3 + i + __rg-slot ", rax" __rg-put
                    end
                end
                # (where to go on when it does not match)
                m __rg-swap
                m nil no ":" __rg-put
                m k __rg-look-end
                kind 1 band if m nil "jmp " after __rg-at __rg-put else m nil "jmp " m __rg-fail __rg-put end
                m __rg-swap
                simple if m "fail" no map-set drop else 1 __rg_pushed! m "fail" nil map-set drop end
                width 0 > if m nil "sub rdi, " width __rg-n __rg-put end
            end
        end
    end
end
compile-only

#__rg-looked [* | m] -> [*]
# The end of a look-around's instructions.
word __rg-looked
    let m in
        m "looks" __rg-get let ks in
            ks list-last let k in
                m "looks" ks 0 ks list-length 1 - list-slice map-set drop
                k "kind" __rg-get 2 >= if
                    m nil "cmp rdi, " k "at" __rg-get __rg-slot __rg-put
                    m nil "jne " m __rg-fail __rg-put
                end
                m k __rg-look-end
                m "fail" k "outer" __rg-get map-set drop
                k "kind" __rg-get 1 band if m nil "jmp " m __rg-fail __rg-put end
            end
        end
    end
end
compile-only

#__rg-one [*, m | pc:int] -> [* | next:int]
# The code of the instruction at pc, and of those it is one with.
word __rg-one
    dup __rg-op let m pc op in
        m nil pc __rg-at ":" __rg-put
        # (a loop comes back here with the choices of the turn before)
        pc 4 __rg-mark? pc __rg-loop? not and if 1 __rg_pushed! end
        pc __rg-byte? if
            pc __rg-bytes-run let n in
                m pc n __rg-take
                pc n + ret
            end
        end
        op __RG_SPLIT == if
            # (regex.sl has copies of a choice where code jumps to it)
            pc __rg-a pc __rg-b min 1 - pc != if m pc __rg-a pc __rg-b min 1 - pc 1 + __rg-goto pc 1 + ret end
            pc __rg-loop? if
                pc __rg-lazy? if m pc __rg-lazy else m pc __rg-greedy end
                pc 3 + ret
            end
            m pc __rg-split
        elif op __RG_JMP == if m pc __rg-a pc 1 + __rg-goto
        elif op __RG_SAVE == if m pc __rg-save
        elif op __RG_PROGRESS == if
            m nil "cmp " pc __rg-a __rg-cell ", rdi" __rg-put
            m nil "je " pc __rg-b __rg-at __rg-put
        elif op __RG_LOOKI == if m pc __rg-look
        elif op __RG_LOOKEND == if m __rg-looked
        elif op __RG_BREF == if m pc __rg-back-reference
        elif op __RG_WORDB == op __RG_NWORDB == or if m op __RG_WORDB == __rg-boundary
        elif op __RG_MATCH == if
            m nil "cmp rdi, " __RG_MUST __rg-slot __rg-put
            m nil "je " m __rg-fail __rg-put
            m nil "jmp .match" __rg-put
        else
            m pc __rg-anchor
        end
        pc 1 +
    end
end
compile-only

# ---------------------------------------------------------------------------
#  Compile time: the start of a match, and the parts all patterns have
# ---------------------------------------------------------------------------

#__rg-prefix [*] -> [*, pc:int | n:int]
# The bytes the pattern begins with: the first's instruction, and how many.
word __rg-prefix
    0 let pc in
        while pc __rg-op __RG_SAVE == do pc 1 + pc! end
        pc __rg-byte? pc 1 __rg-mark? not and if pc pc pc __rg-bytes-run __rg-literal else pc 0 end
    end
end
compile-only

#__rg-common [* | c:int] -> [* | n:int]
# About how common a byte is in texts.
word __rg-common
    let c in
        " etaoinsrhldcumfpgwybvkxjqz" let letters in
            letters string-length for i in
                letters i i 1 + string-slice "." source-cursor-new source-cursor-peek c == if 100 i 3 * - ret end
            end
        end
        c '0' >= c '9' <= and if 45 ret end
        c 0 == c 10 == or if 60 ret end
        c '.' == c ',' == or c '_' == or c '-' == or c '"' == or c '(' == or c ')' == or c '/' == or c '=' == or if 40 ret end
        c 'A' >= c 'Z' <= and if 25 ret end
        c 128 >= if 30 ret end
        15
    end
end
compile-only

#__rg-rare [*, pc:int, n:int | but:int] -> [* | i:int]
# Which of the n bytes from pc on is the least common, but not number `but`.
word __rg-rare
    -1 1000 let pc n but best least in
        n for i in
            i but != if pc i + __rg-a __rg-common let k in k least < if i best! k least! end end end
        end
        best
    end
end
compile-only

#__rg-rarest [*, pc:int | n:int] -> [*, i:int | j:int]
# The two least common of the first 16 of them, by their number.
word __rg-rarest
    16 min let pc n in pc n -1 __rg-rare let i in i pc n i __rg-rare end end
end
compile-only

#__rg-find-bytes [*, m, pc:int | n:int] -> [*]
# The next place with the n bytes the pattern begins with: 16 places at a time
# where two of them are, the two least common.
word __rg-find-bytes
    2dup __rg-rarest __rg-label __rg-label __rg-label let m pc n i j next found few in
        pc i + __rg-a pc j + __rg-a let ci cj in
            m nil next ":" __rg-put
            m nil "lea rax, [rdi + " i j max 16 + __rg-n "]" __rg-put
            m nil "cmp rax, r8" __rg-put
            m nil "ja " few __rg-put
            m nil "movdqu xmm2, [rdi + " i __rg-n "]" __rg-put
            m nil "movdqu xmm3, [rdi + " j __rg-n "]" __rg-put
            m nil "pcmpeqb xmm2, " m ci __rg-xmm __rg-put
            m nil "pcmpeqb xmm3, " m cj __rg-xmm __rg-put
            m nil "pand xmm2, xmm3" __rg-put
            m nil "pmovmskb ecx, xmm2" __rg-put
            m nil "test ecx, ecx" __rg-put
            m nil "jnz " found __rg-put
            m nil "add rdi, 16" __rg-put
            m nil "jmp " next __rg-put
            m nil found ":" __rg-put
            m nil "bsf ecx, ecx" __rg-put
            m nil "add rdi, rcx" __rg-put
            m nil "jmp .start" __rg-put
            m nil few ":" __rg-put
            m nil "lea rax, [rdi + " n __rg-n "]" __rg-put
            m nil "cmp rax, r8" __rg-put
            m nil "ja .none" __rg-put
            m nil "cmp byte [rdi + " i __rg-n "], " ci __rg-n __rg-put
            m nil "je .start" __rg-put
            m nil "inc rdi" __rg-put
            m nil "jmp " few __rg-put
        end
    end
end
compile-only

#__rg-find [* | m] -> [*]
# .next, where a failed match goes on: the next start, and .find, the first one
# from rdi on; .start.
word __rg-find
    __rg-prefix 0 __rg-first dup __rg-usable? let m pc n f usable in
        # (a pattern that begins with \A as one that begins with ^)
        pc __rg-op __RG_STRBEG == if 3 __rg_kind! end
        __rg_pushed @ if
            m nil ".popped:" __rg-put
            m nil "add r10, 16" __rg-put
        end
        m nil ".next:" __rg-put
        __rg_kind @ 3 == if
            m nil "jmp .none" __rg-put
            m nil ".find:" __rg-put
            m nil "cmp rdi, rsi" __rg-put
            m nil "jne .none" __rg-put
        else
            __rg_hard @ __rg_kind @ 0 != and __rg_kind @ 4 != and __rg_choices @ 0 != and if
                m nil "test r9, r9" __rg-put
                m nil "jle .none" __rg-put
            end
            __rg_head @ 0 >= if
                m nil "mov rdi, " __RG_NEXT __rg-slot __rg-put
            else
                m nil "mov rdi, " __RG_START __rg-slot __rg-put
                m nil "inc rdi" __rg-put
            end
            m nil ".find:" __rg-put
            m nil "cmp rdi, r8" __rg-put
            m nil "ja .none" __rg-put
            __rg_kind @ 2 == if
                m nil "cmp rdi, rsi" __rg-put
                m nil "je .start" __rg-put
                m nil "cmp byte [rdi - 1], 10" __rg-put
                m nil "je .start" __rg-put
                __rg-set let s in s 10 + 1 u8! m s __rg-less __rg-scan end
                m nil "cmp rdi, r8" __rg-put
                m nil "jae .none" __rg-put
                m nil "inc rdi" __rg-put
            elif n 2 >= if
                m pc n __rg-find-bytes
            elif __rg_kind @ 1 == __rg_kind @ 4 == or usable or f 257 __rg-all? not and if
                m f __rg-less __rg-scan
                f 256 + u8@ 0 == if
                    m nil "cmp rdi, r8" __rg-put
                    m nil "jae .none" __rg-put
                end
            end
        end
        m nil ".start:" __rg-put
        m nil "mov " __RG_START __rg-slot ", rdi" __rg-put
        __rg_head @ 0 >= if m __rg-tried end
    end
end
compile-only

#__rg-frame [*] -> [* | n:int]
# The bytes of the frame.
word __rg-frame __rg_slots @ 8 * __rg_pushed @ if __RG_ROOM + end 15 + -16 band end
compile-only

#__rg-registers [*, m | back:flag] -> [*]
# The registers a system call takes, to cells of the frame, or back.
word __rg-registers
    "rcx rax rdi rsi rdx r8 r10 r11 r9" " " string-split let m back rs in
        rs list-length for i in
            back if m nil "mov " rs i list-get ", " __RG_T i + __rg-slot __rg-put else m nil "mov " __RG_T i + __rg-slot ", " rs i list-get __rg-put end
        end
    end
end
compile-only

#__rg-map [* | m] -> [*]
# rsi bytes from the system, zeros: their address in rax, or a negative number.
word __rg-map
    let m in
        m nil "xor edi, edi" __rg-put
        m nil "mov edx, 3" __rg-put
        m nil "mov r10d, 34" __rg-put
        m nil "mov r8, -1" __rg-put
        m nil "xor r9d, r9d" __rg-put
        m nil "mov eax, 9" __rg-put
        m nil "syscall" __rg-put
    end
end
compile-only

#__rg-noting [* | m] -> [*]
# .note: the choice number eax at the place rdi; eax is 1 when it was noted
# before.  .begin: many steps have been taken: from here on the choices are
# noted, a bit each, and one that failed is not taken again, or only counted
# when the bits would take over 64 MB.  Both go on at rcx.
word __rg-noting
    __rg_nreg @ 4 <= let m can in
        m nil ".note:" __rg-put
        m nil "cmp qword " __RG_MODE __rg-slot ", 1" __rg-put
        m nil "je .bit" __rg-put
        m nil "mov " __RG_T 10 + __rg-slot ", rcx" __rg-put
        m nil "lea rcx, [rel .noted]" __rg-put
        m nil "jmp .begin" __rg-put
        m nil ".noted:" __rg-put
        m nil "mov rcx, " __RG_T 10 + __rg-slot __rg-put
        m nil "cmp qword " __RG_MODE __rg-slot ", 1" __rg-put
        m nil "je .bit" __rg-put
        m nil "xor eax, eax" __rg-put
        m nil "jmp rcx" __rg-put
        m nil ".bit:" __rg-put
        m nil "xor r9d, r9d" __rg-put
        m nil "mov rdx, rdi" __rg-put
        m nil "sub rdx, " __RG_FROM __rg-slot __rg-put
        m nil "imul rdx, rdx, " __rg_choices @ __rg-n __rg-put
        m nil "add rdx, rax" __rg-put
        # (a repetition that checks its progress: whether it took something)
        __rg_nreg @ for i in
            m nil "xor eax, eax" __rg-put
            m nil "cmp " __rg_ng @ 2 * i + __rg-cell ", rdi" __rg-put
            m nil "setne al" __rg-put
            m nil "lea rdx, [rax + 2 * rdx]" __rg-put
        end
        m nil "mov rax, " __RG_BITS __rg-slot __rg-put
        m nil "bts [rax], rdx" __rg-put
        m nil "setc al" __rg-put
        m nil "movzx eax, al" __rg-put
        m nil "jmp rcx" __rg-put
        m nil ".begin:" __rg-put
        m nil "cmp qword " __RG_MODE __rg-slot ", 0" __rg-put
        m nil "jne .giveup" __rg-put
        m nil "mov qword " __RG_MODE __rg-slot ", 2" __rg-put
        can if
            m 0 __rg-registers
            m nil "mov rsi, r8" __rg-put
            m nil "sub rsi, " __RG_FROM __rg-slot __rg-put
            m nil "inc rsi" __rg-put
            m nil "imul rsi, rsi, " __rg_choices @ __rg-n __rg-put
            __rg_nreg @ if m nil "shl rsi, " __rg_nreg @ __rg-n __rg-put end
            m nil "shr rsi, 3" __rg-put
            m nil "add rsi, 8" __rg-put
            m nil "cmp rsi, 67108864" __rg-put
            m nil "ja .counted" __rg-put
            m nil "mov " __RG_BYTES __rg-slot ", rsi" __rg-put
            m __rg-map
            m nil "test rax, rax" __rg-put
            m nil "js .counted" __rg-put
            m nil "mov " __RG_BITS __rg-slot ", rax" __rg-put
            m nil "mov qword " __RG_MODE __rg-slot ", 1" __rg-put
            m nil ".counted:" __rg-put
            m 1 __rg-registers
            m nil "xor r9d, r9d" __rg-put
            m nil "cmp qword " __RG_MODE __rg-slot ", 1" __rg-put
            m nil "je .begun" __rg-put
        end
        # (regex.sl's limit)
        m nil "mov r9, r8" __rg-put
        m nil "sub r9, rsi" __rg-put
        m nil "imul r9, r9, 60" __rg-put
        m nil "add r9, 49998000" __rg-put
        m nil ".begun:" __rg-put
        m nil "jmp rcx" __rg-put
    end
end
compile-only

#__rg-growing [* | m] -> [*]
# .grow: more room for the choices to go back to; goes on at rcx.
word __rg-growing
    let m in
        m nil ".grow:" __rg-put
        m 0 __rg-registers
        m nil "mov rsi, " __RG_SIZE __rg-slot __rg-put
        m nil "add rsi, rsi" __rg-put
        m nil "mov eax, 65536" __rg-put
        m nil "cmp rsi, rax" __rg-put
        m nil "cmovb rsi, rax" __rg-put
        m __rg-map
        m nil "test rax, rax" __rg-put
        m nil "js .full" __rg-put
        m nil "mov r8, rax" __rg-put
        m nil "mov r9, rsi" __rg-put
        m nil "mov rdi, rax" __rg-put
        m nil "mov rsi, " __RG_BASE __rg-slot __rg-put
        m nil "mov rcx, " __RG_T 6 + __rg-slot __rg-put
        m nil "sub rcx, rsi" __rg-put
        m nil "lea rax, [r8 + rcx]" __rg-put
        m nil "mov " __RG_T 6 + __rg-slot ", rax" __rg-put
        m nil "shr rcx, 3" __rg-put
        m nil "rep movsq" __rg-put
        m nil "lea rax, [r8 + r9 - 32]" __rg-put
        m nil "mov " __RG_T 7 + __rg-slot ", rax" __rg-put
        m nil "mov rdi, " __RG_BASE __rg-slot __rg-put
        m nil "mov rsi, " __RG_SIZE __rg-slot __rg-put
        m nil "mov " __RG_BASE __rg-slot ", r8" __rg-put
        m nil "mov " __RG_SIZE __rg-slot ", r9" __rg-put
        m nil "test rsi, rsi" __rg-put
        m nil "jz .grown" __rg-put
        m nil "mov eax, 11" __rg-put
        m nil "syscall" __rg-put
        m nil ".grown:" __rg-put
        m 1 __rg-registers
        m nil "jmp rcx" __rg-put
        m nil ".full:" __rg-put
        m 1 __rg-registers
        m nil "jmp .giveup" __rg-put
    end
end
compile-only

#__rg-result [* | m] -> [*]
# .match: a match from .start's place to rdi; .none: no match.
word __rg-result
    let m in
        m nil ".match:" __rg-put
        m nil "mov rdx, " __RG_M __rg-slot __rg-put
        m nil "mov ecx, 1" __rg-put
        m nil "test rdx, rdx" __rg-put
        m nil "jz .done" __rg-put
        m nil "mov rax, " __RG_START __rg-slot __rg-put
        m nil "mov [rdx], rax" __rg-put
        m nil "sub rdi, rax" __rg-put
        m nil "mov [rdx + 8], rdi" __rg-put
        __rg_ng @ 1 - for i in
            i 1 + __rg-label let g there in
                m nil "mov rax, " g 2 * __rg-cell __rg-put
                m nil "mov rdi, " g 2 * 1 + __rg-cell __rg-put
                m nil "sub rdi, rax" __rg-put
                m "undo" __rg-get g 2 * __rg-n map-has? if
                    m nil "cmp rax, -1" __rg-put
                    m nil "jne " there __rg-put
                    m nil "xor eax, eax" __rg-put
                    m nil "xor edi, edi" __rg-put
                    m nil there ":" __rg-put
                end
                m nil "mov [rdx + " g 16 * __rg-n "], rax" __rg-put
                m nil "mov [rdx + " g 16 * 8 + __rg-n "], rdi" __rg-put
            end
        end
        m nil "jmp .done" __rg-put
        __rg_choices @ __rg_pushed @ or if
            m nil ".giveup:" __rg-put
            __rg_looks @ if
                m nil "xor r9d, r9d" __rg-put
                m nil "jmp " __RG_GIVE __rg-slot __rg-put
            end
        end
        m nil ".none:" __rg-put
        m nil "xor ecx, ecx" __rg-put
        m nil "jmp .done" __rg-put
    end
end
compile-only

#__rg-done [* | m] -> [*]
# .done, the end of the code: ecx is the result.
word __rg-done
    let m in
        m nil ".done:" __rg-put
        __rg_choices @ __rg_hard @ not and __rg_pushed @ or if
            m nil "mov rax, " __RG_SIZE __rg-slot __rg-put
            m nil "or rax, " __RG_BITS __rg-slot __rg-put
            m nil "jz .out" __rg-put
            m nil "mov " __RG_T __rg-slot ", rcx" __rg-put
            m nil "mov rdi, " __RG_BASE __rg-slot __rg-put
            m nil "mov rsi, " __RG_SIZE __rg-slot __rg-put
            m nil "test rsi, rsi" __rg-put
            m nil "jz .kept" __rg-put
            m nil "mov eax, 11" __rg-put
            m nil "syscall" __rg-put
            m nil ".kept:" __rg-put
            m nil "mov rdi, " __RG_BITS __rg-slot __rg-put
            m nil "test rdi, rdi" __rg-put
            m nil "jz .freed" __rg-put
            m nil "mov rsi, " __RG_BYTES __rg-slot __rg-put
            m nil "mov eax, 11" __rg-put
            m nil "syscall" __rg-put
            m nil ".freed:" __rg-put
            m nil "mov rcx, " __RG_T __rg-slot __rg-put
            m nil ".out:" __rg-put
        end
        m nil "mov eax, ecx" __rg-put
        m nil "add rsp, " __rg-frame __rg-n __rg-put
    end
end
compile-only

#__rg-begin [* | m] -> [*]
# The code before .find.
word __rg-begin
    __rg_choices @ __rg_hard @ not and let m noted in
        m nil "sub rsp, " __rg-frame __rg-n __rg-put
        m nil "mov " __RG_M __rg-slot ", rax" __rg-put
        m nil "lea r8, [rsi + rdx]" __rg-put
        m nil "add rdi, rsi" __rg-put
        m nil "test rcx, rcx" __rg-put
        m nil "mov rcx, -1" __rg-put
        m nil "cmovnz rcx, rdi" __rg-put
        m nil "mov " __RG_MUST __rg-slot ", rcx" __rg-put
        noted __rg_pushed @ or if
            m nil "xor eax, eax" __rg-put
            m nil "mov " __RG_SIZE __rg-slot ", rax" __rg-put
            m nil "mov " __RG_BITS __rg-slot ", rax" __rg-put
        end
        noted if
            m nil "mov " __RG_FROM __rg-slot ", rdi" __rg-put
            m nil "mov " __RG_MODE __rg-slot ", rax" __rg-put
            m nil "lea r9, [4 * rdx + 2000]" __rg-put
        elif __rg_choices @ if
            m nil "mov r9, rdx" __rg-put
            m nil "shl r9, 6" __rg-put
            m nil "add r9, 50000000" __rg-put
        end
        __rg_pushed @ if
            m nil "lea r10, [rsp + " __rg_slots @ 8 * __rg-n "]" __rg-put
            m nil "mov " __RG_BASE __rg-slot ", r10" __rg-put
            m nil "lea rax, [rel .popped]" __rg-put
            m nil "mov [r10], rax" __rg-put
            m nil "lea r11, [r10 + " __RG_ROOM 32 - __rg-n "]" __rg-put
            m nil "add r10, 16" __rg-put
        end
        __rg_looks @ if
            m nil "lea rax, [rel .none]" __rg-put
            m nil "mov " __RG_GIVE __rg-slot ", rax" __rg-put
        end
        m "undo" __rg-get map-keys let cs in
            cs list-length for i in m nil "mov qword [rsp + " cs i list-get try-string>int drop __RG_CELLS + 8 * __rg-n "], -1" __rg-put end
        end
        m "xmm" __rg-get map-keys let bs in
            bs list-length for i in
                bs i list-get let b in
                    m "xmm" __rg-get b __rg-get let x in
                        m nil "mov eax, " b try-string>int drop 0x1010101 * __rg-n __rg-put
                        m nil "movd " x ", eax" __rg-put
                        m nil "pshufd " x ", " x ", 0" __rg-put
                    end
                end
            end
        end
        m nil "jmp .find" __rg-put
    end
end
compile-only

#__rg-notes [*] -> [*]
# What the instructions say about each other (see __rg_marks), and the
# pattern's kind.
word __rg-notes
    __rg_np @ 1 + dup halloc dup rot memzero __rg_marks!
    __rg_np @ 2 + 8 * dup halloc dup rot memzero 0 let skipped deep in
        __rg_np @ for i in
            i __rg-op let op in
                -1 -1 let x y in
                    op __RG_SPLIT == if i __rg-a x! i __rg-b y!
                    elif op __RG_JMP == op __RG_LOOKI == or if i __rg-a x!
                    elif op __RG_PROGRESS == if i __rg-b x! end
                    2 for k in
                        k if y else x end let to in
                            to 0 >= if
                                to 1 __rg-mark
                                to i > if
                                    skipped i 1 + 8 * + 1 +! skipped to 8 * + -1 +!
                                else
                                    # (a copy of the loop's choice goes where that goes)
                                    to 4 __rg-mark
                                end
                            end
                        end
                    end
                    i __rg-back? if i __rg-head 4 __rg-mark i __rg-head 1 __rg-mark end
                end
                op __RG_BREF == if 1 __rg_hard! end
                op __RG_LOOKI == if i __rg-simple? not if 1 __rg_hard! 1 __rg_looks! end end
            end
        end
        __rg_np @ for i in
            deep skipped i 8 * + @ + deep!
            deep if i 2 __rg-mark end
        end
        skipped hfree
    end
end
compile-only

#__rg-head-loop [*] -> [*]
# Finds the loop over one byte or set the pattern begins with.
word __rg-head-loop
    0 let pc in
        __rg_hard @ __rg_nreg @ or if ret end
        begin
            pc __rg-op let op in
                op __RG_SAVE == op __RG_BOL >= op __RG_STREND <= and or not if break end
                pc 1 + pc!
            end
        again
        pc __rg-loop? if pc __rg_head! ret end
        pc __rg-byte? if pc 1 + __rg-loop? else 0 end if
            pc __rg-bytes pc 2 + __rg-bytes let s t in
                s t __rg-in? t s __rg-in? and if pc 1 + __rg_head! end
            end
        end
    end
end
compile-only

#__rg-code [* | re:ptr] -> [* | asm:text]
# The body of NAME.__run for a compiled regex.
word __rg-code
    let re in
        re @ __rg_prog! re 8 + @ __rg_np! re 16 + @ __rg_ng!
        re 24 + @ __rg_ng @ 2 * - __rg_nreg! re 56 + @ __rg_kind!
        0 __rg_hard! 0 __rg_pushed! 0 __rg_choices! 0 __rg_looks! -1 __rg_head! 0 __rg_labels!
        __RG_CELLS re 24 + @ + __rg_slots!
        __rg-notes __rg-head-loop
        map-new "code" list-new map-set "late" list-new map-set "xmm" map-new map-set
        "undo" map-new map-set "looks" list-new map-set "fail" nil map-set
        let m in
            # (the registers of the bytes a search looks for, before loops take them all)
            __rg-prefix let pc n in
                n 2 >= if pc n __rg-rarest let i j in m pc i + __rg-a __rg-xmm drop m pc j + __rg-a __rg-xmm drop end end
            end
            0 let pc in
                while pc __rg_np @ < do m pc __rg-one pc! end
            end
            m "code" __rg-get let body in
                m "code" list-new map-set drop
                m __rg-find
                m "code" __rg-get let find in
                    m "code" list-new map-set drop
                    m __rg-result
                    __rg_pushed @ if
                        m nil ".fail:" __rg-put
                        m nil "sub r10, 16" __rg-put
                        m nil "mov rdi, [r10 + 8]" __rg-put
                        m nil "jmp [r10]" __rg-put
                        m "undo" __rg-get map-keys let cs in
                            cs list-length for i in
                                cs i list-get let c in
                                    m nil ".u" c ":" __rg-put
                                    m nil "mov " c try-string>int drop __rg-cell ", rdi" __rg-put
                                    m nil "jmp .fail" __rg-put
                                end
                            end
                        end
                        m __rg-growing
                    end
                    __rg_choices @ __rg_hard @ not and if m __rg-noting end
                    m __rg-done
                    m "code" __rg-get let end_ in
                        m "code" list-new map-set drop
                        m __rg-begin
                        nil "\n" m "code" __rg-get "\n" string-join "\n" find "\n" string-join "\n" body "\n" string-join "\n"
                        m "late" __rg-get "\n" string-join "\n" end_ "\n" string-join "\n" __rg-join
                    end
                end
            end
        end
        __rg_marks @ hfree
    end
end
compile-only

# ---------------------------------------------------------------------------
#  Compile time: regex NAME "PATTERN"
# ---------------------------------------------------------------------------

#__rg-error [*, message | token] -> [*]
# An error at the token.
word __rg-error
    let msg tok in
        "error" "regex-invalid" "ct_diagnostic" nil msg tok token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

#__rg-text? [* | token] -> [* | flag]
# Whether it is a string literal.
word __rg-text? dup nil? if drop 0 else token-lexeme "\"" string-starts-with? end end
compile-only

#__rg-utf8 [*, addr:ptr | c:int] -> [* | n:int]
# Writes a character's bytes.
word __rg-utf8
    let p u in
        u 0x80 < if p u u8! 1 ret end
        u 0x800 < if p u 6 shr 0xc0 bor u8! p 1 + u 63 band 0x80 bor u8! 2 ret end
        u 0x10000 < if p u 12 shr 0xe0 bor u8! p 1 + u 6 shr 63 band 0x80 bor u8! p 2 + u 63 band 0x80 bor u8! 3 ret end
        p u 18 shr 0xf0 bor u8! p 1 + u 12 shr 63 band 0x80 bor u8! p 2 + u 6 shr 63 band 0x80 bor u8! p 3 + u 63 band 0x80 bor u8! 4
    end
end
compile-only

#__rg-byte [*, addr:ptr | b:int] -> [* | n:int]
# Writes a byte of a \xHH.
word __rg-byte u8! 1 end
compile-only

#__rg-read [* | tokens] -> [*, text:ptr, len:int | places]
# The bytes of the literals, and for each the token and the place in it.
word __rg-read
    0 list-new let toks n places in
        toks list-length for i in toks i list-get token-lexeme string-utf8-length n + n! end
        n 1 + halloc 0 let text at in
            toks list-length for i in
                toks i list-get let tok in
                    tok token-lexeme "." source-cursor-new let c in
                        c source-cursor-read drop drop
                        begin
                            c source-cursor-pos let from in
                                c source-cursor-read nip let ch in
                                    ch '"' == if break end
                                    0 let byte in
                                    ch '\\' == if
                                        c source-cursor-read nip ch!
                                        ch 'n' == if 10 ch! elif ch 't' == if 9 ch! elif ch 'r' == if 13 ch! elif ch '0' == if 0 ch! elif ch 'e' == if 27 ch!
                                        elif ch 'a' == if 7 ch! elif ch 'b' == if 8 ch! elif ch 'f' == if 12 ch! elif ch 'v' == if 11 ch!
                                        elif ch 'x' == if
                                            c source-cursor-read nip hex_digit_value 4 shl c source-cursor-read nip hex_digit_value bor ch! 1 byte!
                                        elif ch 'u' == if
                                            c source-cursor-read 2drop 0 ch!
                                            begin
                                                c source-cursor-read nip hex_digit_value let d in d 0 < if break end ch 4 shl d bor ch! end
                                            again
                                        end
                                    end
                                    text at + ch byte if __rg-byte else __rg-utf8 end let k in
                                        k for j in places list-new tok list-append from list-append c source-cursor-pos list-append list-append drop end
                                        at k + at!
                                    end
                                    end
                                end
                            end
                        again
                    end
                end
            end
            text at places
        end
    end
end
compile-only

#__rg-place [*, toks, places | at:int] -> [* | token]
# The part of the literal the byte is written as; past the last one, the quote
# that ends it.
word __rg-place
    let toks places at in
        at places list-length < if
            places at list-get let p in p 0 list-get p 1 list-get p 2 list-get token-slice end
        else
            toks list-last let t in t t token-lexeme string-length dup 1 - swap token-slice end
        end
    end
end
compile-only

#__rg-wrong [*, toks | places] -> [*]
# regex.sl's error, where it is.
word __rg-wrong
    let toks places in
        _re_error @ _re_message let msg in
            # (the byte it looks at, or the one it has just taken)
            _re_error_at @ msg "un" string-starts-with? msg "missing" string-starts-with? or if else 1 - end
            0 max let at in
                msg toks places at __rg-place __rg-error
            end
        end
    end
end
compile-only

#__rg-names [*, text:ptr, len:int, toks | places] -> [* | names]
# The field of each group.
word __rg-names
    list-new 0 let t n toks places names i in
        while i n < do
            t i + u8@ let c in
                c '\\' == if i 2 + i!
                elif c '[' == if
                    # (a "]" right at its start is one of the set)
                    i 1 + i!
                    i n < if t i + u8@ '^' == else 0 end if i 1 + i! end
                    i n < if t i + u8@ ']' == else 0 end if i 1 + i! end
                    while i n < if t i + u8@ ']' != else 0 end do i t i + u8@ '\\' == if 2 else 1 end + i! end
                    i 1 + i!
                elif c '(' == if
                    i 1 + i!
                    i n < if t i + u8@ '?' == else 0 end if
                        t i + 1 + u8@ 'P' == if
                            i 3 + i!
                            i let from in
                                while t i + u8@ '>' != do i 1 + i! end
                                t from + i from - cells>string let name in
                                    name identifier? not if nil "a group's name is a field: " name " cannot be one" __rg-join toks places from __rg-place __rg-error end
                                    names name list-contains? name "all" string-equal? or if
                                        nil "the match has a field " name " already" __rg-join toks places from __rg-place __rg-error
                                    end
                                    names name list-append drop
                                end
                            end
                        end
                    else
                        names "g" names list-length 1 + __rg-n string-append list-append drop
                    end
                else i 1 + i! end
            end
        end
        names
    end
end
compile-only

#__rg-words [*, out, token | text] -> [*]
# Words, with one blank between two, at the token.
word __rg-words
    " " string-split let out tok ws in
        ws list-length for i in ws i list-get dup "" string-equal? if drop else out swap tok swap token-with-lexeme list-append drop end end
    end
end
compile-only

#__rg-word-of [*, out, name, rest, effect | body] -> [*]
# The word NAME.rest.
word __rg-word-of
    let out name rest effect body in
        name token-lexeme rest string-append let full in
            out name nil "word " full " " body " end" __rg-join __rg-words
            full effect ct-definition-set-kinds drop
        end
    end
end
compile-only

#__rg-own-words [*, out, name | groups:int] -> [*]
word __rg-own-words
    let out name groups in
        name token-lexeme nil " &" name token-lexeme ".__run " groups 16 * __rg-n " " __rg-join let n run in
            out name ".matches?" "[*, text:ptr | len:int] -> [* | flag:flag]"
                nil "let t n in 0 t n 0 0 " n ".__run end" __rg-join __rg-word-of
            out name ".search" nil "[*, text:ptr | len:int] -> [* | m:" n "]" __rg-join
                nil "let t n in " n ".__place t n 0 0 " n ".__run if " n ".__place else 0 end end" __rg-join __rg-word-of
            out name ".search_from" nil "[*, m:" n ", text:ptr, len:int | start:int] -> [* | found:flag]" __rg-join
                nil "0 " n ".__run" __rg-join __rg-word-of
            out name ".next" nil "[*, m:" n ", text:ptr | len:int] -> [* | found:flag]" __rg-join
                nil "let m t n in &" n ".__run m t n _rxw_next end" __rg-join __rg-word-of
            out name ".count" "[*, text:ptr | len:int] -> [* | n:int]" nil "let t n in" run "t n _rxw_count end" __rg-join __rg-word-of
            out name ".find_all" "[*, text:ptr | len:int] -> [* | sl:ptr]" nil "let t n in" run "t n _rxw_find_all end" __rg-join __rg-word-of
            out name ".split" "[*, text:ptr | len:int] -> [* | sl:ptr]" nil "let t n in" run "t n _rxw_split end" __rg-join __rg-word-of
            out name ".replace" "[*, text:ptr, len:int, repl:ptr | repl_len:int] -> [*, addr:ptr | len:int]"
                nil "let t n r rn in" run "t n r rn _rxw_replace end" __rg-join __rg-word-of
        end
    end
end
compile-only

#__rg-make [*, name, toks, places, names | re:ptr] -> [*]
# The struct and the words.
word __rg-make
    list-new let name toks places names re out in
        name token-lexeme let n in
            out name nil "struct " n " field all str" __rg-join __rg-words
            names list-length for i in out name nil " field " names i list-get " str" __rg-join __rg-words end
            out name "end" __rg-words
            out name "[*, m:rax, text:rsi, len:rdx, start:rdi | must:rcx] -> [* | found:rax]" token-with-lexeme list-append drop
            out name nil ":asm " n ".__run {" __rg-join __rg-words
            out name re __rg-code token-with-lexeme list-append drop
            out name "} ;" __rg-words
            # (NAME.search's place)
            "regex_place" gensym let place in
                nil "alignb 8\n" place ": resq " names list-length 1 + 2 * __rg-n "\n" __rg-join ct-output-append-bss
                out name "[*] -> [* | m:rax]" token-with-lexeme list-append drop
                out name nil ":asm " n ".__place {" __rg-join __rg-words
                out name nil " lea rax, [rel " place "] " __rg-join token-with-lexeme list-append drop
                out name "} ;" __rg-words
            end
            n ".__run" string-append "[*, m:ptr, text:ptr, len:int, start:int | must:int] -> [* | found:flag]" ct-definition-set-kinds drop
            n ".__place" string-append nil "[*] -> [* | m:" n "]" __rg-join ct-definition-set-kinds drop
            out name names list-length 1 + __rg-own-words
        end
        out list>syntax emit
    end
end
compile-only

#regex [*] -> [*]
# regex NAME "PATTERN": see the top.
word regex
    ct-parser-current list-new let at toks in
        ct-parser-definition nil? not if "regex stands at the top level" at __rg-error end
        0 ct-parser-peek nil? if "regex needs a name: regex Date \"\\d+-\\d+\"" at __rg-error end
        ct-parser-consume let name in
            # (in a file imported `as m` it is m.Date, a private one FILE:Date)
            name token-lexeme ":" string-split list-last "." string-split list-last identifier? not if "regex needs a name: regex Date \"\\d+-\\d+\"" name __rg-error end
            while 0 ct-parser-peek __rg-text? do toks ct-parser-consume list-append drop end
            toks list-length 0 == if "regex needs a pattern, a string: regex Date \"\\d+-\\d+\"" name __rg-error end
            toks __rg-read let text len places in
                text len 0 regex_compile let re in
                    re 0 == if toks places __rg-wrong end
                    name toks places text len toks places __rg-names re __rg-make
                    re regex_free
                end
                text hfree
            end
        end
    end
end
immediate
compile-only

word __rg-forms-on "regex NAME" ct-parser-register-definition-form end
compile-only
compile-time __rg-forms-on
