# mux_loop - what `l2 mux` does each time something happened, and the terminal
# it is seen on
#
#   c 0 mux_tty_open mux_tty_on     # a client on the terminal at stdin
#   begin
#       loop m mux_turn ev_run_once drop    # what is due, pictures drawn, a wait
#       c.left@ nip if break end            # why it is to go
#   again
#   c mux_tty_off

import stdlib.sl
import linux.sl
import str.sl
import fmt.sl
import io.sl
import hma.sl
import term.sl
import time.sl
import evloop.sl
import mux.sl
import mux_draw.sl
import mux_cmd.sl
import mux_scripts.sl

# ---------------------------------------------------------------------------
#  One turn
# ---------------------------------------------------------------------------

#__sooner_of [*, a:int | b:int] -> [* | ms:int]
# Of two waits the shorter, -1 being no end.
word __sooner_of let a b in a 0 < if b elif b 0 < if a else a b min end end end

#__soon? [* | c:MuxClient] -> [* | flag:flag]
# Whether a picture need not wait for its time: what a key did, or what the
# program that got it wrote since; or few small ones, as for a key held down.
word __soon?
    let c_:MuxClient in
        c_.at_once@ if 1 ret end
        c_.typed@ if
            c_ mux_window_of MuxWindow.active@ as MuxPane MuxPane.fed@ c_.typed@ > if 1 ret end
        end
        c_.m@ Mux.now@ c_.burst@ - MUX_FRAME_NS < c_.burst_n@ MUX_FEW < and c_.burst_bytes@ MUX_FEW_BYTES < and
    end
end

#mux_picture [* | c:MuxClient] -> [* | wait_ms:int]
# What the client shows brought up to date, unless it still has bytes of the
# last picture to take, or had one just now and this is no answer to a key and
# no small one; -1, or when to come back.
word mux_picture
    let c_:MuxClient in
        c_.s@ 0 == if -1 ret end
        # (given back for a while)
        c_.tty@ 0 >= c_.watch@ 0 == and if -1 ret end
        c_ mux_stale? not if -1 ret end
        c_.full@ if -1 ret end
        c_.drawn@ MUX_FRAME_NS + c_.m@ Mux.now@ - let left in
            left 0 > c_.all@ not and if c_ __soon? not if left 999999 + 1000000 / ret end end
        end
        c_.m@ Mux.now@ c_.burst@ - MUX_FRAME_NS >= if c_.m@ Mux.now@ c_.burst! 0 c_.burst_n! 0 c_.burst_bytes! end
        c_.out@ strbuf_len let before in
            c_ mux_draw
            c_.burst_n@ 1 + c_.burst_n! c_.burst_bytes@ c_.out@ strbuf_len + before - c_.burst_bytes!
        end
        0 c_.typed! 0 c_.at_once!
        # (a picture that a program holds back has an end)
        c_ mux_window_of let w:MuxWindow in
            w.panes@ da_len for i in w i mux_pane_at MuxPane.held_since@ if 100 ret end end
        end
        -1
    end
end

#mux_turn [* | m:Mux] -> [* | wait_ms:int]
# All that is due now; how long the loop may sleep after it.
word mux_turn
    let m:Mux in
        monotonic_ns m.now!
        m mux_tick let wait in
            m.scripts@ if m mux_scripts_tick wait __sooner_of wait! end
            m.clients@ da_len for i in m.clients@ i da_get as MuxClient mux_client_tick wait __sooner_of wait! end
            m.clients@ da_len for i in
                m.clients@ i da_get as MuxClient let c_:MuxClient in c_ mux_picture wait __sooner_of wait! c_ mux_tty_flush end
            end
            wait
        end
    end
end

#mux_end [* | m:Mux] -> [*]
# Every session closed, and its programs given their time to end.
word mux_end
    let m:Mux in
        while m.sessions@ da_len do m 0 mux_session_at mux_session_close end
        monotonic_ns 5000000000 + let until in
            begin
                monotonic_ns m.now!
                m mux_tick let wait in
                    m.ending@ da_len 0 == m.now@ until > or if break end
                    m.loop@ wait 0 < if 100 else wait 100 min end ev_run_once drop
                end
            again
        end
    end
end

# ---------------------------------------------------------------------------
#  The terminal
# ---------------------------------------------------------------------------

const __F_DUPFD_CLOEXEC 1030

#mux_tty_open [*, c:MuxClient | fd:Fd] -> [* | ok:flag]
# The client is on this terminal: a description of its own is opened, so that
# not to wait for it does not concern those who have it too.
word mux_tty_open
    let c_:MuxClient fd in
        fd "/proc/self/fd/%d" sprintf let path:str in
            path O_RDWR O_NOCTTY bor O_NONBLOCK bor O_CLOEXEC bor 0 open_file let own in
                path str_free
                # (another user's, after su: the one there is)
                own 0 < if fd __F_DUPFD_CLOEXEC 0 syscall.fcntl own! own 0 >= if own F_SETFL own F_GETFL 0 syscall.fcntl O_NONBLOCK bor syscall.fcntl drop end end
                own 0 < if 0 ret end
                own 21505 c_ MuxClient.was.addr syscall.ioctl if own close ignore 0 ret end
                own as Fd c_.tty!
            end
        end
        c_ mux_tty_size
        1
    end
end

#mux_tty_size [* | c:MuxClient] -> [*]
# Asks for the size (24 lines and 80 columns for a terminal that does not
# know).
word mux_tty_size
    let c_:MuxClient in
        c_.tty@ term_size let rows cols in
            rows 0 == cols 0 == or if 24 rows! 80 cols! end
            rows c_.rows@ != cols c_.cols@ != or if c_ rows 1000 min cols 1000 min mux_client_resize end
        end
        c_ mux_fit
    end
end

#mux_tty_on [* | c:MuxClient] -> [*]
# Every key a byte (as cfmakeraw), read from the loop on, and the terminal
# told what mux_client_start says.
word mux_tty_on
    let c_:MuxClient in
        64 halloc let raw in
            raw c_ MuxClient.was.addr 64 memcpy 2drop
            raw dup u32@ 1515 bnot band u32!
            raw 4 + dup u32@ 1 bnot band u32!
            raw 8 + dup u32@ 304 bnot band 48 bor u32!
            raw 12 + dup u32@ 32843 bnot band u32!
            raw 22 + 0 u8!
            raw 23 + 1 u8!
            c_.tty@ 21506 raw syscall.ioctl drop
            raw hfree
        end
        c_.m@ Mux.loop@ c_.tty@ EPOLLIN q( c_ | c_ @ as MuxClient __tty_event ) ev_on_fd c_.watch!
        c_ mux_client_start
    end
end

#mux_tty_pause [* | c:MuxClient] -> [*]
# The terminal as it was, for mux_tty_on to take it again.
word mux_tty_pause
    let c_:MuxClient in
        c_.watch@ 0 == if ret end
        c_.watch@ ev_cancel 0 c_.watch!
        c_ mux_client_end
        # (one that takes nothing is not waited for)
        20 for
            c_ mux_tty_flush
            c_.full@ not if break end
            10 sleep_ms
        end
        c_.out@ strbuf_reset drop 0 c_.sent! 0 c_.full!
        c_.tty@ 21506 c_ MuxClient.was.addr syscall.ioctl drop
        0 c_.mouse!
    end
end

#mux_tty_off [* | c:MuxClient] -> [*]
# The terminal as it was, and let go.
word mux_tty_off
    let c_:MuxClient in
        c_.tty@ 0 < if ret end
        c_ mux_tty_pause
        c_.tty@ close ignore
        -1 as Fd c_.tty!
    end
end

#mux_fit_all [* | m:Mux] -> [*]
# Each window as large as the client that was used last and shows it wants.
word mux_fit_all
    let m:Mux in
        m.clients@ let l in
            l da_len for i in
                l i da_get as MuxClient let c_:MuxClient in
                    1 let last in
                        c_ mux_window_of let w:MuxWindow in
                            l da_len for j in l j da_get as MuxClient let o:MuxClient in o mux_window_of w == o.used@ c_.used@ > and if 0 last! end end end
                            w last and if c_ mux_fit end
                        end
                    end
                end
            end
        end
    end
end

#mux_tty_flush [* | c:MuxClient] -> [*]
# The bytes for the terminal: as many as it takes now, the rest when the loop
# says that there is room.
word mux_tty_flush
    let c_:MuxClient in
        c_.tty@ 0 < if ret end
        begin
            c_.out@ strbuf_len c_.sent@ - let left in
                left 0 == if c_.out@ strbuf_reset drop 0 c_.sent! break end
                c_.tty@ c_.out@ strbuf_data c_.sent@ + left syscall.write let n in
                    n EINTR neg == if continue end
                    n EAGAIN neg == if break end
                    n 0 <= if c_ "the terminal is gone" mux_client_leave c_.out@ strbuf_len c_.sent! continue end
                    c_.sent@ n + c_.sent!
                end
            end
        again
        c_.out@ strbuf_len 0 != let full in
            full c_.full@ != if
                full c_.full!
                c_.watch@ if c_.watch@ full if EPOLLIN EPOLLOUT bor else EPOLLIN end ev_events end
            end
        end
    end
end

#mux_client_leave [*, c:MuxClient | why:str] -> [*]
# The client is to go: the loop's owner sees it.
word mux_client_leave
    let c_:MuxClient why:str in c_.left@ nip 0 == if c_ MuxClient.left.addr why mux_reset_str end end
end

#__tty_event [*, events:int | c:MuxClient] -> [*]
word __tty_event
    let ev c_:MuxClient in
        c_.m@ let m:Mux in
            m monotonic_ns Mux.now!
            ev EPOLLOUT band if c_ mux_tty_flush end
            ev EPOLLOUT bnot band if
                c_.tty@ m.buf@ MUX_READ syscall.read let n in
                    n 0 > if c_ m.buf@ n mux_input
                    elif n EINTR neg == n EAGAIN neg == or not if c_ "the terminal is gone" mux_client_leave end
                end
            end
        end
    end
end

#mux_term_colors [*, term:str | colorterm:str] -> [* | n:int]
# How many colours a terminal with these TERM and COLORTERM has: 16777216,
# 256, 16, or 0.
word mux_term_colors
    let term:str more:str in
        more "truecolor" streq more "24bit" streq or term "-direct" ends_with? or if 16777216 ret end
        8 for i in
            term i match [0] => "kitty" [1] => "alacritty" [2] => "ghostty" [3] => "foot" [4] => "wezterm" [5] => "iterm" [6] => "contour" [_] => "rio" end contains? if 16777216 ret end
        end
        term "256" contains? if 256 ret end
        term "vt" starts_with? term "dumb" streq or term "-m" ends_with? or if 0 else 16 end
    end
end
