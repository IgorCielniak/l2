# lev_screen - what the tests of lev's live features share: the editor (built
# by the compiler under test) on a pseudo-terminal, its output drawn on a
# screen (libs/vt.sl) that a test waits on.

import ./tools_support.sl
import ../../libs/vt.sl
import pty.sl
import poll.sl
import time.sl

global g_lev_tool           # the editor this test built (a path), or 0
global g_lev_pid
global g_lev_fd
global g_lev_vt

#screen-start [*, cmd, rows | cols] -> [*]
# A program on a terminal of the size, for the words below.
word screen-start
    let cmd rows cols in
        cmd rows cols pty_spawn g_lev_fd! g_lev_pid!
        rows cols vt_new g_lev_vt!
    end
end

#lev-start [*, args, args_len, rows | cols] -> [*]
# The editor started in the scratch directory with the arguments (split at
# spaces) on a terminal of the size.
word lev-start
    let a n rows cols in
        g_lev_tool "lev" _sup_tool dup strlen cmd_new 120000 cmd_timeout cmd_tied
        "-u" cmd_arg "NONE" cmd_arg "--compiler" cmd_arg compiler-path cmd_arg a n args
        "L2_ROOT" root cmd_env "LEV_CLIPBOARD" "internal" cmd_env "XDG_STATE_HOME" "state" scratch-path cmd_env "XDG_CACHE_HOME" "cache" scratch-path cmd_env
        "NO_COLOR" cmd_unset_env scratch cmd_cwd
        rows cols screen-start
    end
end

#lev-take [* | ms] -> [* | n]
# What it wrote within that time drawn (0: nothing).
word lev-take
    g_lev_fd @ POLLIN rot wait_fd 0 <= if 0 ret end
    65536 halloc
    let buf in
        g_lev_fd @ buf 65536 syscall.read
        let n in
            n 0 > if g_lev_vt @ buf n vt_feed g_lev_vt @ vt_take_reply let ra rn in rn if g_lev_fd @ ra rn write_all ignore end end end
            buf hfree n 0 max
        end
    end
end

#screen [*] -> [*, addr | len]
# The screen's text.
word screen g_lev_vt @ vt_text drop end

#screen-row [* | row] -> [*, addr | len]
word screen-row g_lev_vt @ swap vt_row_text end

#keys [*, addr | len] -> [*]
# Keys typed.
word keys g_lev_fd @ -rot write_all ignore end

#wait-screen [*, addr | len] -> [*]
# Until the screen has the text (a failure after 40 seconds, or at the
# editor's end).
word wait-screen
    let a n in
        monotonic_ns 40000000000 +
        let dl in
            begin
                screen a n contains? if ret end
                monotonic_ns dl > if break end
                1000 lev-take 0 == if
                    # (it ended)
                    g_lev_fd @ POLLIN 0 wait_fd 0 > if break end
                end
            again
        end
        "the screen never had \"" a n str_cat "\":\n" str_cat screen str_cat fail-test
    end
end

#wait-gone [*, addr | len] -> [*]
# Until the screen has the text no more.
word wait-gone
    let a n in
        monotonic_ns 40000000000 +
        let dl in
            begin
                screen a n contains? not if ret end
                monotonic_ns dl > if break end
                1000 lev-take drop
            again
        end
        "the screen still has \"" a n str_cat "\":\n" str_cat screen str_cat fail-test
    end
end

#lev-at-work? [*] -> [* | flag]
# Whether the editor runs or waits for the processor (on a busy machine it
# may write nothing for long and still have keys to do).
word lev-at-work?
    "/proc/" g_lev_pid @ int>s str_cat "/stat" str_cat file_read not if str_free 0 ret end
    let a n in
        # PID (NAME) STATE ...
        a n 41 last_index_of_byte 2 + a + u8@ dup 82 == swap 68 == or
        a n str_free
    end
end

#settle [*] -> [*]
# Until it has written nothing for a while and has nothing to do.
word settle begin 150 lev-take 0 == lev-at-work? not and if break end again end

#wait-until [*, q, what | what_len] -> [*]
# Until q [*] -> [* | flag] says 1 (a failure after 40 seconds); what the
# editor writes meanwhile is drawn.
word wait-until
    let q wa wn in
        monotonic_ns 40000000000 + let dl in
            begin
                q qcall if ret end
                monotonic_ns dl > if break end
                20 lev-take 0 == if 5 sleep_ms end
            again
        end
        wa wn " did not come; the screen:\n" str_cat screen str_cat fail-test
    end
end

#wait-file [*, name | name_len] -> [*]
# Until the scratch directory has the file.
word wait-file
    let a n in q( a n | a @ n @ scratch-path exists? ) a n wait-until end
end

#lev-end [*] -> [*, written, written_len | code]
# What the editor still writes until it has ended, and its exit code (128
# and the signal that ended it).
word lev-end
    g_lev_fd @ 40000 pty_read_all g_lev_pid @ wait_code
    g_lev_fd @ close ignore
end

#lev-quit [*] -> [*]
# :qa!, and its exit code 0.
word lev-quit
    "\e\e:qa!\r" keys
    begin 5000 lev-take 0 == if break end again
    g_lev_pid @ wait_code 0 assert=
    g_lev_fd @ close ignore
end

#click [*, row | col] -> [*]
# A left click on the cell (from 0).
word click
    let r c in
        "\e[<0;" c 1 + int>s str_cat ";" str_cat r 1 + int>s str_cat "M" str_cat keys
        "\e[<0;" c 1 + int>s str_cat ";" str_cat r 1 + int>s str_cat "m" str_cat keys
    end
end

#ctl [*, addr | len] -> [*, addr | len]
# The keys with ^X written for Ctrl-X, a new string.
word ctl
    let a n in
        n strbuf_new 0
        let i in
            while i n < do
                a i + u8@
                let c in
                    c 94 == i 1 + n < and if a i + 1 + u8@ 64 - strbuf_append_char i 2 + i! else c strbuf_append_char i 1 + i! end
                end
            end
        end
        strbuf_detach
    end
end

#count-in [*, text, text_len, part | part_len] -> [* | n]
word count-in count_of end

#screen-count [*, part | part_len] -> [* | n]
# How often the screen has the text.
word screen-count let a n in screen a n count-in end end
