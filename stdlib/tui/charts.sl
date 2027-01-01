# tui/charts - charts (chart.sl) and other coloured text on a tui.sl screen
#
#   import tui/charts.sl
#
#   chart_new let c:Chart in
#       c "load" vals n chart_series
#       scr 2 0 8 60 c q( chart_lines ) tui_chart     # 8 rows, 60 columns
#   end
#
# chart.sl writes its colours as terminal sequences (`\e[36m`).  tui_put
# shows such a sequence as text; tui_put_sgr takes it as the look of what
# comes after it, so the output of any program that colours lines can be
# shown.

import ../stdlib.sl
import ../str.sl
import ../strbuf.sl
import ../lang/quot.sl
import ../chart.sl
import ./tui.sl
import ../lang/short_circuit.sl

# The first number of `1;36` (0 when it is empty), and what is after its ;.
[* | s:str] -> [*, n:int | rest:str]
word __tui_code
    ';' str_cut drop let one:str rest:str in one parse_int drop rest end
end

# The rest of `38;5;N` or `38;2;R;G;B`: the text after it and the color.
[* | s:str] -> [*, s:str, color:int | ok:bool]
word __tui_sgr_more
    let s:str in
        s __tui_code let kind s:str in
            kind 5 == if s __tui_code let n s:str in s n 1 end ret end
            kind 2 == if
                s __tui_code let r s:str in s __tui_code let g s:str in s __tui_code let b s:str in
                    s r g b tui_rgb 1
                end end end
                ret
            end
            s 0 0
        end
    end
end

# The look after the sequence whose numbers are s (`1;36`), from attr; 0
# goes back to base.
[*, s:str, attr:int | base:int] -> [* | attr:int]
word __tui_sgr_attr
    let s:str attr base in
        s.len 0 == if base ret end
        while s.len do
            s __tui_code let n rest:str in
                rest s!
                n match
                    [0] => base attr!
                    [1] => attr TUI_BOLD bor attr!
                    [2] => attr TUI_DIM bor attr!
                    [3] => attr TUI_ITALIC bor attr!
                    [4] => attr TUI_UNDERLINE bor attr!
                    [7] => attr TUI_REVERSE bor attr!
                    [9] => attr TUI_STRIKE bor attr!
                    [22] => attr TUI_BOLD TUI_DIM bor bnot band attr!
                    [23] => attr TUI_ITALIC bnot band attr!
                    [24] => attr TUI_UNDERLINE bnot band attr!
                    [27] => attr TUI_REVERSE bnot band attr!
                    [29] => attr TUI_STRIKE bnot band attr!
                    [30..37] => attr n 30 - tui_fg attr!
                    [38] => s __tui_sgr_more let left:str color ok in left s! ok if attr color tui_fg attr! end end
                    [39] => attr -1 tui_fg attr!
                    [40..47] => attr n 40 - tui_bg attr!
                    [48] => s __tui_sgr_more let left:str color ok in left s! ok if attr color tui_bg attr! end end
                    [49] => attr -1 tui_bg attr!
                    [90..97] => attr n 82 - tui_fg attr!
                    [100..107] => attr n 92 - tui_bg attr!
                    [_] =>
                end
            end
        end
        attr
    end
end

# tui_put_clip for a text with colour sequences in it (other sequences are
# left out): the column after it.
[*, scr:ptr, row:int, col:int, s:str, attr:int | maxcol:int] -> [* | col:int]
word tui_put_sgr
    let scr row col s:str attr maxcol in
        attr let now in
            while s.len do
                s 27 index_of_byte let at in
                    at 0 < if s.len at! end
                    at if scr row col s.ptr at now maxcol tui_put_clip col! end
                    s.ptr at + s.len at - s!
                end
                s.len if
                    # ESC [ numbers letter; ESC and one byte
                    s.len 1 > and-if s.ptr 1 + u8@ '[' == end if
                        2 while dup s.len < and-if dup s.ptr + u8@ '@' < end do 1 + end
                        let end_ in
                            end_ s.len < and-if s.ptr end_ + u8@ 'm' == end if
                                s.ptr 2 + end_ 2 - now attr __tui_sgr_attr now!
                            end
                            end_ 1 + s.len min let used in s.ptr used + s.len used - s! end
                        end
                    else 2 s.len min let used in s.ptr used + s.len used - s! end end
                end
            end
        end
        col
    end
end

# Draws a chart (draw: q( chart_lines ), q( chart_bars ), ...) into the
# rectangle: c's width is set to it, its height so that title and axis fit
# too; what is still too long is cut at the bottom.
[*, scr:ptr, row:int, col:int, height:int, width:int, c:Chart | draw:Quot] -> [*]
word tui_chart
    let scr row col h w c:Chart draw in
        w c.width!
        h 2 - c.title_len@ 0 != - 1 max c.height!
        1024 strbuf_new c draw qcall let sb in
            sb strbuf_str 0 let s:str i in
                while s.len i h < and do
                    s '\n' str_cut drop s! let line:str in
                        scr row i + col line 0 col w + tui_put_sgr drop
                    end
                    1 i+!
                end
            end
            sb strbuf_free
        end
    end
end
