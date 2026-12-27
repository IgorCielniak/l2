# chart - charts made of text: bars, columns, lines, histograms, heat maps
#
#   import chart.sl
#
#   chart_new let c:Chart in
#       defer c chart_free end
#       c "requests by status" chart_title
#       c "200" 9120 chart_bar
#       c "304" 2210 chart_bar
#       c "404" 310 chart_bar
#       c q( chart_bars ) chart_print
#   end
#
#   requests by status
#   200 │██████████████████████████████████████████████████████ 9120
#   304 │█████████████ 2210
#   404 │█▊ 310
#
# A Chart holds the numbers and how they are to look.  What it draws goes to
# the end of a string buffer, so the same chart can stand in a page, a log or
# an editor's window; chart_print writes it to stdout.
#
#   the numbers               the words that draw them
#   chart_bar, chart_bar_f    chart_bars     a bar a row, its label before it
#                             chart_columns  a bar a column, with an axis
#   chart_series, ..._f       chart_lines    lines over time, one a series
#                             chart_histogram how often each size comes in
#                                            the first series
#                             chart_heat     a row a series, darker for more
#   (given with the word)     chart_spark    a line of small bars, in a text
#                             chart_gauge    one bar of a table
#
# chart_new looks at standard output: the terminal's width (80 when it is
# none), colours only on a terminal (term_color?), and plain ASCII when the
# locale (LC_ALL, LC_CTYPE, LANG) is not a UTF-8 one.  chart_fit does it for
# another descriptor, and each is a field that can be set: `40 c.width!`,
# `1 c.ascii!`, `0 c.color!`, `6 c.height!`, `CHART_NS c.unit!`.
#
# The ends of an axis and the steps on it are round numbers (1, 2 or 5 times
# a power of ten, or 25, 250, ...; powers of two for bytes; 1, 2, 5, 10, 15, 30 minutes for
# times).  A row or a column is never wider than the chart: long labels are
# cut.  A number that is no number (NaN, infinite) is a gap.

import stdlib.sl
import strbuf.sl
import str.sl
import dyn_arr.sl
import float.sl
import unicode.sl
import term.sl
import hma.sl
import quot.sl

# What the numbers are (Chart.unit): how they are written.
const CHART_PLAIN 0             # 950, 12.5, 120k, 3.1M
const CHART_NS 1                # nanoseconds: 250 ns, 1.2 ms, 14 s, 10 min
const CHART_BYTES 2             # 512 B, 1.5 KiB, 20 MiB
const CHART_PERCENT 3           # 12.5%

# What lines are drawn with (Chart.cells); with Chart.ascii neither.
const CHART_BRAILLE 0           # eight dots a character
const CHART_BLOCKS 1            # quarters of a character, which more fonts have

struct Chart
    field width i64             # columns, all in all
    field height i64            # rows of columns and lines, at most
    field ascii flag            # only ASCII characters
    field color i64             # 0: none, 8, or 256 (chart_heat has more shades)
    field cells i64             # CHART_BRAILLE or CHART_BLOCKS
    field unit i64              # what the numbers are, CHART_PLAIN ...
    field x_unit i64            # and those along a line chart's x axis
    field low f64               # the axis goes from here at least (NaN: as the numbers are)
    field high f64              # to here
    field x_low f64             # what a series' first number stands at
    field x_high f64            # and its last (NaN: they are counted from 0)
    field title ptr
    field title_len i64
    field left ptr              # texts at the ends of the x axis, in place of numbers
    field left_len i64
    field right ptr
    field right_len i64
    field bars ptr              # a da of ChartRow
    field series ptr            # another
    # while a chart is drawn
    field out ptr
    field lo f64                # the axis
    field hi f64
    field step f64
    field per f64               # the unit its numbers are written in,
    field suffix ptr
    field suffix_len i64
    field digits i64            # and their digits after the point (below 0: that many
                                # in all, with an exponent)
end

struct ChartRow
    field name ptr
    field name_len i64
    field value f64             # a bar's
    field vals ptr              # a series' floats
    field n i64
end

const __NAN 0x7ff8000000000000

#__finite? [* | x:float] -> [* | flag:flag]
word __finite? as int 52 shr 2047 band 2047 != end

# ---------------------------------------------------------------------------
#  A chart and its numbers
# ---------------------------------------------------------------------------

#chart_utf8? [*] -> [* | flag:flag]
# Whether the locale's characters are UTF-8: the first of LC_ALL, LC_CTYPE
# and LANG that is set says so.
word chart_utf8?
    "LC_ALL" getenv not over 0 == or if 2drop
        "LC_CTYPE" getenv not over 0 == or if 2drop
            "LANG" getenv drop
        end
    end
    let a n in
        a 0 == if 0 ret end
        a n "UTF-8" contains? a n "utf8" contains? or a n "utf-8" contains? or a n "UTF8" contains? or
    end
end

#chart_fit [*, c:Chart | fd:Fd] -> [*]
# Width, colours and characters as they suit the descriptor.
word chart_fit
    let c:Chart fd:Fd in
        fd term_size nip dup 0 == if drop 80 end 20 max c.width!
        fd term_color? if
            "TERM" getenv if "256color" contains? else 2drop 0 end "COLORTERM" getenv nip nip or
            if 256 else 8 end
        else 0 end c.color!
        chart_utf8? not c.ascii!
        # (the console of the kernel has no braille)
        "TERM" getenv if "linux" streq else 2drop 0 end if CHART_BLOCKS else CHART_BRAILLE end c.cells!
    end
end

#chart_new [*] -> [* | own c:Chart]
# A chart without numbers, as wide as standard output's terminal; free it
# with chart_free.
word chart_new
    Chart.size halloc
    let c:Chart in
        c Chart.size memzero
        c 1 as Fd chart_fit
        10 c.height!
        __NAN as float c.low! __NAN as float c.high! __NAN as float c.x_low! __NAN as float c.x_high!
        8 da_new c.bars! 4 da_new c.series!
        c
    end
end
must-use

#__rows_free [* | rows:ptr] -> [*]
word __rows_free
    let rows in
        rows da_len for i in
            rows i da_get
            let r:ChartRow in
                r.name@ hfree
                r.vals@ dup if hfree else drop end
                r hfree
            end
        end
        rows da_clear drop
    end
end

#chart_clear [* | c:Chart] -> [*]
# Takes the numbers off it: for the next ones, looking the same.
word chart_clear
    let c:Chart in c.bars@ __rows_free c.series@ __rows_free end
end

#chart_free [* | c:Chart] -> [*]
word chart_free
    let c:Chart in
        c chart_clear
        c.bars@ da_free c.series@ da_free
        c.title@ dup if hfree else drop end
        c.left@ dup if hfree else drop end
        c.right@ dup if hfree else drop end
        c hfree
    end
end

#__text! [*, text:str | cell:ptr] -> [*]
# The two cells made a copy of the text; the one before is freed.
word __text!
    let text:str cell in
        cell @ dup if hfree else drop end
        text str_copy cell 8 + swap ! cell swap !
    end
end

#chart_title [*, c:Chart, text:str] -> [*]
# A line above the chart (the text is copied).
word chart_title let c:Chart text:str in text c.title.addr __text! end end

#chart_ends [*, c:Chart, left:str, right:str] -> [*]
# The texts below the ends of the x axis of chart_lines and chart_heat, in
# place of numbers: "09:00" "now".
word chart_ends
    let c:Chart left:str right:str in left c.left.addr __text! right c.right.addr __text! end
end

#__row [*, name:str, value:float, vals:ptr | n:int] -> [* | r:ChartRow]
word __row
    ChartRow.size halloc
    let name:str value vals n r:ChartRow in
        name str_copy r.name_len! r.name!
        value r.value! vals r.vals! n r.n!
        r
    end
end

#chart_bar_f [*, c:Chart, label:str | value:float] -> [*]
# One more bar (the label is copied).
word chart_bar_f let c:Chart label:str value in c.bars@ label value 0 0 __row da_push c.bars! end end

#chart_bar [*, c:Chart, label:str | value:int] -> [*]
# One more bar, of a whole number.
word chart_bar int>float chart_bar_f end

#chart_series_f [*, c:Chart, name:str, vals:ptr | n:int] -> [*]
# One more series: a copy of n floats, a cell each.  The name stands at the
# line's end ("": none).
word chart_series_f
    let c:Chart name:str vals n in
        n 1 max 8 * halloc
        let copy in
            copy vals n 8 * memcpy 2drop
            c.series@ name 0.0 copy n __row da_push c.series!
        end
    end
end

#chart_series [*, c:Chart, name:str, vals:ptr | n:int] -> [*]
# The same of n whole numbers.
word chart_series
    let c:Chart name:str vals n in
        n 1 max 8 * halloc
        let copy in
            n for i in copy i vals i cell@ int>float cell! end
            c.series@ name 0.0 copy n __row da_push c.series!
        end
    end
end

# ---------------------------------------------------------------------------
#  Numbers as text
# ---------------------------------------------------------------------------

#__per [*, x:float | unit:int] -> [*, per:float, suffix:str]
# The unit a number of that size is written in: how many go into one, and
# what stands after the number.
word __per
    swap fabs
    let unit x in
        unit CHART_NS == if
            x 1000.0 f< if 1.0 " ns" ret end
            x 1000000.0 f< if 1000.0 " us" ret end
            x 1000000000.0 f< if 1000000.0 " ms" ret end
            x 600000000000.0 f< if 1000000000.0 " s" ret end
            x 7200000000000.0 f< if 60000000000.0 " min" ret end
            3600000000000.0 " h" ret
        end
        unit CHART_BYTES == if
            x 1024.0 f< if 1.0 " B" ret end
            x 1048576.0 f< if 1024.0 " KiB" ret end
            x 1073741824.0 f< if 1048576.0 " MiB" ret end
            x 1099511627776.0 f< if 1073741824.0 " GiB" ret end
            1099511627776.0 " TiB" ret
        end
        unit CHART_PERCENT == if 1.0 "%" ret end
        x 100000.0 f< if 1.0 "" ret end
        x 1000000.0 f< if 1000.0 "k" ret end
        x 1000000000.0 f< if 1000000.0 "M" ret end
        x 1000000000000.0 f< if 1000000000.0 "G" ret end
        1000000000000.0 "T"
    end
end

#__decimals [*, sb:ptr, x:float | digits:int] -> [* | sb:ptr]
# x with that many digits after the point; never "-0".
word __decimals
    let sb x digits in
        x digits f>str_f
        let text:str in
            text "-0" starts_with? if
                1 text.len for i in text.ptr i + u8@ dup '1' >= swap '9' <= and if drop 0 end end
                if text swap 1 + swap 1 - text! end
            end
            sb text strbuf_append
        end
    end
end

#strbuf_append_amount [*, sb:ptr, x:float | unit:int] -> [* | sb:ptr]
# The number as a person reads it, to about three digits, in the unit that
# suits its size: 1234567.0 CHART_BYTES gives `1.18 MiB`, 950.0 CHART_PLAIN
# `950`, 0.0 CHART_NS `0 ns`.
word strbuf_append_amount
    let sb x unit in
        x __finite? not if sb "-" strbuf_append ret end
        # (999.96 ms is 1 s)
        x unit CHART_PLAIN == x fabs 100000.0 f< and not if 1.0005 f* end unit __per
        let per suffix:str in
            x per f/
            let v in
                v fabs
                let size in
                    # (too many digits in every unit: 1.8e+308, 2e-20)
                    size 1e15 f> size 0.0 f> size 1e-12 f< and or if
                        unit CHART_PLAIN == if x v! "" suffix! end
                        sb v 3 f>str_g strbuf_append suffix strbuf_append ret
                    end
                    # whole numbers below 100000 in full
                    per 1.0 f== v v ftrunc f== and if 0
                    elif size 99.95 f>= if 0
                    elif size 9.995 f>= if 1
                    elif size 0.9995 f>= size 0.0 f== or if 2
                    else
                        # (three digits after the zeros)
                        2 size 1.0 with digits small up in
                            while small @ up @ f* 1.0 f< digits @ 12 < and do digits 1 +! up up @ 10.0 f* ! end
                            digits @
                        end
                    end
                end
                let digits in
                    sb v digits __decimals drop
                    # the zeros at the end of a fraction
                    digits if
                        while sb strbuf_data sb strbuf_len + 1 - u8@ '0' == do sb sb strbuf_len 1 - strbuf_truncate drop end
                        sb strbuf_data sb strbuf_len + 1 - u8@ '.' == if sb sb strbuf_len 1 - strbuf_truncate drop end
                    end
                end
                sb suffix strbuf_append
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Axes
# ---------------------------------------------------------------------------

#__nice [* | x:float] -> [* | step:float]
# The least of 1, 2 and 5 times a power of ten that is not below x (> 0);
# 25, 250, ... and 0.25, ... too.
word __nice
    1.0 let x p in
        while p x f<= do p 10.0 f* p! end
        while p x f> do p 10.0 f/ p! end
        # (a whole power for a whole number: 0.1's powers are not exact)
        x p f/
        let m in
            m 1.0000001 f<= if 1.0 elif m 2.0000001 f<= if 2.0 elif m 2.5000001 f<= p 1.0 f!= and if 2.5 elif m 5.0000001 f<= if 5.0 else 10.0 end
        end
        let m in
            p 0.5 f< if m 10.0 f* 10.0 p f/ fround f/ else m p f* end
        end
    end
end

#__nice_time [* | ns:float] -> [* | step:float]
# The same for a time of a minute or more.
word __nice_time
    let x in
        { 1 2 5 10 15 30 60 120 180 360 720 1440 }
        let minutes in
            minutes @ for i in
                minutes i 1 + cell@ int>float 60000000000.0 f*
                let step in step x f>= if step ret end end
            end
        end
        x 86400000000000.0 f/ __nice 86400000000000.0 f*
    end
end

#__step_for [*, raw:float | unit:int] -> [* | step:float]
# A round step, not below raw.
word __step_for
    let raw unit in
        # (a step whose powers of ten are all doubles)
        raw 1e-290 fmax raw!
        unit CHART_BYTES == raw 1.0 f> and if
            1.0 let p in while p raw f< do p 2.0 f* p! end p end ret
        end
        unit CHART_NS == raw 30000000000.0 f> and if raw __nice_time ret end
        raw __nice
    end
end

#__axis [*, c:Chart, lo:float, hi:float, steps:int, unit:int | whole:flag] -> [*]
# The chart's axis: from lo to hi or a little more, in at most that many
# round steps (1 at least when the numbers are whole ones).
word __axis
    let c:Chart lo hi steps unit whole in
        # (so that their difference and the round ends are finite)
        lo -1e300 fmax 1e300 fmin lo! hi -1e300 fmax 1e300 fmin hi!
        lo hi f== if
            lo 0.0 f> if 0.0 lo! elif lo 0.0 f< if 0.0 hi! else 1.0 hi! end
        end
        # (0 is a step: numbers on both sides of it need two)
        steps lo 0.0 f< hi 0.0 f> and if 2 else 1 end max steps!
        hi lo f- steps int>float f/ unit __step_for
        let step in
            whole step 1.0 f< and if 1.0 step! end
            while 1 do
                lo step f/ ffloor step f* c.lo!
                hi step f/ fceil step f* c.hi!
                step c.step!
                # (the round ends may take a step more than there are)
                c.hi@ c.lo@ f- step f/ steps int>float 0.01 f+ f> if
                    step 1.01 f* unit __step_for step!
                else break end
            end
        end
        c c.lo@ fabs c.hi@ fabs fmax unit __axis_text
    end
end

#__axis_text [*, c:Chart, most:float | unit:int] -> [*]
# How the axis' numbers are written: all in one unit, with the digits its
# step needs.
word __axis_text
    let c:Chart most unit in
        most unit __per c.suffix_len! c.suffix! c.per!
        c.step@ c.per@ f/
        let s in
            0 let digits in
                while s s fround f- fabs s 0.001 f* f> digits 9 < and do s 10.0 f* s! digits 1 + digits! end
                # (too large or too small for digits alone: below 0, as 2.5e+20)
                most c.per@ f/ 1e15 f> digits 9 == or if
                    c.step@ most 0.001 f* f>= if -4 else -12 end digits!
                    unit CHART_PLAIN == if "" c.suffix_len! c.suffix! 1.0 c.per! end
                end
                digits c.digits!
            end
        end
    end
end

#__tick [*, sb:ptr, c:Chart | x:float] -> [* | sb:ptr]
# A number of the axis ("0" with no unit).
word __tick
    let sb c:Chart x in
        x fabs c.step@ 0.001 f* f< if sb "0" strbuf_append ret end
        c.digits@ 0 < if
            sb x c.per@ f/ c.digits@ neg f>str_g strbuf_append
        else sb x c.per@ f/ c.digits@ __decimals end
        c.suffix@ c.suffix_len@ strbuf_append
    end
end

#__tick_width [*, c:Chart | steps:int] -> [* | n:int]
# The columns of the widest number of the axis.
word __tick_width
    32 strbuf_new 0
    let c:Chart steps sb most in
        steps 1 + for i in
            sb strbuf_reset c c.lo@ i int>float c.step@ f* f+ __tick strbuf_len most max most!
        end
        sb strbuf_free
        most
    end
end

# ---------------------------------------------------------------------------
#  Writing
# ---------------------------------------------------------------------------

#__s [*, c:Chart, text:str] -> [*]
word __s let c:Chart text:str in c.out@ text strbuf_append drop end end

#__times [*, c:Chart, text:str | n:int] -> [*]
word __times let c:Chart text:str n in n 0 max for c text __s end end end

#__pick [*, c:Chart, fine:str, plain:str] -> [*]
# One text or, for ASCII, the other.
word __pick let c:Chart fine:str plain:str in c c.ascii@ if plain else fine end __s end end

#__eol [* | c:Chart] -> [*]
# The end of a row, without the spaces before it.
word __eol
    let c:Chart in
        c.out@ let sb in
            while sb strbuf_len 0 > if sb strbuf_data sb strbuf_len + 1 - u8@ ' ' == else 0 end do
                sb sb strbuf_len 1 - strbuf_truncate drop
            end
            sb "\n" strbuf_append drop
        end
    end
end

#__color [*, c:Chart | code:int] -> [*]
# (0: back to none)
word __color let c:Chart code in c.color@ if c.out@ code strbuf_append_sgr drop end end end

#__hue [* | i:int] -> [* | code:int]
# The color of series i.
word __hue
    6 % match
        [0] => SGR_CYAN [1] => SGR_YELLOW [2] => SGR_MAGENTA [3] => SGR_GREEN [4] => SGR_BLUE [_] => SGR_RED
    end
end

#__label_width [*, c:Chart, text:str] -> [* | n:int]
# The columns __label takes for it when there is room.
word __label_width
    let c:Chart text:str in
        0 let w in
            while text.len 0 > do
                text grapheme_next
                let rest:str g:str in
                    w c g __glyph_width + w!
                    rest text!
                end
            end
            w
        end
    end
end

#__glyph_width [*, c:Chart, g:str] -> [* | n:int]
# (a control character is written as `?`, in ASCII any that is not ASCII)
word __glyph_width
    let c:Chart g:str in
        g.ptr u8@ let b in b 32 < b 127 == or b 128 >= c.ascii@ and or if 1 ret end end
        g grapheme_width
    end
end

#__label [*, c:Chart, text:str | room:int] -> [* | n:int]
# As much of the text as fits into that many columns, `…` after a part of
# it: the columns it took.
word __label
    let c:Chart text:str room in
        c text __label_width room > 0
        let cut w in
            cut if room 1 - room! end
            while text.len 0 > do
                text grapheme_next
                let rest:str g:str in
                    c g __glyph_width
                    let gw in
                        w gw + room > if break end
                        g.ptr u8@ let b in b 32 < b 127 == or b 128 >= c.ascii@ and or end if c "?" __s else c g __s end
                        w gw + w!
                    end
                    rest text!
                end
            end
            cut if c "…" "~" __pick w 1 + w! end
            w
        end
    end
end

#__label_left [*, c:Chart, text:str | room:int] -> [*]
# The text in a column that wide, at its left.
word __label_left let c:Chart text:str room in room c text room __label - c swap " " rot __times end end

#__title [* | c:Chart] -> [*]
word __title
    let c:Chart in
        c.title_len@ 0 == if ret end
        c SGR_BOLD __color c c.title@ c.title_len@ c.width@ __label drop c 0 __color c __eol
    end
end

#__tick_right [*, c:Chart, x:float | room:int] -> [*]
# The axis' number at the right of a column that wide.
word __tick_right
    32 strbuf_new let c:Chart x room sb in
        sb c x __tick strbuf_str
        let text:str in c " " room text.len - __times c text __s end
        sb strbuf_free
    end
end

#__eighths [*, c:Chart, n:int | code:int] -> [*]
# A bar to the right, n eighths of a character long.
word __eighths
    let c:Chart n code in
        n 0 <= if ret end
        c code __color
        c.ascii@ if c "#" n 4 + 8 / 1 max __times else
            c "█" n 8 / __times
            n 8 % match
                [1] => "▏" [2] => "▎" [3] => "▍" [4] => "▌" [5] => "▋" [6] => "▊" [7] => "▉" [_] => ""
            end
            let text:str in c text __s end
        end
        c 0 __color
    end
end

#__level [*, c:Chart | n:int] -> [*]
# A character filled from below, by n eighths (0 to 8).
word __level
    let c:Chart n in
        c.ascii@ if
            n 0 <= if " " elif n 2 <= if "." elif n 5 <= if ":" else "#" end
        else
            n match
                [1] => "▁" [2] => "▂" [3] => "▃" [4] => "▄" [5] => "▅" [6] => "▆" [7] => "▇" [8] => "█" [_] => " "
            end
        end
        let text:str in c text __s end
    end
end

#__cells_of [*, part:float, whole:float | width:int] -> [* | eighths:int]
# How long a bar of that share of the width is: an eighth at least for
# what is more than nothing.
word __cells_of
    let part whole width in
        part __finite? not whole 0.0 f<= or if 0 ret end
        part 0.0 f<= if 0 ret end
        part whole f/ 1.0 fmin width 8 * int>float f* fround float>int 1 max
    end
end

# ---------------------------------------------------------------------------
#  In a text: a line of small bars, one bar
# ---------------------------------------------------------------------------

#chart_spark_f [*, sb:ptr, c:Chart, vals:ptr | n:int] -> [* | sb:ptr]
# n floats as a line of characters, the lowest and the highest number the
# lowest and the highest: `▁▂▄▇█▆▃`.  Of more numbers than the chart is wide each
# character is the mean of some that follow each other.
word chart_spark_f
    let sb c:Chart vals n in
        n 0 <= if sb ret end
        sb c.out!
        c vals n __range
        let lo hi in
            n c.width@ min
            let w in
                w for i in
                    vals i n * w / i 1 + n * w / __mean
                    let v in
                        v __finite? not if c " " __s else
                            c hi lo f> if v lo f- hi lo f- f/ 7.0 f* fround float>int 1 + else 4 end
                            c.ascii@ if
                                match [1] => "_" [2] => "." [3] => "-" [4] => "=" [5] => "+" [6] => "*" [7] => "%" [_] => "#" end __s
                            else __level end
                        end
                    end
                end
            end
        end
        sb
    end
end

#chart_spark [*, sb:ptr, c:Chart, vals:ptr | n:int] -> [* | sb:ptr]
# The same of n whole numbers.
word chart_spark
    let sb c:Chart vals n in
        n 1 max 8 * halloc
        let copy in
            n for i in copy i vals i cell@ int>float cell! end
            sb c copy n chart_spark_f drop
            copy hfree
        end
        sb
    end
end

#__range [*, c:Chart, vals:ptr | n:int] -> [*, lo:float | hi:float]
# The least and the greatest that are numbers (0 0: none is).
word __range
    0 0.0 0.0 let c:Chart vals n any lo hi in
        n for i in
            vals i cell@
            let v in
                v __finite? if
                    any if lo v fmin lo! hi v fmax hi! else v lo! v hi! 1 any! end
                end
            end
        end
        lo hi
    end
end

#__mean [*, vals:ptr, from:int | to:int] -> [* | x:float]
word __mean
    0.0 0 let vals from to sum n in
        while from to < do
            vals from cell@ let v in v __finite? if sum v f+ sum! n 1 + n! end end
            from 1 + from!
        end
        n if sum n int>float f/ else __NAN as float end
    end
end

#chart_gauge [*, sb:ptr, c:Chart, part:int, whole:int | width:int] -> [* | sb:ptr]
# One bar, part of a whole that would be width characters long, and spaces
# up to that width: a column of a table.
word chart_gauge
    let sb c:Chart part whole width in
        sb c.out!
        part int>float whole int>float width __cells_of
        let n in
            c n SGR_CYAN __eighths
            c " " width n c.ascii@ if 4 + 8 / n 0 > if 1 max end else 7 + 8 / end - __times
        end
        sb
    end
end

# ---------------------------------------------------------------------------
#  Bars
# ---------------------------------------------------------------------------

#__bar_at [*, c:Chart | i:int] -> [* | r:ChartRow]
word __bar_at swap Chart.bars@ swap da_get as ChartRow end

#__bars_range [* | c:Chart] -> [*, lo:float | hi:float]
# The bars' least and greatest number, 0 and the chart's low and high with
# them.
word __bars_range
    0.0 0.0 let c:Chart lo hi in
        c.bars@ da_len for i in
            c i __bar_at ChartRow.value@ let v in v __finite? if lo v fmin lo! hi v fmax hi! end end
        end
        c.low@ __finite? if lo c.low@ fmin lo! end
        c.high@ __finite? if hi c.high@ fmax hi! end
        lo hi
    end
end

#__labels_width [* | c:Chart] -> [* | n:int]
# The columns of the bars' labels, a third of the chart at most.
word __labels_width
    0 let c:Chart w in
        c.bars@ da_len for i in
            c i __bar_at let r:ChartRow in c r.name@ r.name_len@ __label_width w max w! end
        end
        w c.width@ 3 / min
    end
end

#chart_bars [*, sb:ptr | c:Chart] -> [* | sb:ptr]
# The bars, one a row: label, bar, number.  When some are below 0 the
# numbers stand before the bars, which go to both sides of a line.
word chart_bars
    let sb c:Chart in
        sb c.out!
        c __title
        c __labels_width 0 64 strbuf_new c __bars_range
        let lw nw text lo hi in
            defer text strbuf_free end
            c.bars@ da_len for i in
                text strbuf_reset c i __bar_at ChartRow.value@ c.unit@ strbuf_append_amount strbuf_len nw max nw!
            end
            lw c.width@ nw - 8 - 1 max min lw!
            # the columns the bars have, those below 0 at the left
            c.width@ lw - nw - 3 - 4 max lo 0.0 f<
            let room both in
                both if room 1 - room! room int>float lo fneg f* hi lo f- f/ fround float>int 1 max room 1 - min else 0 end
                let left in
                    c.bars@ da_len for i in
                        c i __bar_at
                        let r:ChartRow in
                            c r.name@ r.name_len@ lw __label_left
                            c " " __s
                            text strbuf_reset r.value@ c.unit@ strbuf_append_amount drop
                            both if
                                c " " nw text strbuf_len - __times c text strbuf_str __s c " " __s
                                c r.value@ lo left __bar_below
                                c "│" "|" __pick
                                c r.value@ hi room left - __cells_of SGR_CYAN __eighths
                            else
                                c "│" "|" __pick
                                c r.value@ hi room __cells_of SGR_CYAN __eighths
                                c " " __s c text strbuf_str __s
                            end
                            c __eol
                        end
                    end
                end
            end
        end
        sb
    end
end

#__bar_below [*, c:Chart, x:float, lo:float | width:int] -> [*]
# The bar of a number below 0, up to the line at its right, in half
# characters.
word __bar_below
    let c:Chart x lo width in
        x __finite? x 0.0 f< and if x lo f/ width 2 * int>float f* fround float>int 1 max else 0 end
        let n in
            c " " width n 1 + 2 / - __times
            n 0 == if ret end
            c SGR_YELLOW __color
            c.ascii@ if c "#" n 1 + 2 / __times else
                n 2 % if c "▐" __s end
                c "█" n 2 / __times
            end
            c 0 __color
        end
    end
end

#chart_columns [*, sb:ptr | c:Chart] -> [* | sb:ptr]
# The bars side by side, with an axis at the left and the labels below
# (every second one, or fewer, when all have no room).  Of more bars than
# columns each column is the highest of some that follow each other.
word chart_columns
    let sb c:Chart in
        sb c.out!
        c __title
        c.bars@ da_len
        let n in
            n 0 == if sb ret end
            c c __bars_range c.height@ 2 / 1 max c.unit@ c __whole_bars? __axis
            c.hi@ c.lo@ f- c.step@ f/ fround float>int
            let steps in
                c steps __tick_width c.height@ steps / 1 max
                let tw k in
                    c.width@ tw - 2 - 1 max
                    let room in
                        # each column's bars and its characters
                        n room + 1 - room / 1 max
                        let group in
                            n group + 1 - group /
                            let cols in
                                room cols / 10 min
                                let slot in
                                    steps k * for row in
                                        # (row 0 at the top; its upper edge is at a step when k divides it)
                                        row k % 0 == if
                                            c c.hi@ row k / int>float c.step@ f* f- tw __tick_right c " ┤" " +" __pick
                                        else c " " tw __times c " │" " |" __pick end
                                        c SGR_CYAN __color
                                        cols for i in
                                            c c i group * i 1 + group * n min __highest
                                            c.step@ k int>float f/ steps k * row - 1 - __row_fill
                                            let level in
                                                slot 1 - 1 max for
                                                    level 100 >= if
                                                        level 100 - 2 / match [0] => " " [1] => "▀" [_] => "█" end
                                                        let text:str in c.ascii@ level 100 > and if c "#" __s else c text __s end end
                                                    else c level __level end
                                                end
                                                slot 1 > if c " " __s end
                                            end
                                        end
                                        c.color@ if c.out@ __trim c 0 __color end
                                        c __eol
                                    end
                                    c c.lo@ tw __tick_right c " └" " +" __pick
                                    c "─" "-" __pick_text cols slot * slot 1 > if 1 - end __times
                                    c __eol
                                    c group cols slot tw 2 + __column_labels
                                end
                            end
                        end
                    end
                end
            end
        end
        sb
    end
end

#__trim [* | sb:ptr] -> [*]
# Takes the spaces off its end.
word __trim
    let sb in
        while sb strbuf_len 0 > if sb strbuf_data sb strbuf_len + 1 - u8@ ' ' == else 0 end do
            sb sb strbuf_len 1 - strbuf_truncate drop
        end
    end
end

#__pick_text [*, c:Chart, fine:str, plain:str] -> [*, c:Chart, text:str]
word __pick_text let c:Chart fine:str plain:str in c c.ascii@ if plain else fine end end end

#__whole_bars? [* | c:Chart] -> [* | flag:flag]
# All are whole numbers.
word __whole_bars?
    let c:Chart in
        c.bars@ da_len for i in
            c i __bar_at ChartRow.value@ let v in v __finite? if v v ftrunc f!= if 0 ret end end end
        end
        1
    end
end

#__highest [*, c:Chart, from:int | to:int] -> [* | x:float]
# Of the bars from..to-1 the number farthest from 0 (NaN: none has one).
word __highest
    __NAN as float let c:Chart from to best in
        while from to < do
            c from __bar_at ChartRow.value@
            let v in
                v __finite? if best __finite? if v fabs best fabs f> else 1 end if v best! end end
            end
            from 1 + from!
        end
        best
    end
end

#__row_fill [*, c:Chart, x:float, per_row:float | up:int] -> [* | level:int]
# How much of the row `up` rows above the axis' low end a bar of x fills:
# 0 to 8 eighths from below, or 100 to 104 quarters from above for one
# under the line at 0.  (c is only passed by.)
word __row_fill
    let c:Chart x per up in
        x __finite? not if 0 ret end
        c.lo@ up int>float per f* f+
        let from in
            from per 0.001 f* f+ 0.0 f>= if
                x 0.0 f<= if 0 ret end
                x from f- per f/ 8.0 f* fround float>int 0 max 8 min
                # (a little is more than nothing)
                dup 0 == from per f< and from per 0.001 f* f<= and if drop 1 end
            else
                x 0.0 f>= if 100 ret end
                from per f+ x f- per f/ 4.0 f* fround float>int 0 max 4 min 100 +
            end
        end
    end
end

#__column_labels [*, c:Chart, group:int, cols:int, slot:int | indent:int] -> [*]
# The row of labels below the columns.
word __column_labels
    let c:Chart group cols slot indent in
        0 let w in
            cols for i in
                c i group * __bar_at let r:ChartRow in c r.name@ r.name_len@ __label_width w max w! end
            end
            w 0 == if ret end
            # a label at every `each` columns; in columns of 6 or more each has
            # its label, cut
            slot 6 >= if 1 else w slot + slot / end
            let each in
                c " " indent __times
                0 let at in
                    cols for i in
                        i each % 0 == if
                            c i group * __bar_at
                            let r:ChartRow in
                                c " " i slot * at - __times
                                i slot * at max at!
                                each slot * 1 - cols slot * at - min
                                let room in
                                    room c r.name@ r.name_len@ __label_width >= i 0 == or slot 6 >= or if
                                        at c r.name@ r.name_len@ room __label + at!
                                    end
                                end
                            end
                        end
                    end
                end
                c __eol
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Lines
# ---------------------------------------------------------------------------

# The picture: for each character a byte of its dots, and one of the
# series that has it.
struct __Grid
    field w i64
    field h i64
    field sx i64                # dots of a character, across and down
    field sy i64
    field bits ptr
    field who ptr
end

#__dot [*, g:__Grid, x:int, y:int | who:int] -> [*]
word __dot
    let g:__Grid x y who in
        x 0 < y 0 < or x g.w@ g.sx@ * >= or y g.h@ g.sy@ * >= or if ret end
        y g.sy@ / g.w@ * x g.sx@ / +
        let at in
            x g.sx@ % y g.sy@ %
            let dx dy in
                g.sy@ 4 == if dy 3 == if 64 dx shl else 1 dx 3 * dy + shl end
                else 1 dy g.sx@ * dx + shl end
            end
            g.bits@ at + dup u8@ rot bor u8!
            g.who@ at + who u8!
        end
    end
end

#__segment [*, g:__Grid, x0:int, y0:int, x1:int, y1:int | who:int] -> [*]
# A line of dots from one to the other.
word __segment
    let g:__Grid x0 y0 x1 y1 who in
        x1 x0 - abs y1 y0 - abs max
        let n in
            n 0 == if g x0 y0 who __dot ret end
            # (of a line far out of the picture only the part inside: a row a dot)
            0 n 1 + let from to in
                y1 y0 - abs n == if
                    g.h@ g.sy@ * 1 -
                    let last in
                        y1 y0 > if y0 neg 0 max from! last y0 - 1 + to min to!
                        else y0 last - 0 max from! y0 1 + to min to! end
                    end
                end
                to from - 0 max for k in k from + let i in
                    g x0 x1 x0 - i * 2 * n + n 2 * __floordiv +
                    y0 y1 y0 - i * 2 * n + n 2 * __floordiv +
                    who __dot
                end end
            end
        end
    end
end

#__floordiv [*, a:int | b:int] -> [* | q:int]
# a / b, rounded down (b > 0).
word __floordiv let a b in a 0 >= if a b / else a neg b + 1 - b / neg end end end

#__series_at [*, c:Chart | i:int] -> [* | r:ChartRow]
word __series_at swap Chart.series@ swap da_get as ChartRow end

#__series_range [* | c:Chart] -> [*, lo:float, hi:float | whole:flag]
# The least and greatest number of all series, and whether all are whole.
word __series_range
    0 0.0 0.0 1 let c:Chart any lo hi whole in
        c.series@ da_len for i in
            c i __series_at
            let r:ChartRow in
                r.n@ for k in
                    r.vals@ k cell@
                    let v in
                        v __finite? if
                            any if lo v fmin lo! hi v fmax hi! else v lo! v hi! 1 any! end
                            whole if v v ftrunc f== whole! end
                        end
                    end
                end
            end
        end
        lo hi whole
    end
end

#__longest [* | c:Chart] -> [* | n:int]
# The numbers of the longest series.
word __longest 0 let c:Chart n in c.series@ da_len for i in c i __series_at ChartRow.n@ n max n! end n end end

#chart_lines [*, sb:ptr | c:Chart] -> [* | sb:ptr]
# The series as lines over an x axis, on which each goes from end to end.
# The axis at the left starts at 0 unless the numbers are far from it (or
# Chart.low and high say otherwise).  Each line's name stands at its end.
word chart_lines
    let sb c:Chart in
        sb c.out!
        c __title
        c __longest 0 == if sb ret end
        c __series_range
        let lo hi whole in
            lo 0.0 f> lo hi lo f- f< and if 0.0 lo! end
            c.low@ __finite? if c.low@ lo! end
            c.high@ __finite? if c.high@ hi! end
            hi lo f< if lo hi! end
            c lo hi c.height@ 1 - 2 / 1 max c.unit@ whole __axis
        end
        c.hi@ c.lo@ f- c.step@ f/ fround float>int
        let steps in
            c steps __tick_width c __names_width
            let tw nw in
                __Grid.size halloc
                let g:__Grid in
                    defer g.bits@ hfree g hfree end
                    c.width@ tw - 2 - nw - 4 max g.w!
                    c.height@ 1 - steps / 1 max steps * 1 + g.h!
                    c.ascii@ if 1 else 2 end g.sx!
                    c.ascii@ c.cells@ CHART_BLOCKS == or if 2 else 4 end g.sy!
                    g.w@ g.h@ * 2 * halloc g.bits!
                    g.bits@ g.w@ g.h@ * 2 * memzero
                    g.bits@ g.w@ g.h@ * + g.who!
                    c.series@ da_len for i in c g i __draw_line end
                    c g steps tw __lines_rows
                    c " " tw __times
                    c g.w@ tw 2 + __x_axis
                end
            end
        end
        sb
    end
end

#__names_width [* | c:Chart] -> [* | n:int]
# The columns the names at the lines' ends take, a space before them.
word __names_width
    0 let c:Chart w in
        c.series@ da_len for i in
            c i __series_at let r:ChartRow in c r.name@ r.name_len@ __label_width w max w! end
        end
        # (in ASCII the character the line is made of stands before the name)
        w if w c.width@ 4 / min 1 + c.ascii@ c.series@ da_len 1 > and if 2 + end else 0 end
    end
end

#__y_of [*, c:Chart, g:__Grid | x:float] -> [* | y:int]
# The row of dots of a number: a step of the axis is in the middle of a
# character.  (Numbers outside the axis are outside the picture.)
word __y_of
    let c:Chart g:__Grid x in
        c.hi@ x f- c.hi@ c.lo@ f- f/ g.h@ 1 - g.sy@ * int>float f* g.sy@ 1 - int>float 2.0 f/ f+
        -1000000.0 fmax 1000000.0 fmin fround float>int
    end
end

#__draw_line [*, c:Chart, g:__Grid | i:int] -> [*]
word __draw_line
    let c:Chart g:__Grid i in
        c i __series_at 0 0 0
        let r:ChartRow have px py in
            r.n@ for k in
                r.vals@ k cell@
                let v in
                    v __finite? not if 0 have! else
                        r.n@ 1 > if k g.w@ g.sx@ * 1 - * 2 * r.n@ 1 - + r.n@ 1 - 2 * / else 0 end
                        c g v __y_of
                        let x y in
                            have if g px py x y i __segment else g x y i __dot end
                            x px! y py! 1 have!
                        end
                    end
                end
            end
        end
    end
end

#__put_cell [*, c:Chart, g:__Grid | at:int] -> [*]
# The character with those dots.
word __put_cell
    let c:Chart g:__Grid at in
        g.bits@ at + u8@
        let bits in
            c.ascii@ if
                c c.series@ da_len 1 > if
                    g.who@ at + u8@ 6 % match [0] => "*" [1] => "o" [2] => "+" [3] => "x" [4] => "=" [_] => "%" end
                else bits match [1] => "'" [2] => "." [_] => ":" end end
                __s
            elif g.sy@ 4 == if
                c.out@ bits 0x2800 + strbuf_append_utf8 drop
            else
                c bits match
                    [1] => "▘" [2] => "▝" [3] => "▀" [4] => "▖" [5] => "▌" [6] => "▞" [7] => "▛" [8] => "▗"
                    [9] => "▚" [10] => "▐" [11] => "▜" [12] => "▄" [13] => "▙" [14] => "▟" [_] => "█"
                end __s
            end
        end
    end
end

#__lines_rows [*, c:Chart, g:__Grid, steps:int | tw:int] -> [*]
# The rows of the picture, the axis before and the names after them.
word __lines_rows
    let c:Chart g:__Grid steps tw in
        g.h@ 1 - steps /
        # the series named at each row (its number + 1): where it ends, or
        # the next row that is free
        g.h@ 8 * halloc
        let k at in
            defer at hfree end
            at g.h@ 8 * memzero
            c.series@ da_len for i in c g i at __place_name end
            g.h@ for row in
                row k % 0 == if
                    c c.hi@ row k / int>float c.step@ f* f- tw __tick_right c " ┤" " +" __pick
                else c " " tw __times c " │" " |" __pick end
                -1 let hue in
                    at row cell@
                    let name in
                        g.w@ for x in
                            row g.w@ * x +
                            let cell in
                                g.bits@ cell + u8@ if
                                    g.who@ cell + u8@ hue != if g.who@ cell + u8@ hue! c hue __hue __color end
                                    c g cell __put_cell
                                else c " " __s end
                            end
                        end
                        name if
                            c name 1 - __series_at
                            let r:ChartRow in
                                c name 1 - __hue __color c " " __s
                                c.ascii@ c.series@ da_len 1 > and if
                                    c name 1 - 6 % match [0] => "*" [1] => "o" [2] => "+" [3] => "x" [4] => "=" [_] => "%" end __s
                                    c " " __s
                                end
                                c r.name@ r.name_len@ c.width@ 4 / __label drop
                                0 hue!
                            end
                        else c.out@ __trim end
                        hue 0 >= if c 0 __color end
                    end
                end
                c __eol
            end
        end
    end
end

#__place_name [*, c:Chart, g:__Grid, i:int | at:ptr] -> [*]
# The row for the name of series i: that of its last number, or the
# nearest that is free.
word __place_name
    let c:Chart g:__Grid i at in
        c i __series_at
        let r:ChartRow in
            r.name_len@ 0 == if ret end
            r.n@
            let k in
                while k 0 > if r.vals@ k 1 - cell@ __finite? not else 0 end do k 1 - k! end
                k 0 == if ret end
                c g r.vals@ k 1 - cell@ __y_of g.sy@ / 0 max g.h@ 1 - min
                let row in
                    g.h@ for d in
                        row d + let q in q g.h@ < if at q cell@ 0 == else 0 end if at q i 1 + cell! ret end end
                        row d - let q in q 0 >= if at q cell@ 0 == else 0 end if at q i 1 + cell! ret end end
                    end
                end
            end
        end
    end
end

#__x_axis [*, c:Chart, w:int | indent:int] -> [*]
# The line below a picture w wide, and the texts or numbers under it.
word __x_axis
    let c:Chart w indent in
        c.left_len@ c.right_len@ or if
            c " └" " +" __pick c "─" "-" __pick_text w __times c __eol
            c " " indent __times
            c c.left@ c.left_len@ w 2 / __label
            let used in
                c c.right@ c.right_len@ __label_width w used - 1 - min
                let rw in
                    c " " w used - rw - __times
                    rw 0 > if c c.right@ c.right_len@ rw __label drop end
                end
            end
            c __eol
            ret
        end
        c.x_low@ __finite? c.x_high@ __finite? and if c.x_low@ c.x_high@ 0 else 0.0 c __longest 1 - 1 max int>float 1 end
        let lo hi whole in
            hi lo f<= if lo 1.0 f+ hi! end
            c lo hi w 12 / 2 max c.x_unit@ whole __axis
            c lo fabs hi fabs fmax c.x_unit@ __axis_text
            c " └" " +" __pick
            w for x in
                c lo hi w x __tick_at if drop c "┬" "+" __pick else drop c "─" "-" __pick end
            end
            c __eol
            # the numbers, in the middle under their steps
            0 32 strbuf_new
            let at sb in
                c " " indent __times
                w for x in
                    c lo hi w x __tick_at if
                        let v in
                            sb strbuf_reset c v __tick strbuf_str
                            let text:str in
                                x text.len 2 / - w text.len - min 0 max
                                let from in
                                    from at at 0 > + >= if
                                        c " " from at - __times c text __s
                                        from text.len + at!
                                    end
                                end
                            end
                        end
                    else drop end
                end
                sb strbuf_free
                c __eol
            end
        end
    end
end

#__tick_at [*, c:Chart, lo:float, hi:float, w:int | x:int] -> [*, v:float | flag:flag]
# Whether a step of the axis from lo to hi, w characters long, is at
# character x: the step.
word __tick_at
    let c:Chart lo hi w x in
        # the step nearest to the middle of the character
        lo x int>float w 1 - 1 max int>float f/ hi lo f- f* f+ c.step@ f/ fround c.step@ f*
        let v in
            v hi lo f- 0.000001 f* f+ lo f< v hi lo f- 0.000001 f* f- hi f> or if v 0 ret end
            v
            v lo f- hi lo f- f/ w 1 - int>float f* fround float>int x ==
        end
    end
end

# ---------------------------------------------------------------------------
#  Histograms and heat maps
# ---------------------------------------------------------------------------

#chart_histogram [*, sb:ptr | c:Chart] -> [* | sb:ptr]
# The numbers of the first series, counted in ranges of the same round
# size (Chart.height of them at most): a bar for each range.  A range holds
# its first number and not its last.
word chart_histogram
    let sb c:Chart in
        c.series@ da_len 0 == if sb c.out! c __title sb ret end
        c 0 __series_at
        let r:ChartRow in
            c __series_range
            let lo hi whole in
                c.low@ __finite? if c.low@ lo! end
                c.high@ __finite? if c.high@ hi! end
                # as many ranges as the count's logarithm to 2 and one, 4 at least
                r.n@ 1 let n bins in
                    while n 1 > do n 2 / n! bins 1 + bins! end
                    bins 4 max c.height@ 1 max min bins!
                    lo hi f== whole and if hi 1.0 f+ hi! end
                    c lo hi bins c.unit@ whole __axis
                end
                chart_new
                let t:Chart in
                    defer t chart_free end
                    c.width@ t.width! c.ascii@ t.ascii! c.color@ t.color!
                    t c.title@ c.title_len@ chart_title
                    c.hi@ c.lo@ f- c.step@ f/ fround float>int
                    # (a number at the very end starts a range of its own)
                    hi c.hi@ f== if 1 + end
                    let bins in
                        bins 8 * halloc 64 strbuf_new
                        let counts text in
                            defer counts hfree text strbuf_free end
                            counts bins 8 * memzero
                            r.n@ for i in
                                r.vals@ i cell@
                                let v in
                                    v __finite? if
                                        v c.lo@ f- c.step@ f/ 0.0000001 f+ ffloor float>int
                                        let k in k 0 >= k bins < and if counts k 8 * + 1 +! end end
                                    end
                                end
                            end
                            # (the empty ranges at the end)
                            while bins 1 > if counts bins 1 - cell@ 0 == else 0 end do bins 1 - bins! end
                            c bins __tick_width
                            let w in
                                bins for i in
                                    text strbuf_reset drop
                                    text c c.lo@ i int>float c.step@ f* f+ w __append_right
                                    text t.ascii@ if " - " else " – " end strbuf_append drop
                                    text c c.lo@ i 1 + int>float c.step@ f* f+ w __append_right
                                    t text strbuf_str counts i cell@ chart_bar
                                end
                            end
                        end
                    end
                    sb t chart_bars
                end
            end
        end
    end
end

#__append_right [*, sb:ptr, c:Chart, x:float | w:int] -> [*]
# A number of c's axis at the right of w columns.
word __append_right
    let sb c:Chart x w in
        32 strbuf_new let one in
            one c x __tick drop
            sb sb strbuf_len w one strbuf_len - + ' ' strbuf_pad_to one strbuf_str strbuf_append drop
            one strbuf_free
        end
    end
end

const __SHADES 11

#__shade [* | i:int] -> [* | code:int]
# The color (of 256) for the i-th of 11 steps from little to much.
word __shade
    match
        [0] => 17 [1] => 18 [2] => 24 [3] => 30 [4] => 36 [5] => 42 [6] => 77 [7] => 113 [8] => 149 [9] => 185 [_] => 226
    end
end

#__shade_cell [*, c:Chart, share:float | n:int] -> [*]
# n characters as dark (or as light) as the share, 0 to 1.
word __shade_cell
    let c:Chart share n in
        c.color@ 256 == if
            c.out@ "\e[48;5;" strbuf_append share __SHADES 1 - int>float f* fround float>int __shade strbuf_append_int "m" strbuf_append drop
            c " " n __times c 0 __color
        elif c.ascii@ if
            " .:-=+*#%@" drop share 9.0 f* fround float>int + 1
            let text:str in c text n __times end
        else
            share 4.0 f* fround float>int match [0] => " " [1] => "░" [2] => "▒" [3] => "▓" [_] => "█" end
            let text:str in c text n __times end
        end
    end
end

#__heat_key [*, c:Chart, lo:float, hi:float | indent:int] -> [*]
# The row that shows what the shades mean, when it has room.
word __heat_key
    32 strbuf_new 32 strbuf_new let c:Chart lo hi indent from to in
        from lo c.unit@ strbuf_append_amount " " strbuf_append drop
        to " " strbuf_append hi c.unit@ strbuf_append_amount drop
        from strbuf_len to strbuf_len + __SHADES + indent + c.width@ <= if
            c " " indent __times c from strbuf_str __s
            __SHADES for i in c i int>float __SHADES 1 - int>float f/ 1 __shade_cell end
            c to strbuf_str __s c __eol
        end
        from strbuf_free to strbuf_free
    end
end

#chart_heat [*, sb:ptr | c:Chart] -> [* | sb:ptr]
# A row for each series, a character or more for each number: the darker the
# greater (with 256 colors: from blue to yellow).  Of more numbers than have
# room each character is the mean of some that follow each other.  The last
# row shows what the shades mean.
word chart_heat
    let sb c:Chart in
        sb c.out!
        c __title
        c __longest
        let n in
            n 0 == if sb ret end
            c __series_range drop
            let lo hi in
                lo 0.0 f> if 0.0 lo! end
                c.low@ __finite? if c.low@ lo! end
                c.high@ __finite? if c.high@ hi! end
                hi lo f<= if lo 1.0 f+ hi! end
                0 c.series@ da_len for i in
                    c i __series_at let r:ChartRow in c r.name@ r.name_len@ __label_width max end
                end c.width@ 3 / min
                let lw in
                    c.width@ lw - 2 - 1 max
                    let room in
                        n room min room n / 1 max 4 min
                        let cols each in
                            c.series@ da_len for i in
                                c i __series_at
                                let r:ChartRow in
                                    c r.name@ r.name_len@ lw __label_left c " │" " |" __pick
                                    cols for x in
                                        x n * cols / x 1 + n * cols /
                                        let from to in
                                            r.vals@ from r.n@ min to r.n@ min __mean
                                            let v in
                                                v __finite? if c v lo f- hi lo f- f/ 0.0 fmax 1.0 fmin each __shade_cell
                                                else c " " each __times end
                                            end
                                        end
                                    end
                                    c __eol
                                end
                            end
                            c " " lw __times c cols each * lw 2 + __x_axis
                            c lo hi lw 2 + __heat_key
                        end
                    end
                end
            end
        end
        sb
    end
end

#chart_print [*, c:Chart | draw:Quot] -> [*]
# Writes a chart to standard output: `c q( chart_lines ) chart_print`.
# draw [*, sb:ptr | c:Chart] -> [* | sb:ptr] appends its text.
word chart_print
    let c draw in
        4096 strbuf_new c draw qcall
        dup strbuf_str write_buf strbuf_free
    end
end
