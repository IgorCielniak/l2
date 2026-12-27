# mux_draw - a client's screen: the panes of its window, their borders, the
# status line and what lies over them (`l2 mux`, libs/mux.sl)
#
#   m 24 80 16777216 "/dev/pts/3" mux_client_new let c_:MuxClient in
#       s c_.s!
#       c_ mux_client_start                   # the terminal made ready
#       c_ mux_draw                           # what changed since the last time
#       c_.out@ strbuf_str ...                # the bytes for the terminal
#       c_ mux_client_text                    # the screen as text (tests)
#   end
#
# A client has two grids of cells: front, what the terminal shows, and back,
# what it should.  mux_draw makes back anew when something changed (copying a
# screen of cells takes less than finding out what to copy) and writes the
# cells that differ.  Lines that moved up as a whole are moved by the
# terminal.

import stdlib.sl
import hma.sl
import str.sl
import strs.sl
import strbuf.sl
import dyn_arr.sl
import math.sl
import unicode.sl
import errno.sl
import ./vt.sl
import ./tui.sl
import ./mux_layout.sl
import ./mux.sl
import ./mux_format.sl
import ./mux_copy.sl

# What gives a terminal back.
const MUX_TERM_END "\e[r\e]8;;\e\\\e[m\e[?1003l\e[?1002l\e[?1000l\e[?1006l\e[?1004l\e[?2004l\e[?2026l\e[0 q\e[?25h\e[?1049l"
const MUX_FRAME_NS 16000000     # at least so long between two pictures of a flood,
const MUX_FEW 4                 # but so many small ones may come in that time,
const MUX_FEW_BYTES 1024        # of so many bytes together
const MUX_HELD_NS 1000000000    # a picture held back (synchronized output) is shown after that

const __BLANK 32

# ---------------------------------------------------------------------------
#  Styles by name
# ---------------------------------------------------------------------------

#__color_named [* | s:str] -> [* | color:int]
# A VtStyle's colour: a name, `colour123`, `#rrggbb`, `default`; -1 for none
# of these.
word __color_named
    let s:str in
        s "default" streq_ci s "terminal" streq_ci or if 0 ret end
        s.len 0 > if s.ptr u8@ '#' == else 0 end if s vt_parse_color let rgb in rgb 0 < if -1 else rgb VT_RGB bor end ret end end
        0 let at in
            s "colour" starts_with? if 6 at! elif s "color" starts_with? if 5 at! end
            at if s.ptr at + s.len at - parse_int let n ok in ok n 256 u< and if n 1 + else -1 end ret end end
        end
        0 let bright in
            s "bright" starts_with? if 8 bright! s.ptr 6 + s.len 6 - s! end
            "black red green yellow blue magenta cyan white" split_ws let l in
                l s strlist_index_of let i in l strlist_free i 0 < if -1 else i bright + 1 + end end
            end
        end
    end
end

#mux_style [*, text:str | style:VtStyle] -> [* | ok:flag]
# Changes the style by what the text says: `fg=red,bg=#102030,bold,noreverse`,
# or `default` for none of all that.
word mux_style
    let text:str style:VtStyle in
        1 let ok in
            begin
                text.len 0 == if break end
                text ',' str_cut drop let one:str rest:str in
                    rest text!
                    one trim one!
                    one "fg=" starts_with? if one.ptr 3 + one.len 3 - __color_named let v in v 0 < if 0 ok! else v style.fg! end end
                    elif one "bg=" starts_with? if one.ptr 3 + one.len 3 - __color_named let v in v 0 < if 0 ok! else v style.bg! end end
                    elif one.len if
                        1 let on in
                            one "no" starts_with? if 0 on! one.ptr 2 + one.len 2 - one! end
                            one match
                                ["bold" | "bright"] => VT_BOLD
                                ["dim"] => VT_DIM
                                ["italics" | "italic"] => VT_ITALIC
                                ["underscore" | "underline"] => VT_UNDERLINE
                                ["blink"] => VT_BLINK
                                ["reverse"] => VT_REVERSE
                                ["hidden"] => VT_HIDDEN
                                ["strikethrough"] => VT_STRIKE
                                ["overline"] => VT_OVERLINE
                                ["ne"] => -1
                                ["default"] => 0 style.fg! 0 style.bg! 0 style.attr! 0
                                [_] => 0 ok! 0
                            end let bits in
                                bits -1 == if 0 style.attr!
                                elif on if style.attr@ bits bor style.attr!
                                else style.attr@ bits bnot band style.attr! end
                            end
                        end
                    end
                end
            again
            ok
        end
    end
end

#mux_attr [*, m:Mux, text:str | base:int] -> [* | attr:int]
# The cells' attribute of a style given by name, changed from another one.
word mux_attr
    let m:Mux text:str base in
        text.len 0 == if base ret end
        VtStyle.size halloc as VtStyle let style:VtStyle in
            m.pool@ base style vt_attr_style
            text style mux_style drop
            m.pool@ style vt_style_attr
            style hfree
        end
    end
end

# ---------------------------------------------------------------------------
#  Clients
# ---------------------------------------------------------------------------

#__blank_cells [*, cells_:ptr | n:int] -> [*]
word __blank_cells let cells_ n in n for i in cells_ i cells + __BLANK ! end end end

#__client_grids [*, c_:MuxClient, rows:int | cols:int] -> [*]
# Its size, with empty grids.
word __client_grids
    let c_:MuxClient rows cols in
        rows 1 max VT_MAX_ROWS min rows! cols 1 max VT_MAX_COLS min cols!
        c_.m@ Mux.pool@ let pool:VtPool in
            c_.front@ if
                pool c_.front@ vt_pool_forget pool c_.back@ vt_pool_forget
                c_.front@ hfree c_.back@ hfree
            end
            rows c_.rows! cols c_.cols!
            rows cols * let n in
                n cells halloc c_.front! n cells halloc c_.back!
                c_.front@ n __blank_cells c_.back@ n __blank_cells
                pool c_.front@ n vt_pool_keep pool c_.back@ n vt_pool_keep
            end
        end
        1 c_.all!
    end
end

#mux_client_new [*, m:Mux, rows:int, cols:int, colors:int | name:str] -> [* | c:MuxClient]
# A client that shows nothing yet.
word mux_client_new
    let m:Mux rows cols colors name:str in
        MuxClient.size halloc dup MuxClient.size memzero as MuxClient let c_:MuxClient in
            m c_.m! m mux_use dup c_.id! c_.used! -1 c_.menu_row!
            colors c_.colors! -1 as Fd c_.tty! name str_copy c_.name! "" str_copy c_.left! "" str_copy c_.text! "" str_copy c_.command! "" str_copy c_.title!
            4096 strbuf_new c_.out! 256 strbuf_new c_.in!
            tui_input_new c_.input! 8 da_new c_.tabs!
            c_ rows cols __client_grids
            m.clients@ c_ da_push m.clients!
            c_
        end
    end
end

#mux_client_free [* | c:MuxClient] -> [*]
word mux_client_free
    let c_:MuxClient in
        c_.m@ let m:Mux in
            m MuxEvent.client_detached c_.s@ 0 as MuxWindow 0 as MuxPane c_.name@ mux_event
            m.pool@ c_.front@ vt_pool_forget m.pool@ c_.back@ vt_pool_forget
            m.clients@ dup c_ da_find da_remove drop m.clients!
            m mux_changed
        end
        c_.front@ hfree c_.back@ hfree
        c_.out@ strbuf_free c_.in@ strbuf_free c_.input@ tui_input_free c_.tabs@ da_free
        c_.list@ if c_.list@ strs_free end
        c_.name@ str_free c_.left@ str_free c_.text@ str_free c_.command@ str_free c_.title@ str_free
        c_ hfree
    end
end

#mux_client_resize [*, c:MuxClient, rows:int | cols:int] -> [*]
# The terminal has another size.
word mux_client_resize
    let c_:MuxClient rows cols in
        c_ rows cols __client_grids
        c_.m@ mux_changed
        c_.m@ MuxEvent.client_resized c_.s@ 0 as MuxWindow 0 as MuxPane c_.name@ mux_event
    end
end

#mux_client_start [* | c:MuxClient] -> [*]
# What the terminal is told first: the other screen, pasted text in brackets,
# word of the focus.
word mux_client_start
    let c_:MuxClient in
        c_.out@ "\e[?1049h\e[?1l\e>\e[m\e[H\e[2J\e[?2004h\e[?1004h\e]10;?\e\\\e]11;?\e\\" strbuf_append c_.out!
        1 c_.all!
    end
end

#mux_client_end [* | c:MuxClient] -> [*]
# And last: as it was.
word mux_client_end
    let c_:MuxClient in
        c_.out@ MUX_TERM_END strbuf_append c_.out!
    end
end

#mux_status_rows [* | c:MuxClient] -> [* | n:int]
# How many rows the status line takes: 1 or 0.
word mux_status_rows let c_:MuxClient in c_ MuxOpt.status mux_c_number c_.rows@ 1 > and end end

#mux_status_row [* | c:MuxClient] -> [* | row:int]
# The row messages are in: the status line's, or the last one.
word mux_status_row
    let c_:MuxClient in
        c_ MuxOpt.status_position mux_c_number c_ mux_status_rows and if 0 else c_.rows@ 1 - end
    end
end

#mux_view_row [* | c:MuxClient] -> [* | row:int]
# The first row of the window.
word mux_view_row let c_:MuxClient in c_ MuxOpt.status_position mux_c_number c_ mux_status_rows and end end

#mux_view_rows [* | c:MuxClient] -> [* | rows:int]
word mux_view_rows let c_:MuxClient in c_.rows@ c_ mux_status_rows - end end

#mux_window_of [* | c:MuxClient] -> [* | w:MuxWindow]
# The window it shows, 0 for none.
word mux_window_of let c_:MuxClient in c_.s@ if c_.s@ MuxSession.cur@ else 0 end as MuxWindow end end

#mux_fit [* | c:MuxClient] -> [*]
# Its window made as large as its screen has room for.
word mux_fit
    let c_:MuxClient in
        c_ mux_window_of let w:MuxWindow in w if w c_ mux_view_rows c_.cols@ mux_window_resize end end
    end
end

# ---------------------------------------------------------------------------
#  Writing on the back grid
# ---------------------------------------------------------------------------

#__back [*, c:MuxClient, row:int | col:int] -> [* | cell:ptr]
inline word __back let c_:MuxClient r k in c_.back@ r c_.cols@ * k + cells + end end

#__split [*, c:MuxClient, row:int | col:int] -> [*]
# Something else is to begin or end before the column: a wide character across
# it is blanked.
word __split
    let c_:MuxClient r k in
        r c_.rows@ u< k 0 > and k c_.cols@ < and not if ret end
        c_ r k __back let p in
            p @ 0xffffffff band if ret end
            p p @ __BLANK bor !
            p 8 - p 8 - @ 0xffffffff00000000 band __BLANK bor !
        end
    end
end

#mux_put [*, c:MuxClient, row:int, col:int, end:int, attr:int | s:str] -> [* | col:int]
# The text from the column on, not at end or after it; the column after it.
# Control characters are left out.
word mux_put
    let c_:MuxClient row col end_ attr s:str in
        row c_.rows@ u< not if col ret end
        end_ c_.cols@ min end_!
        c_ row col __split
        0 let i in
            while i s.len < do
                s.ptr i + s.len i - utf8_decode let cp used in
                    i used + i!
                    cp 32 >= cp 127 < and cp 0xa0 >= or if cp uc_width else 0 end let w in
                        w if
                            col w + end_ > if break end
                            c_ row col w + __split
                            col 0 >= if
                                c_ row col __back cp attr 32 shl bor !
                                w 2 == if c_ row col 1 + __back attr 32 shl ! end
                            end
                            col w + col!
                        end
                    end
                end
            end
        end
        col
    end
end

#mux_fill [*, c:MuxClient, row:int, from:int, to:int | attr:int] -> [*]
# Blanks from a column up to another one.
word mux_fill
    let c_:MuxClient row from to attr in
        row c_.rows@ u< to from > and if
            c_ row from __split c_ row to __split
            to c_.cols@ min from 0 max - 0 max for i in c_ row from 0 max i + __back attr 32 shl __BLANK bor ! end
        end
    end
end

#mux_put_styled [*, c:MuxClient, row:int, col:int, end:int, attr:int | s:str] -> [* | col:int]
# The same for a text with #[styles] (mux_format's): each changes the one the
# text started with... or goes back to it (default).  c 0: only measured.
word mux_put_styled
    let c_:MuxClient row col end_ base s:str in
        base let attr in
            begin
                s.len 0 == if break end
                s '#' index_of_byte let at in
                    at 0 < if s.len at! end
                    s.ptr at let text:str in
                        c_ if c_ row col end_ attr text mux_put else col text str_width + end col!
                    end
                    s.ptr at + s.len at - s!
                end
                s.len 0 == if break end
                s.len 1 > if s.ptr 1 + u8@ else 0 end let k in
                    k '[' == if
                        s ']' index_of_byte let e in
                            e 0 < if s.len 1 - e! end
                            c_ if
                                s.ptr 2 + e 2 - 0 max let style:str in
                                    style trim "default" streq if base else c_.m@ style attr mux_attr end attr!
                                end
                            end
                            s.ptr e + 1 + s.len e - 1 - s!
                        end
                    else
                        # (`##` is a `#`)
                        c_ if c_ row col end_ attr "#" mux_put else col 1 + end col!
                        k '#' == if 2 else 1 end let used in s.ptr used + s.len used - 0 max s! end
                    end
                end
            again
        end
        col
    end
end

#mux_styled_width [* | s:str] -> [* | cols:int]
word mux_styled_width let s:str in 0 as MuxClient 0 0 0 0 s mux_put_styled end end

#__dots [*, c:MuxClient, row:int, from:int, to:int | attr:int] -> [*]
# Where no window is.
word __dots
    let c_:MuxClient row from to attr in
        to from - 0 max for i in c_ row from i + __back 0xb7 attr 32 shl bor ! end
    end
end

# ---------------------------------------------------------------------------
#  Panes and borders
# ---------------------------------------------------------------------------

#__draw_pane [*, c:MuxClient | p:MuxPane] -> [*]
# Its rows, as much of them as is seen.
word __draw_pane
    let c_:MuxClient p:MuxPane in
        p.vt@ let v:VT in
            c_ mux_view_row p.row@ + c_.top@ - p.col@ c_.side@ - let row0 col0 in
                # the columns of it that are on the screen
                col0 neg 0 max p.cols@ c_.cols@ col0 - min let from to in
                    to from <= if ret end
                    c_.m@ let m:Mux in
                        p.copy@ if p.cols@ cells halloc m p.w@ MuxOpt.mode_style mux_w_text 0 mux_attr m p.w@ MuxOpt.copy_mode_match_style mux_w_text 0 mux_attr else 0 0 0 end
                    end let line marked found in
                        p.copy@ if p mux_copy_hits end
                        p.rows@ for r in
                            row0 r + let row in
                                row c_ mux_view_row >= row c_ mux_view_row c_ mux_view_rows + < and if
                                    p.copy@ if
                                        p r line p.cols@ mux_copy_cells let n in
                                            p.cols@ n - for i in line n i + cells + __BLANK ! end
                                        end
                                        p r line marked found mux_copy_marks
                                        line
                                    else v r vt_row_cells end let src in
                                        c_ row col0 from + __back let dst in
                                            dst src from cells + to from - cells memcpy 2drop
                                            # (a wide character cut in half is a blank)
                                            dst @ 0xffffffff band 0 == if dst dst @ __BLANK bor ! end
                                            to p.cols@ < if
                                                src to cells + @ 0xffffffff band 0 == if
                                                    dst to from - 1 - cells + let e in e e @ 0xffffffff00000000 band __BLANK bor ! end
                                                end
                                            end
                                            v vt_reversed? if
                                                to from - for i in dst i cells + let q in q @ 0x8000000000000000 band not if q q @ VT_REVERSE 32 shl bxor ! end end end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        line if
                            line hfree
                            # where in the history that is, in the corner
                            p mux_copy_place let t:str in
                                t.len 0 > t.len p.cols@ <= and row0 c_ mux_view_row >= and row0 c_ mux_view_row c_ mux_view_rows + < and if
                                    col0 p.cols@ + t.len - let at in at 0 >= if c_ row0 at at t.len + c_.cols@ min marked t mux_put drop end end
                                end
                                t str_free
                            end
                        end
                    end
                end
            end
        end
    end
end

#__line_glyph [* | sides:int] -> [* | cp:int]
# A border's character by the sides it goes on to: 1 up, 2 down, 4 left, 8
# right.
word __line_glyph
    match
        [1 | 2 | 3] => 0x2502
        [4 | 8 | 12] => 0x2500
        [5] => 0x2518
        [6] => 0x2510
        [9] => 0x2514
        [10] => 0x250c
        [7] => 0x2524
        [11] => 0x251c
        [13] => 0x2534
        [14] => 0x252c
        [_] => 0x253c
    end
end

#__border? [*, w:MuxWindow, row:int | col:int] -> [* | flag:flag]
word __border? let w:MuxWindow r k in w.root@ r k mux_at nip 0 >= end end

#__near? [*, p:MuxPane, row:int | col:int] -> [* | flag:flag]
# Whether the place is on the pane's border.
word __near?
    let p:MuxPane r k in
        r p.row@ 1 - >= r p.row@ p.rows@ + <= and k p.col@ 1 - >= and k p.col@ p.cols@ + <= and
    end
end

#__draw_borders [*, c:MuxClient, w:MuxWindow | n:MuxNode] -> [*]
# The lines between the kids of a branch, and of those in it.
word __draw_borders
    let c_:MuxClient w:MuxWindow n:MuxNode in
        n.kids@ 0 == if ret end
        w mux_mux let m:Mux in
            m w MuxOpt.pane_border_style mux_w_text 0 mux_attr m w MuxOpt.pane_active_border_style mux_w_text 0 mux_attr
            w.active@ as MuxPane w.panes@ da_len 2 == let plain bright active:MuxPane two in
                n mux_kids for i in
                    n i mux_kid let k:MuxNode in
                        i n mux_kids 1 - < if
                            n.kind@ MUX_ROWS == if n.cols@ else n.rows@ end for j in
                                n.kind@ MUX_ROWS == if k.row@ k.rows@ + n.col@ j + else n.row@ j + k.col@ k.cols@ + end let r col in
                                    w r 1 - col __border? 1 band w r 1 + col __border? if 2 bor end
                                    w r col 1 - __border? if 4 bor end w r col 1 + __border? if 8 bor end let sides in
                                        sides 0 == if n.kind@ MUX_ROWS == if 4 else 1 end sides! end
                                        two if
                                            # (half of the line for each of the two: which one is active is seen)
                                            n.kind@ MUX_ROWS == if col n.cols@ 2 / < else r n.rows@ 2 / < end
                                            n 0 mux_kid MuxNode.pane@ active == ==
                                        else active r col __near? end if bright else plain end let attr in
                                            r c_.top@ - col c_.side@ - let row at in
                                                row c_ mux_view_rows u< at c_.cols@ u< and if
                                                    c_ row c_ mux_view_row + at __back sides __line_glyph attr 32 shl bor !
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        c_ w k __draw_borders
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The status line
# ---------------------------------------------------------------------------

#__window_list [*, c:MuxClient, who:MuxWho | s:MuxSession] -> [* | list:str]
# The windows' names as one styled text (a new string), where each starts and
# ends in it in c.tabs.
word __window_list
    let c_:MuxClient who:MuxWho s:MuxSession in
        c_.m@ s.cur@ 128 strbuf_new 0 let m:Mux now sb at in
            c_.tabs@ da_clear drop
            s.windows@ da_len for i in
                s i mux_window_at let w:MuxWindow in
                    i if
                        w MuxOpt.window_status_separator mux_w_text let gap:str in sb gap strbuf_append sb! at gap mux_styled_width + at! end
                    end
                    w who.w! w.active@ as MuxPane who.p!
                    w w now == if MuxOpt.window_status_current_style
                    elif w.bell@ if MuxOpt.window_status_bell_style
                    elif w.activity@ if MuxOpt.window_status_activity_style
                    else MuxOpt.window_status_style end mux_w_text let style:str in
                        style.len if sb "#[" strbuf_append style strbuf_append ']' strbuf_append_char sb! end
                        who w w now == if MuxOpt.window_status_current_format else MuxOpt.window_status_format end mux_w_text 1 mux_format let t:str in
                            t mux_styled_width let width in
                                c_.tabs@ w.id@ da_push at da_push at width + da_push c_.tabs!
                                at width + at!
                            end
                            sb t strbuf_append "#[default]" strbuf_append sb!
                            t str_free
                        end
                    end
                end
            end
            sb strbuf_detach
        end
    end
end

#__draw_status [* | c:MuxClient] -> [*]
word __draw_status
    let c_:MuxClient in
        c_ mux_status_rows not if ret end
        c_.m@ c_.s@ c_ mux_window_of let m:Mux s:MuxSession now:MuxWindow in
            c_ mux_status_row m s MuxOpt.status_style mux_s_text 0 mux_attr let row attr in
                c_ row 0 c_.cols@ attr mux_fill
                MuxWho.size halloc as MuxWho let who:MuxWho in
                    m who.m! c_ who.c! s who.s!
                    c_ who s __window_list
                    now who.w! now.active@ as MuxPane who.p!
                    who s MuxOpt.status_left mux_s_text 1 mux_format who s MuxOpt.status_right mux_s_text 1 mux_format let list:str left:str right:str in
                        left mux_styled_width s MuxOpt.status_left_length mux_s_number min c_.cols@ min
                        right mux_styled_width s MuxOpt.status_right_length mux_s_number min list mux_styled_width let lw rw width in
                            c_.cols@ lw - rw < if 0 rw! end
                            c_.cols@ lw - rw - lw let room start in
                                width room <= if
                                    s MuxOpt.status_justify mux_s_number match
                                        [1] => start room width - 2 / + start!
                                        [2] => start room width - + start!
                                    end
                                else
                                    # moved so far that the one shown is seen
                                    c_.tabs@ da_len 3 / for i in
                                        c_.tabs@ i 3 * da_get now.id@ == if start c_.tabs@ i 3 * 2 + da_get room - 0 max - start! end
                                    end
                                end
                                c_ row start lw room + attr list mux_put_styled drop
                                c_.tabs@ da_len 3 / for i in
                                    c_.tabs@ i 3 * 1 + over i 3 * 1 + da_get start + lw max da_set_at
                                    c_.tabs@ i 3 * 2 + over i 3 * 2 + da_get start + lw room + min da_set_at
                                end
                            end
                            c_ row 0 lw attr mux_fill
                            c_ row 0 lw attr left mux_put_styled drop
                            rw if c_ row c_.cols@ rw - c_.cols@ attr right mux_put_styled drop end
                        end
                        list str_free left str_free right str_free
                    end
                    who hfree
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  What lies over it
# ---------------------------------------------------------------------------

# Digits of 3 by 5, a bit for each cell, the upper left one first.
#__digit_bits [* | digit:int] -> [* | bits:int]
word __digit_bits
    match
        [0] => 0x7b6f
        [1] => 0x2492
        [2] => 0x73e7
        [3] => 0x73cf
        [4] => 0x5bc9
        [5] => 0x79cf
        [6] => 0x79ef
        [7] => 0x7249
        [8] => 0x7bef
        [_] => 0x7bcf
    end
end

#__draw_numbers [*, c:MuxClient | w:MuxWindow] -> [*]
# Each pane's number over it, large where there is room.
word __draw_numbers
    let c_:MuxClient w:MuxWindow in
        w.panes@ da_len for i in
            w i mux_pane_at let p:MuxPane in
                p.shown@ if
                    p mux_pane_number int>str str_copy let text:str in
                        c_ mux_view_row p.row@ + c_.top@ - p.col@ c_.side@ - w.active@ p == if 2 else 5 end let row col color in
                            p.rows@ 6 >= p.cols@ text.len 7 * 2 + >= and if
                                row p.rows@ 5 - 2 / + row! col p.cols@ text.len 7 * 1 - - 2 / + col!
                                text.len for k in
                                    text.ptr k + u8@ '0' - __digit_bits let bits in
                                        15 for b in
                                            bits 14 b - shr 1 band if
                                                row b 3 / + col k 7 * + b 3 % 2 * + let r at in
                                                    c_ r at at 2 + color 9 shl mux_fill
                                                end
                                            end
                                        end
                                    end
                                end
                            else
                                c_ row p.rows@ 2 / + col p.cols@ text.len - 2 / + dup text.len + color text mux_put drop
                            end
                        end
                        text str_free
                    end
                end
            end
        end
    end
end

#__draw_input [*, c:MuxClient | row:int] -> [* | col:int]
# The question and what was typed: where the cursor is.
word __draw_input
    let c_:MuxClient row in
        c_.m@ let m:Mux in
            m c_ MuxOpt.message_style mux_c_text 0 mux_attr let attr in
                c_ row 0 c_.cols@ attr mux_fill
                c_ row 0 c_.cols@ attr c_.text@ mux_put
                c_.input@ tui_input_text c_.input@ tui_input_cursor let from text:str at in
                    # (the end of a long one is seen)
                    text.ptr at str_width let before in
                        0 let skip in
                            while before skip - from + c_.cols@ >= do skip 1 + skip! end
                            text skip neg text str_width + neg mux_cut_width text!
                            c_ row from c_.cols@ attr text mux_put drop
                            from before skip - +
                        end
                    end
                end
            end
        end
    end
end

#__draw_lines [*, c:MuxClient | top:int] -> [*]
# Lines of text (c.text, the help; or the tree's), the one at c.at marked.
word __draw_lines
    let c_:MuxClient rows in
        c_.m@ c_ mux_view_row let m:Mux first in
            c_.text@ '\n' split_char let l in
                m c_ mux_window_of MuxOpt.mode_style mux_w_text 0 mux_attr let marked in
                    c_.at@ c_.scroll@ rows + >= if c_.at@ rows - 1 + c_.scroll! end
                    c_.at@ c_.scroll@ < if c_.at@ c_.scroll! end
                    rows for i in
                        c_.scroll@ i + let k in
                            k c_.at@ == c_.over@ MuxOver.tree == and if marked else 0 end let attr in
                                c_ first i + 0 c_.cols@ attr mux_fill
                                k l strlist_len < if c_ first i + 0 c_.cols@ attr l k strlist_get mux_put_styled drop end
                            end
                        end
                    end
                end
                l strlist_free
            end
        end
    end
end

#mux_menu_place [* | c:MuxClient] -> [*, row:int, col:int, rows:int | cols:int]
# Where the menu is, with the lines around it.
word mux_menu_place
    let c_:MuxClient in
        c_.list@ strlist_len 3 / 2 + c_.text@ str_width 2 + let rows cols in
            rows 2 - for i in
                c_.list@ i 3 * strlist_get let name:str in 0 as MuxClient 0 0 10000 0 name mux_put_styled end
                c_.list@ i 3 * 1 + strlist_get str_width let k in k if k 3 + + end end
                cols max cols!
            end
            cols 4 + c_.cols@ min cols!
            c_.menu_row@ 0 < if c_.rows@ rows - 2 / c_.cols@ cols - 2 / else c_.menu_row@ c_.menu_col@ end let row col in
                row c_.rows@ rows - min 0 max col c_.cols@ cols - min 0 max rows cols
            end
        end
    end
end

#__draw_menu [* | c:MuxClient] -> [*]
word __draw_menu
    let c_:MuxClient in
        c_ mux_menu_place c_.m@ c_ mux_window_of MuxOpt.mode_style mux_w_text 0 mux_attr let row col rows cols marked in
            col cols + let end_ in
                rows for i in
                    row i + let r in
                        c_ r col end_ 0 mux_fill
                        0 let line in
                            i 0 == i rows 1 - == or if 1 line! else c_.list@ i 1 - 3 * strlist_get nip 0 == line! end
                            line if
                                cols for k in
                                    c_ r col k + end_ 0
                                    k 0 == if i 0 == if "┌" elif i rows 1 - == if "└" else "├" end
                                    elif k cols 1 - == if i 0 == if "┐" elif i rows 1 - == if "┘" else "┤" end
                                    else "─" end mux_put drop
                                end
                                i 0 == c_.text@ nip 0 != and if c_ r col 2 + end_ 1 - 0 c_.text@ mux_put_styled drop end
                            else
                                c_ r col end_ 0 "│" mux_put drop
                                i 1 - c_.at@ == if marked else 0 end let attr in
                                    c_ r col 1 + end_ 1 - attr mux_fill
                                    c_ r col 2 + end_ 1 - attr c_.list@ i 1 - 3 * strlist_get mux_put_styled drop
                                    c_.list@ i 1 - 3 * 1 + strlist_get let key:str in
                                        key.len if
                                            end_ 4 - key str_width - let at in
                                                c_ r c_ r at end_ 1 - attr "(" mux_put end_ 1 - attr key mux_put let at in c_ r at end_ 1 - attr ")" mux_put drop end
                                            end
                                        end
                                    end
                                end
                                c_ r end_ 1 - end_ 0 "│" mux_put drop
                            end
                        end
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The bytes for the terminal
# ---------------------------------------------------------------------------

#__say [*, c:MuxClient | s:str] -> [*]
word __say let c_:MuxClient s:str in c_.out@ s strbuf_append c_.out! end end

#__say_int [*, c:MuxClient | n:int] -> [*]
word __say_int let c_:MuxClient n in c_.out@ n strbuf_append_int c_.out! end end

#__near_16 [* | index:int] -> [* | n:int]
# The one of the 16 colours that is nearest to one of the 256.
word __near_16
    let i in
        i 16 < if i ret end
        i 232 >= if i 232 - let g in g 6 < if 0 elif g 14 < if 8 elif g 20 < if 7 else 15 end end ret end
        i 16 - let k in
            k 36 / k 6 / 6 % k 6 % let r g b in
                r g max b max let most in
                    most 2 < if 0 ret end
                    r most 2 / > if 1 else 0 end g most 2 / > if 2 else 0 end + b most 2 / > if 4 else 0 end + most 4 >= if 8 else 0 end +
                end
            end
        end
    end
end

#__say_color [*, c:MuxClient, color:int | base:int] -> [*]
# `;38;5;N` and its kind (base 30, the background 40), as far as the terminal
# has it.
word __say_color
    let c_:MuxClient color base in
        color 0 == if ret end
        color VT_RGB band if
            c_.colors@ 256 > if
                c_ ";" __say c_ base 8 + __say_int c_ ";2;" __say
                c_ color 16 shr 255 band __say_int c_ ";" __say c_ color 8 shr 255 band __say_int c_ ";" __say c_ color 255 band __say_int
                ret
            end
            color 0xffffff band vt_nearest_color 1 + color!
        end
        color 1 - let i in
            i 16 >= c_.colors@ 256 < and if i __near_16 i! end
            c_ ";" __say
            i 8 < if c_ base i + __say_int
            elif i 16 < if c_ base 52 + i + __say_int
            else c_ base 8 + __say_int c_ ";5;" __say c_ i __say_int end
        end
    end
end

#__say_attr [*, c:MuxClient | attr:int] -> [*]
# The terminal set to write cells with that attribute.
word __say_attr
    let c_:MuxClient attr in
        attr c_.attr@ == if ret end
        attr c_.attr!
        VtStyle.size halloc as VtStyle let s:VtStyle in
            c_.m@ Mux.pool@ attr s vt_attr_style
            s.attr@ let a in
                c_ "\e[0" __say
                a VT_BOLD band if c_ ";1" __say end
                a VT_DIM band if c_ ";2" __say end
                a VT_ITALIC band if c_ ";3" __say end
                a VT_UNDERLINE band if
                    a VT_UNDERLINE_MASK band 27 shr let kind in
                        # (the kinds of it, and its colour, only where 24-bit colours say it is a new terminal)
                        kind c_.colors@ 256 > and if c_ ";4:" __say c_ kind __say_int else c_ ";4" __say end
                    end
                end
                a VT_BLINK band if c_ ";5" __say end
                a VT_REVERSE band if c_ ";7" __say end
                a VT_HIDDEN band if c_ ";8" __say end
                a VT_STRIKE band if c_ ";9" __say end
                a VT_OVERLINE band if c_ ";53" __say end
            end
            c_.colors@ if
                c_ s.fg@ 30 __say_color c_ s.bg@ 40 __say_color
                s.line@ c_.colors@ 256 > and if
                    s.line@ VT_RGB band if
                        c_ ";58:2::" __say c_ s.line@ 16 shr 255 band __say_int c_ ":" __say c_ s.line@ 8 shr 255 band __say_int c_ ":" __say c_ s.line@ 255 band __say_int
                    else c_ ";58:5:" __say c_ s.line@ 1 - __say_int end
                end
            end
            c_ "m" __say
            s.link@ c_.link@ != if
                s.link@ c_.link!
                # (the number holds the parts of one link together)
                s.link@ if c_ "\e]8;id=" __say c_ s.link@ __say_int c_ ";" __say c_ c_.m@ Mux.pool@ s.link@ vt_link __say else c_ "\e]8;;" __say end
                c_ "\e\\" __say
            end
            s hfree
        end
    end
end

#__say_goto [*, c:MuxClient, row:int | col:int] -> [*]
# The terminal's cursor put there.
word __say_goto
    let c_:MuxClient r k in
        r c_.row@ == if
            k c_.col@ == if ret end
            k c_.col@ > if c_ "\e[" __say k c_.col@ - let n in n 1 > if c_ n __say_int end end c_ "C" __say k c_.col! ret end
            k 0 == if c_ "\r" __say 0 c_.col! ret end
        end
        c_ "\e[" __say c_ r 1 + __say_int c_ ";" __say c_ k 1 + __say_int c_ "H" __say
        r c_.row! k c_.col!
    end
end

#__write_row [*, c:MuxClient | row:int] -> [*]
# The cells of the row that the terminal has not.
word __write_row
    let c_:MuxClient r in
        c_ r 0 __back c_.front@ r c_.cols@ * cells + c_.cols@ let back front cols in
            back front cols cells memeq if ret end
            # from here on the row is blank, as erasing leaves it
            cols let end_ in
                while end_ 0 > if back end_ 1 - cells + @ __BLANK == else 0 end do end_ 1 - end_! end
                0 let k in
                    while k cols < do
                        back k cells + @ let cell_ in
                            cell_ front k cells + @ == if k 1 + k! continue end
                            k end_ >= cols k - 4 > and if
                                c_ r k __say_goto c_ 0 __say_attr c_ "\e[K" __say
                                cols k - for i in front k i + cells + __BLANK ! end
                                ret
                            end
                            # (of a wide character both halves)
                            cell_ 0xffffffff band 0 == k 0 > and if k 1 - k! back k cells + @ cell_! end
                            k 1 + cols < if back k 1 + cells + @ 0xffffffff band 0 == else 0 end if 2 else 1 end let w in
                                # what lies between and is the same is written again when that is shorter
                                r c_.row@ == k c_.col@ - let same gap in
                                    same gap 0 > and gap 4 < and if
                                        1 let plain in
                                            gap for i in back c_.col@ i + cells + @ let b in b 32 shr c_.attr@ == b 0xffffffff band dup 32 >= swap 127 < and and not if 0 plain! end end end
                                            plain if gap for i in c_.out@ back c_.col@ i + cells + @ 0xff band strbuf_append_char c_.out! end k c_.col! end
                                        end
                                    end
                                end
                                c_ r k __say_goto
                                c_ cell_ 32 shr __say_attr
                                c_.out@ c_.m@ Mux.pool@ cell_ vt_append_char c_.out!
                                back k cells + @ front k cells + swap !
                                w 2 == if back k 1 + cells + @ front k 1 + cells + swap ! end
                                k w + k! k c_.col!
                                # terminals do not agree on where the cursor is after some
                                cell_ 0xffffffff band 0x80000000 >= k cols >= or if -1 c_.row! end
                            end
                        end
                    end
                end
            end
        end
    end
end

#__same_row? [*, c:MuxClient, front_row:int | back_row:int] -> [* | flag:flag]
word __same_row?
    let c_:MuxClient f b in
        c_.front@ f c_.cols@ * cells + c_ b 0 __back c_.cols@ cells memeq
    end
end

#__blank_row? [*, c:MuxClient | row:int] -> [* | flag:flag]
word __blank_row?
    let c_:MuxClient r in
        c_ r 0 __back let p in p @ __BLANK == c_.cols@ 1 > and if p p 8 + c_.cols@ 1 - cells memeq else p @ __BLANK == end end
    end
end

#__scroll [* | c:MuxClient] -> [*]
# Rows of the window that are all some lines higher than they were: the
# terminal moves them, which is much shorter than writing them.
word __scroll
    let c_:MuxClient in
        c_ mux_view_row c_ mux_view_row c_ mux_view_rows + 1 - let a b in
            while a b < if c_ a a __same_row? else 0 end do a 1 + a! end
            while a b < if c_ b b __same_row? else 0 end do b 1 - b! end
            b a - 4 < if ret end
            # a row with something in it, and where it was
            0 let by in
                a let r in
                    while r b < if c_ r __blank_row? else 0 end do r 1 + r! end
                    b r - for i in
                        by 0 == if c_ r i + 1 + r __same_row? if i 1 + by! end end
                    end
                end
                by 0 == if ret end
                0 0 let moved still in
                    b a - 1 + by - for i in
                        c_ a i + by + a i + __same_row? if moved 1 + moved! end
                        c_ a i + a i + __same_row? if still 1 + still! end
                    end
                    moved still - 3 < if ret end
                end
                c_ 0 __say_attr
                c_ "\e[" __say c_ a 1 + __say_int c_ ";" __say c_ b 1 + __say_int c_ "r\e[" __say
                c_ by __say_int c_ "S\e[r" __say
                -1 c_.row!
                c_.front@ a c_.cols@ * cells + let p in
                    p p by c_.cols@ * cells + b a - 1 + by - c_.cols@ * cells memmove
                    p b a - 1 + by - c_.cols@ * cells + by c_.cols@ * __blank_cells
                end
            end
        end
    end
end

#__mouse_wanted [*, c:MuxClient | w:MuxWindow] -> [* | mode:int]
# What the terminal should tell of the mouse: presses and drags, all moves for
# a program that wants them.
word __mouse_wanted
    let c_:MuxClient w:MuxWindow in
        c_ MuxOpt.mouse mux_c_number not if 0 ret end
        w.active@ MuxPane.vt@ vt_mouse 1003 == if 1003 else 1002 end
    end
end

#__write_modes [*, c:MuxClient | w:MuxWindow] -> [*]
word __write_modes
    let c_:MuxClient w:MuxWindow in
        c_ w __mouse_wanted let mode in
            mode c_.mouse@ != if
                c_.mouse@ if c_ "\e[?" __say c_ c_.mouse@ __say_int c_ "l" __say end
                mode if c_ "\e[?" __say c_ mode __say_int c_ "h\e[?1006h" __say else c_ "\e[?1006l" __say end
                mode c_.mouse!
            end
        end
        c_ MuxOpt.set_titles mux_c_number if
            MuxWho.size halloc as MuxWho let who:MuxWho in
                c_.m@ who.m! c_ who.c! c_.s@ who.s! w who.w! w.active@ as MuxPane who.p!
                who c_ MuxOpt.set_titles_string mux_c_text 0 mux_format mux_clean_line let t:str in
                    t c_.title@ streq not if
                        c_ "\e]2;" __say c_ t __say c_ "\e\\" __say
                        c_ MuxClient.title.addr t mux_reset_str
                    end
                    t str_free
                end
                who hfree
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  A picture
# ---------------------------------------------------------------------------

#mux_compose [* | c:MuxClient] -> [*, row:int, col:int | shape:int]
# The back grid as it should be now, and the cursor: its place (-1: hidden)
# and its shape.
word mux_compose
    let c_:MuxClient in
        c_ mux_window_of let w:MuxWindow in
            w 0 == if c_.back@ c_.rows@ c_.cols@ * __blank_cells -1 -1 0 ret end
            w.active@ as MuxPane c_ mux_view_row c_ mux_view_rows c_.top@ c_.side@ let p:MuxPane first rows top side in
                # of a window that is larger the part with the cursor
                p.copy@ if p mux_copy_cursor else p.vt@ vt_cursor end p.vt@ vt_cursor_shape let r k shape in
                    w.rows@ rows <= if 0 c_.top! else
                        p.row@ r + let y in
                            y c_.top@ < if y c_.top! end y c_.top@ rows + >= if y rows - 1 + c_.top! end
                            c_.top@ w.rows@ rows - min c_.top!
                        end
                    end
                    w.cols@ c_.cols@ <= if 0 c_.side! else
                        p.col@ k + let x in
                            x c_.side@ < if x c_.cols@ 2 / - 0 max c_.side! end x c_.side@ c_.cols@ + >= if x c_.cols@ 2 / - c_.side! end
                            c_.side@ w.cols@ c_.cols@ - min c_.side!
                        end
                    end
                    # and around one that is smaller dots
                    rows for i in
                        w.rows@ c_.top@ - i <= if c_ first i + 0 c_.cols@ 0 __dots
                        elif w.cols@ c_.cols@ < if c_ first i + w.cols@ c_.cols@ 0 __dots end
                    end
                    w.panes@ da_len for i in
                        w i mux_pane_at let q:MuxPane in
                            q.shown@ if
                                # (one that is held back stays as it was, for a while)
                                q.held_since@ if
                                    c_.m@ Mux.now@ q.held_since@ - MUX_HELD_NS < c_.all@ not and c_.seen@ c_.m@ Mux.changes@ == and
                                    c_.top@ top == and c_.side@ side == and q.copy@ 0 == and
                                else 0 end
                                if else c_ q __draw_pane end
                            end
                        end
                    end
                    w.zoom@ if else c_ w w.root@ __draw_borders end
                    p.copy@ 0 == if p.vt@ vt_cursor_shown? not if -1 r! end end
                    r 0 >= if first p.row@ + r + c_.top@ - r! p.col@ k + c_.side@ - k! end
                    c_ __draw_status
                    c_.over@ match
                        [MuxOver.message] =>
                            c_ mux_status_row c_.m@ c_ MuxOpt.message_style mux_c_text 0 mux_attr let row attr in
                                c_ row 0 c_.cols@ attr mux_fill
                                c_ row 0 c_.cols@ attr c_.text@ mux_put drop
                            end
                        [MuxOver.prompt | MuxOver.confirm] =>
                            c_ mux_status_row let row in c_ row __draw_input k! row r! 0 shape! end
                        [MuxOver.numbers] => c_ w __draw_numbers
                        [MuxOver.tree | MuxOver.help] => c_ rows __draw_lines -1 r!
                        [MuxOver.menu] => c_ __draw_menu -1 r!
                        [MuxOver.nothing] =>
                    end
                    r k shape
                end
            end
        end
    end
end

#mux_draw [* | c:MuxClient] -> [*]
# The bytes that make the terminal show what there is now, put after those in
# c.out.
word mux_draw
    let c_:MuxClient in
        c_ mux_compose let r k shape in
            c_.out@ strbuf_len let from in
                c_.all@ if
                    c_ "\e[r\e]8;;\e\\\e[0m\e[H\e[2J" __say
                    c_.front@ c_.rows@ c_.cols@ * __blank_cells
                    0 c_.attr! 0 c_.link! 0 c_.row! 0 c_.col! -1 c_.shown! -1 c_.shape!
                    0 c_.all!
                else
                    c_ __scroll
                end
                c_.rows@ for i in c_ i __write_row end
                # a longer one is shown at once, without its cursor running about
                c_.out@ strbuf_len from - 64 > if
                    c_.out@ from "\e[?2026h\e[?25l" strbuf_insert "\e[?2026l" strbuf_append c_.out!
                    0 c_.shown!
                end
                r 0 >= r c_.rows@ < and k c_.cols@ u< and if
                    c_ r k __say_goto
                    shape c_.shape@ != if c_ "\e[" __say c_ shape __say_int c_ " q" __say shape c_.shape! end
                    c_.shown@ 1 != if c_ "\e[?25h" __say 1 c_.shown! end
                else
                    c_.shown@ 0 != if c_ "\e[?25l" __say 0 c_.shown! end
                end
            end
        end
        c_ mux_window_of let w:MuxWindow in
            w if c_ w __write_modes w.changes@ c_.seen_window! end
            w c_.window!
        end
        c_.m@ let m:Mux in m.changes@ c_.seen! m.now@ c_.drawn! end
    end
end

#mux_stale? [* | c:MuxClient] -> [* | flag:flag]
# Whether something changed that it shows.
word mux_stale?
    let c_:MuxClient in
        c_ mux_window_of let w:MuxWindow in
            c_.all@ c_.seen@ c_.m@ Mux.changes@ != or w c_.window@ != or
            w if w.changes@ c_.seen_window@ != or end
        end
    end
end

#mux_client_text [* | c:MuxClient] -> [* | s:str]
# Its screen as text, a line for each row, blanks at the ends left out (a new
# string).
word mux_client_text
    let c_:MuxClient in
        c_ mux_compose drop 2drop
        1024 strbuf_new let sb in
            c_.rows@ for r in
                sb strbuf_len let from in
                    c_.cols@ for k in sb c_.m@ Mux.pool@ c_ r k __back @ vt_append_char sb! end
                    while sb strbuf_len from > if sb strbuf_data sb strbuf_len 1 - + u8@ ' ' == else 0 end do sb dup strbuf_len 1 - strbuf_truncate sb! end
                    sb '\n' strbuf_append_char sb!
                end
            end
            sb strbuf_detach
        end
    end
end
