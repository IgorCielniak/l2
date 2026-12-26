# mux_copy - a pane's copy mode: looking at what scrolled away (`l2 mux`,
# libs/mux.sl)
#
#   p mux_copy_start
#   p "page-up" "" mux_copy_do drop           # by tmux's names (send-keys -X)
#   p row cells max mux_copy_cells            # what the pane shows then
#   p mux_copy_end
#
# Lines have numbers that go on for ever: those of the history as libs/vt.sl
# counts them (vt_history_end), the screen's after them.  So the view stays on
# its lines while the program writes more.

import stdlib.sl
import hma.sl
import str.sl
import strbuf.sl
import ./vt.sl
import ./mux.sl

struct MuxCopy
    field top i64               # the number of the line at the top
    field line i64              # the cursor's
    field col i64
    field want i64              # the column up and down keep to
    field wheel flag            # started by the wheel: the end of the way down ends it
end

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

#mux_append_line [*, sb:ptr, p:MuxPane, line:int | styled:flag] -> [* | sb:ptr]
# The text of a line, without the blanks at its end; with its colours as
# escape sequences.
word mux_append_line
    let sb p:MuxPane line styled in
        p.cols@ 8 * 8 + halloc p.w@ mux_mux Mux.pool@ let buf pool:VtPool in
            p line buf p.cols@ mux_line_cells let n in
                while n 0 > if buf n 1 - cells + @ dup 0xffffffff band 32 == swap 32 shr 0 == styled not or and else 0 end do n 1 - n! end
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
            y p.copy!
        end
        p.w@ mux_window_changed
    end
end

#mux_copy_end [* | p:MuxPane] -> [*]
word mux_copy_end
    let p:MuxPane in
        p.copy@ if p.copy@ hfree 0 p.copy! p.w@ mux_window_changed end
    end
end

#__copy_in [* | p:MuxPane] -> [*]
# The cursor on a line there is, the view where the cursor is in it.
word __copy_in
    let p:MuxPane in
        p mux_copy p mux_line_first p mux_line_last let y:MuxCopy first last in
            y.line@ first max last min y.line!
            y.top@ first max last p.rows@ - 1 + min y.top!
            y.line@ y.top@ < if y.line@ y.top! end
            y.line@ y.top@ p.rows@ + >= if y.line@ p.rows@ - 1 + y.top! end
            y.col@ 0 max p.cols@ 1 - min y.col!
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

#mux_copy_marks [*, p:MuxPane, row:int, cells_:ptr | n:int] -> [*]
# The part of the row that is selected, or found, drawn as such.
word mux_copy_marks 2drop 2drop end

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
                    y.wheel@ by 0 > and top end_ >= and if p mux_copy_end ret end
                end
            end
        end
        p __copy_in p.w@ mux_window_changed
    end
end

#mux_copy_do [*, p:MuxPane, name:str | arg:str] -> [* | known:flag]
# A command of the copy mode, by tmux's name for it.
word mux_copy_do
    let p:MuxPane name:str arg:str in
        p mux_copy let y:MuxCopy in
            y 0 == if 1 ret end
            name match
                ["cancel"] => p mux_copy_end 1 ret
                ["cursor-up"] => y.line@ 1 - y.line!
                ["cursor-down"] => y.line@ 1 + y.line!
                ["cursor-left"] => y.col@ 1 - y.col!
                ["cursor-right"] => y.col@ 1 + y.col!
                ["page-up"] => p p.rows@ 2 - 1 max neg mux_copy_scroll 1 ret
                ["page-down"] => p p.rows@ 2 - 1 max mux_copy_scroll 1 ret
                ["halfpage-up"] => p p.rows@ 2 / 1 max neg mux_copy_scroll 1 ret
                ["halfpage-down"] => p p.rows@ 2 / 1 max mux_copy_scroll 1 ret
                ["scroll-up"] => p -1 mux_copy_scroll 1 ret
                ["scroll-down"] => p 1 mux_copy_scroll 1 ret
                ["history-top"] => p mux_line_first y.line! 0 y.col!
                ["history-bottom"] => p mux_line_last y.line! 0 y.col!
                [_] => 0 ret
            end
            p __copy_in p.w@ mux_window_changed
            1
        end
    end
end
