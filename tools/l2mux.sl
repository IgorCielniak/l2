# l2mux - several terminals in one: `l2 mux`
#
# The model is in libs/mux.sl (sessions, windows, panes and their programs),
# the picture in libs/mux_draw.sl, the commands and keys in libs/mux_cmd.sl.

import stdlib.sl
import linux.sl
import str.sl
import io.sl
import fs.sl
import process.sl
import evloop.sl
import on_failure.sl
import argparse.sl
import ../libs/mux_loop.sl

flags "--no-ct-run-main"

const SIGWINCH 28               # the terminal has another size

#wrong [* | text:str] -> [*]
# Says it and ends.
word wrong "l2 mux: " ewrite_buf eputs 2 exit end

#options [*] -> [* | ap:ptr]
word options
    "l2 mux" "Several terminals in one: sessions of windows, split into panes.\nThe keys are listed under C-b ?." ap_new
    "alone" 'a' "in this process: everything ends with the terminal" ap_flag
    "screen" 0 "ROWSxCOLS: draw once on such a screen, without a terminal or programs" ap_option
    "keys" 0 "the keys typed before that" ap_option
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

#run-headless [*, rows:int, cols:int | keys:str] -> [*]
# Without a terminal: the keys (each part between newlines read on its own),
# then the screen printed.  No programs are started.
word run-headless
    let rows cols keys:str in
        0 mux_new let m:Mux in
            m mux_commands
            m rows cols 256 "headless" mux_client_new let c_:MuxClient in
                m "0" "/" mux_session_new let s:MuxSession in
                    s "" "sh" "/" m MuxOpt.base_index mux_number mux_window_new drop
                    c_ s mux_show
                end
                keys '\n' split_char let parts in
                    parts strlist_len for i in
                        c_.s@ if c_ parts i strlist_get mux_input m.now@ 1000000000 + m.now! end
                        m mux_tick drop c_ mux_client_tick drop
                    end
                    parts strlist_free
                end
                c_.s@ if c_ mux_client_text let t:str in t write_buf t str_free end else c_.left@ puts end
                c_ mux_client_free
            end
            m mux_free_commands m mux_free
        end
    end
end

# ---------------------------------------------------------------------------
#  In one process
# ---------------------------------------------------------------------------

#run-alone [* | command:str] -> [*]
# The terminal and the programs in this process, until the last program ends.
word run-alone
    let command:str in
        ev_new let loop in
            loop mux_new let m:Mux in
                m mux_commands
                m 24 80 "TERM" getenv drop "COLORTERM" getenv drop mux_term_colors "terminal" mux_client_new let c_:MuxClient in
                    c_ 0 mux_tty_open not if "needs a terminal" wrong end
                    getcwd let cwd:str in
                        m "" cwd mux_session_new let s:MuxSession in
                            c_ s mux_show
                            s "" command cwd m MuxOpt.base_index mux_number mux_window_new drop
                        end
                        cwd str_free
                    end
                    c_ mux_fit
                    loop SIGWINCH q( c_ | drop c_ @ as MuxClient mux_tty_size ) ev_signal drop
                    loop SIGTERM q( c_ | drop c_ @ as MuxClient "ended by a signal" mux_client_leave ) ev_signal drop
                    loop SIGHUP q( c_ | drop c_ @ as MuxClient "the terminal is gone" mux_client_leave ) ev_signal drop
                    c_ mux_tty_on
                    begin
                        m mux_turn let wait in
                            c_.left@ nip m.stop@ or if break end
                            loop wait ev_run_once drop
                        end
                    again
                    c_ mux_tty_off
                    m mux_end
                    "[" write_buf c_.left@ dup if else 2drop "ended" end write_buf "]" puts
                    c_ mux_client_free
                end
                m mux_free_commands m mux_free
            end
            loop ev_free
        end
    end
end

#start [* | ap:ptr] -> [* | code:int]
word start
    let ap in
        ap "screen" ap_get let text:str given in
            given if
                text screen-size let rows cols in
                    rows 0 == if "--screen takes ROWSxCOLS" wrong end
                    rows cols ap "keys" "" ap_get_or run-headless
                end
                0 ret
            end
        end
        "" run-alone
        0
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
