# vt - a terminal emulator's screen: the grid of cells a program's output
# (an xterm's escape sequences) draws, for a terminal inside a program
#
#   24 80 vt_new                             # vt
#   dup "\e[2J\e[3;5Hhi" vt_feed             # (cleared; "hi" at row 2, col 4)
#   dup 2 vt_row_text 2dup puts str_free     # "    hi"
#   dup vt_cursor                            # 2 6 (row, column, from 0)
#   dup vt_take_scrolled 2dup puts str_free  # the lines gone off the top
#   vt_free
#
# A cell is a code point (low 32 bits; 0 for the right half of a wide
# character) and an attribute (the high 32): the foreground's colour in
# bits 0-8 (0 the default, N+1 the 256-colour palette's N), the
# background's in bits 9-17, then VT_BOLD, VT_DIM, VT_ITALIC,
# VT_UNDERLINE and VT_REVERSE (vt_cell_attr gives the attribute alone).
#
# What it understands: UTF-8 (wide characters take two cells, combining
# marks are dropped); \r \n \b \t; ESC 7 8 D E M c, ESC ( 0 (the line
# drawing set, as Unicode) and ESC ( B; the CSI sequences for the cursor
# (A-H, a, d, e, f, `, s, u), erasing (J K X), inserting and deleting
# (@ P L M), scrolling (S T) and its region (r), the attributes (m: 16,
# 256 and 24-bit colours, the last as the nearest of the 256), the modes
# (h l: insert, ?1 application cursor keys, ?7 wrap, ?25 the cursor
# shown, ?47 ?1047 ?1049 the alternate screen, ?2004 bracketed paste) and
# the reports (5n 6n c >c, as replies to read with vt_take_reply); OSC 0
# and 2 (the title), 51 (requests to the program around the terminal).
# Anything else is read and left out.
#
# Lines that scroll off the top of the main screen (not the alternate one,
# nor a scroll region that starts below the top) are kept, rows a long
# line wrapped across joined again (unless vt_split_rows), until
# vt_take_scrolled takes them; a line that is still going on below is
# vt_pending.

import stdlib.sl
import str.sl
import strbuf.sl
import unicode.sl

const VT_BOLD 0x40000
const VT_DIM 0x80000
const VT_ITALIC 0x100000
const VT_UNDERLINE 0x200000
const VT_REVERSE 0x400000

struct VT
    field rows 8
    field cols 8
    field cells 8               # rows * cols cells of 8 bytes
    field wrap 8                # a byte per row: 1 when it goes on in the next
    field r 8                   # the cursor
    field c 8
    field pend 8                # 1: the last column written, the next character wraps
    field attr 8                # the attribute characters are written with
    field top 8                 # the scroll region, rows top to bot
    field bot 8
    field sr 8                  # the cursor saved (ESC 7, CSI s)
    field sc 8
    field sattr 8
    field alt 8                 # 1 on the alternate screen
    field mcells 8              # the main screen's cells and wraps while it is away
    field mwrap 8
    field modes 8               # the __VT_M_ bits
    field st 8                  # the parser's state
    field np 8                  # CSI: the parameters given
    field params 8              # 16 cells
    field priv 8                # CSI: its private marker (? > = <), or 0
    field inter 8               # CSI: its intermediate byte, or 0
    field u8cp 8                # UTF-8 read so far: the code point, the bytes to come
    field u8left 8
    field osc 8                 # OSC: its text (a strbuf)
    field title 8               # a strbuf
    field reply 8               # a strbuf
    field scrolled 8            # a strbuf: the lines gone off the top, each ended by \n
    field pending 8             # a strbuf: the start of a line that wrapped off the top
    field g0 8                  # 1: the line drawing set
    field changes 8             # how many times the screen changed
    field split 8               # 1: rows a line wrapped across stay apart (vt_split_rows)
    field reqs 8                # a strbuf: the OSC 51 requests, each ended by \n
end

const __VT_M_INSERT 1
const __VT_M_APPCUR 2
const __VT_M_NOWRAP 4
const __VT_M_HIDDEN 8
const __VT_M_PASTE 16

#__vt_blank [* | vt] -> [* | cell]
# An erased cell: a space with the background of the attribute.
word __vt_blank VT.attr@ 0x3fe00 band 32 shl 32 bor end

#__vt_at [*, vt, r | c] -> [* | addr]
# The cell's address.
word __vt_at
    with v r c in v @ VT.cells@ r @ v @ VT.cols@ * c @ + 8 * + end
end

#__vt_fill [*, vt, r, c | n] -> [*]
# n cells of the row from c erased.
word __vt_fill
    with v r c n in
        v @ __vt_blank v @ r @ c @ __vt_at
        with b p in
            n @ for p @ b @ ! p p @ 8 + ! end
        end
    end
end

#__vt_clear_rows [*, vt, from | to] -> [*]
# Rows from to to-1 erased (not wrapping).
word __vt_clear_rows
    with v f t in
        f @ while dup t @ < do
            v @ over 0 v @ VT.cols@ __vt_fill
            v @ VT.wrap@ over + 0 c!
            1 +
        end
        drop
    end
end

#vt_new [*, rows | cols] -> [* | vt]
# An empty screen of that size, the cursor at the top left.
word vt_new
    with rows cols in
        VT.size alloc
        with v in
            v @ rows @ 1 max VT.rows! v @ cols @ 1 max VT.cols!
            v @ v @ VT.rows@ v @ VT.cols@ * 8 * alloc VT.cells!
            v @ v @ VT.rows@ alloc VT.wrap!
            v @ 128 alloc VT.params!
            v @ 64 strbuf_new VT.osc! v @ 64 strbuf_new VT.title! v @ 64 strbuf_new VT.reply!
            v @ 256 strbuf_new VT.scrolled! v @ 64 strbuf_new VT.pending!
            v @ 64 strbuf_new VT.reqs!
            v @ v @ VT.rows@ 1 - VT.bot!
            v @ 0 v @ VT.rows@ __vt_clear_rows
            v @
        end
    end
end

#vt_free [* | vt] -> [*]
word vt_free
    with v in
        v @ VT.alt@ if
            v @ VT.mcells@ v @ VT.rows@ v @ VT.cols@ * 8 * free v @ VT.mwrap@ v @ VT.rows@ free
        end
        v @ VT.cells@ v @ VT.rows@ v @ VT.cols@ * 8 * free
        v @ VT.wrap@ v @ VT.rows@ free
        v @ VT.params@ 128 free
        v @ VT.osc@ strbuf_free v @ VT.title@ strbuf_free v @ VT.reply@ strbuf_free
        v @ VT.scrolled@ strbuf_free v @ VT.pending@ strbuf_free v @ VT.reqs@ strbuf_free
        v @ VT.size free
    end
end

#vt_rows [* | vt] -> [* | rows]
word vt_rows VT.rows@ end

#vt_cols [* | vt] -> [* | cols]
word vt_cols VT.cols@ end

#vt_cell [*, vt, row | col] -> [* | cell]
# The cell (see the header); a blank one outside the screen.
word vt_cell
    with v r c in
        r @ 0 < r @ v @ VT.rows@ >= or c @ 0 < or c @ v @ VT.cols@ >= or if 32 ret end
        v @ r @ c @ __vt_at @
    end
end

#vt_cell_char [* | cell] -> [* | cp]
word vt_cell_char 0xffffffff band end

#vt_cell_attr [* | cell] -> [* | attr]
word vt_cell_attr 32 shr end

#vt_cursor [* | vt] -> [*, row | col]
word vt_cursor dup VT.r@ swap VT.c@ end

#vt_cursor_shown? [* | vt] -> [* | flag]
word vt_cursor_shown? VT.modes@ __VT_M_HIDDEN band 0 == end

#vt_alt? [* | vt] -> [* | flag]
# On the alternate screen (a full-screen program's).
word vt_alt? VT.alt@ end

#vt_app_cursor? [* | vt] -> [* | flag]
# The cursor keys are to be sent as ESC O A (not ESC [ A).
word vt_app_cursor? VT.modes@ __VT_M_APPCUR band 0 != end

#vt_bracketed_paste? [* | vt] -> [* | flag]
word vt_bracketed_paste? VT.modes@ __VT_M_PASTE band 0 != end

#vt_changes [* | vt] -> [* | n]
# A count the screen's changes move on.
word vt_changes VT.changes@ end

#vt_title [* | vt] -> [*, addr | len]
# The title the program set (a part of the screen's own string).
word vt_title VT.title@ strbuf_str end

#vt_row_wrapped? [*, vt | row] -> [* | flag]
# The row's line goes on in the next row (it was too long for it).
word vt_row_wrapped?
    with v r in
        r @ 0 < r @ v @ VT.rows@ >= or if 0 ret end
        v @ VT.wrap@ r @ + c@
    end
end

#__vt_blank? [* | cell] -> [* | flag]
# A space (or a wide character's right half) with no background, nor
# reverse or underline: nothing shows there.
word __vt_blank?
    dup 0xffffffff band dup 32 == swap 0 == or
    swap 32 shr 0x63fe00 band 0 == and
end

#__vt_trimmed [*, vt | row] -> [* | n]
# The row's cells up to its last that shows something.
word __vt_trimmed
    with v r in
        v @ VT.cols@
        while dup 0 > if v @ r @ 2 pick 1 - __vt_at @ __vt_blank? else 0 end do 1 - end
    end
end

#__vt_cells_append [*, sb, vt, row | n] -> [* | sb]
# The row's first n cells' characters added.
word __vt_cells_append
    with sb v r n in
        n @ upto
            v @ r @ rot __vt_at @ 0xffffffff band
            dup 0 == if drop else sb @ swap strbuf_append_utf8 sb swap ! end
        end
        sb @
    end
end

#__vt_utf8_len [* | cp] -> [* | bytes]
# The code point's bytes in UTF-8 (0 for 0: no character).
word __vt_utf8_len
    with c in
        c @ 0 == if 0 ret end
        c @ 128 < if 1 ret end
        c @ 0x800 < if 2 ret end
        c @ 0x10000 < if 3 ret end
        4
    end
end

#__vt_bytes [*, vt, row | n] -> [* | bytes]
# How many bytes the row's first n cells' characters take.
word __vt_bytes
    0
    with v r n k in
        n @ upto
            v @ r @ rot __vt_at @ 0xffffffff band
            with c in
                c @ __vt_utf8_len
                k k @ rot + !
            end
        end
        k @
    end
end

#__vt_row_append [*, sb, vt, row | trim] -> [* | sb]
# The row's characters added (its spaces at the end left out for trim).
word __vt_row_append
    with sb v r trim in
        sb @ v @ r @ trim @ if v @ r @ __vt_trimmed else v @ VT.cols@ end __vt_cells_append
    end
end

#__vt_last_row [* | vt] -> [* | row]
# The last row with something in it, or the cursor's when it is below
# (on the alternate screen the last).
word __vt_last_row
    with v in
        v @ VT.alt@ if v @ VT.rows@ 1 - ret end
        v @ VT.rows@ 1 -
        while dup v @ VT.r@ > if v @ over __vt_trimmed 0 == v @ VT.wrap@ 2 pick + c@ 0 == and else 0 end do 1 - end
    end
end

#vt_text [* | vt] -> [*, addr, len | cursor]
# The screen as text (a new string): vt_pending, then its rows to the
# last with something in it (on the alternate screen all of them), a row
# that wraps joined with the next, the others' spaces at the end left out
# (not those before the cursor); and the cursor's offset in it.
word vt_text
    with v in
        v @ VT.rows@ v @ VT.cols@ 1 + * 16 + strbuf_new
        v @ VT.pending@ strbuf_str strbuf_append
        v @ __vt_last_row 0
        with sb last at in
            last @ 1 + upto
                with r in
                    r @ v @ VT.r@ == if at sb @ strbuf_len v @ r @ v @ VT.c@ __vt_bytes + ! end
                    v @ VT.wrap@ r @ + c@ r @ last @ < and v @ VT.split@ not and if
                        sb sb @ v @ r @ v @ VT.cols@ __vt_cells_append !
                    else
                        v @ r @ __vt_trimmed r @ v @ VT.r@ == if v @ VT.c@ max end
                        with n in sb sb @ v @ r @ n @ __vt_cells_append ! end
                        r @ last @ < if sb sb @ 10 strbuf_append_char ! end
                    end
                end
            end
            sb @ strbuf_detach at @
        end
    end
end

#vt_row_text [*, vt | row] -> [*, addr | len]
# The row's text, its spaces at the end left out (a new string).
word vt_row_text
    with v r in
        v @ VT.cols@ 8 + strbuf_new
        r @ 0 < r @ v @ VT.rows@ >= or if strbuf_detach ret end
        v @ r @ 1 __vt_row_append strbuf_detach
    end
end

#vt_split_rows [*, vt | flag] -> [*]
# 1: vt_text and the lines that go off the top keep a long line's rows
# apart, each a line, as the screen shows them (for a window that does
# not wrap lines); 0 (at first) joins them.
word vt_split_rows VT.split! end

#vt_take_scrolled [* | vt] -> [*, addr | len]
# The lines that went off the top since the last time, each ended by a
# newline (a new string; "" for none).
word vt_take_scrolled
    VT.scrolled@ dup strbuf_str str_copy rot strbuf_reset drop
end

#vt_pending [* | vt] -> [*, addr | len]
# The start of a line that went off the top while it goes on in the first
# row (a part of the screen's own string; "" for none).
word vt_pending VT.pending@ strbuf_str end

#vt_take_requests [* | vt] -> [*, addr | len]
# What the program asked of the program its terminal is in, by OSC 51
# (ESC ] 51 ; TEXT BEL, as vim's terminal takes them): each TEXT ended by
# a newline (a new string; "" for none).
word vt_take_requests
    VT.reqs@ dup strbuf_str str_copy rot strbuf_reset drop
end

#vt_take_reply [* | vt] -> [*, addr | len]
# What the program asked the terminal to answer (reports), to write back
# to it: a new string, "" for none.
word vt_take_reply
    VT.reply@ dup strbuf_str str_copy rot strbuf_reset drop
end

#__vt_scroll_off [*, vt | row] -> [*]
# The main screen's row goes off its top: into the lines kept.
word __vt_scroll_off
    with v r in
        v @ VT.wrap@ r @ + c@ v @ VT.split@ not and
        with joined in
            v @ VT.pending@ v @ r @ joined @ not __vt_row_append v @ swap VT.pending!
        end
        v @ VT.wrap@ r @ + c@ v @ VT.split@ not and not if
            v @ VT.scrolled@ v @ VT.pending@ strbuf_str strbuf_append 10 strbuf_append_char v @ swap VT.scrolled!
            v @ VT.pending@ strbuf_reset drop
        end
    end
end

#__vt_up [*, vt, top, bot | n] -> [*]
# Rows top..bot moved up n (the top ones dropped, kept as lines when the
# region starts at the main screen's top), n erased rows at the bottom.
word __vt_up
    with v t b n in
        n n @ b @ t @ - 1 + min !
        n @ 0 <= if ret end
        t @ 0 == v @ VT.alt@ not and if
            n @ upto v @ swap __vt_scroll_off end
        end
        v @ VT.cols@ 8 *
        with rb in
            v @ t @ 0 __vt_at v @ t @ n @ + 0 __vt_at b @ t @ - n @ - 1 + rb @ * memmove
            v @ VT.wrap@ t @ + v @ VT.wrap@ t @ + n @ + b @ t @ - n @ - 1 + memmove
        end
        v @ b @ n @ - 1 + b @ 1 + __vt_clear_rows
    end
end

#__vt_down [*, vt, top, bot | n] -> [*]
# Rows top..bot moved down n (the bottom ones dropped), n erased rows at
# the top.
word __vt_down
    with v t b n in
        n n @ b @ t @ - 1 + min !
        n @ 0 <= if ret end
        v @ VT.cols@ 8 *
        with rb in
            v @ t @ n @ + 0 __vt_at v @ t @ 0 __vt_at b @ t @ - n @ - 1 + rb @ * memmove
            v @ VT.wrap@ t @ + n @ + v @ VT.wrap@ t @ + b @ t @ - n @ - 1 + memmove
        end
        v @ t @ t @ n @ + __vt_clear_rows
    end
end

#__vt_lf [* | vt] -> [*]
# The cursor down a row, the region scrolled at its bottom.
word __vt_lf
    with v in
        v @ 0 VT.pend!
        v @ VT.r@ v @ VT.bot@ == if v @ v @ VT.top@ v @ VT.bot@ 1 __vt_up ret end
        v @ VT.r@ v @ VT.rows@ 1 - < if v @ v @ VT.r@ 1 + VT.r! end
    end
end

#__vt_ri [* | vt] -> [*]
# The cursor up a row, the region scrolled down at its top.
word __vt_ri
    with v in
        v @ 0 VT.pend!
        v @ VT.r@ v @ VT.top@ == if v @ v @ VT.top@ v @ VT.bot@ 1 __vt_down ret end
        v @ VT.r@ 0 > if v @ v @ VT.r@ 1 - VT.r! end
    end
end

#__vt_line_char [* | cp] -> [* | cp]
# The line drawing set's character for an ASCII one.
word __vt_line_char
    with c in
        c @ 'j' == if 0x2518 ret end
        c @ 'k' == if 0x2510 ret end
        c @ 'l' == if 0x250c ret end
        c @ 'm' == if 0x2514 ret end
        c @ 'n' == if 0x253c ret end
        c @ 'q' == if 0x2500 ret end
        c @ 't' == if 0x251c ret end
        c @ 'u' == if 0x2524 ret end
        c @ 'v' == if 0x2534 ret end
        c @ 'w' == if 0x252c ret end
        c @ 'x' == if 0x2502 ret end
        c @ 'a' == if 0x2592 ret end
        c @ '`' == if 0x25c6 ret end
        c @ '~' == if 0x00b7 ret end
        c @ 'f' == if 0x00b0 ret end
        c @
    end
end

#__vt_put [*, vt | cp] -> [*]
# A character at the cursor, which goes on (wrapping first when the last
# column was written).
word __vt_put
    with v cp in
        v @ VT.g0@ cp @ 128 < and if cp cp @ __vt_line_char ! end
        cp @ uc_width
        with w in
            w @ 0 == if ret end
            v @ VT.cols@ 2 < if w 1 ! end
            v @ VT.pend@ v @ VT.c@ w @ + v @ VT.cols@ > or
            v @ VT.modes@ __VT_M_NOWRAP band 0 == and if
                v @ VT.c@ w @ + v @ VT.cols@ > v @ VT.pend@ or if
                    v @ VT.wrap@ v @ VT.r@ + 1 c!
                    v @ 0 VT.c! v @ __vt_lf
                end
            end
            v @ VT.c@ w @ + v @ VT.cols@ > if v @ v @ VT.cols@ w @ - VT.c! end
            v @ VT.modes@ __VT_M_INSERT band if
                v @ v @ VT.r@ v @ VT.c@ __vt_at
                with p in
                    p @ w @ 8 * + p @ v @ VT.cols@ v @ VT.c@ - w @ - 0 max 8 * memmove
                end
            end
            v @ v @ VT.r@ v @ VT.c@ __vt_at cp @ v @ VT.attr@ 32 shl bor !
            w @ 2 == if v @ v @ VT.r@ v @ VT.c@ 1 + __vt_at v @ VT.attr@ 32 shl ! end
            v @ VT.c@ w @ + v @ VT.cols@ >= if
                v @ VT.modes@ __VT_M_NOWRAP band 0 == if v @ 1 VT.pend! end
                v @ v @ VT.cols@ 1 - VT.c!
            else
                v @ v @ VT.c@ w @ + VT.c!
            end
        end
    end
end

#__vt_param [*, vt, i | default] -> [* | n]
# The CSI's parameter i, or the default when it is missing or 0.
word __vt_param
    with v i d in
        i @ v @ VT.np@ >= if d @ ret end
        v @ VT.params@ i @ 8 * + @ dup 0 == if drop d @ end
    end
end

#__vt_param0 [*, vt | i] -> [* | n]
# The CSI's parameter i, 0 when missing.
word __vt_param0
    with v i in
        i @ v @ VT.np@ >= if 0 ret end
        v @ VT.params@ i @ 8 * + @
    end
end

#__vt_goto [*, vt, r | c] -> [*]
# The cursor to the place, kept on the screen.
word __vt_goto
    with v r c in
        v @ r @ 0 max v @ VT.rows@ 1 - min VT.r!
        v @ c @ 0 max v @ VT.cols@ 1 - min VT.c!
        v @ 0 VT.pend!
    end
end

#__vt_erase [*, vt | how] -> [*]
# CSI J: 0 from the cursor to the end, 1 from the start to the cursor, 2
# and 3 everything.
word __vt_erase
    with v h in
        h @ 0 == if
            v @ v @ VT.r@ v @ VT.c@ v @ VT.cols@ v @ VT.c@ - __vt_fill
            v @ VT.wrap@ v @ VT.r@ + 0 c!
            v @ v @ VT.r@ 1 + v @ VT.rows@ __vt_clear_rows
            ret
        end
        h @ 1 == if
            v @ 0 v @ VT.r@ __vt_clear_rows
            v @ v @ VT.r@ 0 v @ VT.c@ 1 + __vt_fill
            ret
        end
        v @ 0 v @ VT.rows@ __vt_clear_rows
    end
end

#__vt_erase_line [*, vt | how] -> [*]
# CSI K: 0 from the cursor to the end of the row, 1 from its start, 2 all.
word __vt_erase_line
    with v h in
        h @ 0 == if
            v @ v @ VT.r@ v @ VT.c@ v @ VT.cols@ v @ VT.c@ - __vt_fill
            v @ VT.wrap@ v @ VT.r@ + 0 c!
            ret
        end
        h @ 1 == if v @ v @ VT.r@ 0 v @ VT.c@ 1 + __vt_fill ret end
        v @ v @ VT.r@ 0 v @ VT.cols@ __vt_fill
        v @ VT.wrap@ v @ VT.r@ + 0 c!
    end
end

#__vt_ich [*, vt | n] -> [*]
# CSI @: n blanks at the cursor, the rest of the row moved right.
word __vt_ich
    with v n in
        n n @ v @ VT.cols@ v @ VT.c@ - min !
        v @ v @ VT.r@ v @ VT.c@ __vt_at
        with p in
            p @ n @ 8 * + p @ v @ VT.cols@ v @ VT.c@ - n @ - 8 * memmove
        end
        v @ v @ VT.r@ v @ VT.c@ n @ __vt_fill
    end
end

#__vt_dch [*, vt | n] -> [*]
# CSI P: n cells at the cursor deleted, the rest of the row moved left.
word __vt_dch
    with v n in
        n n @ v @ VT.cols@ v @ VT.c@ - min !
        v @ v @ VT.r@ v @ VT.c@ __vt_at
        with p in
            p @ p @ n @ 8 * + v @ VT.cols@ v @ VT.c@ - n @ - 8 * memmove
        end
        v @ v @ VT.r@ v @ VT.cols@ n @ - n @ __vt_fill
    end
end

#__vt_level [* | c] -> [* | level]
# The 6x6x6 cube's level (0-5) nearest to a 0-255 component.
word __vt_level
    with c in
        c @ 48 < if 0 ret end
        c @ 115 < if 1 ret end
        c @ 35 - 40 /
    end
end

#__vt_color [*, r, g | b] -> [* | index]
# The 256-colour palette's colour nearest to the 24-bit one.
word __vt_color
    with r g b in
        r @ g @ == r @ b @ == and if
            r @ 8 < if 16 ret end
            r @ 238 > if 231 ret end
            r @ 8 - 10 / 232 + ret
        end
        r @ __vt_level 36 * g @ __vt_level 6 * + b @ __vt_level + 16 +
    end
end

#__vt_ext_color [*, vt | i] -> [*, index | used]
# 38/48's colour from the parameters after i (5;N or 2;R;G;B): the
# palette's index (-1 for none) and the parameters it took.
word __vt_ext_color
    with v i in
        v @ i @ 1 + __vt_param0 5 == if v @ i @ 2 + __vt_param0 255 band 2 ret end
        v @ i @ 1 + __vt_param0 2 == if
            v @ i @ 2 + __vt_param0 v @ i @ 3 + __vt_param0 v @ i @ 4 + __vt_param0 __vt_color 4 ret
        end
        -1 0
    end
end

#__vt_set_fg [*, vt | color] -> [*]
# The foreground: the palette's colour, or -1 the default.
word __vt_set_fg
    with v c in v @ v @ VT.attr@ 0x1ff bnot band c @ 1 + 0x1ff band bor VT.attr! end
end

#__vt_set_bg [*, vt | color] -> [*]
word __vt_set_bg
    with v c in v @ v @ VT.attr@ 0x3fe00 bnot band c @ 1 + 0x1ff band 9 shl bor VT.attr! end
end

#__vt_attr_on [*, vt, bit | on] -> [*]
word __vt_attr_on
    with v b on in
        on @ if v @ v @ VT.attr@ b @ bor VT.attr! else v @ v @ VT.attr@ b @ bnot band VT.attr! end
    end
end

#__vt_sgr [* | vt] -> [*]
# CSI m: the attribute.
word __vt_sgr
    with v in
        v @ VT.np@ 0 == if v @ 0 VT.attr! ret end
        0
        while dup v @ VT.np@ < do
            v @ over __vt_param0
            with i p in
                p @ 0 == if v @ 0 VT.attr! end
                p @ 1 == if v @ VT_BOLD 1 __vt_attr_on end
                p @ 2 == if v @ VT_DIM 1 __vt_attr_on end
                p @ 3 == if v @ VT_ITALIC 1 __vt_attr_on end
                p @ 4 == if v @ VT_UNDERLINE 1 __vt_attr_on end
                p @ 7 == if v @ VT_REVERSE 1 __vt_attr_on end
                p @ 22 == if v @ VT_BOLD VT_DIM bor 0 __vt_attr_on end
                p @ 23 == if v @ VT_ITALIC 0 __vt_attr_on end
                p @ 24 == if v @ VT_UNDERLINE 0 __vt_attr_on end
                p @ 27 == if v @ VT_REVERSE 0 __vt_attr_on end
                p @ 30 >= p @ 37 <= and if v @ p @ 30 - __vt_set_fg end
                p @ 39 == if v @ -1 __vt_set_fg end
                p @ 40 >= p @ 47 <= and if v @ p @ 40 - __vt_set_bg end
                p @ 49 == if v @ -1 __vt_set_bg end
                p @ 90 >= p @ 97 <= and if v @ p @ 82 - __vt_set_fg end
                p @ 100 >= p @ 107 <= and if v @ p @ 92 - __vt_set_bg end
                p @ 38 == p @ 48 == or if
                    v @ i @ __vt_ext_color
                    with c used in
                        c @ 0 >= if p @ 38 == if v @ c @ __vt_set_fg else v @ c @ __vt_set_bg end end
                        i i @ used @ + !
                    end
                end
                i @ 1 +
            end
        end
        drop
    end
end

#__vt_alt_on [* | vt] -> [*]
# To the alternate screen (erased).
word __vt_alt_on
    with v in
        v @ VT.alt@ if ret end
        v @ v @ VT.cells@ VT.mcells! v @ v @ VT.wrap@ VT.mwrap!
        v @ v @ VT.rows@ v @ VT.cols@ * 8 * alloc VT.cells!
        v @ v @ VT.rows@ alloc VT.wrap!
        v @ 1 VT.alt!
        v @ 0 v @ VT.rows@ __vt_clear_rows
    end
end

#__vt_alt_off [* | vt] -> [*]
# Back to the main screen.
word __vt_alt_off
    with v in
        v @ VT.alt@ not if ret end
        v @ VT.cells@ v @ VT.rows@ v @ VT.cols@ * 8 * free v @ VT.wrap@ v @ VT.rows@ free
        v @ v @ VT.mcells@ VT.cells! v @ v @ VT.mwrap@ VT.wrap!
        v @ 0 VT.alt!
    end
end

#__vt_save [* | vt] -> [*]
word __vt_save
    with v in v @ v @ VT.r@ VT.sr! v @ v @ VT.c@ VT.sc! v @ v @ VT.attr@ VT.sattr! end
end

#__vt_restore [* | vt] -> [*]
word __vt_restore
    with v in v @ v @ VT.sr@ v @ VT.sc@ __vt_goto v @ v @ VT.sattr@ VT.attr! end
end

#__vt_mode_bit [*, vt, bit | on] -> [*]
word __vt_mode_bit
    with v b on in
        on @ if v @ v @ VT.modes@ b @ bor VT.modes! else v @ v @ VT.modes@ b @ bnot band VT.modes! end
    end
end

#__vt_modes [*, vt | on] -> [*]
# CSI h (on) and l: the modes the parameters name.
word __vt_modes
    with v on in
        v @ VT.np@ upto
            v @ swap __vt_param0
            with p in
                v @ VT.priv@ '?' == if
                    p @ 1 == if v @ __VT_M_APPCUR on @ __vt_mode_bit end
                    p @ 7 == if v @ __VT_M_NOWRAP on @ not __vt_mode_bit end
                    p @ 25 == if v @ __VT_M_HIDDEN on @ not __vt_mode_bit end
                    p @ 2004 == if v @ __VT_M_PASTE on @ __vt_mode_bit end
                    p @ 47 == p @ 1047 == or if on @ if v @ __vt_alt_on else v @ __vt_alt_off end end
                    p @ 1049 == if
                        on @ if v @ __vt_save v @ __vt_alt_on else v @ __vt_alt_off v @ __vt_restore end
                    end
                else
                    p @ 4 == if v @ __VT_M_INSERT on @ __vt_mode_bit end
                end
            end
        end
    end
end

#__vt_report [* | vt] -> [*]
# CSI n and c: the answers, for vt_take_reply.
word __vt_report
    with v in
        v @ VT.priv@ '>' == if v @ VT.reply@ "\e[>0;10;1c" strbuf_append drop ret end
        v @ 0 __vt_param0 0 == if v @ VT.reply@ "\e[?62;22c" strbuf_append drop end
    end
end

#__vt_dsr [* | vt] -> [*]
# CSI n: 5 (the status), 6 (where the cursor is).
word __vt_dsr
    with v in
        v @ VT.reply@
        with sb in
            v @ 0 __vt_param0 5 == if sb @ "\e[0n" strbuf_append drop end
            v @ 0 __vt_param0 6 == if
                sb @ "\e[" strbuf_append v @ VT.r@ 1 + strbuf_append_int 59 strbuf_append_char
                v @ VT.c@ 1 + strbuf_append_int 'R' strbuf_append_char drop
            end
        end
    end
end

#__vt_csi_move [*, vt | f] -> [* | done]
# The CSI's moves of the cursor (1 when f was one).
word __vt_csi_move
    with v f in
        v @ 0 1 __vt_param
        with n in
            f @ 'A' == if
                v @ VT.r@ v @ VT.top@ >= if v @ VT.top@ else 0 end
                v @ VT.r@ n @ - max v @ swap v @ VT.c@ __vt_goto 1 ret
            end
            f @ 'B' == f @ 'e' == or if
                v @ VT.r@ v @ VT.bot@ <= if v @ VT.bot@ else v @ VT.rows@ 1 - end
                v @ VT.r@ n @ + min v @ swap v @ VT.c@ __vt_goto 1 ret
            end
            f @ 'C' == f @ 'a' == or if v @ v @ VT.r@ v @ VT.c@ n @ + __vt_goto 1 ret end
            f @ 'D' == if v @ v @ VT.r@ v @ VT.c@ n @ - __vt_goto 1 ret end
            f @ 'E' == if v @ v @ VT.r@ n @ + 0 __vt_goto 1 ret end
            f @ 'F' == if v @ v @ VT.r@ n @ - 0 __vt_goto 1 ret end
            f @ 'G' == f @ '`' == or if v @ v @ VT.r@ n @ 1 - __vt_goto 1 ret end
            f @ 'H' == f @ 'f' == or if v @ n @ 1 - v @ 1 1 __vt_param 1 - __vt_goto 1 ret end
            f @ 'd' == if v @ n @ 1 - v @ VT.c@ __vt_goto 1 ret end
            0
        end
    end
end

#__vt_csi [*, vt | f] -> [*]
# A CSI sequence ended by the byte f.
word __vt_csi
    with v f in
        v @ VT.inter@ if ret end
        f @ 'm' == if v @ __vt_sgr ret end
        f @ 'h' == if v @ 1 __vt_modes ret end
        f @ 'l' == if v @ 0 __vt_modes ret end
        v @ VT.priv@ '>' == f @ 'c' == and if v @ __vt_report ret end
        v @ VT.priv@ if ret end
        v @ f @ __vt_csi_move if ret end
        v @ 0 1 __vt_param
        with n in
            f @ 'J' == if v @ v @ 0 __vt_param0 __vt_erase ret end
            f @ 'K' == if v @ v @ 0 __vt_param0 __vt_erase_line ret end
            f @ 'X' == if v @ v @ VT.r@ v @ VT.c@ n @ v @ VT.cols@ v @ VT.c@ - min __vt_fill ret end
            f @ '@' == if v @ n @ __vt_ich ret end
            f @ 'P' == if v @ n @ __vt_dch ret end
            f @ 'L' == f @ 'M' == or if
                v @ VT.r@ v @ VT.top@ < v @ VT.r@ v @ VT.bot@ > or if ret end
                # (the rows below the cursor, inside the region; not kept)
                v @ VT.alt@ v @ 1 VT.alt!
                with a in
                    f @ 'L' == if v @ v @ VT.r@ v @ VT.bot@ n @ __vt_down else v @ v @ VT.r@ v @ VT.bot@ n @ __vt_up end
                    v @ a @ VT.alt!
                end
                v @ v @ VT.r@ 0 __vt_goto
                ret
            end
            f @ 'S' == if v @ v @ VT.top@ v @ VT.bot@ n @ __vt_up ret end
            f @ 'T' == if v @ v @ VT.top@ v @ VT.bot@ n @ __vt_down ret end
            f @ 'r' == if
                v @ 0 1 __vt_param 1 - v @ 1 v @ VT.rows@ __vt_param 1 - v @ VT.rows@ 1 - min
                with t b in
                    t @ b @ < if v @ t @ VT.top! v @ b @ VT.bot! v @ 0 0 __vt_goto end
                end
                ret
            end
            f @ 's' == if v @ __vt_save ret end
            f @ 'u' == if v @ __vt_restore ret end
            f @ 'n' == if v @ __vt_dsr ret end
            f @ 'c' == if v @ __vt_report ret end
        end
    end
end

#__vt_reset [* | vt] -> [*]
# ESC c: the screen as new.
word __vt_reset
    with v in
        v @ __vt_alt_off
        v @ 0 VT.attr! v @ 0 VT.modes! v @ 0 VT.g0!
        v @ 0 VT.top! v @ v @ VT.rows@ 1 - VT.bot!
        v @ 0 v @ VT.rows@ __vt_clear_rows
        v @ 0 0 __vt_goto
    end
end

#__vt_osc_end [* | vt] -> [*]
# An OSC ended: 0 and 2 set the title, 51 is a request to the program
# the terminal is in (vt_take_requests).
word __vt_osc_end
    with v in
        v @ VT.osc@ strbuf_str
        with a n in
            n @ 2 >= if
                a @ c@ '0' == a @ c@ '2' == or a @ 1 + c@ ';' == and if
                    v @ VT.title@ strbuf_reset a @ 2 + n @ 2 - strbuf_append drop
                end
            end
            a @ n @ "51;" starts_with? if
                v @ VT.reqs@ a @ 3 + n @ 3 - strbuf_append 10 strbuf_append_char drop
            end
        end
        v @ VT.osc@ strbuf_reset drop
    end
end

#__vt_esc [*, vt | b] -> [*]
# The byte after an ESC.
word __vt_esc
    with v b in
        v @ 0 VT.st!
        b @ '[' == if v @ 2 VT.st! v @ 0 VT.np! v @ 0 VT.priv! v @ 0 VT.inter! v @ VT.params@ 128 0 memset ret end
        b @ ']' == if v @ 3 VT.st! v @ VT.osc@ strbuf_reset drop ret end
        b @ 'P' == b @ 'X' == or b @ '^' == or b @ '_' == or if v @ 6 VT.st! ret end
        b @ '(' == if v @ 5 VT.st! ret end
        b @ ')' == b @ '*' == or b @ '+' == or b @ '#' == or b @ '%' == or if v @ 8 VT.st! ret end
        b @ '7' == if v @ __vt_save ret end
        b @ '8' == if v @ __vt_restore ret end
        b @ 'D' == if v @ __vt_lf ret end
        b @ 'E' == if v @ 0 VT.c! v @ __vt_lf ret end
        b @ 'M' == if v @ __vt_ri ret end
        b @ 'c' == if v @ __vt_reset ret end
    end
end

#__vt_csi_byte [*, vt | b] -> [*]
# A byte of a CSI sequence.
word __vt_csi_byte
    with v b in
        b @ '0' >= b @ '9' <= and if
            v @ VT.np@ 0 == if v @ 1 VT.np! end
            v @ VT.np@ 16 <= if
                v @ VT.params@ v @ VT.np@ 1 - 8 * +
                dup @ 10 * b @ '0' - + 100000 min !
            end
            ret
        end
        b @ ';' == b @ ':' == or if
            v @ VT.np@ 0 == if v @ 1 VT.np! end
            v @ VT.np@ 16 < if v @ v @ VT.np@ 1 + VT.np! end
            ret
        end
        b @ 0x3c >= b @ 0x3f <= and if v @ b @ VT.priv! ret end
        b @ 0x20 >= b @ 0x2f <= and if v @ b @ VT.inter! ret end
        b @ 0x40 >= b @ 0x7e <= and if v @ 0 VT.st! v @ b @ __vt_csi ret end
        # (a control character inside: acted on, as a terminal does)
        b @ 27 == if v @ 1 VT.st! end
    end
end

#__vt_control [*, vt | b] -> [*]
# A control character (below 32).
word __vt_control
    with v b in
        b @ 27 == if v @ 1 VT.st! ret end
        b @ 13 == if v @ 0 VT.c! v @ 0 VT.pend! ret end
        b @ 10 == b @ 11 == or b @ 12 == or if v @ __vt_lf ret end
        b @ 8 == if v @ VT.c@ 0 > if v @ v @ VT.c@ 1 - VT.c! end v @ 0 VT.pend! ret end
        b @ 9 == if
            v @ v @ VT.c@ 8 / 1 + 8 * v @ VT.cols@ 1 - min VT.c!
            ret
        end
    end
end

#__vt_byte [*, vt | b] -> [*]
# A byte of the program's output.
word __vt_byte
    with v b in
        v @ VT.st@
        with st in
            st @ 2 == if v @ b @ __vt_csi_byte ret end
            st @ 1 == if v @ b @ __vt_esc ret end
            st @ 3 == if
                b @ 7 == if v @ 0 VT.st! v @ __vt_osc_end ret end
                b @ 27 == if v @ 4 VT.st! ret end
                v @ VT.osc@ strbuf_len 512 < if v @ VT.osc@ b @ strbuf_append_char drop end
                ret
            end
            st @ 4 == if v @ 0 VT.st! v @ __vt_osc_end b @ 92 != if v @ b @ __vt_esc end ret end
            st @ 5 == if v @ 0 VT.st! v @ b @ '0' == VT.g0! ret end
            st @ 6 == if b @ 27 == if v @ 7 VT.st! end ret end
            st @ 7 == if b @ 92 == if v @ 0 VT.st! else v @ 6 VT.st! end ret end
            st @ 8 == if v @ 0 VT.st! ret end
        end
        # (UTF-8)
        v @ VT.u8left@ if
            b @ 0xc0 band 0x80 == if
                v @ v @ VT.u8cp@ 6 shl b @ 0x3f band bor VT.u8cp!
                v @ v @ VT.u8left@ 1 - VT.u8left!
                v @ VT.u8left@ 0 == if v @ v @ VT.u8cp@ __vt_put end
                ret
            end
            v @ 0 VT.u8left! v @ 0xfffd __vt_put
        end
        b @ 32 < if v @ b @ __vt_control ret end
        b @ 127 == if ret end
        b @ 128 < if v @ b @ __vt_put ret end
        b @ 0xe0 band 0xc0 == if v @ b @ 0x1f band VT.u8cp! v @ 1 VT.u8left! ret end
        b @ 0xf0 band 0xe0 == if v @ b @ 0x0f band VT.u8cp! v @ 2 VT.u8left! ret end
        b @ 0xf8 band 0xf0 == if v @ b @ 0x07 band VT.u8cp! v @ 3 VT.u8left! ret end
        v @ 0xfffd __vt_put
    end
end

#vt_feed [*, vt, addr | len] -> [*]
# The program's output, drawn.
word vt_feed
    with v a n in
        n @ upto a @ swap + c@ v @ swap __vt_byte end
        v @ v @ VT.changes@ 1 + VT.changes!
    end
end

#__vt_regrid [*, cells, wrap, rows, cols, nrows, ncols | shift] -> [*, cells | wrap]
# The grid copied into one of the new size, its rows from shift on at the
# top (the old ones freed).
word __vt_regrid
    with oc ow rows cols nr nc sh in
        nr @ nc @ * 8 * alloc nr @ alloc
        with c w in
            # (blank cells first)
            nr @ nc @ * upto c @ swap 8 * + 32 ! end
            rows @ sh @ - nr @ min upto
                with i in
                    c @ i @ nc @ * 8 * + oc @ i @ sh @ + cols @ * 8 * + cols @ nc @ min 8 * memcpy 2drop
                    w @ i @ + ow @ i @ sh @ + + c@ cols @ nc @ <= and c!
                end
            end
            oc @ rows @ cols @ * 8 * free ow @ rows @ free
            c @ w @
        end
    end
end

#vt_resize [*, vt, rows | cols] -> [*]
# The screen made that size: rows cut at the right or the bottom (on the
# main screen the top ones go off it when the cursor would be below the
# end), the scroll region the whole screen.
word vt_resize
    with v nr nc in
        nr nr @ 1 max ! nc nc @ 1 max !
        nr @ v @ VT.rows@ == nc @ v @ VT.cols@ == and if ret end
        v @ VT.r@ nr @ - 1 + 0 max
        with sh in
            v @ VT.alt@ not if sh @ upto v @ swap __vt_scroll_off end end
            v @ VT.cells@ v @ VT.wrap@ v @ VT.rows@ v @ VT.cols@ nr @ nc @ sh @ __vt_regrid
            v @ swap VT.wrap! v @ swap VT.cells!
            v @ VT.alt@ if
                v @ VT.mcells@ v @ VT.mwrap@ v @ VT.rows@ v @ VT.cols@ nr @ nc @ 0 __vt_regrid
                v @ swap VT.mwrap! v @ swap VT.mcells!
            end
            v @ nr @ VT.rows! v @ nc @ VT.cols!
            v @ 0 VT.top! v @ nr @ 1 - VT.bot!
            v @ v @ VT.r@ sh @ - v @ VT.c@ __vt_goto
            v @ v @ VT.changes@ 1 + VT.changes!
        end
    end
end
