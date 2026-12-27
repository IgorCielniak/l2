# mux_copy - a pane's copy mode: looking at what scrolled away (`l2 mux`,
# libs/mux.sl)
#
#   p mux_copy_start
#   p "page-up" "" mux_copy_do drop           # by tmux's names (send-keys -X)
#   p row cells max mux_copy_cells            # what the pane shows then
#   p mux_copy_text                           # what is selected
#   p mux_copy_end
#
# Lines have numbers that go on for ever: those of the history as libs/vt.sl
# counts them (vt_history_end), the screen's after them.  So the view stays on
# its lines while the program writes more.

import stdlib.sl
import short_circuit.sl
import hma.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import unicode.sl
import ./vt.sl
import ./mux.sl

const __LINE_ROOM 16384         # so many cells of a line are looked at together
const __NO_END 0x7fffffffffffffff  # after every place


#mux_copy [* | p:MuxPane] -> [* | y:MuxCopy]
inline word mux_copy MuxPane.copy@ as MuxCopy end

#mux_line_first [* | p:MuxPane] -> [* | line:int]
# The number of the oldest line there is.
word mux_line_first let p:MuxPane in p.vt@ vt_history p.vt@ vt_history_end swap - end end

#mux_line_last [* | p:MuxPane] -> [* | line:int]
# That of the screen's last row.
word mux_line_last let p:MuxPane in p.vt@ vt_history drop p.vt@ vt_history_end p.rows@ + 1 - end end

#mux_line_cells [*, p:MuxPane, line:int, cells_:ptr | max:int] -> [* | n:int]
# The cells of a line, by its number, up to max of them; blanks at the end of a
# line of the history are not counted.
word mux_line_cells
    let p:MuxPane line cells_ max_ in
        p.vt@ vt_history p.vt@ vt_history_end let n end_ in
            line end_ < if
                line end_ n - - let i in i 0 < if 0 else p.vt@ i cells_ max_ vt_history_row end end
            else
                line end_ - let r in
                    r p.rows@ >= if 0 ret end
                    max_ p.cols@ min let count in cells_ p.vt@ r vt_row_cells count 8 * memcpy 2drop count end
                end
            end
        end
    end
end

#mux_line_goes_on? [*, p:MuxPane | line:int] -> [* | flag:flag]
# Whether the line was too long for the width and goes on in the next one.
word mux_line_goes_on?
    let p:MuxPane line in
        p.vt@ vt_history p.vt@ vt_history_end let n end_ in
            line end_ < if line end_ n - - let i in i 0 < if 0 else p.vt@ i vt_history_wrapped? end end
            else line end_ - let r in r p.rows@ < if p.vt@ r vt_row_wrapped? else 0 end end end
        end
    end
end

#mux_line_flags [*, p:MuxPane | line:int] -> [* | flags:int]
# What the shell said of the line (VT_ROW_PROMPT, VT_ROW_OUTPUT).
word mux_line_flags
    let p:MuxPane line in
        p.vt@ vt_history p.vt@ vt_history_end let n end_ in
            line end_ < if line end_ n - - let i in i 0 < if 0 else p.vt@ i vt_history_flags end end
            else line end_ - let r in r p.rows@ < if p.vt@ r vt_row_flags else 0 end end end
        end
    end
end

#mux_append_line [*, sb:ptr, p:MuxPane, line:int | styled:flag] -> [* | sb:ptr]
# The text of a line, without the blanks at its end; with its colours as
# escape sequences.
word mux_append_line
    let sb p:MuxPane line styled in
        p.cols@ 8 * 8 + halloc p.w@ mux_mux Mux.pool@ let buf pool:VtPool in
            p line buf p.cols@ mux_line_cells let n in
                while n 0 > and-if buf n 1 - cells + @ dup 0xffffffff band 32 == swap 32 shr 0 == styled not or and end do n 1 - n! end
                0 let attr in
                    n for i in
                        buf i cells + @ let cell in
                            styled cell 32 shr attr != and if
                                cell 32 shr attr!
                                VtStyle.size halloc as VtStyle let style:VtStyle in pool attr style vt_attr_style sb style vt_append_sgr sb! style hfree end
                            end
                            sb pool cell vt_append_char sb!
                        end
                    end
                    attr if sb "\e[0m" strbuf_append sb! end
                end
            end
            buf hfree
        end
        sb
    end
end

#mux_copy_start [* | p:MuxPane] -> [*]
word mux_copy_start
    let p:MuxPane in
        p.copy@ if ret end
        MuxCopy.size halloc dup MuxCopy.size memzero as MuxCopy let y:MuxCopy in
            p.vt@ vt_history drop
            p.vt@ vt_history_end y.top!
            p.vt@ vt_cursor let r c_ in y.top@ r + y.line! c_ y.col! c_ y.want! end
            p.cols@ y.cols! -1 y.mark_line! -1 y.from_line!
            # (what was searched for last goes on in the next copy mode)
            p.w@ mux_mux Mux.find@ str_copy y.find!
            y p.copy!
        end
        p __copy_in p.w@ mux_window_changed
    end
end

#mux_copy_end [* | p:MuxPane] -> [*]
word mux_copy_end
    let p:MuxPane in
        p.copy@ if
            p mux_copy_free
            p.w@ mux_window_changed
        end
    end
end

#__copy_in [* | p:MuxPane] -> [*]
# The cursor on a line there is, the view where the cursor is in it.
word __copy_in
    let p:MuxPane in
        p mux_copy p mux_line_first p mux_line_last let y:MuxCopy first last in
            # at another width the lines have other numbers: as far from the end as before
            y.cols@ p.cols@ != if
                p.cols@ y.cols! last y.below@ - y.line! last y.top_below@ - y.top!
                MuxSelection.none y.sel! -1 y.mark_line! -1 y.from_line!
            end
            y.line@ first max last min y.line!
            y.top@ last p.rows@ - 1 + min first max y.top!
            y.line@ y.top@ < if y.line@ y.top! end
            y.line@ y.top@ p.rows@ + >= if y.line@ p.rows@ - 1 + y.top! end
            y.col@ p.cols@ 1 - min 0 max y.col!
            last y.line@ - y.below! last y.top@ - y.top_below!
        end
    end
end

#mux_copy_cells [*, p:MuxPane, row:int, cells_:ptr | max:int] -> [* | n:int]
# What the row of the view has.
word mux_copy_cells
    let p:MuxPane row cells_ max_ in
        row 0 == if p __copy_in end
        p p mux_copy MuxCopy.top@ row + cells_ max_ mux_line_cells
    end
end

#mux_copy_cursor [* | p:MuxPane] -> [*, row:int | col:int]
# Where the cursor is in the pane.
word mux_copy_cursor let p:MuxPane in p mux_copy let y:MuxCopy in y.line@ y.top@ - y.col@ end end end

#mux_copy_scroll [*, p:MuxPane | by:int] -> [*]
# The view down by lines (up when negative), the cursor staying in its row.
word mux_copy_scroll
    let p:MuxPane by in
        p mux_copy let y:MuxCopy in
            p mux_line_first p mux_line_last p.rows@ - 1 + let first end_ in
                y.top@ by + first max end_ min let top in
                    y.line@ top y.top@ - + y.line!
                    # (at an edge the cursor goes the rest of the way)
                    top y.top@ - by != y.wheel@ not and if y.line@ by + top y.top@ - - y.line! end
                    top y.top!
                    y.wheel@ by 0 > and top end_ >= and y.sel@ MuxSelection.none == and if p mux_copy_end ret end
                end
            end
        end
        p __copy_in p.w@ mux_window_changed
    end
end

# ---------------------------------------------------------------------------
#  Characters and words
# ---------------------------------------------------------------------------

#__room [* | y:MuxCopy] -> [*]
word __room let y:MuxCopy in y.cells@ 0 == if __LINE_ROOM 8 * halloc y.cells! __LINE_ROOM 8 * halloc y.places! end end end

#__first_char [*, p:MuxPane | cell:int] -> [* | cp:int]
# The code point a cell starts with, 0 for the second half of a wide one.
word __first_char
    let p:MuxPane cell in
        cell 0xffffffff band let ch in
            ch 0x80000000 < if ch ret end
            16 strbuf_new p.w@ mux_mux Mux.pool@ cell vt_append_char let sb in sb strbuf_str utf8_decode drop sb strbuf_free end
        end
    end
end

#__char [*, p:MuxPane, line:int | col:int] -> [* | cp:int]
# The character of a place, a blank past the end of the line.
word __char
    let p:MuxPane line col in
        p mux_copy let y:MuxCopy in
            y __room
            p line y.cells@ __LINE_ROOM mux_line_cells col > if p y.cells@ col cells + @ __first_char else 32 end
        end
    end
end

#__used [*, p:MuxPane | line:int] -> [* | n:int]
# The columns of the line up to its last character.
word __used
    let p:MuxPane line in
        p mux_copy let y:MuxCopy in
            y __room
            p line y.cells@ __LINE_ROOM mux_line_cells let n in
                while n 0 > and-if y.cells@ n 1 - cells + @ 0xffffffff band 32 == end do n 1 - n! end
                n
            end
        end
    end
end

#__class [*, p:MuxPane, line:int, col:int | words:flag] -> [* | class:int]
# 0 a blank, 1 one of the option word-separators, 2 another; without `words`
# only blanks and others.
word __class
    let p:MuxPane line col words in
        p line col __char let ch in
            ch 0 == col 0 > and if p line col 1 - __char ch! end
            ch 32 <= ch 0xa0 == or if 0 ret end
            words not if 2 ret end
            8 strbuf_new ch strbuf_append_utf8 let sb in
                p.w@ MuxWindow.s@ MuxOpt.word_separators mux_s_text sb strbuf_str contains? if 1 else 2 end
                sb strbuf_free
            end
        end
    end
end

#__step [*, p:MuxPane | up:flag] -> [*, moved:flag | broken:flag]
# The cursor to the next character, or the one before; broken: the line ended
# between them.
word __step
    let p:MuxPane up in
        p mux_copy let y:MuxCopy in
            up if
                y.col@ 0 > if y.col@ 1 - y.col! 1 0 ret end
                y.line@ p mux_line_first <= if 0 0 ret end
                y.line@ 1 - y.line! p y.line@ __used 1 - 0 max y.col!
                1 p y.line@ mux_line_goes_on? not
            else
                y.col@ 1 + p y.line@ __used < if y.col@ 1 + y.col! 1 0 ret end
                y.line@ p mux_line_last >= if 0 0 ret end
                p y.line@ mux_line_goes_on? not let broken in
                    y.line@ 1 + y.line! 0 y.col! 1 broken
                end
            end
        end
    end
end

#__here [*, p:MuxPane | words:flag] -> [* | class:int]
word __here let p:MuxPane words in p p mux_copy MuxCopy.line@ p mux_copy MuxCopy.col@ words __class end end

#__to_word [*, p:MuxPane | words:flag] -> [*]
# The start of the next word.
word __to_word
    let p:MuxPane words in
        p words __here let from in
            begin
                p 0 __step let moved broken in
                    moved not if ret end
                    p words __here let now in
                        now 0 != now from != broken or and if ret end
                        now 0 == if 0 from! end
                    end
                end
            again
        end
    end
end

#__run [*, p:MuxPane, words:flag | up:flag] -> [*]
# To the last character, or the first, of the word the cursor is in.
word __run
    let p:MuxPane words up in
        p words __here p mux_copy let class y:MuxCopy in
            begin
                y.line@ y.col@ let line col in
                    p up __step let moved broken in
                        moved not if ret end
                        broken if 1 else p words __here class != end if line y.line! col y.col! ret end
                    end
                end
            again
        end
    end
end

#__to_edge [*, p:MuxPane, words:flag | up:flag] -> [*]
# The end of this word, or of the next one when it is there already; up: the
# start of it, or of the one before.
word __to_edge
    let p:MuxPane words up in
        begin
            p up __step drop not if ret end
            p words __here if break end
        again
        p words up __run
    end
end

#__vi? [* | p:MuxPane] -> [* | flag:flag]
# Whether the keys are vi's: the cursor is on a character then, with Emacs's
# it is before one, so that there is a place after the last.
word __vi? MuxPane.w@ MuxOpt.mode_keys mux_w_number end

#__line_end [*, p:MuxPane | line:int] -> [* | col:int]
# The last column the cursor goes to.
word __line_end
    let p:MuxPane line in
        p mux_copy MuxCopy.square@ if p.cols@ 1 - else p line __used p __vi? - 0 max p.cols@ 1 - min end
    end
end

#__blank? [*, p:MuxPane | line:int] -> [* | flag:flag]
word __blank? __used 0 == end

#__word_end [*, p:MuxPane | words:flag] -> [*]
# The end of this word or the next one: on its last character, or after it.
word __word_end
    let p:MuxPane words in
        p __vi? if p words 0 __to_edge ret end
        while p words __here 0 == do p 0 __step drop not if ret end end
        p words 0 __run
        p mux_copy let y:MuxCopy in y.col@ 1 + y.col! end
    end
end

#__paragraph [*, p:MuxPane | by:int] -> [*]
# The next empty line after text, or before it.
word __paragraph
    let p:MuxPane by in
        p mux_copy p mux_line_first p mux_line_last let y:MuxCopy first last in
            2 for i in
                begin
                    y.line@ by + first < y.line@ by + last > or if break end
                    p y.line@ __blank? i == if break end
                    y.line@ by + y.line!
                again
            end
            0 y.col!
        end
    end
end

#__bracket [* | p:MuxPane] -> [*]
# To the bracket that belongs to the next one in the line.
word __bracket
    let p:MuxPane in
        p mux_copy let y:MuxCopy in
            y.line@ y.col@ p y.line@ __used "()[]{}" let line col used all:str in
                begin
                    y.col@ used >= if col y.col! ret end
                    all p y.line@ y.col@ __char index_of_byte let k in
                        k 0 >= if
                            all.ptr k + u8@ all.ptr k 1 bxor + u8@ 0 let this other deep in
                                200000 for
                                    p y.line@ y.col@ __char let ch in
                                        ch this == if deep 1 + deep! elif ch other == if deep 1 - deep! end
                                    end
                                    deep 0 == if ret end
                                    p k 1 band __step drop not if break end
                                end
                                line y.line! col y.col! ret
                            end
                        end
                    end
                    y.col@ 1 + y.col!
                again
            end
        end
    end
end

#__jump [*, p:MuxPane, arg:str, up:flag | before:flag] -> [*]
# To the character given in the line, or just before it; without one to the
# next of the same.
word __jump
    let p:MuxPane arg:str up before in
        p mux_copy let y:MuxCopy in
            arg.len if arg utf8_decode drop y.jump! up y.jump_up! before y.jump_before! end
            y.jump@ 0 == if ret end
            up if -1 else 1 end let by in
                y.col@ by + p y.line@ __used let at used in
                    # (just before one, that one does not count)
                    before arg.len 0 == and if at by + at! end
                    while at used u< and-if p y.line@ at __char y.jump@ != end do at by + at! end
                    at used u< if before if at by - at! end at y.col! end
                end
            end
        end
    end
end

#__prompt [*, p:MuxPane | by:int] -> [*]
# The next line where the shell said that its prompt starts (OSC 133).
word __prompt
    let p:MuxPane by in
        p mux_copy p mux_line_first p mux_line_last let y:MuxCopy first last in
            y.line@ let at in
                begin
                    at by + at!
                    at first < at last > or if ret end
                    p at mux_line_flags VT_ROW_PROMPT band if at y.line! 0 y.col! ret end
                again
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Searching
# ---------------------------------------------------------------------------

#__whole [*, p:MuxPane | line:int] -> [*, n:int | next:int]
# The line that begins in that row, over all rows it goes on in: its cells
# and their places in y.cells and y.places, and the row after it.
word __whole
    let p:MuxPane line in
        p mux_copy let y:MuxCopy in
            y __room
            0 let n in
                begin
                    p line y.cells@ n cells + __LINE_ROOM n - p.cols@ min mux_line_cells let k in
                        k for i in y.places@ n i + cells + line 16 shl i bor ! end
                        n k + n!
                    end
                    p line mux_line_goes_on? n p.cols@ + __LINE_ROOM < and line p mux_line_last < and
                    line 1 + line!
                    not if break end
                again
                n line
            end
        end
    end
end

#__line_start [*, p:MuxPane | line:int] -> [* | line:int]
# The first row of the line that the row belongs to.
word __line_start
    let p:MuxPane line in
        p mux_line_first let first in
            # (a line that goes on for more rows than fit is taken in pieces)
            __LINE_ROOM p.cols@ / for
                line first > if p line 1 - mux_line_goes_on? else 0 end not if line ret end
                line 1 - line!
            end
        end
        line
    end
end

struct __Pattern
    field chars ptr             # code points
    field n i64
    field exact flag            # it has a capital letter: they count
end

#__pattern [* | s:str] -> [* | t:__Pattern]
word __pattern
    let s:str in
        __Pattern.size halloc as __Pattern let t:__Pattern in
            s.len 1 + 8 * halloc t.chars! 0 t.n! 0 t.exact!
            0 let i in
                while i s.len < do
                    s.ptr i + s.len i - utf8_decode let cp used in
                        # (a mark on a letter is in the letter's cell)
                        cp uc_width if t.chars@ t.n@ cells + cp ! t.n@ 1 + t.n! cp uc_lower cp != if 1 t.exact! end end
                        i used + i!
                    end
                end
            end
            t
        end
    end
end

#__pattern_free [* | t:__Pattern] -> [*]
word __pattern_free let t:__Pattern in t.chars@ hfree t hfree end end

#__match [*, p:MuxPane, t:__Pattern, n:int | at:int] -> [* | end:int]
# Whether the n cells of y.cells have it at that index: the index after it, or
# 0.
word __match
    let p:MuxPane t:__Pattern n at in
        p mux_copy MuxCopy.cells@ let from in
            t.n@ for i in
                # (the second half of a wide one is skipped)
                while at n < and-if from at cells + @ 0xffffffff band 0 == end do at 1 + at! end
                at n >= if 0 ret end
                p from at cells + @ __first_char let ch in
                    t.exact@ not if ch 128 < if ch 'A' - 26 u< if ch 32 + ch! end else ch uc_lower ch! end end
                    ch t.chars@ i cells + @ != if 0 ret end
                end
                at 1 + at!
            end
            at
        end
    end
end

#__found_in [*, p:MuxPane, t:__Pattern, n:int, low:int, high:int | last:flag] -> [* | place:int]
# The first or last place where the line in y.cells has it, of those from low
# up to high; -1 for none.
word __found_in
    let p:MuxPane t:__Pattern n low high last in
        p mux_copy t.chars@ @ let y:MuxCopy one in
            # (its first character in both cases, so that most cells are passed quickly)
            t.exact@ if one else one uc_upper end let other in
                n for k in
                    last if n 1 - k - else k end let i in
                        y.cells@ i cells + @ 0xffffffff band let ch in
                            ch one == ch other == or ch 0x80 >= or if
                                y.places@ i cells + @ let at in
                                    at low >= at high < and if p t n i __match if at ret end end
                                end
                            end
                        end
                    end
                end
            end
        end
        -1
    end
end

#__search [*, p:MuxPane, up:flag | here:flag] -> [* | found:flag]
# The cursor to the next place with y.find, or the one before, round the end
# when there is none; here: the cursor's own place is one too.
word __search
    let p:MuxPane up here in
        p mux_copy let y:MuxCopy in
            y.find@ __pattern let t:__Pattern in
                p mux_line_first p mux_line_last y.line@ 16 shl y.col@ bor -1 p y.line@ __line_start let first last from hit start in
                    t.n@ if
                        # the part after the cursor first, then the rest and the cursor's own line
                        2 for round in
                            hit 0 < if
                                round up not and if first elif round if p last __line_start else start end let line in
                                    begin
                                        p line __whole let n next in
                                            round if 0 __NO_END elif up if 0 from here + else from here not + __NO_END end let low high in
                                                p t n low high up __found_in hit!
                                            end
                                            hit 0 >= if break end
                                            round line start == and if break end
                                            up if line first <= if break end p line 1 - __line_start line!
                                            else next last > if break end next line! end
                                        end
                                    again
                                end
                            end
                        end
                    end
                    hit 0 >= if hit 16 shr y.line! hit 0xffff band y.col! end
                    hit 0 >=
                end
                t __pattern_free
            end
        end
    end
end

#mux_copy_hits [* | p:MuxPane] -> [*]
# Which cells of the view belong to a place that was found, for mux_copy_marks.
word mux_copy_hits
    let p:MuxPane in
        p mux_copy let y:MuxCopy in
            y.hits@ if y.hits@ hfree 0 y.hits! end
            y.find@ nip 0 == if ret end
            p.rows@ p.cols@ * halloc dup p.rows@ p.cols@ * memzero y.hits!
            y.find@ __pattern let t:__Pattern in
                p y.top@ __line_start let line in
                    while t.n@ 0 > line y.top@ p.rows@ + < and line p mux_line_last <= and do
                        p line __whole let n next in
                            n for i in
                                y.cells@ i cells + @ 0xffffffff band if
                                    p t n i __match i - 0 max for k in
                                        y.places@ i k + cells + @ let at in
                                            at 16 shr y.top@ - let r in r p.rows@ u< if y.hits@ r p.cols@ * + at 0xffff band + 1 u8! end end
                                        end
                                    end
                                end
                            end
                            next line!
                        end
                    end
                end
                t __pattern_free
            end
        end
    end
end

#__search_new [*, p:MuxPane, what:str, up:flag | here:flag] -> [*]
word __search_new
    let p:MuxPane what:str up here in
        p mux_copy let y:MuxCopy in
            what.len here or if
                y MuxCopy.find.addr what mux_reset_str
                p.w@ mux_mux Mux.find.addr what mux_reset_str
            end
            up y.find_up!
            p up here __search drop
        end
    end
end

#__search_typed [*, p:MuxPane, what:str | up:flag] -> [*]
# For each letter of a search that is being typed: from where it began.
word __search_typed
    let p:MuxPane what:str up in
        p mux_copy let y:MuxCopy in
            y.from_line@ 0 < if y.line@ y.from_line! y.col@ y.from_col!
            else y.from_line@ y.line! y.from_col@ y.col! end
            p what up 1 __search_new
        end
    end
end

# ---------------------------------------------------------------------------
#  Selecting and copying
# ---------------------------------------------------------------------------

#__select [*, y:MuxCopy | kind:MuxSelection] -> [*]
# A selection that starts at the cursor.
word __select let y:MuxCopy kind in kind y.sel! y.line@ y.sel_line! y.col@ y.sel_col! end end

#__bounds [* | p:MuxPane] -> [*, line1:int, col1:int, line2:int | col2:int]
# The selection in order, the last column not in it.
word __bounds
    let p:MuxPane in
        p mux_copy let y:MuxCopy in
            y.sel_line@ y.sel_col@ y.line@ y.col@ let l1 c1 l2 c2 in
                l1 l2 > l1 l2 == c1 c2 > and or if y.line@ l1! y.col@ c1! y.sel_line@ l2! y.sel_col@ c2! end
                y.sel@ MuxSelection.lines == if
                    p l1 __line_start l1! 0 c1!
                    while l2 p mux_line_last < and-if p l2 mux_line_goes_on? end do l2 1 + l2! end
                    p.cols@ c2!
                else
                    y.square@ if y.sel_col@ y.col@ min c1! y.sel_col@ y.col@ max c2! end
                    # (the character under the cursor is in vi's selection, not in Emacs's)
                    p __vi? y.mouse@ or y.sel@ MuxSelection.words == or if
                        c2 1 + c2!
                        c2 p.cols@ < if p l2 c2 __char 0 == if c2 1 + c2! end end
                    end
                end
                l1 c1 l2 c2
            end
        end
    end
end

#__bounds_at [*, y:MuxCopy, line:int, cols:int, line1:int, col1:int, line2:int | col2:int] -> [*, from:int | to:int]
# The columns of a line that are in it.
word __bounds_at
    let y:MuxCopy line cols l1 c1 l2 c2 in
        line l1 < line l2 > or if 0 0 ret end
        y.square@ if c1 c2 else line l1 == if c1 else 0 end line l2 == if c2 else cols end end
    end
end

#mux_copy_text [* | p:MuxPane] -> [* | s:str]
# What is selected, as text (a new string): a line that went over several rows
# in one piece, and no blanks at the end of one.
word mux_copy_text
    let p:MuxPane in
        p mux_copy let y:MuxCopy in
            y.sel@ MuxSelection.none == if "" str_copy ret end
            256 strbuf_new p __bounds let sb l1 c1 l2 c2 in
                y __room
                l2 l1 - 1 + for i in
                    l1 i + let line in
                        p line y.cells@ __LINE_ROOM mux_line_cells y line p.cols@ l1 c1 l2 c2 __bounds_at let n from to in
                            to n min to!
                            p line mux_line_goes_on? y.square@ not and let on in
                                on not if while to from > and-if y.cells@ to 1 - cells + @ 0xffffffff band 32 == end do to 1 - to! end end
                                to from - 0 max for k in sb p.w@ mux_mux Mux.pool@ y.cells@ from k + cells + @ vt_append_char sb! end
                                on not line l2 < and y.sel@ MuxSelection.lines == line l2 == and or if sb '\n' strbuf_append_char sb! end
                            end
                        end
                    end
                end
                sb strbuf_detach
            end
        end
    end
end

#__paint [*, cell:ptr | attr:int] -> [*]
# A cell with another attribute.
inline word __paint 32 shl over @ 0xffffffff band bor ! end

#mux_copy_marks [*, p:MuxPane, row:int, cells_:ptr, selected:int | found:int] -> [*]
# What of the row is selected, or was found, in these attributes (after
# mux_copy_hits: a view's first rows may be none of those that are drawn).
word mux_copy_marks
    let p:MuxPane row to selected found in
        p mux_copy let y:MuxCopy in
            y.hits@ if p.cols@ for i in y.hits@ row p.cols@ * + i + u8@ if to i cells + found __paint end end end
            y.sel@ MuxSelection.none != if
                y y.top@ row + p.cols@ p __bounds __bounds_at let from end_ in
                    end_ p.cols@ min from - 0 max for i in to from i + cells + selected __paint end
                end
            end
            # a wide character has one look, also at the edge of a rectangle
            p.cols@ 1 - for i in
                to i 1 + cells + @ 0xffffffff band 0 == if to i 1 + cells + to i cells + @ 32 shr __paint end
            end
        end
    end
end

#mux_copy_place [* | p:MuxPane] -> [* | text:str]
# What is shown in the corner: the count that was typed, how many lines the
# view is above the end, and of how many (a new string).
word mux_copy_place
    let p:MuxPane in
        p mux_copy let y:MuxCopy in
            y.hidden@ if "" str_copy ret end
            32 strbuf_new y.count@ if y.count@ strbuf_append_int ' ' strbuf_append_char end
            '[' strbuf_append_char p mux_line_last p.rows@ - 1 + y.top@ - strbuf_append_int '/' strbuf_append_char
            p.vt@ vt_history strbuf_append_int ']' strbuf_append_char strbuf_detach
        end
    end
end

#__copied [*, p:MuxPane, text:str, command:str, pipe:flag | more:flag] -> [*]
# A text copied: the first of the buffers, or more at the end of that one; for
# the terminals' clipboards; and as a command's input.
word __copied
    let p:MuxPane text:str command:str pipe more in
        p.w@ mux_mux let m:Mux in
            text.len 0 == if ret end
            more m.buffers@ da_len and if
                m.buffers@ 0 strlist_get text str_cat let all:str in m 0 mux_buffer_drop m all mux_buffer_add all str_free end
            else m text mux_buffer_add end
            p.w@ MuxWindow.s@ m.buffers@ 0 strlist_get mux_clipboard
            pipe if
                command.len 0 == if m MuxOpt.copy_command mux_text command! end
                command.len if m command "" text mux_shell drop end
            end
        end
    end
end

#__select_word [* | p:MuxPane] -> [*]
# The word under the cursor.
word __select_word
    let p:MuxPane in
        p mux_copy let y:MuxCopy in
            p 1 __here if
                p 1 1 __run
                y MuxSelection.words __select 0 y.square!
                p 1 0 __run
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The commands
# ---------------------------------------------------------------------------

#mux_copy_digit [*, p:MuxPane | digit:int] -> [* | taken:flag]
# A digit typed before a command: how often it is to be done.  A 0 is one only
# after another.
word mux_copy_digit
    let p:MuxPane d in
        p mux_copy let y:MuxCopy in
            d 0 == y.count@ 0 == and if 0 ret end
            y.count@ 10 * d + 100000 min y.count!
            p.w@ mux_window_changed
            1
        end
    end
end

#mux_copy_do [*, p:MuxPane, name:str | arg:str] -> [* | known:flag]
# A command of the copy mode, by tmux's name for it; as often as was typed
# before it.
word mux_copy_do
    let p:MuxPane name:str arg:str in
        p mux_copy let y:MuxCopy in
            y 0 == if 1 ret end
            y.count@ 1 max p.rows@ 2 - 1 max p.rows@ 2 / 1 max let n page half in
                0 y.count!
                name "-incremental" ends_with? not if -1 y.from_line! end
                name "copy-" starts_with? name "append-selection" starts_with? or if p name arg __copy_do ret end
                name match
                    ["page-up"] => page n * neg
                    ["page-down"] => page n *
                    ["halfpage-up"] => half n * neg
                    ["halfpage-down"] => half n *
                    ["scroll-up"] => n neg
                    ["scroll-down"] => n
                    ["goto-line"] =>
                        arg parse_int not if drop 0 end p mux_line_last p.rows@ - 1 + swap - y.top!
                        y.top@ y.line! 0
                    [_] => 0
                end let by in
                    by if p by mux_copy_scroll 1 ret end
                end
                name "goto-line" streq not if
                    n for
                        p name arg __copy_step not if 0 ret end
                        p.copy@ 0 == if 1 ret end
                    end
                end
            end
            name "cursor-up" streq name "cursor-down" streq or let vertical in
                # (up and down keep to a column, also over lines that are shorter)
                vertical if y.want@ p y.line@ __line_end min y.col! end
                p __copy_in
                y.col@ 0 > if p y.line@ y.col@ __char 0 == if y.col@ 1 - y.col! end end
                vertical not if y.col@ y.want! end
            end
            p.w@ mux_window_changed
            1
        end
    end
end

#__copy_step [*, p:MuxPane, name:str | arg:str] -> [* | known:flag]
word __copy_step
    let p:MuxPane name:str arg:str in
        p mux_copy let y:MuxCopy in
            name match
                ["cancel"] => p mux_copy_end
                ["cursor-up"] => y.line@ 1 - p mux_line_first max y.line!
                ["cursor-down"] => y.line@ 1 + p mux_line_last min y.line!
                ["cursor-left"] =>
                    y.col@ 0 > if
                        y.col@ 1 - y.col!
                        y.col@ 0 > if p y.line@ y.col@ __char 0 == if y.col@ 1 - y.col! end end
                    else p 1 __step 2drop end
                ["cursor-right"] =>
                    p y.line@ __line_end let end_ in
                        y.col@ end_ < if p y.line@ y.col@ 1 + __char 0 == y.col@ 2 + end_ <= and if 2 else 1 end y.col@ + y.col!
                        elif p y.line@ mux_line_goes_on? if p 0 __step 2drop end
                    end
                ["start-of-line"] => p y.line@ __line_start y.line! 0 y.col!
                ["end-of-line"] =>
                    while y.line@ p mux_line_last < and-if p y.line@ mux_line_goes_on? end do y.line@ 1 + y.line! end
                    p y.line@ __used p __vi? - 0 max y.col!
                ["back-to-indentation"] =>
                    p y.line@ __line_start y.line! 0 y.col!
                    while y.col@ 1 + p y.line@ __used < and-if p 1 __here 0 == end do y.col@ 1 + y.col! end
                ["top-line"] => y.top@ y.line! 0 y.col!
                ["middle-line"] => y.top@ p.rows@ 1 - 2 / + y.line! 0 y.col!
                ["bottom-line"] => y.top@ p.rows@ + 1 - y.line! 0 y.col!
                ["history-top"] => p mux_line_first y.line! 0 y.col!
                ["history-bottom"] => p mux_line_last y.line! 0 y.col!
                ["scroll-middle"] => y.line@ p.rows@ 2 / - y.top!
                ["scroll-top"] => y.line@ y.top!
                ["scroll-bottom"] => y.line@ p.rows@ - 1 + y.top!
                ["next-word"] => p 1 __to_word
                ["next-word-end"] => p 1 __word_end
                ["previous-word"] => p 1 1 __to_edge
                ["next-space"] => p 0 __to_word
                ["next-space-end"] => p 0 __word_end
                ["previous-space"] => p 0 1 __to_edge
                ["next-paragraph"] => p 1 __paragraph
                ["previous-paragraph"] => p -1 __paragraph
                ["next-matching-bracket" | "previous-matching-bracket"] => p __bracket
                ["next-prompt"] => p 1 __prompt
                ["previous-prompt"] => p -1 __prompt
                ["jump-forward"] => p arg 0 0 __jump
                ["jump-backward"] => p arg 1 0 __jump
                ["jump-to-forward"] => p arg 0 1 __jump
                ["jump-to-backward"] => p arg 1 1 __jump
                ["jump-again"] => p "" y.jump_up@ y.jump_before@ __jump
                ["jump-reverse"] => p "" y.jump_up@ not y.jump_before@ __jump
                ["search-forward" | "search-forward-text"] => p arg 0 0 __search_new
                ["search-backward" | "search-backward-text"] => p arg 1 0 __search_new
                ["search-forward-incremental"] => p arg 0 __search_typed
                ["search-backward-incremental"] => p arg 1 __search_typed
                ["search-again"] => p y.find_up@ 0 __search drop
                ["search-reverse"] => p y.find_up@ not 0 __search drop
                ["search-word"] =>
                    y.line@ y.col@ y.sel@ y.sel_line@ y.sel_col@ y.square@ let line col sel sl sc square in
                        MuxSelection.none y.sel!
                        p __select_word p mux_copy_text let what:str in
                            sel y.sel! sl y.sel_line! sc y.sel_col! square y.square! line y.line! col y.col!
                            what.len if p what arg "up" streq 0 __search_new end
                            what str_free
                        end
                    end
                ["begin-selection"] => y MuxSelection.cells __select 0 y.mouse!
                ["select-line"] => y MuxSelection.lines __select 0 y.square!
                ["select-word"] => p __select_word
                ["clear-selection"] => MuxSelection.none y.sel! 0 y.mouse!
                ["rectangle-toggle"] => y.square@ not y.square!
                ["other-end"] =>
                    y.sel@ MuxSelection.none != if
                        y.line@ y.col@ y.sel_line@ y.line! y.sel_col@ y.col! y.sel_col! y.sel_line!
                    end
                ["set-mark"] => y.line@ y.mark_line! y.col@ y.mark_col!
                ["jump-to-mark"] =>
                    y.mark_line@ 0 >= if
                        y.line@ y.col@ y.mark_line@ y.line! y.mark_col@ y.col! y.mark_col! y.mark_line!
                    end
                ["toggle-position"] => y.hidden@ not y.hidden!
                [_] => 0 ret
            end
            1
        end
    end
end

#__copy_do [*, p:MuxPane, name:str | arg:str] -> [* | known:flag]
# copy-selection, copy-pipe, copy-line, copy-end-of-line, copy-pipe-line, ...,
# append-selection: each may be followed by -and-cancel or -no-clear.
word __copy_do
    let p:MuxPane name:str arg:str in
        p mux_copy 0 0 let y:MuxCopy done keep in
            name "-and-cancel" strip_suffix done! name!
            name "-no-clear" strip_suffix keep! name!
            name match
                ["copy-selection" | "copy-pipe" | "append-selection"] =>
                ["copy-line" | "copy-pipe-line"] => y MuxSelection.lines __select 0 y.square!
                ["copy-end-of-line" | "copy-pipe-end-of-line"] =>
                    y MuxSelection.words __select 0 y.square!
                    p "end-of-line" "" __copy_step drop
                [_] => 0 ret
            end
            p mux_copy_text let text:str in
                p text arg name "copy-pipe" starts_with? name "append-selection" streq __copied
                text str_free
            end
            done if p mux_copy_end
            else
                keep not if MuxSelection.none y.sel! 0 y.mouse! end
                p __copy_in p.w@ mux_window_changed
            end
            1
        end
    end
end

# ---------------------------------------------------------------------------
#  With the mouse
# ---------------------------------------------------------------------------

#__by_mouse [* | p:MuxPane] -> [* | y:MuxCopy]
# The copy mode, started when it was not.
word __by_mouse
    let p:MuxPane in
        p.copy@ 0 == if p mux_copy_start 1 p mux_copy swap MuxCopy.wheel! end
        p mux_copy
    end
end

#mux_copy_press [*, p:MuxPane, row:int | col:int] -> [*]
# The mouse's button goes down there: where a selection may begin.
word mux_copy_press
    let p:MuxPane r k in
        p __by_mouse let y:MuxCopy in
            y.top@ r + y.line! k y.col! k y.want!
            p __copy_in
            y MuxSelection.cells __select 1 y.mouse! 0 y.square!
        end
        p.w@ mux_window_changed
    end
end

#mux_copy_drag [*, p:MuxPane, row:int | col:int] -> [*]
# The mouse is there: what lies between is selected.  Above the pane or under
# it the view moves by a line.
word mux_copy_drag
    let p:MuxPane r k in
        p.copy@ 0 == if ret end
        p mux_copy let y:MuxCopy in
            r 0 < if y.top@ 1 - p mux_line_first max y.top!
            elif r p.rows@ >= if y.top@ 1 + p mux_line_last p.rows@ - 1 + min y.top! end
            y.top@ r 0 max p.rows@ 1 - min + y.line! k 0 max p.cols@ 1 - min y.col! y.col@ y.want!
        end
        p __copy_in p.w@ mux_window_changed
    end
end

#mux_copy_click [*, p:MuxPane, row:int, col:int | times:int] -> [*]
# A double click selects a word, a third one the line.
word mux_copy_click
    let p:MuxPane r k times in
        p __by_mouse let y:MuxCopy in y.top@ r + y.line! k y.col! MuxSelection.none y.sel! 1 y.mouse! end
        p times 2 == if "select-word" else "select-line" end "" mux_copy_do drop
    end
end
