# tui/vt - a terminal emulator's screen: the grid of cells a program's output
# (an xterm's escape sequences) draws, for a terminal inside a program
#
#   24 80 vt_new                             # vt
#   dup "\e[2J\e[3;5Hhi" vt_feed             # (cleared; "hi" at row 2, col 4)
#   dup 2 vt_row_text 2dup puts str_free     # "    hi"
#   dup vt_cursor                            # 2 6 (row, column, from 0)
#   dup vt_take_scrolled 2dup puts str_free  # the lines gone off the top
#   vt_free
#
# A cell, as vt_cell gives it, is a code point (low 32 bits; 0 for the right
# half of a wide character) and an attribute (the high 32): the foreground's
# colour in bits 0-8 (0 the default, N+1 the 256-colour palette's N), the
# background's in bits 9-17, then VT_BOLD, VT_DIM, VT_ITALIC, VT_UNDERLINE,
# VT_REVERSE, VT_BLINK, VT_HIDDEN, VT_STRIKE, VT_OVERLINE and the kind of
# underline (VT_UNDERLINE_MASK; vt_cell_attr gives the attribute alone).
# That is all of most cells.  What it leaves out (24-bit colours, which it
# gives as the palette's nearest, the underline's colour, links, combining
# marks) is in vt_cell_style and vt_cell_text.
#
# What it understands: UTF-8 (wide characters take two cells; combining
# marks, joiners and variation selectors stay with the character before
# them); BEL \b \t \n \r SO SI; ESC 7 8 D E H M c = >, ESC ( ) * + with 0
# (the line drawing set, as Unicode) and B, ESC # 8, ESC k (a name); the CSI
# sequences for the cursor (A-H, I, Z, a, d, e, f, `, s, u), erasing (J K X),
# inserting and deleting (@ P L M), repeating (b), scrolling (S T) and its
# region (r), tab stops (g), the attributes (m: 16, 256 and 24-bit colours,
# the kinds of underline and its colour), the cursor's shape (SP q), the
# modes (h l: 4 insert, 20 newline; ?1 application cursor keys, ?5 reversed
# screen, ?6 origin, ?7 wrap, ?12 blinking, ?25 the cursor shown, ?47 ?1047
# ?1048 ?1049 the alternate screen, ?9 ?1000 ?1002 ?1003 ?1005 ?1006 ?1015
# the mouse, ?1004 focus, ?2004 bracketed paste, ?2026 synchronized output),
# a soft reset (!p), the titles' stack (22t 23t); OSC 0 and 2 (the title), 4
# 10 11 12 104 110 111 112 (colours), 8 (links), 52 (the clipboard), 133 (where
# prompts are) and 51 (requests to the program around the terminal).
# Reports: 5n 6n ?6n c >c >q $p 14t 16t 18t, DECRQSS for m, r and SP q,
# XTGETTCAP for a few names, the colours.  Anything else is read and left out.
#
# A program's bytes are not to be trusted, so: what a report answers never
# has text of the program's in it (no report of the title or of the
# clipboard), and titles, names, links, the clipboard's text, numbers,
# parameters and the answers waiting to be taken all have limits (the VT_MAX_
# constants).
#
# Lines that scroll off the top of the main screen (not the alternate one,
# nor a scroll region that starts below the top) are kept: as text, rows a
# long line wrapped across joined again (unless vt_split_rows), until
# vt_take_scrolled takes them, a line that is still going on below being
# vt_pending; or, after vt_history_limit, as cells (vt_history).
#
# vt_resize wraps the main screen's lines again at the new width, the
# history's too; the alternate screen is cut.
#
# The styles, clusters and links that do not fit in a cell are in a pool.
# Each screen has its own, or shares one (vt_pool_new, vt_new_in): the cells
# of two screens with one pool (vt_row_cells) can be compared and copied.
# A pool and its screens belong to one thread.

import ../stdlib.sl
import ../lang/match_name.sl
import ../arr.sl
import ../str.sl
import ../strbuf.sl
import ../dyn_arr.sl
import ../hma.sl
import ../unicode.sl
import ../lang/short_circuit.sl
import ../lang/is.sl

const VT_BOLD 0x40000
const VT_DIM 0x80000
const VT_ITALIC 0x100000
const VT_UNDERLINE 0x200000
const VT_REVERSE 0x400000
const VT_BLINK 0x800000
const VT_HIDDEN 0x1000000
const VT_STRIKE 0x2000000
const VT_OVERLINE 0x4000000
const VT_UNDERLINE_MASK 0x38000000      # with VT_UNDERLINE, the kind: 0 is a single line
const VT_UNDERLINE_DOUBLE 0x10000000
const VT_UNDERLINE_CURLY 0x18000000
const VT_UNDERLINE_DOTTED 0x20000000
const VT_UNDERLINE_DASHED 0x28000000
const __VT_FLAGS 0x3ffc0000             # all of these
const __VT_EXT 0x80000000               # an attribute that is a style's number

const VT_RGB 0x1000000                  # in a style's colour: 24 bits, 0xRRGGBB

const VT_MAX_ROWS 5000
const VT_MAX_COLS 5000
const VT_MAX_TITLE 512                  # bytes of a title or a name
const VT_MAX_LINK 2048                  # bytes of a link
const VT_MAX_OSC 4096                   # bytes of another OSC
const VT_MAX_CLIPBOARD 1048576          # bytes of OSC 52's text
const VT_MAX_REPLY 16384                # bytes of answers waiting
const VT_MAX_REQUESTS 65536             # bytes of OSC 51's
const VT_MAX_CLUSTER 32                 # bytes of a character with its marks

# ---------------------------------------------------------------------------
#  Styles, clusters and links: tables of items, each once
# ---------------------------------------------------------------------------

# How a cell is drawn, all of it.  A colour is 0 (the default), N+1 (the
# palette's N) or VT_RGB with 24 bits; attr has the flags alone.
struct VtStyle
    field attr u32
    field fg u32
    field bg u32
    field line u32              # the underline's colour
    field link u32              # a link's number (vt_link), 0 for none
    field unused u32
end

struct __VtTable
    field size i64              # an item's bytes, a multiple of 8
    field key i64               # how many of them tell it from the others
    field cap i64               # a power of two; item 0 is not used
    field n i64                 # the items used so far, freed ones too
    field live i64
    field items ptr
    field next ptr              # u32 each: item -> the next in its bucket (or the next free one)
    field buckets ptr           # u32 each: the first of a hash's items
    field marks ptr             # a byte per item
    field free i64              # the first freed item
    field most i64              # cap does not get larger than this
    field full i64              # so many adds in vain since the last sweep
end

struct VtPool
    field styles __VtTable
    field clusters __VtTable
    field links __VtTable
    field vts List(VT)          # the screens (a dyn_arr)
    field grids ptr             # cells of others: address, count, ... (vt_pool_keep)
    field widths ptr 256        # the characters below U+10000: a page's widths, or 0
end

# A hash of n bytes (a multiple of 8).
[*, p:ptr | n:int] -> [* | h:int]
word __vt_hash
    let p n in
        0x9e3779b97f4a7c15
        n 3 shr for i in
            p i cells + @ bxor 0xbf58476d1ce4e5b9 * dup 32 shr bxor
        end
    end
end
wrapping

# Tables of that size (a new one, or a larger one with the old items; the
# buckets are to be filled by __vt_table_sweep).
[*, t:__VtTable | cap:int] -> [*]
word __vt_table_room
    let t:__VtTable cap in
        t.items@ let old in
            cap t.size@ * alloc t.items!
            old if t.items@ old t.cap@ t.size@ * memcpy 2drop old t.cap@ t.size@ * free end
        end
        t.marks@ let old in
            cap alloc t.marks!
            old if t.marks@ old t.cap@ memcpy 2drop old t.cap@ free end
        end
        t.next@ if t.next@ t.cap@ 4 * free t.buckets@ t.cap@ 4 * free end
        cap 4 * alloc t.next! cap 4 * alloc t.buckets!
        cap t.cap!
    end
end

[*, t:__VtTable, size:int, key:int, cap:int | most:int] -> [*]
word __vt_table_init
    let t:__VtTable size key cap most in
        most t.most! 0 t.full! size t.size! key t.key! 0 t.items! 0 t.marks! 0 t.next! 0 t.free! 0 t.live! 1 t.n!
        t cap __vt_table_room
    end
end

[* | t:__VtTable] -> [*]
word __vt_table_free
    let t:__VtTable in
        t.items@ t.cap@ t.size@ * free t.marks@ t.cap@ free
        t.next@ t.cap@ 4 * free t.buckets@ t.cap@ 4 * free
    end
end

[*, t:__VtTable | i:int] -> [* | p:ptr]
word __vt_item let t:__VtTable i in t.items@ i t.size@ * + end end

[*, t:__VtTable | key:ptr] -> [* | p:ptr]
word __vt_bucket let t:__VtTable key in t.buckets@ key t.key@ __vt_hash t.cap@ 1 - band 4 * + end end

# The item with that key, 0 when there is none.
[*, t:__VtTable | key:ptr] -> [* | i:int]
word __vt_table_find
    let t:__VtTable key in
        t key __vt_bucket u32@
        while dup and-if t over __vt_item key t.key@ memeq not end do 4 * t.next@ + u32@ end
    end
end

# A new item (size bytes from key), 0 when the table is full.
[*, t:__VtTable | key:ptr] -> [* | i:int]
word __vt_table_add
    let t:__VtTable key in
        t.free@ let i in
            i if
                t.next@ i 4 * + u32@ t.free!
            else
                t.n@ t.cap@ >= if 0 ret end
                t.n@ i! i 1 + t.n!
            end
            t i __vt_item key t.size@ memcpy 2drop
            t.marks@ i + 1 u8!
            t key __vt_bucket let b in
                t.next@ i 4 * + b u32@ u32!
                b i u32!
            end
            1 t.live+!
            i
        end
    end
end

# Frees the items whose mark is 0, and makes the table larger when the others
# fill more than half of it.
[* | t:__VtTable] -> [*]
word __vt_table_sweep
    let t:__VtTable in
        0 t.live!
        1 t.n@ range i in t.marks@ i + u8@ 1 == if 1 t.live+! end end
        t.live@ 2 * t.cap@ > t.cap@ t.most@ < and if
            t t.cap@ 2 * __vt_table_room
        else
            t.buckets@ t.cap@ 4 * memzero
        end
        0 t.free!
        1 t.n@ range i in
            t.marks@ i + u8@ 1 == if
                t t i __vt_item __vt_bucket let b in
                    t.next@ i 4 * + b u32@ u32!
                    b i u32!
                end
            else
                t.next@ i 4 * + t.free@ u32!
                t.marks@ i + 2 u8!
                i t.free!
            end
        end
    end
end

struct __VtCluster
    field len i64
    field text u8 VT_MAX_CLUSTER
end

struct __VtLink
    field hash i64
    field text ptr              # its id, a `;` and the address
    field len i64
end

struct __VtGrid
    field rows i64
    field cols i64
    field lines ptr             # the rows: an address each
    field slab ptr              # where they are
end

# A row: a cell of flags, then its cells.
const __VT_WRAPPED 1            # its line goes on in the next row
const __VT_PAD 2                # its last cell is not the line's: a wide character did not fit
const VT_ROW_PROMPT 4           # a prompt starts in it (OSC 133 A)
const VT_ROW_OUTPUT 8           # a command's output starts in it (OSC 133 C)

# Rows gone off the top, packed: a chunk has many, one after the other.
struct __VtChunk
    field next __VtChunk*
    field prev __VtChunk*
    field cap i64               # all its bytes
    field used i64
    field count i64             # how many of its rows are still there
    field rows u8 ...
end

struct __VtHist
    field limit i64             # how many rows are kept; 0: text is
    field cols i64              # the width they were wrapped at
    field stale bool            # some were wrapped at another one
    field first i64             # the number of the oldest (counted since the start)
    field n i64
    field ring ptr              # the rows' addresses, by number
    field ring_cap i64          # a power of two
    field head __VtChunk*       # the oldest chunk
    field tail __VtChunk*
    field spare __VtChunk*
end

struct __VtSaved                # a cursor saved (ESC 7)
    field r i64
    field c i64
    field pend i64
    field attr i64
    field origin i64
    field gl i64
    field sets i64
end

struct VT
    field rows i64
    field cols i64
    field lines ptr             # the current grid's
    field main __VtGrid
    field alt_grid __VtGrid
    field alt i64               # 1 on the alternate screen
    field r i64                 # the cursor
    field c i64
    field pend i64              # 1: the last column written, the next character wraps
    field attr i64              # the attribute characters are written with
    field blank i64             # an erased cell
    field pen VtStyle           # the attribute, all of it
    field top i64               # the scroll region, rows top to bot
    field bot i64
    field saved __VtSaved 2     # of the main and of the alternate screen
    field modes i64             # the __VT_M_ bits
    field mouse i64             # 0, 9, 1000, 1002 or 1003
    field mouse_form i64        # 0, 1005, 1006 or 1015
    field shape i64             # the cursor's (CSI SP q)
    field sets i64              # G0 to G3, a bit each: 1 is the line drawing set
    field gl i64                # the one in use
    field slow i64              # 1: characters are not just put down (__vt_put)
    field last i64              # the last character, for CSI b
    field joiner i64            # 1: the last one was ZERO WIDTH JOINER
    field tabs ptr              # a byte per column
    # the parser
    field st i64
    field np i64                # CSI: the parameters given
    field params i64 32
    field subs i64              # a bit for each that follows a colon
    field priv i64              # CSI, DCS: the private marker (? > = <), or 0
    field inter i64             # the intermediate bytes
    field u8cp i64              # UTF-8 read so far: the code point, the bytes to come,
    field u8left i64
    field u8low i64             # and what it may not be less than
    field str ptr               # OSC, DCS, ESC k: its text (a strbuf)
    field str_kind i64          # `]`, `P`, `k`, or 0 for one to leave out
    # what the program said
    field title ptr             # strbufs
    field name ptr
    field titles ptr            # the stack: address, length, ... (a dyn_arr)
    field reply ptr
    field scrolled ptr          # the lines gone off the top, each ended by \n
    field pending ptr           # the start of a line that wrapped off the top
    field reqs ptr              # the OSC 51 requests, each ended by \n
    field clip ptr              # OSC 52: what to copy, in base64
    field clips i64             # how often it was set
    field bells i64
    field changes i64           # how many times the screen changed
    field split i64             # 1: rows a line wrapped across stay apart (vt_split_rows)
    field fg i64                # OSC 10, 11, 12: 0xRRGGBB, or -1
    field bg i64
    field cursor_color i64
    field host_fg i64           # the terminal's around it (vt_host_colors), or -1
    field host_bg i64
    field palette ptr           # OSC 4: 256 cells, 0xRRGGBB or -1; 0 when none was set
    field pool VtPool*
    field own bool              # its own pool
    field hist __VtHist
end

const __VT_M_INSERT 1
const __VT_M_APPCUR 2
const __VT_M_NOWRAP 4
const __VT_M_HIDDEN 8
const __VT_M_PASTE 16
const __VT_M_ORIGIN 32
const __VT_M_NEWLINE 64
const __VT_M_REVERSE 128
const __VT_M_BLINK 256
const __VT_M_FOCUS 512
const __VT_M_SYNC 1024
const __VT_M_KEYPAD 2048

# The styles and clusters of n cells are in use.
[*, pool:VtPool, p:ptr | n:int] -> [*]
word __vt_mark_cells
    let pool:VtPool p n in
        n for i in
            p i cells + @ let ch in
                ch 0x8000000080000000 band if
                    ch 0x80000000 band if pool.clusters.marks@ ch 0x7fffffff band + 1 u8! end
                    ch 63 shr if pool.styles.marks@ ch 32 shr 0x7fffffff band + 1 u8! end
                end
            end
        end
    end
end

[*, pool:VtPool | attr:int] -> [*]
word __vt_mark_attr
    let pool:VtPool a in a __VT_EXT band if pool.styles.marks@ a 0x7fffffff band + 1 u8! end end
end

[*, pool:VtPool | g:__VtGrid] -> [*]
word __vt_mark_grid
    let pool:VtPool g:__VtGrid in
        g.lines@ if g.rows@ for r in pool g.lines@ r cells + @ 8 + g.cols@ __vt_mark_cells end end
    end
end

# ---------------------------------------------------------------------------
#  The rows gone off the top
# ---------------------------------------------------------------------------
#
# A packed row: the number of its cells (u16) and of its runs (u16), the
# bytes a character takes (u8: 1, 2 or 4), its flags (u8), the characters,
# and the runs: a number of cells (u16) and their attribute (u32) each.  A row
# with no runs has attribute 0 all over.

const __VT_CHUNK 65536

[* | p:ptr] -> [* | n:int]
word __vt_packed_len let p in p u16@ p 4 + u8@ * p 2 + u16@ 6 * + 6 + end end

# All of the n cells, one or-ed with the other.
[*, cells_:ptr:rdi | n:int:rcx] -> [* | bits:int:rax]
:asm __vt_or {
    pxor xmm0, xmm0
    sub rcx, 4
    jl .rest
.four:
    movdqu xmm1, [rdi]
    movdqu xmm2, [rdi + 16]
    por xmm0, xmm1
    por xmm0, xmm2
    add rdi, 32
    sub rcx, 4
    jge .four
.rest:
    movdqa xmm1, xmm0
    punpckhqdq xmm1, xmm1
    por xmm0, xmm1
    movq rax, xmm0
    add rcx, 4
    jz .done
.one:
    or rax, [rdi]
    add rdi, 8
    dec rcx
    jnz .one
.done:
}
;

# How many of the n cells come before the first with another attribute.
[*, cells_:ptr:rdi, n:int:rcx | attr:int:rdx] -> [* | k:int:rax]
:asm __vt_same_attr {
    xor eax, eax
    movd xmm3, edx
    pshufd xmm3, xmm3, 0
.four:
    lea r8, [rax + 4]
    cmp r8, rcx
    jg .one
    movdqu xmm0, [rdi + rax * 8]
    movdqu xmm1, [rdi + rax * 8 + 16]
    shufps xmm0, xmm1, 0xdd     ; (the high halves)
    pcmpeqd xmm0, xmm3
    movmskps r9d, xmm0
    cmp r9d, 15
    jne .one
    mov rax, r8
    jmp .four
.one:
    cmp rax, rcx
    jge .done
    cmp [rdi + rax * 8 + 4], edx
    jne .done
    inc rax
    jmp .one
.done:
}
;

# The low bytes of n cells' characters (all of them below 256).
[*, to:ptr:rdi, cells_:ptr:rsi | n:int:rcx] -> [*]
:asm __vt_low_bytes {
    xor eax, eax
.eight:
    lea r8, [rax + 8]
    cmp r8, rcx
    jg .one
    movdqu xmm0, [rsi + rax * 8]
    movdqu xmm1, [rsi + rax * 8 + 16]
    shufps xmm0, xmm1, 0x88     ; (the low halves)
    movdqu xmm1, [rsi + rax * 8 + 32]
    movdqu xmm2, [rsi + rax * 8 + 48]
    shufps xmm1, xmm2, 0x88
    packssdw xmm0, xmm1
    packuswb xmm0, xmm0
    movq [rdi + rax], xmm0
    mov rax, r8
    jmp .eight
.one:
    cmp rax, rcx
    jge .done
    mov r8d, [rsi + rax * 8]
    mov [rdi + rax], r8b
    inc rax
    jmp .one
.done:
}
;

# n cells packed.
[*, to:ptr, cells_:ptr, n:int | flags:int] -> [* | end:ptr]
word __vt_pack
    let to row n flags in
        # (what characters and how many attributes there are)
        row n __vt_or 0 let chars runs in
            chars 32 shr if
                0 0 let i attr in
                    while i n < do
                        row i cells + n i - attr __vt_same_attr i+!
                        i n < if 1 runs+! row i cells + 4 + u32@ attr! end
                    end
                end
            end
            # (the first run is one of attribute 0, when the row starts with it)
            runs if row @ 32 shr 0 == if 1 runs+! end end
            chars 0xffffffff band chars!
            chars 256 < if 1 elif chars 65536 < if 2 else 4 end let w in
                to n u16! to 2 + runs u16! to 4 + w u8! to 5 + flags u8!
                to 6 + let p in
                    w 1 == if p row n __vt_low_bytes
                    elif w 2 == if n for i in p i 2 * + row i cells + u16@ u16! end
                    else n for i in p i 4 * + row i cells + u32@ u32! end end
                    n w * p+!
                    runs if
                        0 let from in
                            while from n < do
                                row from cells + 4 + u32@ let at in
                                    row from cells + n from - at __vt_same_attr let k in
                                        p k u16! p 2 + at u32! 6 p+!
                                        k from+!
                                    end
                                end
                            end
                            p
                        end
                    else
                        p
                    end
                end
            end
        end
    end
end

# The first max cells of a packed row.
[*, p:ptr, cells_:ptr | max:int] -> [* | n:int]
word __vt_unpack
    let p to max in
        p u16@ p 2 + u16@ p 4 + u8@ let all runs w in
            all max min let n in
                6 p+!
                w 1 == if n for i in to i cells + p i + u8@ ! end
                elif w 2 == if n for i in to i cells + p i 2 * + u16@ ! end
                else n for i in to i cells + p i 4 * + u32@ ! end end
                all w * p+!
                0 let at in
                    runs for
                        p u16@ p 2 + u32@ let k a in
                            a if at k + n min at - for i in to at i + cells + 4 + a u32! end end
                            k at+!
                        end
                        6 p+!
                    end
                end
                n
            end
        end
    end
end

# The i-th packed row there is.
[*, h:__VtHist | i:int] -> [* | p:ptr]
word __vt_hist_at let h:__VtHist i in h.ring@ h.first@ i + h.ring_cap@ 1 - band cells + @ end end

[* | k:__VtChunk] -> [*]
word __vt_chunk_free let k:__VtChunk in k k.cap@ free end end

# No rows any more, and their memory given back.
[* | h:__VtHist] -> [*]
word __vt_hist_clear
    let h:__VtHist in
        h.head@ let k:__VtChunk in
            while k do k.next@ let next in k __vt_chunk_free next as __VtChunk k! end end
        end
        h.spare@ if h.spare@ __vt_chunk_free end
        h.ring@ if h.ring@ h.ring_cap@ 8 * free end
        h.n@ h.first+!
        0 h.n! 0 h.ring! 0 h.ring_cap! 0 as __VtChunk h.head! 0 as __VtChunk h.tail! 0 as __VtChunk h.spare! 0 h.stale!
    end
end

# An empty chunk leaves the list; one is kept for the next that is needed.
[*, h:__VtHist | k:__VtChunk] -> [*]
word __vt_chunk_drop
    let h:__VtHist k:__VtChunk in
        k.prev@ if k.next@ k.prev@ swap __VtChunk.next! else k.next@ h.head! end
        k.next@ if k.prev@ k.next@ swap __VtChunk.prev! else k.prev@ h.tail! end
        h.spare@ not k.cap@ __VT_CHUNK == and if k h.spare! else k __vt_chunk_free end
    end
end

# The oldest row goes.
[* | h:__VtHist] -> [*]
word __vt_hist_shift
    let h:__VtHist in
        h.head@ let k:__VtChunk in
            -1 k.count+!
            1 h.first+! -1 h.n+!
            k.count@ 0 == if h k __vt_chunk_drop end
        end
    end
end

# The newest row goes.
[* | h:__VtHist] -> [*]
word __vt_hist_pop
    let h:__VtHist in
        h.tail@ let k:__VtChunk in
            k.used@ h h.n@ 1 - __vt_hist_at __vt_packed_len - k.used!
            -1 k.count+!
            -1 h.n+!
            k.count@ 0 == if h k __vt_chunk_drop end
        end
    end
end

# Room for n bytes in the newest chunk.
[*, h:__VtHist | n:int] -> [* | p:ptr]
word __vt_hist_room
    let h:__VtHist n in
        h.tail@ let k:__VtChunk in
            k if k.used@ n + k.cap@ <= if k k.used@ + ret end end
            h.spare@ n __VtChunk.size_for __VT_CHUNK <= and if
                h.spare@ 0 as __VtChunk h.spare!
            else
                n __VtChunk.size_for __VT_CHUNK max dup alloc as __VtChunk let cap new:__VtChunk in cap new.cap! new end
            end
            as __VtChunk let new:__VtChunk in
                __VtChunk.size new.used! 0 new.count!
                k new.prev! 0 as __VtChunk new.next!
                k if new k.next! else new h.head! end
                new h.tail!
                new new.used@ +
            end
        end
    end
end

# A row, the newest one; the oldest goes when there are too many.
[*, h:__VtHist, cells_:ptr, n:int | flags:int] -> [*]
word __vt_hist_push
    let h:__VtHist row n flags in
        h.n@ h.limit@ >= if h __vt_hist_shift end
        h.n@ h.ring_cap@ >= if
            h.ring_cap@ 2 * 256 max let cap in
                cap 8 * alloc let ring in
                    h.n@ for i in ring h.first@ i + cap 1 - band cells + h i __vt_hist_at ! end
                    h.ring@ if h.ring@ h.ring_cap@ 8 * free end
                    ring h.ring! cap h.ring_cap!
                end
            end
        end
        h n 10 * 6 + __vt_hist_room let p in
            h.ring@ h.first@ h.n@ + h.ring_cap@ 1 - band cells + p !
            h.tail@ let k:__VtChunk in
                p row n flags __vt_pack p - k.used+!
                1 k.count+!
            end
            1 h.n+!
        end
    end
end

[*, pool:VtPool | h:__VtHist] -> [*]
word __vt_mark_hist
    let pool:VtPool h:__VtHist in
        h.n@ for i in
            h i __vt_hist_at let p in
                p u16@ p 2 + u16@ p 4 + u8@ let n runs w in
                    6 p+!
                    w 4 == if
                        n for j in
                            p j 4 * + u32@ let ch in
                                ch 0x80000000 band if pool.clusters.marks@ ch 0x7fffffff band + 1 u8! end
                            end
                        end
                    end
                    n w * p+!
                    runs for j in pool p j 6 * + 2 + u32@ __vt_mark_attr end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Pools
# ---------------------------------------------------------------------------

[* | t:__VtTable] -> [*]
word __vt_unmark
    let t:__VtTable in
        1 t.n@ range i in t.marks@ i + let m in m u8@ 1 == if m 0 u8! end end end
    end
end

# The styles, clusters and links no cell has any more are freed.
[* | pool:VtPool] -> [*]
word __vt_pool_sweep
    let pool:VtPool in
        pool.styles.addr __vt_unmark pool.clusters.addr __vt_unmark pool.links.addr __vt_unmark
        pool.vts@ da_len for i in
            pool.vts@ i da_get let v:VT in
                pool v.main.addr __vt_mark_grid pool v.alt_grid.addr __vt_mark_grid
                pool v.hist.addr __vt_mark_hist
                pool v.attr@ __vt_mark_attr pool v.blank@ 32 shr __vt_mark_attr
                2 for j in pool v j VT.saved[] __VtSaved.attr@ __vt_mark_attr end
                v.pen.link@ if pool.links.marks@ v.pen.link@ + 1 u8! end
            end
        end
        pool.grids@ let g in g da_len 2 / for i in pool g i 2 * da_get g i 2 * 1 + da_get __vt_mark_cells end end
        1 pool.styles.n@ range i in
            pool.styles.marks@ i + u8@ 1 == if
                pool.styles.addr i __vt_item as VtStyle VtStyle.link@ let l in l if pool.links.marks@ l + 1 u8! end end
            end
        end
        1 pool.links.n@ range i in
            pool.links.marks@ i + u8@ 0 == if
                pool.links.addr i __vt_item as __VtLink let l:__VtLink in l.text@ l.len@ str_free end
            end
        end
        pool.styles.addr __vt_table_sweep pool.clusters.addr __vt_table_sweep pool.links.addr __vt_table_sweep
    end
end

# The number of the item in the table, added when it is a new one; 0 when
# the table can hold no more.
[*, pool:VtPool, t:__VtTable | key:ptr] -> [* | i:int]
word __vt_intern
    let pool:VtPool t:__VtTable key in
        t key __vt_table_find dup if ret end drop
        t key __vt_table_add dup if ret end drop
        # (full of what cells still have: looked at again only now and then)
        t.full@ if -1 t.full+! 0 ret end
        pool __vt_pool_sweep
        t.live@ 2 * t.cap@ > if 1000 t.full! end
        t key __vt_table_add
    end
end

# Styles, clusters and links for several screens (vt_new_in): free it after
# them.
[*] -> [* | own pool:VtPool]
word vt_pool_new
    VtPool.size halloc as VtPool let pool:VtPool in
        pool VtPool.size memzero
        pool.styles.addr VtStyle.size VtStyle.size 256 1048576 __vt_table_init
        pool.clusters.addr __VtCluster.size __VtCluster.size 128 262144 __vt_table_init
        pool.links.addr __VtLink.size 8 64 8192 __vt_table_init
        4 da_new pool.vts! 4 da_new pool.grids!
        pool
    end
end

[* | own pool:VtPool] -> [*]
word vt_pool_free
    let pool:VtPool in
        1 pool.links.n@ range i in
            pool.links.marks@ i + u8@ 2 != if
                pool.links.addr i __vt_item as __VtLink let l:__VtLink in l.text@ l.len@ str_free end
            end
        end
        pool.styles.addr __vt_table_free pool.clusters.addr __vt_table_free pool.links.addr __vt_table_free
        pool.vts@ da_free pool.grids@ da_free
        256 for i in pool i VtPool.widths@[] dup if hfree else drop end end
        pool hfree
    end
end

# n cells of the caller's own that hold cells of the pool's screens (a copy
# of what a terminal shows): their styles stay as long as they have them.
[*, pool:VtPool, cells_:ptr | n:int] -> [*]
word vt_pool_keep
    let pool:VtPool p n in pool.grids@ p da_push n da_push pool.grids! end
end

# Those cells no longer count (before they are freed).
[*, pool:VtPool | cells_:ptr] -> [*]
word vt_pool_forget
    let pool:VtPool p in
        pool.grids@ let g in
            g da_len 2 / for i in
                g i 2 * da_get p == if
                    g i 2 * da_remove drop i 2 * da_remove drop pool.grids! ret
                end
            end
        end
    end
end

# The address of a style's link (OSC 8; "" for 0): printable ASCII, a part of
# the pool's.
[*, pool:VtPool | link:int] -> [* | s:str in pool]
word vt_link
    let pool:VtPool link in
        link 0 == if "" ret end
        pool.links.addr link __vt_item as __VtLink let l:__VtLink in
            l.text@ l.len@ ';' index_of_byte 1 + let at in l.text@ at + l.len@ at - end
        end
    end
end

# Writes all an attribute of vt_row_cells says into the style.
[*, pool:VtPool, attr:int | style:VtStyle] -> [*]
word vt_attr_style
    let pool:VtPool a style:VtStyle in
        a __VT_EXT band if
            style pool.styles.addr a 0x7fffffff band __vt_item VtStyle.size memcpy 2drop
        else
            style VtStyle.size memzero
            a __VT_FLAGS band style.attr!
            a 0x1ff band style.fg!
            a 9 shr 0x1ff band style.bg!
        end
    end
end

# The attribute of a cell with that style.
[*, pool:VtPool | style:VtStyle] -> [* | attr:int]
word vt_style_attr
    let pool:VtPool style:VtStyle in
        style.fg@ 256 <= style.bg@ 256 <= and style.line@ style.link@ bor 0 == and if
            style.attr@ style.fg@ bor style.bg@ 9 shl bor ret
        end
        pool pool.styles.addr style __vt_intern let i in
            i if i __VT_EXT bor else style.attr@ end
        end
    end
end

# The 6x6x6 cube's level (0-5) nearest to a 0-255 component.
[* | c:int] -> [* | level:int]
word __vt_level
    let c in
        c 48 < if 0 ret end
        c 115 < if 1 ret end
        c 35 - 40 /
    end
end

# The 256-colour palette's colour nearest to 0xRRGGBB.
[* | rgb:int] -> [* | index:int]
word vt_nearest_color
    dup 16 shr 255 band over 8 shr 255 band rot 255 band
    let r g b in
        r g == r b == and if
            r 8 < if 16 ret end
            r 238 > if 231 ret end
            r 8 - 10 / 232 + ret
        end
        r __vt_level 36 * g __vt_level 6 * + b __vt_level + 16 +
    end
end

# A style's colour as the palette's.
[* | color:int] -> [* | color:int]
word __vt_plain_color dup VT_RGB band if 0xffffff band vt_nearest_color 1 + end end

# An attribute as vt_cell gives it: with colours of the palette.
[*, pool:VtPool | attr:int] -> [* | attr:int]
word __vt_plain_attr
    let pool:VtPool a in
        a __VT_EXT band not if a ret end
        pool.styles.addr a 0x7fffffff band __vt_item as VtStyle let s:VtStyle in
            s.attr@ s.fg@ __vt_plain_color bor s.bg@ __vt_plain_color 9 shl bor
        end
    end
end

# The text of a cell's low half that is a cluster's number.
[*, pool:VtPool | ch:int] -> [* | s:str]
word __vt_cluster
    let pool:VtPool ch in
        pool.clusters.addr ch 0x7fffffff band __vt_item as __VtCluster let k:__VtCluster in k.text.addr k.len@ end
    end
end

# Appends what a cell of vt_row_cells shows: a character with its marks
# (nothing for the right half of a wide one).
[*, sb:ptr, pool:VtPool | cell:int] -> [* | sb:ptr]
word vt_append_char
    let sb pool:VtPool cell in
        cell 0xffffffff band let ch in
            ch 0 == if sb
            elif ch 128 < if sb ch strbuf_append_char
            elif ch 0x80000000 band if sb pool ch __vt_cluster strbuf_append
            else sb ch strbuf_append_utf8 end
        end
    end
end

# ---------------------------------------------------------------------------
#  The grid
# ---------------------------------------------------------------------------

# The row: its flags, then its cells.
[*, v:VT | r:int] -> [* | row:ptr]
inline word __vt_row swap VT.lines@ swap cells + @ end

# The cell's address.
[*, v:VT, r:int | c:int] -> [* | addr:ptr]
word __vt_at let v:VT r c in v.lines@ r cells + @ 8 + c cells + end end

# n cells set to one value.
[*, p:ptr:rdi, n:int:rcx | cell:int:rax] -> [*]
:asm __vt_cells! {
    test rcx, rcx
    jle .done
    movq xmm0, rax
    punpcklqdq xmm0, xmm0
    test rcx, 1
    jz .even
    mov [rdi], rax
    add rdi, 8
.even:
    shr rcx, 1
    jz .done
    test rcx, 1
    jz .four
    movdqu [rdi], xmm0
    add rdi, 16
.four:
    shr rcx, 1
    jz .done
.loop:
    movdqu [rdi], xmm0
    movdqu [rdi + 16], xmm0
    add rdi, 32
    dec rcx
    jnz .loop
.done:
}
;

# The printable ASCII bytes at from, n at most, as cells (attr is in a cell's
# high half): how many there were before another byte.
[*, to:ptr:rdi, from:ptr:rsi, n:int:rcx | attr:int:rdx] -> [* | n:int:rax]
:asm __vt_widen {
    xor eax, eax
    movq xmm3, rdx
    punpcklqdq xmm3, xmm3
    pxor xmm4, xmm4
    mov r8, 0x1f1f1f1f1f1f1f1f
    movq xmm5, r8
    punpcklqdq xmm5, xmm5
    mov r8, 0x7f7f7f7f7f7f7f7f
    movq xmm6, r8
    punpcklqdq xmm6, xmm6
.eight:
    lea r8, [rax + 8]
    cmp r8, rcx
    jg .one
    movq xmm0, [rsi + rax]
    movdqa xmm1, xmm0
    pcmpgtb xmm1, xmm5     ; (signed: 128 and up are below 32)
    movdqa xmm2, xmm6
    pcmpgtb xmm2, xmm0
    pand xmm1, xmm2
    pmovmskb r9d, xmm1
    cmp r9b, 0xff
    jne .one
    punpcklbw xmm0, xmm4
    movdqa xmm1, xmm0
    punpcklwd xmm0, xmm4
    punpckhwd xmm1, xmm4
    movdqa xmm2, xmm0
    punpckldq xmm0, xmm4
    punpckhdq xmm2, xmm4
    por xmm0, xmm3
    por xmm2, xmm3
    movdqu [rdi + rax * 8], xmm0
    movdqu [rdi + rax * 8 + 16], xmm2
    movdqa xmm2, xmm1
    punpckldq xmm1, xmm4
    punpckhdq xmm2, xmm4
    por xmm1, xmm3
    por xmm2, xmm3
    movdqu [rdi + rax * 8 + 32], xmm1
    movdqu [rdi + rax * 8 + 48], xmm2
    mov rax, r8
    jmp .eight
.one:
    cmp rax, rcx
    jge .done
    movzx r8d, byte [rsi + rax]
    lea r9d, [r8 - 32]
    cmp r9d, 94
    ja .done
    or r8, rdx
    mov [rdi + rax * 8], r8
    inc rax
    jmp .one
.done:
}
;

# A grid of blank cells.
[*, g:__VtGrid, rows:int | cols:int] -> [*]
word __vt_grid_new
    let g:__VtGrid rows cols in
        rows g.rows! cols g.cols!
        rows 8 * alloc g.lines!
        cols cells 8 + let size in
            rows size * alloc g.slab!
            rows for r in
                g.slab@ r size * + let row in
                    g.lines@ r cells + row !
                    row 8 + cols 32 __vt_cells!
                end
            end
        end
    end
end

[* | g:__VtGrid] -> [*]
word __vt_grid_free
    let g:__VtGrid in
        g.lines@ not if ret end
        g.lines@ g.rows@ 8 * free
        g.slab@ g.rows@ g.cols@ cells 8 + * free
        0 g.lines! 0 g.slab!
    end
end

# The place before column c becomes a border: a wide character across it is
# blanked.
[*, v:VT, row:ptr | c:int] -> [*]
word __vt_split_at
    let v:VT row c in
        c 0 <= c v.cols@ >= or if ret end
        row 8 + c cells + let p in
            p @ 0xffffffff band 0 == if
                p 8 - p 8 - @ 0xffffffff00000000 band 32 bor !
                p p @ 32 bor !
            end
        end
    end
end

# n cells of the row from c erased.
[*, v:VT, r:int, c:int | n:int] -> [*]
word __vt_fill
    let v:VT r c n in
        v r __vt_row let row in
            v row c __vt_split_at v row c n + __vt_split_at
            row 8 + c cells + n v.blank@ __vt_cells!
        end
    end
end

# Rows from to to-1 erased (not wrapping).
[*, v:VT, from:int | to:int] -> [*]
word __vt_clear_rows
    let v:VT from to in
        from to range r in
            v r __vt_row let row in
                row 0 !
                row 8 + v.cols@ v.blank@ __vt_cells!
            end
        end
    end
end

# Tab stops at every eighth column.
[* | v:VT] -> [*]
word __vt_tabs let v:VT in v.cols@ for i in v.tabs@ i + i 8 % 0 == i 0 > and u8! end end end

# An empty screen of that size, the cursor at the top left, with the pool's
# styles (which stays the caller's).
[*, rows:int, cols:int | pool:VtPool] -> [* | v:VT]
word vt_new_in
    let rows cols pool:VtPool in
        rows 1 max VT_MAX_ROWS min rows! cols 1 max VT_MAX_COLS min cols!
        VT.size alloc as VT let v:VT in
            rows v.rows! cols v.cols!
            v.main.addr rows cols __vt_grid_new v.main.lines@ v.lines!
            cols alloc v.tabs! v __vt_tabs
            64 strbuf_new v.str! 64 strbuf_new v.title! 64 strbuf_new v.name! 64 strbuf_new v.reply!
            256 strbuf_new v.scrolled! 64 strbuf_new v.pending!
            64 strbuf_new v.reqs! 64 strbuf_new v.clip! 4 da_new v.titles!
            32 v.blank! rows 1 - v.bot! -1 v.last!
            -1 v.fg! -1 v.bg! -1 v.cursor_color! -1 v.host_fg! -1 v.host_bg!
            pool v.pool!
            pool.vts@ v da_push pool.vts!
            v
        end
    end
end

# An empty screen of that size, the cursor at the top left.
[*, rows:int | cols:int] -> [* | v:VT]
word vt_new
    vt_pool_new vt_new_in as VT let v:VT in 1 v.own! v end
end

[* | own v:VT] -> [*]
word vt_free
    let v:VT in
        v.main.addr __vt_grid_free v.alt_grid.addr __vt_grid_free
        v.hist.addr __vt_hist_clear
        v.tabs@ v.cols@ free
        v.str@ strbuf_free v.title@ strbuf_free v.name@ strbuf_free v.reply@ strbuf_free
        v.scrolled@ strbuf_free v.pending@ strbuf_free v.reqs@ strbuf_free v.clip@ strbuf_free
        v.titles@ let t in t da_len 2 / for i in t i 2 * da_get t i 2 * 1 + da_get str_free end t da_free end
        v.palette@ if v.palette@ 2048 free end
        v.pool@ let pool:VtPool in
            v.own@ if
                pool vt_pool_free
            else
                pool.vts@ dup v da_find da_swap_remove 2drop
            end
        end
        v VT.size free
    end
end

# ---------------------------------------------------------------------------
#  Reading the screen
# ---------------------------------------------------------------------------

[* | v:VT] -> [* | rows:int]
word vt_rows VT.rows@ end

[* | v:VT] -> [* | cols:int]
word vt_cols VT.cols@ end

# The row's cells as they are kept, for vt_attr_style and vt_append_char: a
# character or a cluster's number in the low half, an attribute or a style's
# number in the high one.  Good until the screen changes.
[*, v:VT | row:int] -> [* | cells_:ptr]
word vt_row_cells __vt_row 8 + end

# The cell (see the header); a blank one outside the screen.
[*, v:VT, row:int | col:int] -> [* | cell:int]
word vt_cell
    let v:VT r c in
        r 0 < r v.rows@ >= or c 0 < or c v.cols@ >= or if 32 ret end
        v r c __vt_at @ let cell in
            cell 0x8000000080000000 band not if cell ret end
            cell 0xffffffff band let ch in
                ch 0x80000000 band if v.pool@ ch __vt_cluster utf8_decode drop ch! end
                v.pool@ cell 32 shr __vt_plain_attr 32 shl ch bor
            end
        end
    end
end

[* | cell:int] -> [* | cp:int]
word vt_cell_char 0xffffffff band end

[* | cell:int] -> [* | attr:int]
word vt_cell_attr 32 shr end

# Writes all of how the cell is drawn into the style (VtStyle.size bytes).
[*, v:VT, row:int, col:int | style:VtStyle] -> [*]
word vt_cell_style
    let v:VT r c style:VtStyle in
        v.pool@
        r 0 < r v.rows@ >= or c 0 < or c v.cols@ >= or if 0 else v r c __vt_at @ 32 shr end
        style vt_attr_style
    end
end

# The cell's character with its marks (a new string; "" for the right half of
# a wide one).
[*, v:VT, row:int | col:int] -> [* | own s:str]
word vt_cell_text
    let v:VT r c in
        8 strbuf_new v.pool@
        r 0 < r v.rows@ >= or c 0 < or c v.cols@ >= or if 32 else v r c __vt_at @ end
        vt_append_char strbuf_detach
    end
end

[* | v:VT] -> [*, row:int | col:int]
word vt_cursor dup VT.r@ swap VT.c@ end

[*, v:VT | bit:int] -> [* | bool]
word __vt_mode? swap VT.modes@ band 0 != end

[* | v:VT] -> [* | bool]
word vt_cursor_shown? __VT_M_HIDDEN __vt_mode? not end

# As CSI SP q gave it: 0 the terminal's own, 1 and 2 a block (blinking,
# steady), 3 and 4 an underline, 5 and 6 a bar.
[* | v:VT] -> [* | shape:int]
word vt_cursor_shape VT.shape@ end

# On the alternate screen (a full-screen program's).
[* | v:VT] -> [* | bool]
word vt_alt? VT.alt@ end

# The cursor keys are to be sent as ESC O A (not ESC [ A).
[* | v:VT] -> [* | bool]
word vt_app_cursor? __VT_M_APPCUR __vt_mode? end

[* | v:VT] -> [* | bool]
word vt_app_keypad? __VT_M_KEYPAD __vt_mode? end

[* | v:VT] -> [* | bool]
word vt_bracketed_paste? __VT_M_PASTE __vt_mode? end

# The program wants to know when the terminal gets the keys (vt_focus).
[* | v:VT] -> [* | bool]
word vt_focus_events? __VT_M_FOCUS __vt_mode? end

# The default colours are to be the other way round.
[* | v:VT] -> [* | bool]
word vt_reversed? __VT_M_REVERSE __vt_mode? end

# The program is in the middle of a picture (synchronized output): better
# not drawn now.  A program may forget to end it: wait a second at most.
[* | v:VT] -> [* | bool]
word vt_held? __VT_M_SYNC __vt_mode? end

# The mouse events the program wants: 0 none, 9 presses, 1000 releases too,
# 1002 and drags, 1003 and every move.
[* | v:VT] -> [* | mode:int]
word vt_mouse VT.mouse@ end

# A count the screen's changes move on.
[* | v:VT] -> [* | n:int]
word vt_changes VT.changes@ end

# How often the program rang the bell.
[* | v:VT] -> [* | n:int]
word vt_bells VT.bells@ end

# The title the program set (a part of the screen's own string): UTF-8
# without control characters.
[* | v:VT] -> [* | s:str in v]
word vt_title VT.title@ strbuf_str end

# The name it set with ESC k, as screen and tmux take it for a window's.
[* | v:VT] -> [* | s:str in v]
word vt_name VT.name@ strbuf_str end

# What the program wants in the clipboard (OSC 52), still in base64 (a part of
# the screen's own string), and how often it said so.
[* | v:VT] -> [*, s:str | n:int]
word vt_clipboard let v:VT in v.clip@ strbuf_str v.clips@ end end

# The default colours the program set (OSC 10, 11, 12), 0xRRGGBB or -1.
[* | v:VT] -> [*, fg:int, bg:int | cursor:int]
word vt_colors let v:VT in v.fg@ v.bg@ v.cursor_color@ end end

# The default colours of the terminal around it (0xRRGGBB, or -1), for a
# program that asks.
[*, v:VT, fg:int | bg:int] -> [*]
word vt_host_colors let v:VT fg bg in fg v.host_fg! bg v.host_bg! end end

# What the program made of the palette's colour i (OSC 4): 0xRRGGBB, or -1.
[*, v:VT | i:int] -> [* | rgb:int]
word vt_palette let v:VT i in v.palette@ if v.palette@ i 255 band cells + @ else -1 end end end

# The row's line goes on in the next row (it was too long for it).
[*, v:VT | row:int] -> [* | bool]
word vt_row_wrapped?
    let v:VT r in
        r 0 < r v.rows@ >= or if 0 ret end
        v r __vt_row @ __VT_WRAPPED band
    end
end

# VT_ROW_PROMPT and VT_ROW_OUTPUT, where a shell said so (OSC 133).
[*, v:VT | row:int] -> [* | flags:int]
word vt_row_flags __vt_row @ VT_ROW_PROMPT VT_ROW_OUTPUT bor band end

# A space (or a wide character's right half) with no background, nor
# reverse or underline: nothing shows there.
[* | cell:int] -> [* | bool]
word __vt_blank?
    let cell in
        cell 32 == if 1 ret end
        cell 0xffffffff band is? [32 | 0] not if 0 ret end
        cell 63 shr if 0 ret end
        cell 32 shr VT_UNDERLINE VT_REVERSE bor VT_STRIKE bor VT_OVERLINE bor 0x3fe00 bor band 0 ==
    end
end

# The first n cells without those at their end that are a space and no
# attribute.
[*, cells_:ptr:rdi | n:int:rcx] -> [* | n:int:rcx]
:asm __vt_no_spaces {
    mov eax, 32
    movq xmm3, rax
    punpcklqdq xmm3, xmm3
.four:
    cmp rcx, 4
    jl .one
    movdqu xmm0, [rdi + rcx * 8 - 32]
    movdqu xmm1, [rdi + rcx * 8 - 16]
    pcmpeqd xmm0, xmm3
    pcmpeqd xmm1, xmm3
    pand xmm0, xmm1
    pmovmskb edx, xmm0
    cmp edx, 0xffff
    jne .one
    sub rcx, 4
    jmp .four
.one:
    test rcx, rcx
    jle .done
    cmp [rdi + rcx * 8 - 8], rax
    jne .done
    dec rcx
    jmp .one
.done:
}
;

# The row's cells up to its last that shows something.
[*, row:ptr | cols:int] -> [* | n:int]
word __vt_shown
    let row n in
        begin
            row 8 + n __vt_no_spaces n!
            n 0 > and-if row n cells + @ __vt_blank? end not if n ret end
            -1 n+!
        again
    end
end

[*, v:VT | r:int] -> [* | n:int]
word __vt_trimmed let v:VT r in v r __vt_row v.cols@ __vt_shown end end

# The characters of n cells as UTF-8 (4 bytes each at most; nothing for the right
# half of a wide one), up to a cluster: the cells it took, and the end.
[*, to:ptr:rdi, cells_:ptr:rsi | n:int:rcx] -> [*, k:int:rax | end:ptr:rdi]
:asm __vt_utf8 {
    xor eax, eax
    mov edx, 0xffffff80
    movd xmm5, edx
    pshufd xmm5, xmm5, 0
    pxor xmm6, xmm6
.next:
    lea r8, [rax + 8]
    cmp r8, rcx
    jg .one
    movdqu xmm0, [rsi + rax * 8]
    movdqu xmm1, [rsi + rax * 8 + 16]
    shufps xmm0, xmm1, 0x88     ; (the low halves)
    movdqu xmm1, [rsi + rax * 8 + 32]
    movdqu xmm2, [rsi + rax * 8 + 48]
    shufps xmm1, xmm2, 0x88
    movdqa xmm2, xmm0
    por xmm2, xmm1
    pand xmm2, xmm5
    pcmpeqd xmm2, xmm6
    packssdw xmm0, xmm1
    packuswb xmm0, xmm0
    movdqa xmm1, xmm0
    pcmpeqb xmm1, xmm6
    pandn xmm1, xmm2            ; (all ASCII, and no 0)
    pmovmskb edx, xmm1
    cmp edx, 0xffff
    jne .one
    movq [rdi], xmm0
    add rdi, 8
    mov rax, r8
    jmp .next
.one:
    cmp rax, rcx
    jge .done
    mov edx, [rsi + rax * 8]
    cmp edx, 128
    jae .more
    mov [rdi], dl
    cmp edx, 1
    sbb rdi, -1                 ; (a 0 takes no byte)
    inc rax
    test al, 7
    jnz .one
    jmp .next
.more:
    test edx, edx
    js .done
    mov r9d, edx
    and r9d, 63
    or r9d, 128                 ; the last byte
    cmp edx, 0x800
    jae .three
    shr edx, 6
    or edx, 0xc0
    mov [rdi], dl
    mov [rdi + 1], r9b
    add rdi, 2
    inc rax
    jmp .one
.three:
    mov r10d, edx
    shr r10d, 6
    and r10d, 63
    or r10d, 128
    cmp edx, 0x10000
    jae .long
    shr edx, 12
    or edx, 0xe0
    mov [rdi], dl
    mov [rdi + 1], r10b
    mov [rdi + 2], r9b
    add rdi, 3
    inc rax
    jmp .one
.long:
    mov r11d, edx
    shr r11d, 12
    and r11d, 63
    or r11d, 128
    shr edx, 18
    or edx, 0xf0
    mov [rdi], dl
    mov [rdi + 1], r11b
    mov [rdi + 2], r10b
    mov [rdi + 3], r9b
    add rdi, 4
    inc rax
    jmp .one
.done:
}
;

# The row's first n cells' characters added.
[*, sb:ptr, pool:VtPool, row:ptr | n:int] -> [* | sb:ptr]
word __vt_cells_append
    let sb pool:VtPool row n in
        8 row+!
        while n 0 > do
            sb n 4 * strbuf_reserve sb!
            sb strbuf_data sb strbuf_len + let to in
                to row n __vt_utf8 to - sb 8 + swap +! let k in
                    k n < if sb pool row k cells + @ vt_append_char sb! 1 k+! end
                    k cells row+! k n-!
                end
            end
        end
        sb
    end
end

# How many cells of a wrapped row are its line's.
[*, v:VT | r:int] -> [* | n:int]
word __vt_line_cells let v:VT r in v r __vt_row v.cols@ __vt_joined end end

# The row's characters added (its spaces at the end left out for trim).
[*, sb:ptr, v:VT, r:int | trim:bool] -> [* | sb:ptr]
word __vt_row_append
    let sb v:VT r trim in
        sb v.pool@ v r __vt_row trim if v r __vt_trimmed else v r __vt_line_cells end __vt_cells_append
    end
end

# The last row with something in it, or the cursor's when it is below
# (on the alternate screen the last).
[* | v:VT] -> [* | r:int]
word __vt_last_row
    let v:VT in
        v.alt@ if v.rows@ 1 - ret end
        v.rows@ 1 - let r in
            while r v.r@ > and-if v r __vt_trimmed 0 == v r __vt_row @ __VT_WRAPPED band 0 == and end do -1 r+! end
            r
        end
    end
end

# The screen as text (a new string): vt_pending, then its rows to the
# last with something in it (on the alternate screen all of them), a row
# that wraps joined with the next, the others' spaces at the end left out
# (not those before the cursor); and the cursor's offset in it.
[* | v:VT] -> [*, own s:str | cursor:int]
word vt_text
    let v:VT in
        v.rows@ v.cols@ 1 + * 16 + strbuf_new v.pending@ strbuf_str strbuf_append
        v __vt_last_row 0
        let sb last at in
            last 1 + for r in
                sb strbuf_len let start in
                    v r __vt_row @ __VT_WRAPPED band r last < and v.split@ not and let joined in
                        joined if v r __vt_line_cells
                        elif v r __vt_trimmed r v.r@ == if v.c@ max end let n in
                            r v.r@ == if
                                sb v.pool@ v r __vt_row v.c@ n min __vt_cells_append sb!
                                sb strbuf_len at!
                                sb start strbuf_truncate sb!
                            end
                            sb v.pool@ v r __vt_row n __vt_cells_append sb!
                        end
                        joined not r last < and if sb 10 strbuf_append_char sb! end
                    end
                end
            end
            sb strbuf_detach at
        end
    end
end

# The row's text, its spaces at the end left out (a new string).
[*, v:VT | row:int] -> [* | own s:str]
word vt_row_text
    let v:VT r in
        v.cols@ 8 + strbuf_new
        r 0 < r v.rows@ >= or if strbuf_detach ret end
        v r 1 __vt_row_append strbuf_detach
    end
end

# 1: vt_text and the lines that go off the top keep a long line's rows
# apart, each a line, as the screen shows them (for a window that does
# not wrap lines); 0 (at first) joins them.
[*, v:VT | bool] -> [*]
word vt_split_rows VT.split! end

# The lines that went off the top since the last time, each ended by a
# newline (a new string; "" for none).
[* | v:VT] -> [* | own s:str]
word vt_take_scrolled
    VT.scrolled@ dup strbuf_str str_copy rot strbuf_reset drop
end

# The start of a line that went off the top while it goes on in the first
# row (a part of the screen's own string; "" for none).
[* | v:VT] -> [* | s:str in v]
word vt_pending VT.pending@ strbuf_str end

# What the program asked of the program its terminal is in, by OSC 51
# (ESC ] 51 ; TEXT BEL, as vim's terminal takes them): each TEXT ended by
# a newline (a new string; "" for none).
[* | v:VT] -> [* | own s:str]
word vt_take_requests
    VT.reqs@ dup strbuf_str str_copy rot strbuf_reset drop
end

# What the program asked the terminal to answer (reports), to write back
# to it: a new string, "" for none.
[* | v:VT] -> [* | own s:str]
word vt_take_reply
    VT.reply@ dup strbuf_str str_copy rot strbuf_reset drop
end

# ---------------------------------------------------------------------------
#  Scrolling
# ---------------------------------------------------------------------------

# The row's cells up to its last that is not one erased in the default colour.
[*, row:ptr | cols:int] -> [* | n:int]
word __vt_used
    swap 8 + swap __vt_no_spaces
end

# The cells of a row that goes on in the next one: all, or all but the last
# when a wide character had no room there (and nothing was written there since).
[*, row:ptr | cols:int] -> [* | n:int]
word __vt_joined
    let row n in
        row @ __VT_PAD band if row n cells + @ 0xffffffff band 32 == n 1 > and if n 1 - else n end else n end
    end
end

# The main screen's row goes off its top: into the history, or the lines kept.
[*, v:VT | row:ptr] -> [*]
word __vt_scroll_off
    let v:VT row in
        row @ let flags in
            v.hist.limit@ if
                v.hist.addr row 8 +
                flags __VT_WRAPPED band if row v.cols@ __vt_joined else row v.cols@ __vt_used end
                flags __vt_hist_push
                ret
            end
            flags __VT_WRAPPED band v.split@ not and let joined in
                row v.cols@ joined if __vt_joined else __vt_shown end let n in
                    joined v.pending@ strbuf_len or if
                        v.pending@ v.pool@ row n __vt_cells_append let sb in
                            joined not if
                                v.scrolled@ sb strbuf_str strbuf_append 10 strbuf_append_char v.scrolled!
                                sb strbuf_reset sb!
                            end
                            sb v.pending!
                        end
                    else
                        v.scrolled@ v.pool@ row n __vt_cells_append 10 strbuf_append_char v.scrolled!
                    end
                end
            end
        end
    end
end

# Rows top..bot moved up n (the top ones dropped), n erased rows at the
# bottom.
[*, v:VT, top:int, bot:int | n:int] -> [*]
word __vt_up
    let v:VT t b n in
        n b t - 1 + min n!
        n 0 <= if ret end
        v.lines@ t cells + let p in
            n 1 == if
                p @ let row in
                    p p 8 + b t - 8 * memmove
                    p b t - cells + row !
                end
            else
                n 8 * halloc let keep in
                    keep p n 8 * memcpy 2drop
                    p p n cells + b t - 1 + n - 8 * memmove
                    p b t - 1 + n - cells + keep n 8 * memcpy 2drop
                    keep hfree
                end
            end
        end
        v b n - 1 + b 1 + __vt_clear_rows
    end
end

# The region scrolled up n: its rows are kept when it starts at the main
# screen's top.
[*, v:VT | n:int] -> [*]
word __vt_scroll
    let v:VT n in
        v.top@ 0 == v.alt@ not and if
            n v.bot@ 1 + min for i in v v i __vt_row __vt_scroll_off end
        end
        v v.top@ v.bot@ n __vt_up
    end
end

# Rows top..bot moved down n (the bottom ones dropped), n erased rows at
# the top.
[*, v:VT, top:int, bot:int | n:int] -> [*]
word __vt_down
    let v:VT t b n in
        n b t - 1 + min n!
        n 0 <= if ret end
        v.lines@ t cells + let p in
            n 8 * halloc let keep in
                keep p b t - 1 + n - cells + n 8 * memcpy 2drop
                p n cells + p b t - 1 + n - 8 * memmove
                p keep n 8 * memcpy 2drop
                keep hfree
            end
        end
        v t t n + __vt_clear_rows
    end
end

# The cursor down a row, the region scrolled at its bottom.
[* | v:VT] -> [*]
word __vt_lf
    let v:VT in
        0 v.pend!
        v.r@ v.bot@ == if v 1 __vt_scroll
        elif v.r@ v.rows@ 1 - < if 1 v.r+! end
    end
end

# The cursor up a row, the region scrolled down at its top.
[* | v:VT] -> [*]
word __vt_ri
    let v:VT in
        0 v.pend!
        v.r@ v.top@ == if v v.top@ v.bot@ 1 __vt_down
        elif v.r@ 0 > if -1 v.r+! end
    end
end

# ---------------------------------------------------------------------------
#  Characters
# ---------------------------------------------------------------------------

# The line drawing set's character for an ASCII one.
[* | cp:int] -> [* | cp:int]
word __vt_line_char
    match
        ['j'] => 0x2518
        ['k'] => 0x2510
        ['l'] => 0x250c
        ['m'] => 0x2514
        ['n'] => 0x253c
        ['o'] => 0x23ba
        ['p'] => 0x23bb
        ['q'] => 0x2500
        ['r'] => 0x23bc
        ['s'] => 0x23bd
        ['t'] => 0x251c
        ['u'] => 0x2524
        ['v'] => 0x2534
        ['w'] => 0x252c
        ['x'] => 0x2502
        ['y'] => 0x2264
        ['z'] => 0x2265
        ['{'] => 0x3c0
        ['|'] => 0x2260
        ['}'] => 0xa3
        ['a'] => 0x2592
        ['b'] => 0x2409
        ['c'] => 0x240c
        ['d'] => 0x240d
        ['e'] => 0x240a
        ['h'] => 0x2424
        ['i'] => 0x240b
        ['`'] => 0x25c6
        ['~'] => 0xb7
        ['f'] => 0xb0
        ['g'] => 0xb1
        ['+'] => 0x2192
        [','] => 0x2190
        ['-'] => 0x2191
        ['.'] => 0x2193
        ['0'] => 0x2588
        [_ c] => c
    end
end

# The columns a character takes (uc_width, which has to search).
[*, pool:VtPool | cp:int] -> [* | n:int]
word __vt_width
    let pool:VtPool cp in
        cp 0x10000 >= if cp uc_width ret end
        pool cp 8 shr VtPool.widths@[] let page in
            page 0 == if
                256 halloc page!
                256 for i in page i + cp 0xff00 band i bor uc_width u8! end
                pool cp 8 shr page VtPool.widths![]
            end
            page cp 255 band + u8@
        end
    end
end

# Whether characters are inserted, or are of the line drawing set.
[* | v:VT] -> [*]
word __vt_slow
    let v:VT in v __VT_M_INSERT __vt_mode? v.sets@ v.gl@ shr 1 band or v.slow! end
end

# The line goes on in the next row.
[* | v:VT] -> [*]
word __vt_wrap
    let v:VT in
        v v.r@ __vt_row let row in row row @ __VT_WRAPPED bor ! end
        0 v.c! v __vt_lf
    end
end

# A character joins the one before it: one of no width always, another one
# when that ends in a joiner (0: it does not).
[*, v:VT | cp:int] -> [* | done:bool]
word __vt_combine
    let v:VT cp in
        v.c@ v.pend@ if 1 + end let col in
            col 0 == if cp uc_width 0 == ret end
            v v.r@ __vt_row 8 + col 1 - cells + let p in
                p @ 0xffffffff band 0 == col 1 > and if -8 p+! end
                p @ 0xffffffff band let ch in
                    ch 0 == if 1 ret end
                    __VtCluster.size halloc as __VtCluster let k:__VtCluster in
                        defer k hfree end
                        k __VtCluster.size memzero
                        ch 0x80000000 band if
                            v.pool@ ch __vt_cluster let s n in k.text.addr s n memcpy 2drop n k.len! end
                        else
                            k.text.addr ch utf8_encode k.len!
                        end
                        cp uc_width if
                            k.len@ 3 >= and-if k.text.addr k.len@ + 3 - let z in z u16@ 0x80e2 == z 2 + u8@ 0x8d == and end end not if 0 ret end
                        end
                        k.len@ 4 + VT_MAX_CLUSTER > if 1 ret end
                        k.text.addr k.len@ + cp utf8_encode k.len+!
                        v.pool@ v.pool@ VtPool.clusters.addr k __vt_intern let id in
                            id if p p @ 0xffffffff00000000 band id 0x80000000 bor bor ! end
                        end
                        1
                    end
                end
            end
        end
    end
end

# A character at the cursor, which goes on (wrapping first when the last
# column was written).
[*, v:VT | cp:int] -> [*]
word __vt_put
    let v:VT cp in
        v.slow@ if cp 128 < v.sets@ v.gl@ shr 1 band and if cp __vt_line_char cp! end end
        v.pool@ cp __vt_width let w in
            w 0 == if
                cp 0x80 >= cp 0xa0 < and if ret end
                cp 0x200d == v.joiner!
                v cp __vt_combine drop ret
            end
            v.joiner@ if 0 v.joiner! v cp __vt_combine if ret end end
            w v.cols@ > if ret end
            v.modes@ __VT_M_NOWRAP band 0 == let wrap in
                wrap if
                    v.pend@ if v __vt_wrap
                    elif v.c@ w + v.cols@ > if
                        v v.r@ __vt_row let row in
                            v row v.c@ __vt_split_at
                            row 8 + v.c@ cells + v.blank@ ! row row @ __VT_PAD bor !
                        end
                        v __vt_wrap
                    end
                elif v.c@ w + v.cols@ > if v.cols@ w - v.c! end
                v v.r@ __vt_row let row in
                    v row v.c@ __vt_split_at
                    v.modes@ __VT_M_INSERT band if
                        v row v.cols@ w - __vt_split_at
                        row 8 + v.c@ cells + let p in
                            p w cells + p v.cols@ v.c@ - w - 0 max 8 * memmove
                        end
                    else
                        v row v.c@ w + __vt_split_at
                    end
                    row 8 + v.c@ cells + let p in
                        v.attr@ 32 shl let a in
                            p cp a bor !
                            w 2 == if p 8 + a ! end
                        end
                    end
                end
                cp v.last!
                v.c@ w + let col in
                    col v.cols@ >= if v.cols@ 1 - v.c! wrap v.pend! else col v.c! end
                end
            end
        end
    end
end

# The characters from a on that are in this row: ASCII ones in short runs, those of
# two and three bytes, of one or two columns.  Where they end; a when the first is
# another.
[*, v:VT, a:ptr | end_:ptr] -> [* | a:ptr]
word __vt_put_run
    let v:VT a end_ in
        v.pend@ v.joiner@ or if a ret end
        v v.r@ __vt_row v.c@ v.cols@ v.attr@ 32 shl v.pool@ -1 let row c cols attr pool:VtPool last in
            row 8 + c cells + let p in
                while c cols < a 3 + end_ <= and do
                    a u8@ 1 let cp k in
                        cp 128 < if
                            # (longer runs are __vt_widen's)
                            cp 32 - 95 u< not if break end
                            a 8 + end_ <= and-if a @ 0x8080808080808080 band 0 == end if break end
                        elif cp 0xe0 band 0xc0 == if
                            a 1 + u8@ let b1 in
                                b1 0xc0 band 0x80 != cp 0xc2 < or if break end
                                cp 31 band 6 shl b1 63 band bor cp! 2 k!
                            end
                        elif cp 0xf0 band 0xe0 == if
                            a 1 + u8@ a 2 + u8@ let b1 b2 in
                                b1 0xc0 band 0x80 != b2 0xc0 band 0x80 != or if break end
                                cp 15 band 12 shl b1 63 band 6 shl bor b2 63 band bor cp! 3 k!
                            end
                            cp 0x800 < cp 0xd800 - 0x800 u< or if break end
                        else break end
                        k 1 == if 1
                        else pool cp 8 shr VtPool.widths@[] let page in page if page cp 255 band + u8@ else pool cp __vt_width end end end
                        let w in
                            # (not a mark)
                            w 0 == c w + cols > or if break end
                            last 0 < if v row c __vt_split_at end
                            p cp attr bor !
                            w 2 == if p 8 + attr ! end
                            w cells p+! w c+! k a+! cp last!
                        end
                    end
                end
                last 0 >= if
                    last v.last!
                    c cols < if
                        c v.c!
                        # (the right half of one whose left half was written over)
                        p @ 0xffffffff band 0 == if p p @ 32 bor ! end
                    else
                        cols 1 - v.c!
                        v.modes@ __VT_M_NOWRAP band 0 == v.pend!
                    end
                end
            end
        end
        a
    end
end

# A whole control sequence of numbers alone (after ESC [ a marker at most, no
# colons and no intermediate bytes): its end; 0 when it is another, or cut
# (__vt_byte's then, from its start).
[*, v:VT, a:ptr | end_:ptr] -> [* | a:ptr|0]
word __vt_csi_whole
    let v:VT a end_ in
        a 2 + end_ < and-if a 1 + u8@ '[' == end not if 0 ret end
        2 a+!
        a u8@ 0x3c - 4 u< if a u8@ 1 a+! else 0 end
        0 -1 let priv np x in
            while a end_ < do
                a u8@ let b in
                    b '0' - 10 u< if
                        np 0 == if 1 np! end
                        x 0 max 10 * b '0' - + 100000 min x!
                    elif b ';' == if
                        np 0 == if 1 np! end
                        np 32 >= if 0 ret end
                        v np 1 - x VT.params![]
                        -1 x! 1 np+!
                    elif b 0x40 - 0x3f u< if
                        np if v np 1 - x VT.params![] end
                        np v.np! priv v.priv! 0 v.inter! 0 v.subs!
                        b 'm' == priv 0 == and if v __vt_sgr else v b __vt_csi end
                        a 1 + ret
                    else 0 ret end
                end
                1 a+!
            end
        end
        0
    end
end

# The program's output at a, up to what is not whole, or not so simple, or the end.
[*, v:VT, a:ptr | end_:ptr] -> [* | a:ptr]
word __vt_text
    let v:VT a end_ in
        while a end_ < do
            a u8@ let b in
                b 32 < if
                    b 27 == if
                        v a end_ __vt_csi_whole dup 0 == if drop a ret end a!
                    else v b __vt_control 1 a+! end
                elif b 127 < if
                    v.slow@ if
                        v b __vt_put 1 a+!
                    else
                        v.pend@ if v __vt_wrap end
                        v v.r@ __vt_row let row in
                            v row v.c@ __vt_split_at
                            row 8 + v.c@ cells + a v.cols@ v.c@ - end_ a - min v.attr@ 32 shl __vt_widen let k in
                                k a+!
                                v.c@ k + let c in
                                    c v.cols@ < if
                                        c v.c!
                                        # (the right half of one whose left half was written over)
                                        row 8 + c cells + let p in p @ 0xffffffff band 0 == if p p @ 32 bor ! end end
                                    else
                                        v.cols@ 1 - v.c!
                                        v.modes@ __VT_M_NOWRAP band 0 == v.pend!
                                    end
                                end
                                a 1 - u8@ v.last!
                            end
                        end
                    end
                elif b 127 == if 1 a+!
                else
                    v.slow@ not if
                        v a end_ __vt_put_run let to in to a != if to a! continue end end
                    end
                    # (UTF-8, whole or not; what is cut goes on in __vt_byte)
                    b 0xe0 band 0xc0 == if 2 elif b 0xf0 band 0xe0 == if 3 elif b 0xf8 band 0xf0 == if 4 else 1 end let n in
                        a n + end_ > if a ret end
                        a n utf8_decode let cp k in
                            # (a wrong one goes byte by byte too, for the same result)
                            k n < if a ret end
                            v cp __vt_put k a+!
                        end
                    end
                end
            end
        end
        a
    end
end

# ---------------------------------------------------------------------------
#  Control sequences
# ---------------------------------------------------------------------------

# The CSI's parameter i, or the default when it is missing or 0.
[*, v:VT, i:int | default:int] -> [* | n:int]
word __vt_param
    let v:VT i d in
        i v.np@ >= if d ret end
        v i VT.params@[] dup 0 <= if drop d end
    end
end

# The CSI's parameter i, 0 when missing.
[*, v:VT | i:int] -> [* | n:int]
word __vt_param0 0 __vt_param end

# The cursor to the place, kept on the screen.
[*, v:VT, r:int | c:int] -> [*]
word __vt_goto
    let v:VT r c in
        r 0 max v.rows@ 1 - min v.r!
        c 0 max v.cols@ 1 - min v.c!
        0 v.pend!
    end
end

# The same, from the region's top in origin mode, and then kept in it.
[*, v:VT, r:int | c:int] -> [*]
word __vt_goto_origin
    let v:VT r c in
        v __VT_M_ORIGIN __vt_mode? if v r v.top@ + v.bot@ min c __vt_goto else v r c __vt_goto end
    end
end

# The main screen is about to be erased: its rows go into the history.
[* | v:VT] -> [*]
word __vt_keep_screen
    let v:VT in
        v.hist.limit@ 0 == v.alt@ or if ret end
        v.rows@ while dup 0 > and-if v over 1 - __vt_row v.cols@ __vt_used 0 == end do 1 - end
        for i in v v i __vt_row __vt_scroll_off end
    end
end

# CSI J: 0 from the cursor to the end, 1 from the start to the cursor, 2
# everything, 3 the history.
[*, v:VT | how:int] -> [*]
word __vt_erase
    let v:VT h in
        h match
            [0] =>
                v.r@ v.c@ bor 0 == if v __vt_keep_screen end
                v v.r@ v.c@ v.cols@ v.c@ - __vt_fill
                v v.r@ __vt_row let row in row row @ __VT_WRAPPED __VT_PAD bor bnot band ! end
                v v.r@ 1 + v.rows@ __vt_clear_rows
            [1] =>
                v 0 v.r@ __vt_clear_rows
                v v.r@ 0 v.c@ 1 + __vt_fill
            [2] => v __vt_keep_screen v 0 v.rows@ __vt_clear_rows
            [3] => v.hist.addr __vt_hist_clear
            [_] =>
        end
    end
end

# CSI K: 0 from the cursor to the end of the row, 1 from its start, 2 all.
[*, v:VT | how:int] -> [*]
word __vt_erase_line
    let v:VT h in
        h match
            [0] => v v.r@ v.c@ v.cols@ v.c@ - __vt_fill
            [1] => v v.r@ 0 v.c@ 1 + __vt_fill ret
            [2] => v v.r@ 0 v.cols@ __vt_fill
            [_] => ret
        end
        v v.r@ __vt_row let row in row row @ __VT_WRAPPED __VT_PAD bor bnot band ! end
    end
end

# CSI @: n blanks at the cursor, the rest of the row moved right.
[*, v:VT | n:int] -> [*]
word __vt_ich
    let v:VT n in
        n v.cols@ v.c@ - min n!
        v v.r@ __vt_row let row in
            v row v.c@ __vt_split_at v row v.cols@ n - __vt_split_at
            row 8 + v.c@ cells + let p in
                p n cells + p v.cols@ v.c@ - n - 8 * memmove
                p n v.blank@ __vt_cells!
            end
        end
        0 v.pend!
    end
end

# CSI P: n cells at the cursor deleted, the rest of the row moved left.
[*, v:VT | n:int] -> [*]
word __vt_dch
    let v:VT n in
        n v.cols@ v.c@ - min n!
        v v.r@ __vt_row let row in
            v row v.c@ __vt_split_at v row v.c@ n + __vt_split_at
            row 8 + v.c@ cells + let p in
                p p n cells + v.cols@ v.c@ - n - 8 * memmove
                p v.cols@ v.c@ - n - cells + n v.blank@ __vt_cells!
            end
            row row @ __VT_WRAPPED __VT_PAD bor bnot band !
        end
        0 v.pend!
    end
end

# The pen was changed: the attribute that says so, and the erased cell.
[* | v:VT] -> [*]
word __vt_pen
    let v:VT in
        v.pool@ v.pen.addr vt_style_attr v.attr!
        v.pen.bg@ let bg in
            bg 0 == if 32
            elif bg 256 <= if bg 41 shl 32 bor
            else
                VtStyle.size halloc as VtStyle let s:VtStyle in
                    s VtStyle.size memzero bg s.bg!
                    v.pool@ s vt_style_attr 32 shl 32 bor
                    s hfree
                end
            end
            v.blank!
        end
    end
end

# The pen as an attribute says (its link stays).
[*, v:VT | attr:int] -> [*]
word __vt_pen_from
    let v:VT a in
        v.pen.link@ let link in v.pool@ a v.pen.addr vt_attr_style link v.pen.link! end
        v __vt_pen
    end
end

# How many parameters follow the i-th after colons.
[*, v:VT | i:int] -> [* | n:int]
word __vt_subs
    let v:VT i in
        0 while v.subs@ over i + 1 + shr 1 band over i + 1 + v.np@ < and do 1 + end
    end
end

# The parameter, -1 when it is missing or no byte.
[*, v:VT | i:int] -> [* | n:int]
word __vt_byte_param
    let v:VT i in
        i v.np@ >= if -1 ret end
        v i VT.params@[] dup 255 > if drop -1 end
    end
end

# 38's, 48's or 58's colour from the parameters after i (5;N, 2;R;G;B, or
# with colons, there also 2:SPACE:R:G:B): a style's, or -1, and the
# parameters it took.
[*, v:VT | i:int] -> [*, color:int | used:int]
word __vt_sgr_color
    let v:VT i in
        v i __vt_subs v i 1 + __vt_param0 let subs kind in
            kind 5 == if
                v i 2 + __vt_byte_param dup 0 >= if 1 + end
                subs if subs else 2 end ret
            end
            kind 2 == if
                i 2 + subs 5 >= if 1 + end let at in
                    v at __vt_byte_param v at 1 + __vt_byte_param v at 2 + __vt_byte_param let r g b in
                        r g bor b bor 0 < if -1 else r 16 shl g 8 shl bor b bor VT_RGB bor end
                        subs if subs else 4 end ret
                    end
                end
            end
            -1 subs if subs else 1 end
        end
    end
end

# The pen's flags off taken out, those on put in.
[*, v:VT, off:int | on:int] -> [*]
word __vt_flag_on let v:VT off on in v.pen.attr@ off bnot band on bor v.pen.attr! end end

const __VT_UL 0x38200000                # VT_UNDERLINE and its kinds

# CSI m: the attribute.
[* | v:VT] -> [*]
word __vt_sgr
    let v:VT in
        v.np@ 0 == if 1 v.np! v 0 0 VT.params![] end
        0 let i in
            while i v.np@ < do
                v i __vt_param0 v.subs@ if v i __vt_subs else 0 end let p subs in
                    p match
                        [0] => v.pen.link@ v.pen.addr VtStyle.size memzero v.pen.link!
                        [1] => v 0 VT_BOLD __vt_flag_on
                        [2] => v 0 VT_DIM __vt_flag_on
                        [3] => v 0 VT_ITALIC __vt_flag_on
                        [4] =>
                            v __VT_UL
                            subs if
                                v i 1 + __vt_param0 match
                                    [0] => 0
                                    [2] => VT_UNDERLINE VT_UNDERLINE_DOUBLE bor
                                    [3] => VT_UNDERLINE VT_UNDERLINE_CURLY bor
                                    [4] => VT_UNDERLINE VT_UNDERLINE_DOTTED bor
                                    [5] => VT_UNDERLINE VT_UNDERLINE_DASHED bor
                                    [_] => VT_UNDERLINE
                                end
                            else VT_UNDERLINE end
                            __vt_flag_on
                        [5 | 6] => v 0 VT_BLINK __vt_flag_on
                        [7] => v 0 VT_REVERSE __vt_flag_on
                        [8] => v 0 VT_HIDDEN __vt_flag_on
                        [9] => v 0 VT_STRIKE __vt_flag_on
                        [21] => v __VT_UL VT_UNDERLINE VT_UNDERLINE_DOUBLE bor __vt_flag_on
                        [22] => v VT_BOLD VT_DIM bor 0 __vt_flag_on
                        [23] => v VT_ITALIC 0 __vt_flag_on
                        [24] => v __VT_UL 0 __vt_flag_on
                        [25] => v VT_BLINK 0 __vt_flag_on
                        [27] => v VT_REVERSE 0 __vt_flag_on
                        [28] => v VT_HIDDEN 0 __vt_flag_on
                        [29] => v VT_STRIKE 0 __vt_flag_on
                        [30..37] => p 29 - v.pen.fg!
                        [39] => 0 v.pen.fg!
                        [40..47] => p 39 - v.pen.bg!
                        [49] => 0 v.pen.bg!
                        [53] => v 0 VT_OVERLINE __vt_flag_on
                        [55] => v VT_OVERLINE 0 __vt_flag_on
                        [59] => 0 v.pen.line!
                        [90..97] => p 81 - v.pen.fg!
                        [100..107] => p 91 - v.pen.bg!
                        [38 | 48 | 58] =>
                            v i __vt_sgr_color let color used in
                                used subs!
                                color 0 >= if
                                    p 38 == if color v.pen.fg! elif p 48 == if color v.pen.bg! else color v.pen.line! end
                                end
                            end
                        [_] =>
                    end
                    subs 1 + i+!
                end
            end
        end
        v __vt_pen
    end
end

# ESC 7.
[* | v:VT] -> [*]
word __vt_save
    let v:VT in
        v v.alt@ VT.saved[] let s:__VtSaved in
            v.r@ s.r! v.c@ s.c! v.pend@ s.pend! v.attr@ s.attr!
            v __VT_M_ORIGIN __vt_mode? s.origin! v.gl@ s.gl! v.sets@ s.sets!
        end
    end
end

# ESC 8.
[* | v:VT] -> [*]
word __vt_restore
    let v:VT in
        v v.alt@ VT.saved[] let s:__VtSaved in
            v s.r@ s.c@ __vt_goto s.pend@ v.c@ v.cols@ 1 - == and v.pend!
            v s.attr@ __vt_pen_from
            v.modes@ __VT_M_ORIGIN bnot band s.origin@ if __VT_M_ORIGIN bor end v.modes!
            s.gl@ v.gl! s.sets@ v.sets! v __vt_slow
        end
    end
end

# To the alternate screen (erased).
[* | v:VT] -> [*]
word __vt_alt_on
    let v:VT in
        v.alt@ if ret end
        v.alt_grid.addr v.rows@ v.cols@ __vt_grid_new
        v.alt_grid.lines@ v.lines!
        1 v.alt!
        v 0 v.rows@ __vt_clear_rows
    end
end

# Back to the main screen.
[* | v:VT] -> [*]
word __vt_alt_off
    let v:VT in
        v.alt@ not if ret end
        v.alt_grid.addr __vt_grid_free
        v.main.lines@ v.lines!
        0 v.alt!
    end
end

[*, v:VT, bit:int | on:bool] -> [*]
word __vt_mode_bit
    let v:VT b on in v.modes@ b bnot band on if b bor end v.modes! end
end

# The bit of a private mode that is only a bit, 0 for another.
[* | p:int] -> [* | bit:int]
word __vt_mode_of
    match
        [1] => __VT_M_APPCUR
        [5] => __VT_M_REVERSE
        [12] => __VT_M_BLINK
        [66] => __VT_M_KEYPAD
        [1004] => __VT_M_FOCUS
        [2004] => __VT_M_PASTE
        [2026] => __VT_M_SYNC
        [_] => 0
    end
end

# CSI ? h (on) and l.
[*, v:VT, p:int | on:bool] -> [*]
word __vt_private_mode
    let v:VT p on in
        p __vt_mode_of dup if v swap on __vt_mode_bit ret end drop
        p match
            [3] => v 0 v.rows@ __vt_clear_rows 0 v.top! v.rows@ 1 - v.bot! v 0 0 __vt_goto_origin
            [6] => v __VT_M_ORIGIN on __vt_mode_bit v 0 0 __vt_goto_origin
            [7] => v __VT_M_NOWRAP on not __vt_mode_bit on not if 0 v.pend! end
            [25] => v __VT_M_HIDDEN on not __vt_mode_bit
            [9 | 1000 | 1002 | 1003] => on if p else 0 end v.mouse!
            [1005 | 1006 | 1015] => on if p v.mouse_form! elif v.mouse_form@ p == if 0 v.mouse_form! end
            [47 | 1047] => on if v __vt_alt_on else v __vt_alt_off end
            [1048] => on if v __vt_save else v __vt_restore end
            [1049] => on if v __vt_save v __vt_alt_on else v __vt_alt_off v __vt_restore end
            [_] =>
        end
    end
end

# CSI h (on) and l: the modes the parameters name.
[*, v:VT | on:bool] -> [*]
word __vt_modes
    let v:VT on in
        v.np@ for i in
            v i __vt_param0 let p in
                v.priv@ '?' == if v p on __vt_private_mode
                elif v.priv@ 0 == if
                    p 4 == if v __VT_M_INSERT on __vt_mode_bit v __vt_slow end
                    p 20 == if v __VT_M_NEWLINE on __vt_mode_bit end
                end
            end
        end
    end
end

# CSI ! p.
[* | v:VT] -> [*]
word __vt_soft_reset
    let v:VT in
        v.modes@ __VT_M_REVERSE __VT_M_FOCUS bor __VT_M_PASTE bor band v.modes!
        v.pen.addr VtStyle.size memzero v __vt_pen
        0 v.sets! 0 v.gl! v __vt_slow
        0 v.top! v.rows@ 1 - v.bot! 0 v.shape! 0 v.pend!
        v v.alt@ VT.saved[] __VtSaved.size memzero
    end
end

# ESC c: the screen as new.
[* | v:VT] -> [*]
word __vt_reset
    let v:VT in
        v __vt_alt_off
        v __vt_soft_reset
        0 v.modes! 0 v.mouse! 0 v.mouse_form! -1 v.last!
        v.saved.addr __VtSaved.size 2 * memzero
        v __vt_tabs
        -1 v.fg! -1 v.bg! -1 v.cursor_color!
        v.palette@ if v.palette@ 2048 free 0 v.palette! end
        v __vt_keep_screen
        v 0 v.rows@ __vt_clear_rows
        v 0 0 __vt_goto
    end
end

# ---------------------------------------------------------------------------
#  Answers
# ---------------------------------------------------------------------------

# An answer to the program, left out when too many wait to be taken.
[*, v:VT | s:str] -> [*]
word __vt_say
    let v:VT s n in
        v.reply@ strbuf_len n + VT_MAX_REPLY <= if v.reply@ s n strbuf_append v.reply! end
    end
end

# The same, from a strbuf that is freed.
[*, v:VT | sb:ptr] -> [*]
word __vt_say_strbuf let v:VT sb in v sb strbuf_str __vt_say sb strbuf_free end end

# CSI c, > c and = c: what terminal this is.
[* | v:VT] -> [*]
word __vt_report
    let v:VT in
        v 0 __vt_param0 if ret end
        v.priv@ match
            [0] => v "\e[?62;22c" __vt_say
            ['>'] => v "\e[>41;354;0c" __vt_say
            ['='] => v "\eP!|00000000\e\\" __vt_say
            [_] =>
        end
    end
end

# CSI n: 5 (the status), 6 (where the cursor is; ? 6 the same with ?).
[* | v:VT] -> [*]
word __vt_dsr
    let v:VT in
        v 0 __vt_param0 let p in
            p 5 == v.priv@ 0 == and if v "\e[0n" __vt_say end
            p 6 == if
                32 strbuf_new "\e[" strbuf_append v.priv@ if '?' strbuf_append_char end
                v.r@ v __VT_M_ORIGIN __vt_mode? if v.top@ - end 1 + strbuf_append_int ';' strbuf_append_char
                v.c@ 1 + strbuf_append_int 'R' strbuf_append_char
                v swap __vt_say_strbuf
            end
        end
    end
end

# For CSI $ p: 1 set, 2 reset, 0 not known.
[*, v:VT | p:int] -> [* | n:int]
word __vt_mode_state
    let v:VT p in
        v.priv@ 0 == if
            p 4 == if v __VT_M_INSERT __vt_mode? if 1 else 2 end ret end
            p 20 == if v __VT_M_NEWLINE __vt_mode? if 1 else 2 end ret end
            0 ret
        end
        p __vt_mode_of dup if v swap __vt_mode? if 1 else 2 end ret end drop
        p match
            [6] => v __VT_M_ORIGIN __vt_mode?
            [7] => v __VT_M_NOWRAP __vt_mode? not
            [25] => v __VT_M_HIDDEN __vt_mode? not
            [9 | 1000 | 1002 | 1003] => v.mouse@ p ==
            [1005 | 1006 | 1015] => v.mouse_form@ p ==
            [47 | 1047 | 1049] => v.alt@
            [_] => 0 ret
        end
        if 1 else 2 end
    end
end

[* | v:VT] -> [*]
word __vt_mode_report
    let v:VT in
        v 0 __vt_param0 let p in
            32 strbuf_new "\e[" strbuf_append v.priv@ if '?' strbuf_append_char end
            p strbuf_append_int ';' strbuf_append_char v p __vt_mode_state strbuf_append_int "$y" strbuf_append
            v swap __vt_say_strbuf
        end
    end
end

# `;` and SGR's parameters for a style's colour: base is 30, 40 or 50.
[*, sb:ptr, color:int | base:int] -> [* | sb:ptr]
word __vt_append_color
    let sb c base in
        c 0 == if sb ret end
        sb ';' strbuf_append_char
        c VT_RGB band if
            base 8 + strbuf_append_int ":2::" strbuf_append
            c 16 shr 255 band strbuf_append_int ':' strbuf_append_char
            c 8 shr 255 band strbuf_append_int ':' strbuf_append_char
            c 255 band strbuf_append_int ret
        end
        -1 c+!
        c 8 < base 50 != and if base c + strbuf_append_int ret end
        c 16 < base 50 != and if base 60 + c 8 - + strbuf_append_int ret end
        base 8 + strbuf_append_int ":5:" strbuf_append c strbuf_append_int
    end
end

# Appends the CSI m that gives an xterm this style, whatever it had before.
[*, sb:ptr | style:VtStyle] -> [* | sb:ptr]
word vt_append_sgr
    let sb s:VtStyle in
        s.attr@ let a in
            sb "\e[0" strbuf_append
            a VT_BOLD band if ";1" strbuf_append end
            a VT_DIM band if ";2" strbuf_append end
            a VT_ITALIC band if ";3" strbuf_append end
            a VT_UNDERLINE band if
                a VT_UNDERLINE_MASK band 27 shr dup if ";4:" rot let kind in strbuf_append kind strbuf_append_int end
                else drop ";4" strbuf_append end
            end
            a VT_BLINK band if ";5" strbuf_append end
            a VT_REVERSE band if ";7" strbuf_append end
            a VT_HIDDEN band if ";8" strbuf_append end
            a VT_STRIKE band if ";9" strbuf_append end
            a VT_OVERLINE band if ";53" strbuf_append end
            s.fg@ 30 __vt_append_color s.bg@ 40 __vt_append_color s.line@ 50 __vt_append_color
            'm' strbuf_append_char
        end
    end
end

# CSI KIND ; ROWS ; COLS t
[*, v:VT, kind:int, rows:int | cols:int] -> [*]
word __vt_size_report
    let v:VT kind rows cols in
        32 strbuf_new "\e[" strbuf_append kind strbuf_append_int ';' strbuf_append_char
        rows strbuf_append_int ';' strbuf_append_char cols strbuf_append_int 't' strbuf_append_char
        v swap __vt_say_strbuf
    end
end

# CSI t: the size (18; 14 and 16 in dots, a cell of 8x16), the titles' stack
# (22, 23).  Nothing that moves a window, and no answer with a title.
[* | v:VT] -> [*]
word __vt_window
    let v:VT in
        v 0 __vt_param0 match
            [14] => v 4 v.rows@ 16 * v.cols@ 8 * __vt_size_report
            [16] => v 6 16 8 __vt_size_report
            [18] => v 8 v.rows@ v.cols@ __vt_size_report
            [19] => v 9 v.rows@ v.cols@ __vt_size_report
            [22] =>
                v 1 __vt_param0 1 == v.titles@ da_len 20 >= or not if
                    v.title@ strbuf_str str_copy let s n in v.titles@ s da_push n da_push v.titles! end
                end
            [23] =>
                v 1 __vt_param0 1 == v.titles@ da_len 0 == or not if
                    v.titles@ da_pop swap da_pop swap v.titles! swap let s n in
                        v.title@ strbuf_reset s n strbuf_append v.title!
                        s n str_free
                    end
                end
            [_] =>
        end
    end
end

# ---------------------------------------------------------------------------
#  Sequences by their last byte
# ---------------------------------------------------------------------------

# The CSI's moves of the cursor (1 when f was one).
[*, v:VT | f:int] -> [* | done:bool]
word __vt_csi_move
    let v:VT f in
        v 0 1 __vt_param let n in
            f match
                ['A' | 'F'] =>
                    v v.r@ n - v.r@ v.top@ >= if v.top@ else 0 end max
                    f 'A' == if v.c@ else 0 end __vt_goto
                ['B' | 'e' | 'E'] =>
                    v v.r@ n + v.r@ v.bot@ <= if v.bot@ else v.rows@ 1 - end min
                    f 'E' == if 0 else v.c@ end __vt_goto
                ['C' | 'a'] => v v.r@ v.c@ n + __vt_goto
                ['D'] => v v.r@ v.c@ n - __vt_goto
                ['G' | '`'] => v v.r@ n 1 - __vt_goto
                ['H' | 'f'] => v n 1 - v 1 1 __vt_param 1 - __vt_goto_origin
                ['d'] => v n 1 - v.c@ __vt_goto_origin
                ['I'] => n v.cols@ min for v __vt_tab end
                ['Z'] =>
                    n v.cols@ min for
                        v.c@ 1 - let c in
                            while c 0 > and-if v.tabs@ c + u8@ not end do -1 c+! end
                            v v.r@ c __vt_goto
                        end
                    end
                [_] => 0 ret
            end
            1
        end
    end
end

# CSI L and M: n rows at the cursor put in or taken out, inside the region.
[*, v:VT, n:int | delete:bool] -> [*]
word __vt_rows_in
    let v:VT n del in
        v.r@ v.top@ < v.r@ v.bot@ > or if ret end
        v v.r@ v.bot@ n del if __vt_up else __vt_down end
        v v.r@ 0 __vt_goto
    end
end

# A CSI with no marker and no intermediate byte.
[*, v:VT | f:int] -> [*]
word __vt_csi_plain
    let v:VT f in
        v f __vt_csi_move if ret end
        v 0 1 __vt_param let n in
            f match
                ['m'] => v __vt_sgr
                ['h'] => v 1 __vt_modes
                ['l'] => v 0 __vt_modes
                ['J'] => v v 0 __vt_param0 __vt_erase
                ['K'] => v v 0 __vt_param0 __vt_erase_line
                ['X'] => v v.r@ v.c@ n v.cols@ v.c@ - min __vt_fill
                ['@'] => v n __vt_ich
                ['P'] => v n __vt_dch
                ['L'] => v n 0 __vt_rows_in
                ['M'] => v n 1 __vt_rows_in
                ['S'] => v n __vt_scroll
                # (with five parameters it is mouse tracking of old)
                ['T' | '^'] => v.np@ 1 <= if v v.top@ v.bot@ n __vt_down end
                ['b'] => v.last@ 0 >= if n v.rows@ v.cols@ * min for v v.last@ __vt_put end end
                ['g'] =>
                    v 0 __vt_param0 let how in
                        how 0 == if v.tabs@ v.c@ + 0 u8! end
                        how 3 == if v.tabs@ v.cols@ memzero end
                    end
                ['r'] =>
                    v 1 v.rows@ __vt_param v.rows@ min 1 - let bot in
                        n 1 - bot < if n 1 - v.top! bot v.bot! v 0 0 __vt_goto_origin end
                    end
                ['s'] => v __vt_save
                ['u'] => v __vt_restore
                ['n'] => v __vt_dsr
                ['c'] => v __vt_report
                ['t'] => v __vt_window
                [_] =>
            end
        end
    end
end

# A CSI sequence ended by the byte f.
[*, v:VT | f:int] -> [*]
word __vt_csi
    let v:VT f in
        v.priv@ 8 shl v.inter@ bor let kind in
            kind 0 == if v f __vt_csi_plain ret end
            kind 0x3f00 == if
                f match
                    ['h'] => v 1 __vt_modes
                    ['l'] => v 0 __vt_modes
                    ['J'] => v v 0 __vt_param0 __vt_erase
                    ['K'] => v v 0 __vt_param0 __vt_erase_line
                    ['n'] => v __vt_dsr
                    [_] =>
                end
                ret
            end
            kind is? [0x3e00 | 0x3d00] if
                f 'c' == if v __vt_report end
                f 'q' == kind 0x3e00 == and if v 0 __vt_param0 0 == if v "\eP>|l2 vt(1)\e\\" __vt_say end end
                ret
            end
            kind ' ' == f 'q' == and if
                v 0 __vt_param0 dup 6 <= if v.shape! else drop end ret
            end
            kind '!' == f 'p' == and if v __vt_soft_reset ret end
            kind is? ['$' | 0x3f24] f 'p' == and if v __vt_mode_report end
        end
    end
end

# ---------------------------------------------------------------------------
#  Strings: OSC, DCS, ESC k
# ---------------------------------------------------------------------------

# The strbuf made the text: whole UTF-8 characters without control ones,
# VT_MAX_TITLE bytes at most.
[*, sb:ptr | s:str] -> [* | sb:ptr]
word __vt_clean
    let sb s n in
        sb strbuf_reset sb!
        while n 0 > do
            s n utf8_decode let cp k in
                cp 32 >= cp 127 < cp 0xa0 >= or and cp 0x2028 != and cp 0x2029 != and if
                    sb strbuf_len k + 3 max VT_MAX_TITLE > if sb ret end
                    sb cp strbuf_append_utf8 sb!
                end
                k s+! n k - n!
            end
        end
        sb
    end
end

# n hexadecimal digits (1 to 4) as 0-255, -1 when one is none.
[*, s:ptr | n:int] -> [* | int]
word __vt_hex
    let s n in
        n 1 < n 4 > or if -1 ret end
        0 n for i in
            s i + u8@ hex_digit_value let d in
                d 0 < if drop -1 ret end
                16 * d +
            end
        end
        let x in
            n match
                [1] => x 17 *
                [2] => x
                [3] => x 4 shr
                [_] => x 8 shr
            end
        end
    end
end

# `rgb:RR/GG/BB` (one to four digits each) or `#RRGGBB` (or #RGB, ...) as
# 0xRRGGBB, -1 for anything else.
[* | s:str] -> [* | rgb:int]
word vt_parse_color
    let s n in
        s n "rgb:" starts_with? if
            0 s 4 + n 4 - let rgb p k in
                3 for i in
                    p k '/' str_cut drop let part pn rest rn in
                        part pn __vt_hex let x in
                            x 0 < if -1 ret end
                            rgb 8 shl x bor rgb!
                        end
                        rest p! rn k!
                    end
                end
                k if -1 else rgb end
            end
            ret
        end
        n 4 >= and-if s u8@ '#' == n 1 - 3 % 0 == and end if
            n 1 - 3 / let k in
                s 1 + k __vt_hex s 1 + k + k __vt_hex s 1 + k 2 * + k __vt_hex let r g b in
                    r g bor b bor 0 < if -1 else r 16 shl g 8 shl bor b bor end
                end
            end
            ret
        end
        -1
    end
end

# The answer to a question for a colour: `OSC WHAT ; rgb:... ST`.
[*, v:VT, rgb:int | what:str] -> [*]
word __vt_say_color
    let v:VT rgb what what_len in
        rgb 0 < if ret end
        48 strbuf_new "\e]" strbuf_append what what_len strbuf_append ";rgb:" strbuf_append
        3 for i in
            i if '/' strbuf_append_char end
            rgb 16 i 8 * - shr 255 band let x in
                2 for x 4 shr hex_char strbuf_append_char x 15 band hex_char strbuf_append_char end
            end
        end
        "\e\\" strbuf_append v swap __vt_say_strbuf
    end
end

# OSC 4: INDEX ; COLOUR, and again.
[*, v:VT | s:str] -> [*]
word __vt_osc_palette
    let v:VT s n in
        while n do
            s n ';' str_cut drop let a an rest rn in
                rest rn ';' str_cut drop let b bn more mn in
                    a an parse_int let i ok in
                        ok i 0 >= and i 256 < and if
                            b bn "?" streq if
                                v v i vt_palette a 2 - an 2 + "4;" starts_with? not if i int>str "4;" 2swap str_cat else a 2 - an 2 + str_copy end
                                2dup let t tn in __vt_say_color t tn str_free end
                            else
                                b bn vt_parse_color let rgb in
                                    rgb 0 >= if
                                        v.palette@ not if 2048 alloc v.palette! v.palette@ 256 -1 __vt_cells! end
                                        v.palette@ i cells + rgb !
                                    end
                                end
                            end
                        end
                    end
                    more s! mn n!
                end
            end
        end
    end
end

# OSC 104: some of the colours, or all.
[*, v:VT | s:str] -> [*]
word __vt_osc_reset_palette
    let v:VT s n in
        v.palette@ not if ret end
        n 0 == if v.palette@ 256 -1 __vt_cells! ret end
        while n do
            s n ';' str_cut drop let a an rest rn in
                a an parse_int let i ok in ok i 0 >= and i 256 < and if v.palette@ i cells + -1 ! end end
                rest s! rn n!
            end
        end
    end
end

# OSC 10, 11, 12: the default colours and the cursor's, set or asked for;
# further ones are the next's.
[*, v:VT, which:int | s:str] -> [*]
word __vt_osc_colors
    let v:VT which s n in
        while n which 12 <= and do
            s n ';' str_cut drop let a an rest rn in
                a an "?" streq if
                    v which 10 == if v.fg@ dup 0 < if drop v.host_fg@ end
                    elif which 11 == if v.bg@ dup 0 < if drop v.host_bg@ end
                    elif v.cursor_color@ dup 0 < if drop v.host_fg@ end
                    which 10 == if "10" elif which 11 == if "11" else "12" end __vt_say_color
                else
                    a an vt_parse_color let rgb in
                        rgb 0 >= if
                            which 10 == if rgb v.fg! elif which 11 == if rgb v.bg! else rgb v.cursor_color! end
                        end
                    end
                end
                rest s! rn n!
            end
            1 which+!
        end
    end
end

[* | s:str] -> [* | h:int]
word __vt_text_hash
    let s n in 0xcbf29ce484222325 n for i in s i + u8@ bxor 0x100000001b3 * end end
end
wrapping

# OSC 8: PARAMETERS ; ADDRESS, the link of the characters that follow (none
# for an empty address, or one that is no printable ASCII).
[*, v:VT | s:str] -> [*]
word __vt_osc_link
    let v:VT s n in
        0 v.pen.link!
        s n ';' str_cut let params pn uri un found in
            found not un 0 == or un VT_MAX_LINK > or if v __vt_pen ret end
            un for i in uri i + u8@ 33 - 94 u< not if v __vt_pen ret end end
            # (of the parameters only the id counts)
            "" let id idn in
                while pn do
                    params pn ':' str_cut drop let a an rest rn in
                        a an "id=" starts_with? if a 3 + id! an 3 - idn! end
                        rest params! rn pn!
                    end
                end
                __VtLink.size halloc as __VtLink let l:__VtLink in
                    id idn ";" str_cat let head hn in head hn uri un str_cat head hn str_free end l.len! l.text!
                    # (its number is found by a hash; one of another text with
                    # the same hash takes the next)
                    l.text@ l.len@ __vt_text_hash l.hash!
                    begin
                        v.pool@ VtPool.links.addr l __vt_table_find let i in
                            i if
                                v.pool@ VtPool.links.addr i __vt_item as __VtLink let o:__VtLink in
                                    o.text@ o.len@ l.text@ l.len@ streq if l.text@ l.len@ str_free i v.pen.link! break end
                                end
                                1 l.hash+!
                            else
                                v.pool@ v.pool@ VtPool.links.addr l __vt_intern v.pen.link!
                                v.pen.link@ not if l.text@ l.len@ str_free end
                                break
                            end
                        end
                    again
                    l hfree
                end
            end
        end
        v __vt_pen
    end
end

# OSC 52: WHICH ; BASE64.  Asking for it (`?`) is not answered.
[*, v:VT | s:str] -> [*]
word __vt_osc_clip
    let v:VT s n in
        s n ';' str_cut let which wn data dn found in
            found not data dn "?" streq or if ret end
            dn for i in
                data i + u8@ let b in
                    b is_alnum? b '+' == or b '/' == or b '=' == or not if ret end
                end
            end
            v.clip@ strbuf_reset data dn strbuf_append v.clip!
            1 v.clips+!
        end
    end
end

[*, v:VT | s:str] -> [*]
word __vt_osc
    let v:VT s n in
        s n ';' str_cut drop let a an rest rn in
            a an parse_int not if drop ret end
            match
                [0 | 2] => v.title@ rest rn __vt_clean v.title!
                [4] => v rest rn __vt_osc_palette
                [8] => v rest rn __vt_osc_link
                [10..12] => v a an parse_int drop rest rn __vt_osc_colors
                [51] =>
                    v.reqs@ strbuf_len rn + VT_MAX_REQUESTS < rn 512 <= and if
                        v.reqs@ rest rn strbuf_append 10 strbuf_append_char v.reqs!
                    end
                [52] => v rest rn __vt_osc_clip
                [104] => v rest rn __vt_osc_reset_palette
                [110] => -1 v.fg!
                [111] => -1 v.bg!
                [112] => -1 v.cursor_color!
                [133] =>
                    rn if
                        v v.r@ __vt_row let row in
                            rest u8@ 'A' == if row row @ VT_ROW_PROMPT bor ! end
                            rest u8@ 'C' == if row row @ VT_ROW_OUTPUT bor ! end
                        end
                    end
                [_] =>
            end
        end
    end
end

# DECRQSS: DCS $ q WHAT, the setting of a control sequence.
[*, v:VT | what:str] -> [*]
word __vt_dcs_status
    let v:VT s n in
        64 strbuf_new "\eP1$r" strbuf_append
        s n "m" streq if
            32 strbuf_new v.pen.addr vt_append_sgr let sgr in
                sgr strbuf_str let t tn in t 2 + tn 2 - strbuf_append end sgr strbuf_free
            end
        elif s n "r" streq if v.top@ 1 + strbuf_append_int ';' strbuf_append_char v.bot@ 1 + strbuf_append_int 'r' strbuf_append_char
        elif s n " q" streq if v.shape@ strbuf_append_int " q" strbuf_append
        else strbuf_free v "\eP0$r\e\\" __vt_say ret end
        "\e\\" strbuf_append v swap __vt_say_strbuf
    end
end

# XTGETTCAP: DCS + q NAME ; ..., in hexadecimal: how many colours (Co,
# colors), and that they may be of 24 bits (RGB).
[*, v:VT | names:str] -> [*]
word __vt_dcs_cap
    let v:VT s n in
        while n do
            s n ';' str_cut drop let a an rest rn in
                a an "436F" streq_ci if v "\eP1+r436F=323536\e\\" __vt_say
                elif a an "636F6C6F7273" streq_ci if v "\eP1+r636F6C6F7273=323536\e\\" __vt_say
                elif a an "524742" streq_ci if v "\eP1+r524742=382F382F38\e\\" __vt_say
                else v "\eP0+r\e\\" __vt_say end
                rest s! rn n!
            end
        end
    end
end

# A string ended.
[* | v:VT] -> [*]
word __vt_string_end
    let v:VT in
        v.str@ strbuf_str let s n in
            v.str_kind@ match
                [']'] => v s n __vt_osc
                ['k'] => v.name@ s n __vt_clean v.name!
                ['P'] =>
                    v.priv@ 0 == if
                        v.inter@ '$' == if v s n __vt_dcs_status end
                        v.inter@ '+' == if v s n __vt_dcs_cap end
                    end
                [_] =>
            end
        end
        v.str@ strbuf_reset v.str!
        # (a long one's memory is given back)
        v.str@ strbuf_cap 65536 > if v.str@ strbuf_free 64 strbuf_new v.str! end
        0 v.str_kind!
    end
end

# A byte of a string; one that is too long is left out whole.
[*, v:VT | b:int] -> [*]
word __vt_string_byte
    let v:VT b in
        v.str_kind@ 0 == if ret end
        v.str@ strbuf_len let n in
            n VT_MAX_OSC >= if
                n VT_MAX_CLIPBOARD < v.str_kind@ ']' == and and-if v.str@ strbuf_data 3 "52;" streq end not if
                    0 v.str_kind! v.str@ strbuf_reset v.str! ret
                end
            end
        end
        v.str@ b strbuf_append_char v.str!
    end
end

# ---------------------------------------------------------------------------
#  The parser
# ---------------------------------------------------------------------------

# Its states.  In a sequence control characters act as they do outside, ESC
# starts another one and CAN and SUB end it.
const __VT_GROUND 0
const __VT_ESC 1                # after an ESC
const __VT_CSI 2
const __VT_STRING 3             # in an OSC or the like
const __VT_ESC_MORE 4           # after an ESC and an intermediate byte
const __VT_SKIP 5               # in a CSI that is wrong, to its last byte
const __VT_DCS 6                # in the parameters of a DCS
const __VT_DCS_ESC 7            # after an ESC in a DCS

[*, v:VT | kind:int] -> [*]
word __vt_string_start
    let v:VT kind in __VT_STRING v.st! kind v.str_kind! v.str@ strbuf_reset v.str! end
end

# The byte after an ESC.
[*, v:VT | b:int] -> [*]
word __vt_esc
    let v:VT b in
        __VT_GROUND v.st!
        b is? [0x20..0x2f] if __VT_ESC_MORE v.st! b v.inter! ret end
        b match
            ['[' | 'P'] =>
                b '[' == if __VT_CSI else __VT_DCS end v.st!
                0 v.np! 0 v.priv! 0 v.inter! 0 v.subs!
            [']'] => 0 v.inter! v ']' __vt_string_start
            ['k'] => 0 v.inter! v 'k' __vt_string_start
            ['X' | '^' | '_'] => 1 v.inter! v 0 __vt_string_start
            ['7'] => v __vt_save
            ['8'] => v __vt_restore
            ['D'] => v __vt_lf
            ['E'] => 0 v.c! v __vt_lf
            ['H'] => v.tabs@ v.c@ + 1 u8!
            ['M'] => v __vt_ri
            ['c'] => v __vt_reset
            ['='] => v __VT_M_KEYPAD 1 __vt_mode_bit
            ['>'] => v __VT_M_KEYPAD 0 __vt_mode_bit
            ['n'] => 2 v.gl! v __vt_slow
            ['o'] => 3 v.gl! v __vt_slow
            [_] =>
        end
    end
end

# The byte after an ESC and an intermediate one: a character set, or ESC # 8,
# the screen full of E.
[*, v:VT | b:int] -> [*]
word __vt_esc_more
    let v:VT b in
        b is? [0x20..0x2f] if 0 v.inter! ret end
        __VT_GROUND v.st!
        v.inter@ '(' - let g in
            g 4 u< if
                v.sets@ 1 g shl bnot band b '0' == if 1 g shl bor end v.sets!
                v __vt_slow ret
            end
        end
        v.inter@ '#' == b '8' == and if
            0 v.top! v.rows@ 1 - v.bot!
            v.rows@ for r in v r __vt_row let row in row 0 ! row 8 + v.cols@ 'E' __vt_cells! end end
            v 0 0 __vt_goto
        end
    end
end

# A byte of a CSI sequence, or of a DCS up to its text.
[*, v:VT | b:int] -> [*]
word __vt_csi_byte
    let v:VT b in
        b is? ['0'..'9'] if
            v.inter@ if __VT_SKIP v.st! ret end
            v.np@ 0 == if 1 v.np! v 0 -1 VT.params![] end
            v v.np@ 1 - VT.params[] let p in p @ 0 max 10 * b '0' - + 100000 min p swap ! end
            ret
        end
        b is? [';' | ':'] if
            v.inter@ if __VT_SKIP v.st! ret end
            v.np@ 0 == if 1 v.np! v 0 -1 VT.params![] end
            v.np@ 32 >= if __VT_SKIP v.st! ret end
            v v.np@ -1 VT.params![]
            b ':' == if v.subs@ 1 v.np@ shl bor v.subs! end
            1 v.np+!
            ret
        end
        b is? [0x3c..0x3f] if
            v.np@ v.inter@ or v.priv@ or if __VT_SKIP v.st! else b v.priv! end ret
        end
        b is? [0x20..0x2f] if v.inter@ 8 shl b bor 0xffff band v.inter! ret end
        b is? [0x40..0x7e] if
            v.st@ __VT_DCS == if
                # (the byte that ends the parameters is part of what it is)
                v b 'q' == v.inter@ and if 'P' else 0 end __vt_string_start ret
            end
            __VT_GROUND v.st! v b __vt_csi
        end
    end
end

# To the next tab stop, or the last column.
[* | v:VT] -> [*]
word __vt_tab
    let v:VT in
        v.c@ v.cols@ 1 - >= if ret end
        v.c@ 1 + let c in
            while c v.cols@ 1 - < and-if v.tabs@ c + u8@ not end do 1 c+! end
            c v.c!
        end
    end
end

# A control character (below 32, no ESC).
[*, v:VT | b:int] -> [*]
word __vt_control
    let v:VT b in
        b match
            [7] => 1 v.bells+!
            [8] => v.c@ 0 > if -1 v.c+! end 0 v.pend!
            [9] => v __vt_tab
            [10 | 11 | 12] => v __vt_lf v __VT_M_NEWLINE __vt_mode? if 0 v.c! end
            [13] => 0 v.c! 0 v.pend!
            [14] => 1 v.gl! v __vt_slow
            [15] => 0 v.gl! v __vt_slow
            [_] =>
        end
    end
end

# A byte in an OSC, DCS or another string.
[*, v:VT | b:int] -> [*]
word __vt_in_string
    let v:VT b in
        b is? [24 | 26] if 0 v.str_kind! v __vt_string_end __VT_GROUND v.st! ret end
        b 27 == if
            v.str_kind@ 'P' == v.priv@ or v.inter@ or if __VT_DCS_ESC v.st! ret end
            v __vt_string_end __VT_ESC v.st! ret
        end
        b 7 == v.inter@ 0 == and if v __vt_string_end __VT_GROUND v.st! ret end
        b 32 >= if v b __vt_string_byte end
    end
end

# A byte of the program's output.
[*, v:VT | b:int] -> [*]
word __vt_byte
    let v:VT b in
        v.st@ let st in
            st __VT_GROUND == if
                # (UTF-8 that came in parts, or is wrong)
                v.u8left@ if
                    b 0xc0 band 0x80 == if
                        v.u8cp@ 6 shl b 0x3f band bor v.u8cp!
                        -1 v.u8left+!
                        v.u8left@ 0 == if
                            v v.u8cp@ let cp in cp v.u8low@ < cp 0x10ffff > or cp 0xd800 - 0x800 u< or if 0xfffd else cp end end __vt_put
                        end
                        ret
                    end
                    0 v.u8left! v 0xfffd __vt_put
                end
                b 27 == if __VT_ESC v.st! ret end
                b 32 < if v b __vt_control ret end
                b 127 == if ret end
                b 128 < if v b __vt_put ret end
                b 0xe0 band 0xc0 == if b 0x1f band v.u8cp! 1 v.u8left! 0x80 v.u8low! ret end
                b 0xf0 band 0xe0 == if b 0x0f band v.u8cp! 2 v.u8left! 0x800 v.u8low! ret end
                b 0xf8 band 0xf0 == if b 0x07 band v.u8cp! 3 v.u8left! 0x10000 v.u8low! ret end
                v 0xfffd __vt_put ret
            end
            st __VT_STRING == if v b __vt_in_string ret end
            st __VT_DCS_ESC == if
                b '\\' == if v __vt_string_end __VT_GROUND v.st! else __VT_STRING v.st! end ret
            end
            b 27 == if __VT_ESC v.st! ret end
            b is? [24 | 26] if __VT_GROUND v.st! ret end
            b 32 < if v b __vt_control ret end
            b 127 == if ret end
            st match
                [__VT_ESC] => v b __vt_esc
                [__VT_CSI | __VT_DCS] => v b __vt_csi_byte
                [__VT_ESC_MORE] => v b __vt_esc_more
                [__VT_SKIP] => b 0x40 >= if __VT_GROUND v.st! end
                [_] =>
            end
        end
    end
end

# The program's output, drawn.
[*, v:VT, addr:ptr | len:int] -> [*]
word vt_feed
    let v:VT a n in
        a n + let end_ in
            while a end_ < do
                v.st@ v.u8left@ or 0 == if v a end_ __vt_text a! end
                a end_ < if v a u8@ __vt_byte 1 a+! end
            end
        end
        1 v.changes+!
    end
end

# ---------------------------------------------------------------------------
#  Another size: lines wrapped again
# ---------------------------------------------------------------------------

# Rows go in, those of one line one after the other, and rows of another
# width come out: into a history, or into memory (row after row, as a
# grid's slab has them).
struct __VtFlow
    field cols i64
    field hist __VtHist*        # 0: into rows
    field rows ptr
    field room i64              # how many rows fit there
    field n i64                 # the rows that came out
    field row ptr               # the one being filled: its flags and cells
    field k i64
    field at_r i64 3            # places in the lines, the row they came out in
    field at_c i64 3            # (-1: not yet) and the column; cols: after the last cell
end

[*, cols:int | hist:__VtHist] -> [* | f:__VtFlow]
word __vt_flow_new
    __VtFlow.size halloc as __VtFlow let cols hist:__VtHist f:__VtFlow in
        f __VtFlow.size memzero
        cols f.cols! hist f.hist!
        cols cells 8 + alloc f.row!
        f.row@ 8 + cols 32 __vt_cells!
        hist not if 64 f.room! f.room@ cols cells 8 + * alloc f.rows! end
        3 for i in f i -1 __VtFlow.at_r![] end
        f
    end
end

[* | f:__VtFlow] -> [*]
word __vt_flow_free
    let f:__VtFlow in
        f.cols@ cells 8 + let size in
            f.row@ size free
            f.rows@ if f.rows@ f.room@ size * free end
        end
        f hfree
    end
end

# The row is full, or its line ends.
[*, f:__VtFlow | flags:int] -> [*]
word __vt_flow_out
    let f:__VtFlow flags in
        f.row@ @ flags bor flags!
        f.hist@ if
            f.hist@ f.row@ 8 + f.k@ flags __vt_hist_push
        else
            f.cols@ cells 8 + let size in
                f.n@ f.room@ >= if
                    f.rows@ f.room@ size * dup 2 * realloc f.rows! f.room@ 2 * f.room!
                end
                f.row@ flags !
                f.rows@ f.n@ size * + f.row@ size memcpy 2drop
            end
        end
        f.row@ 0 !
        f.row@ 8 + f.k@ 32 __vt_cells!
        1 f.n+! 0 f.k!
    end
end

# More cells of the line.
[*, f:__VtFlow, cells_:ptr | n:int] -> [*]
word __vt_flow_cells
    let f:__VtFlow p n in
        f.row@ 8 + f.k@ f.cols@ let row k cols in
            n for i in
                p i cells + @ let cell_ in
                    cell_ 0xffffffff band if
                        i 1 + n < if p i 1 + cells + @ 0xffffffff band 0 == if 2 else 1 end else 1 end k + cols > if
                            # (a place at its end moves on with the line)
                            k f.k!
                            3 for j in
                                f j __VtFlow.at_r@[] f.n@ == f j __VtFlow.at_c@[] k >= and if
                                    f j f.n@ 1 + __VtFlow.at_r![] f j 0 __VtFlow.at_c![]
                                end
                            end
                            f __VT_WRAPPED k cols < if __VT_PAD bor end __vt_flow_out
                            0 k!
                        end
                    end
                    # (in one column there is no room for a wide character)
                    cols 1 == if
                        i 1 + n < if p i 1 + cells + @ 0xffffffff band 0 == cell_ 0xffffffff band 0 != and if cell_ 0xffffffff00000000 band 32 bor cell_! end end
                    end
                    k cols < if row k cells + cell_ ! 1 k+! end
                end
            end
            k f.k!
        end
    end
end

# The place is here, or so many columns past the line's end.
[*, f:__VtFlow, which:int | past:int] -> [*]
word __vt_flow_mark
    let f:__VtFlow which past in
        f which f.n@ __VtFlow.at_r![]
        f which f.k@ past + past if f.cols@ 1 - min end __VtFlow.at_c![]
    end
end

# The history's rows from that one on.
[*, f:__VtFlow, h:__VtHist, from:int | buf:ptr] -> [*]
word __vt_flow_hist
    let f:__VtFlow h:__VtHist from buf in
        from h.n@ range i in
            h i __vt_hist_at let p in
                p 5 + u8@ let flags in
                    f.k@ 0 == if f.row@ flags VT_ROW_PROMPT VT_ROW_OUTPUT bor band ! end
                    f buf p buf VT_MAX_COLS __vt_unpack __vt_flow_cells
                    flags __VT_WRAPPED band not if f 0 __vt_flow_out end
                end
            end
        end
    end
end

# The history wrapped at the screen's width.
[* | v:VT] -> [*]
word __vt_hist_fit
    let v:VT in
        v.hist.stale@ not if ret end
        __VtHist.size halloc as __VtHist let new:__VtHist in
            new __VtHist.size memzero v.hist.limit@ new.limit!
            VT_MAX_COLS cells alloc let buf in
                v.cols@ new __vt_flow_new let f:__VtFlow in
                    f v.hist.addr 0 buf __vt_flow_hist
                    # (its last line goes on on the screen)
                    f.k@ if f __VT_WRAPPED __vt_flow_out end
                    f __vt_flow_free
                end
                buf VT_MAX_COLS cells free
            end
            # (the rows' numbers go on, so that the newest has the same)
            v.hist.first@ v.hist.n@ + let end_ in
                v.hist.addr __vt_hist_clear
                v.hist.addr new __VtHist.size memcpy 2drop
                end_ v.hist.n@ - let first in
                    # (a row's place in the ring goes by its number)
                    v.hist.n@ if
                        v.hist.ring_cap@ 8 * alloc let ring in
                            v.hist.n@ for i in ring first i + v.hist.ring_cap@ 1 - band cells + v.hist.addr i __vt_hist_at ! end
                            v.hist.ring@ v.hist.ring_cap@ 8 * free ring v.hist.ring!
                        end
                    end
                    first v.hist.first!
                end
            end
            v.cols@ v.hist.cols! 0 v.hist.stale!
            new hfree
        end
    end
end

# The main screen at that size: its lines wrapped again, the cursor cur (and
# the saved one) staying with their characters.  What does not fit goes
# off the top; when the screen was full to its end and there is more room
# now, rows of the history come back.
[*, v:VT, rows:int, cols:int | cur:__VtSaved] -> [*]
word __vt_reflow
    let v:VT rows cols cur:__VtSaved in
        v.main.lines@ v.main.rows@ v.main.cols@ let lines orows ocols in
            # (the last row that counts)
            orows 1 - let last in
                while last cur.r@ > and-if lines last cells + @ dup ocols __vt_used 0 == swap @ __VT_WRAPPED band 0 == and end do -1 last+! end
                cols 0 as __VtHist __vt_flow_new let f:__VtFlow in
                    # the history's last rows: the start of the first line at least
                    v.hist.n@ if
                        v.hist.n@ let k in
                            while k 0 > and-if
                                v.hist.addr k 1 - __vt_hist_at 5 + u8@ __VT_WRAPPED band v.hist.n@ k - rows orows max < or
                            end do -1 k+! end
                            VT_MAX_COLS cells alloc let buf in f v.hist.addr k buf __vt_flow_hist buf VT_MAX_COLS cells free end
                            while v.hist.n@ k > do v.hist.addr __vt_hist_pop end
                        end
                    end
                    v 0 VT.saved[] let saved:__VtSaved in
                        last 1 + for r in
                            lines r cells + @ let row in
                                row @ let flags in
                                    f.k@ 0 == if f.row@ flags VT_ROW_PROMPT VT_ROW_OUTPUT bor band ! end
                                    r 0 == if f 2 0 __vt_flow_mark end
                                    flags __VT_WRAPPED band if
                                        row ocols __vt_joined
                                    else
                                        # (a coloured rest of a row does not wrap)
                                        row ocols __vt_used
                                        while dup cols > and-if row over cells + @ let cell in cell 0xffffffff band 32 == cell 32 shr v.pool@ swap __vt_plain_attr VT_UNDERLINE VT_REVERSE bor band 0 == and end end do 1 - end
                                    end
                                    # the row in pieces, at the places to follow
                                    0 let n at in
                                        begin
                                            n 0 let next which in
                                                cur.r@ r == cur.c@ cur.pend@ + at >= and cur.c@ cur.pend@ + next < and f 0 __VtFlow.at_r@[] 0 < and if cur.c@ cur.pend@ + next! 1 which! end
                                                saved.r@ r == saved.c@ at >= and saved.c@ next < and f 1 __VtFlow.at_r@[] 0 < and if saved.c@ next! 2 which! end
                                                # (not between the halves of a wide character)
                                                next 0 > next n < and and-if row 8 + next cells + @ 0xffffffff band 0 == end let half in
                                                    next half - next!
                                                    f row 8 + at cells + next at - __vt_flow_cells
                                                    next at!
                                                    which if f which 1 - half __vt_flow_mark end
                                                end
                                                which if
                                                else break end
                                            end
                                        again
                                        cur.r@ r == f 0 __VtFlow.at_r@[] 0 < and if f 0 cur.c@ cur.pend@ + n - __vt_flow_mark end
                                        saved.r@ r == f 1 __VtFlow.at_r@[] 0 < and if f 1 saved.c@ n - __vt_flow_mark end
                                    end
                                    flags __VT_WRAPPED band r last < and not if f 0 __vt_flow_out end
                                end
                            end
                        end
                        # the first row of the screen
                        f 2 __VtFlow.at_r@[] let top in
                            last orows 1 - == if top f.n@ rows - min top! end
                            f.n@ top - rows > if f.n@ rows - top! end
                            f 0 __VtFlow.at_r@[] top min 0 max top!
                            v.main.addr __vt_grid_free v.main.addr rows cols __vt_grid_new
                            v.alt@ not if v.main.lines@ v.lines! end
                            cols cells 8 + let size in
                                v.cols@ cols v.cols!
                                top for i in v f.rows@ i size * + __vt_scroll_off end
                                v.cols!
                                f.n@ top - rows min for i in
                                    v.main.lines@ i cells + @ f.rows@ top i + size * + size memcpy 2drop
                                end
                            end
                            f 0 __VtFlow.at_r@[] top - 0 max rows 1 - min cur.r!
                            f 0 __VtFlow.at_c@[] let c in c cols >= cur.pend! c cols 1 - min cur.c! end
                            f 1 __VtFlow.at_r@[] 0 >= if
                                f 1 __VtFlow.at_r@[] top - 0 max rows 1 - min saved.r!
                                f 1 __VtFlow.at_c@[] cols 1 - min saved.c!
                            else
                                saved.r@ rows 1 - min saved.r! saved.c@ cols 1 - min saved.c!
                            end
                        end
                    end
                    f __vt_flow_free
                end
            end
        end
    end
end

# The alternate screen at that size: cut at the right, and at the bottom, or
# at the top when the cursor would be below the end.
[*, v:VT, rows:int | cols:int] -> [*]
word __vt_cut
    let v:VT rows cols in
        __VtGrid.size halloc as __VtGrid let old:__VtGrid in
            old v.alt_grid.addr __VtGrid.size memcpy 2drop
            v.alt_grid.addr rows cols __vt_grid_new
            v.r@ rows - 1 + 0 max let sh in
                old.rows@ sh - rows min for r in
                    v.alt_grid.lines@ r cells + @ old.lines@ r sh + cells + @ let to from in
                        to 8 + from 8 + old.cols@ cols min 8 * memcpy 2drop
                        # (half a wide character)
                        cols old.cols@ < if
                            from 8 + cols cells + @ 0xffffffff band 0 == if to cols cells + let p in p p @ 0xffffffff00000000 band 32 bor ! end end
                        end
                    end
                end
                v.r@ sh - v.r!
            end
            v.c@ cols 1 - min v.c! v.pend@ v.c@ cols 1 - == and v.pend!
            old __vt_grid_free old hfree
            v.alt_grid.lines@ v.lines!
        end
        v 1 VT.saved[] let s:__VtSaved in s.r@ rows 1 - min s.r! s.c@ cols 1 - min s.c! end
    end
end

# The screen made that size: the main screen's lines wrapped again at the
# new width, its top rows going off it when they do not fit, the cursor
# where it was in its line; the alternate screen cut at the right or the
# bottom; the scroll region the whole screen.
[*, v:VT, rows:int | cols:int] -> [*]
word vt_resize
    let v:VT rows cols in
        rows 1 max VT_MAX_ROWS min rows! cols 1 max VT_MAX_COLS min cols!
        rows v.rows@ == cols v.cols@ == and if ret end
        cols v.cols@ != v.hist.limit@ and if 1 v.hist.stale! end
        v.alt@ if
            v rows cols v 0 VT.saved[] __vt_reflow
            v rows cols __vt_cut
        else
            __VtSaved.size halloc as __VtSaved let cur:__VtSaved in
                v.r@ cur.r! v.c@ cur.c! v.pend@ cur.pend!
                v rows cols cur __vt_reflow
                cur.r@ v.r! cur.c@ v.c! cur.pend@ v.pend!
                cur hfree
            end
        end
        cols v.cols@ != if
            cols alloc let tabs in
                cols for i in tabs i + i v.cols@ < if v.tabs@ i + u8@ else i 8 % 0 == end u8! end
                v.tabs@ v.cols@ free tabs v.tabs!
            end
        end
        rows v.rows! cols v.cols!
        0 v.top! rows 1 - v.bot!
        1 v.changes+!
    end
end

# ---------------------------------------------------------------------------
#  The history
# ---------------------------------------------------------------------------

# Keeps so many of the rows that go off the top, with their attributes, for
# vt_history_row (vt_take_scrolled gives nothing then); 0 keeps none, and text
# is kept again.
[*, v:VT | rows:int] -> [*]
word vt_history_limit
    let v:VT rows in
        rows 0 max v.hist.limit!
        rows if while v.hist.n@ rows > do v.hist.addr __vt_hist_shift end else v.hist.addr __vt_hist_clear end
    end
end

# How many rows there are, wrapped at the screen's width.
[* | v:VT] -> [* | n:int]
word vt_history let v:VT in v __vt_hist_fit v.hist.n@ end end

# How many rows went off the top since the start: the number of the first
# row of the screen, when all rows are counted.  It tells how far a place in
# the history has moved.
[* | v:VT] -> [* | number:int]
word vt_history_end let v:VT in v.hist.first@ v.hist.n@ + end end

# Writes the cells of the history's row i (0 the oldest), max at most, as
# vt_row_cells has them: how many there are; the rest of the row is blank.
[*, v:VT, i:int, cells_:ptr | max:int] -> [* | n:int]
word vt_history_row
    let v:VT i to max in
        v __vt_hist_fit
        i 0 < i v.hist.n@ >= or if 0 ret end
        v.hist.addr i __vt_hist_at to max __vt_unpack
    end
end

# The row's line goes on in the next one.
[*, v:VT | i:int] -> [* | bool]
word vt_history_wrapped?
    let v:VT i in
        v __vt_hist_fit
        i 0 < i v.hist.n@ >= or if 0 ret end
        v.hist.addr i __vt_hist_at 5 + u8@ __VT_WRAPPED band
    end
end

# VT_ROW_PROMPT and VT_ROW_OUTPUT of a row of the history.
[*, v:VT | i:int] -> [* | flags:int]
word vt_history_flags
    let v:VT i in
        v __vt_hist_fit
        i 0 < i v.hist.n@ >= or if 0 ret end
        v.hist.addr i __vt_hist_at 5 + u8@ VT_ROW_PROMPT VT_ROW_OUTPUT bor band
    end
end

[* | v:VT] -> [*]
word vt_history_clear VT.hist.addr __vt_hist_clear end

# The memory the history takes.
[* | v:VT] -> [* | n:int]
word vt_history_bytes
    let v:VT in
        v.hist.ring_cap@ 8 *
        v.hist.head@ let k:__VtChunk in while k do k.cap@ + k.next@ k! end end
    end
end

# ---------------------------------------------------------------------------
#  What the terminal says to the program
# ---------------------------------------------------------------------------

const VT_MOUSE_LEFT 0
const VT_MOUSE_MIDDLE 1
const VT_MOUSE_RIGHT 2
const VT_MOUSE_NONE 3           # (a move with no button)
const VT_MOUSE_WHEEL_UP 64
const VT_MOUSE_WHEEL_DOWN 65
const VT_MOUSE_SHIFT 4          # added to a button
const VT_MOUSE_ALT 8
const VT_MOUSE_CTRL 16
const VT_MOUSE_PRESS 0          # what happened
const VT_MOUSE_RELEASE 1
const VT_MOUSE_MOVE 2

# Appends what the mouse does (VT_MOUSE_PRESS, _RELEASE, _MOVE) at a cell of
# the screen as the program asked for it: nothing when it did not ask for
# such an event.
[*, sb:ptr, v:VT, row:int, col:int, button:int | event:int] -> [* | sb:ptr]
word vt_append_mouse
    let sb v:VT r c button event in
        v.mouse@ let mode in
            mode 0 == if sb ret end
            r 0 < c 0 < or r v.rows@ >= or c v.cols@ >= or if sb ret end
            event VT_MOUSE_RELEASE == mode 9 == button 64 >= or and if sb ret end
            event VT_MOUSE_MOVE == if
                mode 1002 < if sb ret end
                mode 1002 == button 3 band 3 == and if sb ret end
            end
            button event VT_MOUSE_MOVE == if 32 + end let b in
                v.mouse_form@ match
                    [1006] =>
                        sb "\e[<" strbuf_append b strbuf_append_int ';' strbuf_append_char
                        c 1 + strbuf_append_int ';' strbuf_append_char r 1 + strbuf_append_int
                        event VT_MOUSE_RELEASE == if 'm' else 'M' end strbuf_append_char
                    [1015] =>
                        event VT_MOUSE_RELEASE == if b 3 bor b! end
                        sb "\e[" strbuf_append b 32 + strbuf_append_int ';' strbuf_append_char
                        c 1 + strbuf_append_int ';' strbuf_append_char r 1 + strbuf_append_int 'M' strbuf_append_char
                    [_] =>
                        event VT_MOUSE_RELEASE == if b 3 bor b! end
                        v.mouse_form@ 1005 == let wide in
                            # (a place too far for a byte is not told)
                            c r max wide if 2014 else 222 end > if sb ret end
                            sb "\e[M" strbuf_append b 32 + strbuf_append_char
                            wide if c 33 + strbuf_append_utf8 r 33 + strbuf_append_utf8
                            else c 33 + strbuf_append_char r 33 + strbuf_append_char end
                        end
                end
            end
        end
    end
end

# The terminal gets the keys, or no longer: said to a program that asked for it
# (with the answers, vt_take_reply).
[*, v:VT | on:bool] -> [*]
word vt_focus
    let v:VT on in v vt_focus_events? if v on if "\e[I" else "\e[O" end __vt_say end end
end

# Appends pasted text as the program is to get it: a newline as Enter, in
# brackets when it asked for them, and then without an ESC in it, so that the
# text cannot end them.
[*, sb:ptr, v:VT | s:str] -> [* | sb:ptr]
word vt_append_paste
    let sb v:VT s n in
        v vt_bracketed_paste? let brackets in
            brackets if sb "\e[200~" strbuf_append sb! end
            n for i in
                s i + u8@ let b in
                    b 27 == brackets and not if sb b 10 == if 13 else b end strbuf_append_char sb! end
                end
            end
            brackets if sb "\e[201~" strbuf_append else sb end
        end
    end
end
