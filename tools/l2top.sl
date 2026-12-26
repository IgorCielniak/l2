# l2top - `l2 top`: what the machine does, in the terminal
#
#   l2 top                        the screen (q quits, ? helps)
#   l2 top --once                 printed once: the machine and its busiest processes
#   l2 top --once --json          the same as JSON, all processes
#
# libs/proc.sl reads and parses /proc and /sys, libs/l2top.sl makes the
# numbers of it, this file draws them (libs/tui.sl, tui_table.sl and
# tui_chart.sl) and takes the keys.

flags "--no-ct-run-main"
import stdlib.sl
import argparse.sl
import errno.sl
import except.sl
import float.sl
import fmt.sl
import process.sl
import time.sl
import ../libs/tui.sl
import ../libs/tui_table.sl
import ../libs/tui_chart.sl
import ../libs/l2top.sl

enum View processes charts disks network end
enum Mode normal filter signals ask details help end

const SIGNALS "TERM INT HUP KILL STOP CONT QUIT USR1 USR2"

struct App
    field t Top*
    field scr ptr
    field c Chart*
    field view View
    field mode Mode
    field quit flag
    field paused flag
    field interval i64          # nanoseconds
    # the processes
    field table TuiTable*
    field by TopBy
    field dir i64
    field tree flag
    field mine flag             # only the user's own
    field kernel flag           # those of the kernel too
    field moved flag            # the selection was moved: it stays on its process
    field filter ptr            # a tui input
    # one of them: in the details, or to get a signal
    field pid i64
    field start i64
    field details ptr           # a tui view
    field signals ptr           # a tui list
    field signal i64
    # the other tables
    field disks TuiTable*
    field nets TuiTable*
    # a line said at the bottom, and until when
    field said ptr
    field said_until i64
end

# ---------------------------------------------------------------------------
#  Colours and small texts
# ---------------------------------------------------------------------------

#level-attr [* | share:int] -> [* | attr:int]
# Green, yellow and red as something fills up.
word level-attr
    match
        [*] when 900 >= => TUI_RED tui_color
        [*] when 600 >= => TUI_YELLOW tui_color
        [_] => TUI_GREEN tui_color
    end
end

#put-share [*, scr, row, col, share:int | attr:int] -> [*]
# A share in five columns, at the right: ` 12.3`.
word put-share
    let scr row col share attr in
        8 strbuf_new share strbuf_append_share let sb in
            scr row col 5 sb strbuf_len - 0 max + sb strbuf_str attr tui_put drop
            sb strbuf_free
        end
    end
end

const EIGHTHS "▏▎▍▌▋▊▉█"

#meter [*, scr, row, col, width, share:int | attr:int] -> [*]
# A bar as long as the share of the width.
word meter
    let scr row col w share attr in
        share 0 max 1000 min w * 8 * 500 + 1000 / let n in
            scr row col 1 w '·' TUI_DIM tui_fill
            scr row col 1 n 8 / '█' attr tui_fill
            n 8 % let rest in
                rest if scr row col n 8 / + EIGHTHS drop rest 1 - 3 * + 3 attr tui_put drop end
            end
        end
    end
end

#say [*, app:App | text:str] -> [*]
# Shows a line at the bottom for some seconds.
word say
    let app:App text:str in
        app.said@ strbuf_reset text strbuf_append app.said!
        monotonic_ns 4000000000 + app.said_until!
    end
end

# ---------------------------------------------------------------------------
#  The processes' table
# ---------------------------------------------------------------------------

#proc-at [*, app:App | row:int] -> [* | p:TopProc]
word proc-at let app:App row in app.t@ Top.procs@ row ProcList.get end end

#proc-cell [*, sb:ptr, row:int, col:TopBy | app:App] -> [* | sb:ptr]
word proc-cell
    let sb row col app:App in
        app row proc-at let p:TopProc in
            sb
            col match
                [TopBy.pid] => p.pid@ strbuf_append_int
                [TopBy.user] => p.user@ TopUser.name@ p.user@ TopUser.name_len@ strbuf_append
                [TopBy.state] => p.state@ strbuf_append_char
                [TopBy.nice] => p.nice@ strbuf_append_int
                [TopBy.threads] => p.threads@ strbuf_append_int
                [TopBy.cpu] => p.cpu@ strbuf_append_share
                [TopBy.share] => p.memory@ app.t@ Top.memory@ top_share strbuf_append_share
                [TopBy.memory] => p.memory@ strbuf_append_short
                [TopBy.time] => p.ticks@ PROC_HZ / strbuf_append_clock
                [TopBy.command] => app.tree@ if p strbuf_append_branch end p.command@ p.command_len@ strbuf_append
            end
        end
    end
end

#proc-look [*, row:int, col:TopBy, attr:int | app:App] -> [* | attr:int]
word proc-look
    let row col attr app:App in
        app row proc-at let p:TopProc in
            # (the row selected keeps one look)
            attr if attr ret end
            col match
                [TopBy.cpu] => p.cpu@ 5 >= if p.cpu@ level-attr else TUI_DIM end
                [TopBy.state] =>
                    p.state@ match
                        ['R'] => TUI_GREEN tui_color
                        ['D' | 'Z'] => TUI_RED tui_color
                        ['T' | 't'] => TUI_YELLOW tui_color
                        [_] => TUI_DIM
                    end
                [TopBy.command] => p.command@ c@ '[' == if TUI_DIM else 0 end
                [_] => 0
            end
        end
    end
end

#proc-shown? [*, row:int | app:App] -> [* | flag:flag]
word proc-shown?
    let row app:App in
        app row proc-at let p:TopProc in
            app.mine@ if p.user@ TopUser.uid@ syscall.geteuid != if 0 ret end end
            # (2 is kthreadd, which starts the kernel's own)
            app.kernel@ not p.pid@ 2 == p.parent@ 2 == or and if 0 ret end
            app.tree@ if p top_hidden? not else 1 end
        end
    end
end

#arrange [* | app:App] -> [*]
# Puts the processes in their order.
word arrange
    let app:App in
        app.t@ app.by@ app.dir@ top_sort
        app.tree@ if app.t@ top_tree end
    end
end

#renew [* | app:App] -> [*]
# The tables take over what was read.
word renew
    let app:App in
        app arrange
        app.table@ app.t@ Top.procs@ ProcList.len tui_table_set_count
        # (until the user picks one the first stays selected, whichever it is)
        app.moved@ not if app.table@ 0 tui_table_select_at end
        app.disks@ app.t@ Top.mounts@ TopMounts.len tui_table_set_count
        app.nets@ app.t@ Top.nets@ TopNets.len tui_table_set_count
    end
end

#selected [* | app:App] -> [* | p:TopProc]
# The process selected, 0 when there is none.
word selected
    let app:App in
        app.table@ tui_table_row let row in row 0 < if 0 as TopProc else app row proc-at end end
    end
end

#chosen [* | app:App] -> [* | p:TopProc]
# The process the details or a signal are for, 0 when it is gone.
word chosen
    let app:App in
        app.t@ app.pid@ top_find let p:TopProc in
            p if p.start@ app.start@ == else 0 end if p else 0 as TopProc end
        end
    end
end

# ---------------------------------------------------------------------------
#  The other tables
# ---------------------------------------------------------------------------

#disk-cell [*, sb:ptr, row:int, col:int | app:App] -> [* | sb:ptr]
word disk-cell
    let sb row col app:App in
        app.t@ Top.mounts@ row TopMounts.get let m:TopMount in
            app.t@ m top_mount_dev let d:TopDev in
                sb
                col match
                    [0] => m.path@ m.path_len@ strbuf_append
                    [1] => m.source@ m.source_len@ strbuf_append
                    [2] => m.type@ m.type_len@ strbuf_append
                    [3] => m.size@ strbuf_append_short
                    [4] => m.used@ strbuf_append_short
                    [5] => m.available@ strbuf_append_short
                    [6] => m.used@ m.used@ m.available@ + top_share strbuf_append_share
                    [7] => d if d.read_rate@ strbuf_append_short else "-" strbuf_append end
                    [_] => d if d.write_rate@ strbuf_append_short else "-" strbuf_append end
                end
            end
        end
    end
end

#disk-value [*, row:int, col:int | app:App] -> [* | n:int]
word disk-value
    let row col app:App in
        app.t@ Top.mounts@ row TopMounts.get let m:TopMount in
            app.t@ m top_mount_dev let d:TopDev in
                col match
                    [3] => m.size@
                    [4] => m.used@
                    [5] => m.available@
                    [6] => m.used@ m.used@ m.available@ + top_share
                    [7] => d if d.read_rate@ else -1 end
                    [_] => d if d.write_rate@ else -1 end
                end
            end
        end
    end
end

#net-value [*, row:int, col:int | app:App] -> [* | n:int]
word net-value
    let row col app:App in
        app.t@ Top.nets@ row TopNets.get let n:TopNet in
            col match
                [1] => n.in_rate@
                [2] => n.out_rate@
                [3] => n.in_bytes@
                [4] => n.out_bytes@
                [_] => n.errors@
            end
        end
    end
end

#net-cell [*, sb:ptr, row:int, col:int | app:App] -> [* | sb:ptr]
word net-cell
    let sb row col app:App in
        app.t@ Top.nets@ row TopNets.get let n:TopNet in
            col 0 == if sb n.name@ n.name_len@ strbuf_append
            elif col 5 == if sb n.errors@ strbuf_append_int
            else sb row col app net-value strbuf_append_short end
        end
    end
end

# ---------------------------------------------------------------------------
#  Drawing
# ---------------------------------------------------------------------------

#draw-chart [*, app:App, row, col, height, width, title:str, a:Ring, an:str, b:Ring, bn:str | unit:int] -> [*]
# One or two (b 0: one) lines over the last minutes, as far back as two
# reads a column reach.
word draw-chart
    let app:App row col h w title:str a:Ring an:str b:Ring bn:str unit in
        h 4 < w 24 < or if ret end
        app.c@ let c:Chart in
            c chart_clear
            c title chart_title
            unit c.unit!
            unit CHART_PERCENT == if 0.0 c.low! 100.0 c.high! else 0.0 c.low! F_NAN c.high! end
            w 8 - 2 * TOP_HISTORY min 2 max let n in
                n cells halloc let vals in
                    2 for i in
                        i if b bn else a an end let r:Ring name:str in
                            r if
                                # (what is not known yet is a gap at the left)
                                r n ring_last let from:ptr had in
                                    n had - for k in vals k F_NAN cell! end
                                    had for k in
                                        from k cell@ int>float unit CHART_PERCENT == if 10.0 f/ end
                                        vals n had - k + rot cell!
                                    end
                                end
                                c name vals n chart_series_f
                            end
                        end
                    end
                    vals hfree
                end
                # (how long that is)
                32 strbuf_new "-" strbuf_append n 1 - app.interval@ 1000000 / * 1000 / strbuf_append_clock let sb in
                    c sb strbuf_str "now" chart_ends
                    sb strbuf_free
                end
            end
            app.scr@ row col h w c q( chart_lines ) tui_chart
        end
    end
end

#cpu-chart [*, app:App, row, col, height | width] -> [*]
word cpu-chart
    let app:App row col h w in
        app row col h w "processor" app.t@ Top.past_cpu@ "" 0 as Ring "" CHART_PERCENT draw-chart
    end
end

#memory-chart [*, app:App, row, col, height | width] -> [*]
word memory-chart
    let app:App row col h w in
        app.t@ let t:Top in
            app row col h w "memory" t.past_memory@ "used" t.swap@ if t.past_swap@ else 0 as Ring end "swap" CHART_BYTES draw-chart
        end
    end
end

#disk-chart [*, app:App, row, col, height | width] -> [*]
word disk-chart
    let app:App row col h w in
        app row col h w "disks, a second" app.t@ Top.past_read@ "read" app.t@ Top.past_write@ "written" CHART_BYTES draw-chart
    end
end

#net-chart [*, app:App, row, col, height | width] -> [*]
word net-chart
    let app:App row col h w in
        app row col h w "network, a second" app.t@ Top.past_in@ "in" app.t@ Top.past_out@ "out" CHART_BYTES draw-chart
    end
end

#draw-title [*, app:App, row | width] -> [*]
# The machine at the left, the views at the right.
word draw-title
    let app:App row w in
        app.t@ app.scr@ let t:Top scr in
            128 strbuf_new " " strbuf_append t top_title
            "  up " strbuf_append t.uptime@ strbuf_append_clock
            "  load" strbuf_append 3 for i in " " strbuf_append t i Top.loads@[] 2 strbuf_append_fixed end
            let sb in
                scr row sb strbuf_str TUI_REVERSE tui_bar
                sb strbuf_free
            end
            app.paused@ if scr row w 9 - " paused " TUI_BOLD TUI_REVERSE bor tui_put drop end
        end
    end
end

const VIEW_NAMES "1 processes|2 charts|3 disks|4 network"

#view-names [*] -> [* | names:ptr]
word view-names VIEW_NAMES '|' split_char end

#draw-tabs [*, app:App | row] -> [*]
word draw-tabs
    let app:App row in
        view-names let names in
            app.scr@ row 0 names app.view@ TUI_DIM TUI_BOLD TUI_UNDERLINE bor tui_tabs let col in
                app.view@ View.processes == app.filter@ tui_input_text nip app.mode@ Mode.filter == or and if
                    app.scr@ row col 2 + "filter: " TUI_DIM tui_put drop
                    app.filter@ app.scr@ row col 10 + app.scr@ tui_cols col 11 + - 1 max app.mode@ Mode.filter == if TUI_UNDERLINE else TUI_YELLOW tui_color end
                    tui_input_draw
                    app.mode@ Mode.filter != if app.scr@ tui_cursor_hide end
                end
            end
            names strlist_free
        end
    end
end

const LEVELS "▁▂▃▄▅▆▇█"

#draw-cores [*, app:App, row, col, height | width] -> [* | rows:int]
# A meter for each core, or when there are too many for the room one for all
# and a line with a small bar for each.
word draw-cores
    let app:App row col h w in
        app.t@ Top.cores@ app.scr@ let cores scr in
            cores TopCores.len 1 - let n in
                n 1 < if 0 ret end
                # (as few next to each other as there are rows for)
                n h + 1 - h / w 1 + 16 / 1 max min let across in
                    n across + 1 - across / let rows in
                        rows h <= if
                            w 1 + across / 1 - let each in
                                n for i in
                                    cores i 1 + TopCores.get let k:TopCore in
                                        row i rows % + col i rows / each 1 + * + let y x in
                                            scr y x k.id@ int>str TUI_CYAN tui_color 3 tui_put_pad
                                            scr y x 3 + each 9 - 0 max k.use@ k.use@ level-attr meter
                                            scr y x each + 5 - k.use@ 0 put-share
                                        end
                                    end
                                end
                            end
                            rows ret
                        end
                    end
                end
                scr row col "cpu" TUI_CYAN tui_color tui_put drop
                scr row col 4 + w 10 - 0 max app.t@ Top.cpu@ app.t@ Top.cpu@ level-attr meter
                scr row col w + 5 - app.t@ Top.cpu@ 0 put-share
                h 2 < if 1 ret end
                n w min for i in
                    cores i 1 + TopCores.get TopCore.use@ let use in
                        scr row 1 + col i + LEVELS drop use 7 * 500 + 1000 / 3 * + 3 use level-attr tui_put drop
                    end
                end
                2
            end
        end
    end
end

#draw-amount [*, app:App, row, col, width, name:str, used:int | whole:int] -> [*]
# `mem ███··· 1.1G/14G`
word draw-amount
    let app:App row col w name:str used whole in
        app.scr@ let scr in
            scr row col name TUI_CYAN tui_color tui_put drop
            16 strbuf_new used strbuf_append_short "/" strbuf_append whole strbuf_append_short let sb in
                scr row col 5 + w 17 - 0 max used whole top_share used whole top_share level-attr meter
                scr row col w + sb strbuf_len - sb strbuf_str 0 tui_put drop
                sb strbuf_free
            end
        end
    end
end

#draw-flow [*, app:App, row, col, name:str, in_:int, in_name:str, out_:int | out_name:str] -> [*]
# `net  in 1.2K/s  out 380B/s`
word draw-flow
    let app:App row col name:str in_ in_name:str out_ out_name:str in
        app.scr@ let scr in
            scr row col name TUI_CYAN tui_color tui_put drop
            48 strbuf_new in_name strbuf_append " " strbuf_append in_ strbuf_append_short "/s  " strbuf_append
            out_name strbuf_append " " strbuf_append out_ strbuf_append_short "/s" strbuf_append let sb in
                scr row col 5 + sb strbuf_str 0 tui_put drop
                sb strbuf_free
            end
        end
    end
end

#draw-counts [*, app:App, row | col] -> [*]
word draw-counts
    let app:App row col in
        app.t@ let t:Top in
            64 strbuf_new t.procs@ ProcList.len strbuf_append_int " processes, " strbuf_append t.threads@ strbuf_append_int
            " threads, " strbuf_append t.running@ strbuf_append_int " running" strbuf_append let sb in
                app.scr@ row col sb strbuf_str 0 tui_put drop
                sb strbuf_free
            end
        end
    end
end

#draw-numbers [*, app:App, row, col, height | width] -> [* | rows:int]
# Memory, swap, disk, network and the counts, as many as there is room for.
word draw-numbers
    let app:App row col h w in
        app.t@ 0 let t:Top at in
            at h < if app row col w "mem" t.memory_used@ t.memory@ draw-amount at 1 + at! end
            at h < t.swap@ 0 > and if app row at + col w "swap" t.swap_used@ t.swap@ draw-amount at 1 + at! end
            at h < if app row at + col "disk" t.disk_read@ "read" t.disk_write@ "write" draw-flow at 1 + at! end
            at h < if app row at + col "net" t.net_in@ "in" t.net_out@ "out" draw-flow at 1 + at! end
            at h < if app row at + col draw-counts at 1 + at! end
            at
        end
    end
end

#draw-summary [*, app:App, row, height | width] -> [* | rows:int]
# The meters, next to each other when the screen is wide enough.
word draw-summary
    let app:App row h w in
        h 1 < if 0 ret end
        w 72 >= if
            w 3 - 2 / let half in
                app row 1 h 5 max half draw-cores
                app row half 3 + h 5 min w half - 4 - draw-numbers max
            end
        else
            app row 1 h 3 / 1 max w 2 - draw-cores let used in
                used app row used + 1 h used - w 2 - draw-numbers +
            end
        end
    end
end

const PROC_HINTS "Enter details  k signal  / filter  t tree  < > sort  r reverse  u mine  p pause  ? help  q quit"
const OTHER_HINTS "Tab next view  < > sort  r reverse  p pause  ? help  q quit"

#draw-bottom [*, app:App, row | width] -> [*]
# What was said last, or the keys.
word draw-bottom
    let app:App row w in
        app.scr@ let scr in
            app.said@ strbuf_len monotonic_ns app.said_until@ < and if
                scr row 1 app.said@ strbuf_str TUI_YELLOW tui_color tui_put drop
            elif app.mode@ Mode.filter == if
                scr row 1 "Enter keep it  Esc none" TUI_BOLD TUI_DIM w tui_hints drop
            else
                scr row 1 app.view@ View.processes == if PROC_HINTS else OTHER_HINTS end TUI_BOLD TUI_DIM w tui_hints drop
            end
        end
    end
end

#columns [*, app:App | width] -> [*]
# Leaves out what matters least on a narrow screen.
word columns
    let app:App w in
        app.table@ let table:TuiTable in
            table TopBy.nice w 100 >= tui_table_show
            table TopBy.threads w 90 >= tui_table_show
            table TopBy.share w 70 >= tui_table_show
            table TopBy.time w 60 >= tui_table_show
            table TopBy.user w 46 >= tui_table_show
        end
    end
end

#draw-view [*, app:App, row, height | width] -> [*]
word draw-view
    let app:App row h w in
        h 1 < if ret end
        app.view@ match
            [View.processes] =>
                # (charts only where the table keeps most of the room)
                h 24 >= if
                    w 40 / 1 max 3 min let n in
                        w n / let each in
                            app row 0 7 each 1 - cpu-chart
                            n 1 > if app row each 7 each 1 - net-chart end
                            n 2 > if app row each 2 * 7 each 1 - memory-chart end
                        end
                    end
                    row 8 + row! h 8 - h!
                end
                app w columns
                app.table@ app.scr@ row 0 h w tui_table_draw
            [View.charts] =>
                w 90 >= if
                    h 2 / w 2 / let hh ww in
                        app row 0 hh ww 1 - cpu-chart
                        app row ww hh w ww - memory-chart
                        app row hh + 0 h hh - ww 1 - disk-chart
                        app row hh + ww h hh - w ww - net-chart
                    end
                else
                    h 6 / 1 max 4 min let n in
                        h n / let each in
                            app row 0 each w cpu-chart
                            n 1 > if app row each + 0 each w net-chart end
                            n 2 > if app row each 2 * + 0 each w disk-chart end
                            n 3 > if app row each 3 * + 0 each w memory-chart end
                        end
                    end
                end
            [View.disks] =>
                h 14 >= if app row h + 9 - 0 9 w disk-chart h 10 - h! end
                app.disks@ app.scr@ row 0 h w tui_table_draw
            [View.network] =>
                h 14 >= if app row h + 9 - 0 9 w net-chart h 10 - h! end
                app.nets@ app.scr@ row 0 h w tui_table_draw
        end
    end
end

#window [*, app:App, height, width, title:str] -> [*, row, col, height | width]
# A box in the middle of the screen, as large as fits: what is inside it.
word window
    let app:App h w title:str in
        app.scr@ let scr in
            h scr tui_rows min w scr tui_cols min let hh ww in
                scr tui_rows hh - 2 / scr tui_cols ww - 2 / let row col in
                    scr row col hh ww title 0 tui_box
                    row 1 + col 2 + hh 2 - 0 max ww 4 - 0 max
                end
            end
        end
    end
end

const HELP "Keys

Up Down PgUp PgDn Home End   select a process (the wheel and a click too)
Left Right                   the columns that do not fit
Tab  1 2 3 4                 the next view, a view
/                            only processes with these words; Esc: all again
Enter                        everything about the process
k  F9                        send it a signal (asks first)
t                            as a tree: who started whom; Space folds a branch
< >                          sort by the column before, the next (or click its title)
P M T N                      sort by processor, memory, time, number
r                            the other way round
u                            only your processes
K                            the kernel's own too
p                            pause
+ -                          read more often, less often
Ctrl-L  Ctrl-Z               draw anew, suspend
q                            quit

Columns

S      R runs, S sleeps, D waits for a disk, Z has ended, T is stopped, I is idle
CPU%   of one core: 200 are two cores busy
MEM    what is in memory; what it shares with others counts in each
TIME   the processor time it used since it started

The memory in use does not count what the kernel keeps of files and can give
back. In a container some numbers are those of the machine around it: the title
says which. The read and write rates are always those of the whole disk."

#draw-details [* | app:App] -> [*]
word draw-details
    let app:App in
        app.scr@ let scr in
            app chosen let p:TopProc in
                32 strbuf_new p if p.pid@ else app.pid@ end strbuf_append_int
                p if " " strbuf_append p.name@ p.name_len@ strbuf_append else ": it has ended" strbuf_append end
                let sb in
                    app scr tui_rows 2 - 28 min scr tui_cols 4 - sb strbuf_str window
                    sb strbuf_free
                end
                let row col h w in
                    # its processor use, a column a read
                    p if
                        p.reads@ TOP_PROC_HISTORY min w 14 - min 0 max let n in
                            scr row col "cpu" TUI_DIM tui_put drop
                            n for i in
                                p p.reads@ n - i + TOP_PROC_HISTORY % TopProc.past@[] let cpu in
                                    scr row col 4 + i + LEVELS drop cpu 1000 min 7 * 999 + 1000 / 3 * + 3 cpu level-attr tui_put drop
                                end
                            end
                            scr row col n + 5 + p.cpu@ 0 put-share
                        end
                        app.details@ tui_view_top let top in
                            app.details@ tui_view_clear
                            1024 strbuf_new app.t@ p top_details let sb in
                                app.details@ sb strbuf_str 0 tui_view_add
                                sb strbuf_free
                            end
                            app.details@ top tui_view_set_top
                        end
                    end
                    app.details@ scr row 2 + col h 4 - 0 max w tui_view_draw
                    scr row h + 1 - col "k signal  Up Down scroll  Esc back" TUI_BOLD TUI_DIM col w + tui_hints drop
                end
            end
        end
    end
end

#signal-line [*, scr, row, col, width, i:int | selected:flag] -> [*]
word signal-line
    let scr row col w i selected in
        SIGNALS split_ws let names in
            scr row col names i strlist_get selected if TUI_REVERSE else 0 end w tui_put_pad
            names strlist_free
        end
    end
end

#draw-signals [* | app:App] -> [*]
word draw-signals
    let app:App in
        app chosen let p:TopProc in
            app.pid@ p if p.name@ p.name_len@ else "" end "signal for %d %s" sprintf
        end let title:str in
            app 13 40 title window
            title str_free
        end let row col h w in
            app.signals@ app.scr@ row col h 1 - 0 max w &signal-line tui_list_draw
            app.scr@ row h + 1 - col "Enter send  Esc back" TUI_BOLD TUI_DIM col w + tui_hints drop
        end
    end
end

#draw-question [* | app:App] -> [*]
word draw-question
    let app:App in
        app chosen let p:TopProc in
            p not if ret end
            app 5 64 "sure?" window let row col h w in
                app.signal@ signal_name p.pid@ p.name@ p.name_len@ "Send %s to %d (%s)?" sprintf let text:str in
                    app.scr@ row col text TUI_BOLD w tui_put_pad
                    text str_free
                end
                app.scr@ row 2 + col "y yes  n no" TUI_BOLD TUI_DIM col w + tui_hints drop
            end
        end
    end
end

#draw [* | app:App] -> [*]
# Everything, each time: tui_render sends what changed.
word draw
    let app:App in
        app.scr@ let scr in
            scr tui_rows scr tui_cols let h w in
                scr tui_clear
                app 0 w draw-title
                # (the title, the views, the keys; what is left goes first to
                # the view, then to the meters)
                1 let row in
                    h 12 >= if row app row h 16 - 3 / 2 + 2 max 8 min w draw-summary + row! end
                    h 4 >= if app row draw-tabs row 1 + row! end
                    app row h row - 1 - w draw-view
                end
                h 2 >= if app h 1 - w draw-bottom end
                app.mode@ match
                    [Mode.details] => app draw-details
                    [Mode.signals] => app draw-signals
                    [Mode.ask] => app draw-question
                    [Mode.help] =>
                        app h w 84 min "l2 top" window let row col hh ww in
                            app.details@ scr row col hh ww tui_view_draw
                        end
                    [_] =>
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Keys
# ---------------------------------------------------------------------------

#show-text [*, app:App, text:str | mode:Mode] -> [*]
# Opens the window with a text.
word show-text
    let app:App text:str mode in
        app.details@ tui_view_clear
        text.len if app.details@ text 0 tui_view_add end
        app.details@ 0 tui_view_set_top
        mode app.mode!
    end
end

#choose [*, app:App | mode:Mode] -> [*]
# The process selected is the one the next window is for.
word choose
    let app:App mode in
        app selected let p:TopProc in
            p not if app "no process is selected" say ret end
            p.pid@ app.pid! p.start@ app.start!
            app "" mode show-text
        end
    end
end

#sort-by [*, app:App, by:TopBy | dir:int] -> [*]
word sort-by let app:App by dir in app.table@ by dir tui_table_sort end end

#view-table [* | app:App] -> [* | table:TuiTable]
# The table of the view, 0 when it has none.
word view-table
    let app:App in
        app.view@ match
            [View.processes] => app.table@
            [View.disks] => app.disks@
            [View.network] => app.nets@
            [_] => 0 as TuiTable
        end
    end
end

#set-interval [*, app:App | ns:int] -> [*]
word set-interval
    let app:App ns in
        ns 250000000 max 60000000000 min app.interval!
        app.interval@ 1000000 / 1000 / app.interval@ 1000000 / 1000 % "every %d.%03d seconds" sprintf let text:str in
            app text say text str_free
        end
    end
end

#fold [* | app:App] -> [*]
word fold
    let app:App in
        app selected let p:TopProc in
            p not if ret end
            app.tree@ not if app "Space folds a branch of the tree (t)" say ret end
            p.child@ 0 == p.folded@ not and if ret end
            p.folded@ not p.folded!
            app renew
        end
    end
end

#key-filter [*, app:App | key:int] -> [*]
word key-filter
    let app:App key in
        app.filter@ key tui_input_key match
            [TUI_INPUT_SUBMIT] => Mode.normal app.mode!
            [TUI_INPUT_CANCEL] => app.filter@ "" tui_input_set app.table@ "" tui_table_filter Mode.normal app.mode!
            [TUI_INPUT_CHANGED] => app.table@ app.filter@ tui_input_text tui_table_filter
            [TUI_INPUT_IGNORED] => app.table@ key tui_table_key if 1 app.moved! end
            [_] =>
        end
    end
end

#key-signals [*, app:App | key:int] -> [*]
word key-signals
    let app:App key in
        key TUI_KEY_ESC == key 'q' == or if Mode.normal app.mode! ret end
        app.signals@ key tui_list_key 2 == key TUI_KEY_ENTER == or if
            SIGNALS split_ws let names in
                names app.signals@ tui_list_sel strlist_get signal_number app.signal!
                names strlist_free
            end
            Mode.ask app.mode!
        end
    end
end

#key-question [*, app:App | key:int] -> [*]
# Only `y` sends it.
word key-question
    let app:App key in
        Mode.normal app.mode!
        key 'y' != if app "nothing sent" say ret end
        app chosen let p:TopProc in
            p if app.t@ p app.signal@ top_signal else ESRCH neg end let res in
                app.signal@ signal_name let name:str in
                    res 0 == if name app.pid@ "sent %s to %d" sprintf
                    elif res ESRCH neg == if app.pid@ "%d has ended" sprintf
                    else app.pid@ res strerror "cannot signal %d: %s" sprintf end
                end
                let text:str in app text say text str_free end
            end
        end
    end
end

#key-processes [*, app:App | key:int] -> [* | used:flag]
# The keys of the view with the processes.
word key-processes
    let app:App key in
        key match
            ['/'] => Mode.filter app.mode!
            [TUI_KEY_ESC] => app.filter@ "" tui_input_set app.table@ "" tui_table_filter
            [TUI_KEY_ENTER] => app Mode.details choose
            ['k' | TUI_KEY_F9] => app Mode.signals choose app.signals@ 0 tui_list_select
            ['t'] => app.tree@ not app.tree! app renew
            [' '] => app fold
            ['P'] => app TopBy.cpu -1 sort-by
            ['M'] => app TopBy.memory -1 sort-by
            ['T'] => app TopBy.time -1 sort-by
            ['N'] => app TopBy.pid 1 sort-by
            ['u'] => app.mine@ not app.mine! app.table@ tui_table_refresh
                app app.mine@ if "only your processes" else "everyone's processes" end say
            ['K'] => app.kernel@ not app.kernel! app.table@ tui_table_refresh
                app app.kernel@ if "with the kernel's own" else "without the kernel's own" end say
            [_] => 0 ret
        end
        1
    end
end

#key-normal [*, app:App | key:int] -> [*]
word key-normal
    let app:App key in
        app.view@ View.processes == if app key key-processes if ret end end
        app view-table let table:TuiTable in
            table if
                table key tui_table_key dup if app.view@ View.processes == if 1 app.moved! end end
                # (a click on the row selected opens it)
                2 == app.view@ View.processes == and if app Mode.details choose ret end
            end
            key match
                ['q' | TUI_KEY_F10] => 1 app.quit!
                ['?' | 'h' | TUI_KEY_F1] => app HELP Mode.help show-text
                [TUI_KEY_TAB] => app.view@ 1 + View.count % as View app.view!
                [TUI_KEY_BACKTAB] => app.view@ View.count + 1 - View.count % as View app.view!
                ['1'..'4'] => key '1' - as View app.view!
                ['p'] => app.paused@ not app.paused!
                ['+' | '='] => app app.interval@ 2 / set-interval
                ['-'] => app app.interval@ 2 * set-interval
                ['<'] => table if table -1 tui_table_sort_step end
                ['>'] => table if table 1 tui_table_sort_step end
                ['r'] => table if table table.sort_col@ tui_table_sort_turn end
                [_] =>
            end
        end
    end
end

#handle [*, app:App | key:int] -> [*]
word handle
    let app:App key in
        key match
            [3 | TUI_KEY_EOF] => 1 app.quit! ret
            [12] => app.scr@ tui_invalidate ret
            [26] => tui_suspend app.scr@ tui_invalidate ret
            [TUI_KEY_RESIZE] => app.scr@ tui_term_size tui_screen_resize ret
            [TUI_KEY_NONE] => ret
            [_] =>
        end
        app.mode@ match
            [Mode.normal] => app key key-normal
            [Mode.filter] => app key key-filter
            [Mode.signals] => app key key-signals
            [Mode.ask] => app key key-question
            [Mode.details] =>
                key match
                    [TUI_KEY_ESC | TUI_KEY_ENTER | 'q'] => Mode.normal app.mode!
                    ['k' | TUI_KEY_F9] => Mode.signals app.mode! app.signals@ 0 tui_list_select
                    [_] => app.details@ key tui_view_key drop
                end
            [Mode.help] => app.details@ key tui_view_key not key TUI_KEY_RELEASE != and if Mode.normal app.mode! end
        end
    end
end

# ---------------------------------------------------------------------------
#  Start and end
# ---------------------------------------------------------------------------

#app-new [* | t:Top] -> [* | app:App]
word app-new
    App.size halloc as App let t:Top app:App in
        app App.size memzero
        t app.t! chart_new app.c! 1000000000 app.interval!
        app.c@ Chart.color.addr 0 ! app.c@ Chart.ascii.addr 0 !
        TopBy.cpu app.by! -1 app.dir! 1 app.kernel!
        tui_input_new app.filter! tui_view_new app.details! tui_list_new app.signals!
        SIGNALS split_ws let names in app.signals@ names strlist_len tui_list_set_count names strlist_free end
        64 strbuf_new app.said!

        q( app | app @ proc-cell ) tui_table_new let table:TuiTable in
            table app.table!
            table "PID" 7 TUI_COL_NUMBER TUI_COL_FIT bor tui_table_column
            table "USER" 9 0 tui_table_column
            table "S" 1 0 tui_table_column
            table "NICE" 4 TUI_COL_NUMBER tui_table_column
            table "THR" 4 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
            table "CPU%" 5 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
            table "MEM%" 5 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
            table "MEM" 5 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
            table "TIME" 9 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
            table "COMMAND" 20 TUI_COL_REST tui_table_column
            q( app | app @ swap proc-at let p:TopProc in p.pid@ 48 shl p.start@ bxor end ) table.keys!
            q( app | app @ proc-shown? ) table.where!
            q( app | app @ proc-look ) table.style!
            q( app | let by dir in app @ as App let app:App in by app.by! dir app.dir! app arrange end end ) table.sorter!
        end

        q( app | app @ disk-cell ) tui_table_new let table:TuiTable in
            table app.disks!
            table "MOUNTED ON" 14 TUI_COL_REST tui_table_column
            table "DEVICE" 10 TUI_COL_REST tui_table_column
            table "TYPE" 6 TUI_COL_FIT tui_table_column
            table "SIZE" 5 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
            table "USED" 5 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
            table "FREE" 5 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
            table "USE%" 5 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
            table "READ/s" 6 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
            table "WRITE/s" 7 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
            q( app | app @ disk-value ) table.values!
            q( app | let row col attr in
                col 6 == attr 0 == and if row col app @ disk-value level-attr else attr end
            end ) table.style!
        end

        q( app | app @ net-cell ) tui_table_new let table:TuiTable in
            table app.nets!
            table "INTERFACE" 12 TUI_COL_REST tui_table_column
            table "IN/s" 7 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
            table "OUT/s" 7 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
            table "IN" 7 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
            table "OUT" 7 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
            table "ERRORS" 7 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
            q( app | app @ net-value ) table.values!
        end
        app
    end
end

#quot-free [* | q:Quot] -> [*]
word quot-free let q:Quot in q if q qfree end end end

#table-free [* | table:TuiTable] -> [*]
# The table and its quotations.
word table-free
    let table:TuiTable in
        table.cells@ quot-free table.values@ quot-free table.keys@ quot-free
        table.where@ quot-free table.style@ quot-free table.sorter@ quot-free
        table tui_table_free
    end
end

#app-free [* | app:App] -> [*]
word app-free
    let app:App in
        app.table@ table-free app.disks@ table-free app.nets@ table-free
        app.filter@ tui_input_free app.details@ tui_view_free app.signals@ tui_list_free
        app.said@ strbuf_free app.c@ chart_free app.t@ top_free
        app.scr@ if app.scr@ tui_screen_free end
        app hfree
    end
end

#run-headless [*, app:App, rows, cols | keys:str] -> [*]
# Without a terminal: the keys (each part between newlines read on its
# own), then the screen printed.
word run-headless
    let app:App rows cols keys:str in
        rows cols tui_screen_new app.scr!
        app renew app draw
        keys '\n' split_char let parts in
            parts strlist_len for i in
                parts i strlist_get tui_feed
                begin
                    tui_next_key let key in
                        key TUI_KEY_NONE == app.quit@ or if break end
                        # (nothing here to suspend, nor another size)
                        key 26 != if app key handle app draw end
                    end
                again
            end
            parts strlist_free
        end
        app.scr@ tui_text write_buf
    end
end

#run-tui [* | app:App] -> [* | ok:flag]
# On the terminal, until it is told to stop.
word run-tui
    let app:App in
        tui_init not if 0 ret end
        tui_guard
        tui_term_size tui_screen_new app.scr!
        1 tui_mouse
        # (the second read comes soon: rates need two)
        monotonic_ns 250000000 + let due in
            app renew
            begin
                app draw app.scr@ tui_render
                app.paused@ if 1000 else due monotonic_ns - 999999 + 1000000 / 0 max end tui_read_key let key in
                    app key handle
                end
                app.quit@ if break end
                monotonic_ns let now in
                    now due >= app.paused@ not and if
                        app.t@ now top_read app renew
                        now app.interval@ + due!
                    # (a shorter interval counts at once)
                    elif due now - app.interval@ > if now app.interval@ + due! end
                end
            again
        end
        tui_end
        1
    end
end

#options [*] -> [* | ap:ptr]
word options
    "l2 top" "Shows what the machine does: processor, memory, disks, network, processes.\nThe keys are listed under ?." ap_new
    "once" '1' "print it once and exit" ap_flag
    "json" 'j' "as JSON (with --once)" ap_flag
    "count" 'n' "how many processes --once prints (20; all with --json)" ap_option
    "interval" 'd' "the seconds between two reads (1)" ap_option
    "sort" 's' "by pid, user, state, nice, threads, cpu, memory, time or command (cpu)" ap_option
    "reverse" 'r' "the other way round" ap_flag
    "filter" 'f' "only processes with these words" ap_option
    "tree" 't' "processes as a tree" ap_flag
    "mine" 'u' "only your own processes" ap_flag
    "screen" 0 "ROWSxCOLS: draw once on such a screen, without a terminal" ap_option
    "keys" 0 "the keys typed before that" ap_option
    "root" 0 "read DIR/proc and DIR/sys (recorded ones)" ap_option
end

#wrong [* | text:str] -> [*]
# Says it and ends.
word wrong "l2 top: " ewrite_buf eputs 2 exit end

#sort-named [* | name:str] -> [* | by:TopBy]
# The column of that name, -1 for none.
word sort-named
    let name:str in
        TopBy.count for i in i as TopBy let by in by TopBy.name name streq_ci if by ret end end end
        -1 as TopBy
    end
end

#screen-size [* | text:str] -> [*, rows | cols]
# `24x80`; 0 0 when it is not one.
word screen-size
    'x' str_cut drop let rows:str cols:str in
        rows parse_int cols parse_int let r rok c cok in
            rok cok and r 1 - 1000 u< and c 1 - 1000 u< and if r c else 0 0 end
        end
    end
end

#second-read [*, app:App | ap:ptr] -> [*]
# Rates take two reads: another one, after --interval or half a second.
# Recorded files do not change by waiting.
word second-read
    let app:App ap in
        app.t@ let t:Top in
            ap "interval" ap_get nip nip if app.interval@ else 500000000 end let wait in
                t t.real@ if wait 1000000 / sleep_ms monotonic_ns else t.now@ wait + end top_read
            end
        end
    end
end

#print-once [*, app:App | ap:ptr] -> [*]
word print-once
    let app:App ap in
        app.t@ let t:Top in
            app arrange
            ap "count" ap "json" ap_flag? if TUI_ALL_ROWS else 20 end ap_get_int not if "--count takes a number" wrong end let most in
                t ap "filter" "" ap_get_or top_matching let rows in
                    ap "json" ap_flag? if
                        t rows most top_json let j in
                            4096 strbuf_new j 2 json_emit_pretty let sb in sb strbuf_str puts sb strbuf_free end
                            j json_free
                        end
                    else
                        4096 strbuf_new t rows most top_text let sb in sb strbuf_str write_buf sb strbuf_free end
                    end
                    rows ProcList.free
                end
            end
        end
    end
end

#start [* | ap:ptr] -> [* | code:int]
word start
    let ap in
        ap "root" "" ap_get_or monotonic_ns top_open let t:Top in
            t 0 < if "cannot read /proc: " t strerror str_cat wrong end
            t app-new let app:App in
                defer app app-free end
                ap "interval" ap_get let text:str given in
                    given if
                        text str>float not if drop -1.0 end 1000000000.0 f* float>int let ns in
                            ns 100000000 < ns 3600000000000 > or if "--interval takes seconds, from 0.1 to 3600" wrong end
                            ns app.interval!
                        end
                    end
                end
                ap "sort" "cpu" ap_get_or sort-named let by in
                    by 0 < if "--sort takes pid, user, state, nice, threads, cpu, memory, time or command" wrong end
                    by app.by!
                    by TopBy.threads >= by TopBy.time <= and if -1 else 1 end ap "reverse" ap_flag? if neg end app.dir!
                end
                ap "tree" ap_flag? app.tree! ap "mine" ap_flag? app.mine!
                ap "once" ap_flag? ap "json" ap_flag? or if
                    app ap second-read app ap print-once
                    0 ret
                end
                app.table@ app.by@ app.dir@ tui_table_sort
                ap "filter" "" ap_get_or let text:str in
                    app.filter@ text tui_input_set app.table@ text tui_table_filter
                end
                ap "screen" ap_get let text:str given in
                    given if
                        text screen-size let rows cols in
                            rows 0 == if "--screen takes ROWSxCOLS" wrong end
                            app ap second-read
                            app rows cols ap "keys" "" ap_get_or run-headless
                        end
                        0 ret
                    end
                end
                app run-tui not if "needs a terminal (or --once)" wrong end
                0
            end
        end
    end
end

word main
    options let ap in
        defer ap ap_free end
        ap ap_parse match
            [AP_HELP] => 0
            [AP_ERROR] => 2
            [_] => ap start
        end
    end
end
