# chart.sl: each chart as text, in Unicode, ASCII and with colors; the
# numbers' units; and random charts, no row of which is wider than asked.
import stdlib.sl
import chart.sl
import rand.sl
import unicode.sl

#plain [*] -> [* | c:Chart]
# A chart that looks the same wherever the test runs.
word plain
    chart_new let c:Chart in
        60 c.width! 8 c.height! 0 c.ascii! 0 c.color! CHART_BRAILLE c.cells!
        c
    end
end

#amount [*, x:float | unit] -> [*]
word amount 32 strbuf_new -rot strbuf_append_amount dup strbuf_str write_buf " / " write_buf strbuf_free end

word amounts
    [ 0.0 1.0 999.0 1234.0 99999.0 123456.0 -1500000.0 0.5 0.00123 12.345 999.96 1e15 ] let l in
        CHART_PERCENT 1 + for unit in l @ for i in l i 1 + 8 * + @ unit amount end cr end
        l arr_free
    end
    3.6e12 CHART_NS amount 9e10 CHART_NS amount 999960000.0 CHART_NS amount cr
end

word statuses
    let c:Chart in
        c "requests by status" chart_title
        c "200" 9120 chart_bar c "304 not modified" 2210 chart_bar c "404" 310 chart_bar
        c "500" 3 chart_bar c "501" 0 chart_bar
    end
end

word bars
    plain let c:Chart in
        c statuses
        c q( chart_bars ) chart_print c q( chart_columns ) chart_print
        1 c.ascii!
        c q( chart_bars ) chart_print c q( chart_columns ) chart_print
        0 c.ascii! 8 c.color! 24 c.width! 3 c.height!
        c q( chart_bars ) chart_print c q( chart_columns ) chart_print
        c chart_clear 0 c.color! 60 c.width! 8 c.height! CHART_PERCENT c.unit!
        c "change" chart_title
        c "nbody" -12.5 chart_bar_f c "sort" 3.25 chart_bar_f c "json" 0.0 chart_bar_f c "hash" -1.0 chart_bar_f
        c "gone" 0.0 0.0 f/ chart_bar_f
        c q( chart_bars ) chart_print c q( chart_columns ) chart_print
        1 c.ascii! c q( chart_bars ) chart_print c q( chart_columns ) chart_print
        # more bars than columns: the highest of each group
        c chart_clear c "" chart_title 0 c.ascii! CHART_PLAIN c.unit! 30 c.width!
        100 for i in c i int>str i 50 - abs chart_bar end
        c q( chart_columns ) chart_print
        c chart_free
    end
end

word line_charts
    plain 1600 halloc 1600 halloc let c:Chart a b in
        200 for i in
            a i i int>float 0.05 f* fsin 40.0 f* 50.0 f+ cell!
            b i i int>float 0.03 f* fcos 20.0 f* 30.0 f+ cell!
        end
        c "read" a 200 chart_series_f
        c q( chart_lines ) chart_print
        c "write" b 200 chart_series_f
        c "10:00" "now" chart_ends
        c q( chart_lines ) chart_print
        CHART_BLOCKS c.cells! c q( chart_lines ) chart_print
        1 c.ascii! c q( chart_lines ) chart_print
        c q( chart_histogram ) chart_print c q( chart_heat ) chart_print
        0 c.ascii! c q( chart_histogram ) chart_print c q( chart_heat ) chart_print
        256 c.color! 20 c.width! 4 c.height! c q( chart_heat ) chart_print c q( chart_lines ) chart_print
        c chart_free
        # bytes, times, a gap, numbers on the x axis
        plain c!
        20 for i in a i i i * 40 * cell! end
        c "" a 20 chart_series CHART_BYTES c.unit! CHART_NS c.x_unit! 0.0 c.x_low! 1.2e12 c.x_high!
        c q( chart_lines ) chart_print
        c chart_clear CHART_NS c.unit!
        20 for i in a i i 7 == if 0.0 0.0 f/ else i int>float 1e6 f* 2e6 f+ end cell! end
        c "ms" a 20 chart_series_f c q( chart_lines ) chart_print
        c chart_free a hfree b hfree
    end
end

word texts
    plain 256 strbuf_new { 3 1 4 1 5 9 2 6 } let c:Chart sb v in
        sb c v 8 + 8 chart_spark "|" strbuf_append c 30 100 20 chart_gauge "|" strbuf_append c 0 0 5 chart_gauge "|\n" strbuf_append drop
        4 c.width! sb c v 8 + 8 chart_spark "|" strbuf_append c v 8 + 0 chart_spark "|\n" strbuf_append drop
        1 c.ascii! 80 c.width!
        sb c v 8 + 8 chart_spark "|" strbuf_append c 30 100 20 chart_gauge "|\n" strbuf_append drop
        sb strbuf_str write_buf
        # labels: control characters, wide ones, too long
        sb strbuf_reset drop 30 c.width!
        c "a\e[31mb" 1 chart_bar c "日本語日本語日本語" 2 chart_bar
        sb c chart_bars drop 0 c.ascii! sb c chart_bars drop
        # no numbers
        c chart_clear sb c chart_bars c chart_columns c chart_lines c chart_histogram c chart_heat drop
        sb strbuf_str write_buf
        sb strbuf_free c chart_free
    end
end

#widest [*, addr | len] -> [* | n]
word widest
    0 let text:str most in
        while text.len 0 > do
            text 10 index_of_byte let n in
                text.ptr n str_width most max most!
                text n 1 + - swap n 1 + + swap text!
            end
        end
        most
    end
end

word random
    7 srand
    plain 4096 strbuf_new 4000 halloc 0 let c:Chart sb v bad in
        600 for round in
            c chart_clear
            rand 70 u% 20 + c.width! rand 12 u% 1 + c.height! rand 2 u% c.ascii! rand 2 u% c.cells! rand 4 u% c.unit! rand 4 u% c.x_unit!
            rand 12 u% let size in
                1 size for 10 * end let scale in
                    rand 40 u% rand 3 u% 0 == if 5 * end for i in
                        c i int>str rand 5 u% 0 == if 2drop "a label that is long" end
                        rand scale u% as int rand 3 u% 0 == if neg end chart_bar
                    end
                    rand 4 u% for s in
                        rand 500 u% let n in
                            n for i in v i rand scale u% as int cell! end
                            c s int>str v n chart_series
                        end
                    end
                end
            end
            5 for k in
                sb strbuf_reset c k match [0] => chart_bars [1] => chart_columns [2] => chart_lines [3] => chart_histogram [_] => chart_heat end
                strbuf_str widest c.width@ > if bad 1 + bad! round puti " " write_buf k puti cr end
            end
        end
        bad puti cr
        c chart_free sb strbuf_free v hfree
    end
end

# Numbers no axis can hold with all their digits, and lines far out of the
# picture (which took seconds).
word extremes
    1.7e308 CHART_PLAIN amount -1.7e308 CHART_BYTES amount 2e40 CHART_NS amount 1e18 CHART_PERCENT amount 5e-324 CHART_PLAIN amount cr
    plain 4096 strbuf_new let c:Chart sb in
        40 c.width! 5 c.height!
        c "a" 1.7e308 chart_bar_f c "b" -1.7e308 chart_bar_f c "c" 5e-324 chart_bar_f
        [ 1.7e308 -1.7e308 3.0 ] let l in c "s" l 8 + 3 chart_series_f l arr_free end
        sb c chart_bars c chart_columns c chart_lines c chart_histogram c chart_heat drop
        c chart_clear 1000.0 c.high! 0.0 c.low!
        [ 1.7e308 -1.7e308 1e9 5.0 ] let l in 1000 for c "" l 8 + 4 chart_series_f end l arr_free end
        sb c chart_lines drop
        c chart_clear 0x7ff8000000000000 as float dup c.low! c.high!
        [ 1e-300 3e-300 2e-300 ] let l in c "t" l 8 + 3 chart_series_f l arr_free end
        sb c chart_lines strbuf_str write_buf
        sb strbuf_free c chart_free
    end
end

word main amounts bars line_charts texts random extremes 0 end
