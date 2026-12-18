# termios.sl's words no other test calls, on a pseudo-terminal this test
# opens (/dev/ptmx) and puts in place of standard input for a while:
# term_raw_on (echo and line buffering off, VMIN and VTIME 0: bytes with no
# newline are read at once, and nothing is echoed), term_raw_off (the
# settings saved restored: a line is read only once it ends, and echoed);
# stdin_nonblock_on (O_NONBLOCK set: a read with nothing there gives -11,
# EAGAIN; the old flags saved) and stdin_nonblock_off (the flags back).
# Standard input is put back at the end.
import stdlib.sl
import linux.sl
import str.sl
import fs.sl
import net.sl
import termios.sl

const TIOCGPTN 2147767344
const TIOCSPTLCK 1074025521

#open_pty [*] -> [*, master | slave]
# A new pseudo-terminal's two ends (negative errnos when there is none).
word open_pty
    "/dev/ptmx" O_RDWR O_NOCTTY bor 0 open_file
    8 alloc
    with m buf in
        m @ 0 < if m @ m @ else
            buf @ 0 !
            m @ TIOCSPTLCK buf @ syscall.ioctl drop
            m @ TIOCGPTN buf @ syscall.ioctl drop
            m @
            "/dev/pts/" buf @ u32@ int>str str_cat
            2dup O_RDWR O_NOCTTY bor 0 open_file
            -rot str_free
        end
        buf @ 8 free
    end
end

#lflag [*] -> [* | flags]
# The ECHO (8) and ICANON (2) bits of standard input's c_lflag.
word lflag
    64 alloc
    with t in
        0 TCGETS t @ syscall.ioctl drop
        t @ 12 + u32@ 10 band
        t @ 64 free
    end
end

#vmin_vtime [*] -> [* | n]
# Standard input's VMIN and VTIME (c_cc[6] and c_cc[5]) as VMIN*256+VTIME.
word vmin_vtime
    64 alloc
    with t in
        0 TCGETS t @ syscall.ioctl drop
        t @ 23 + c@ 256 * t @ 22 + c@ +
        t @ 64 free
    end
end

#take [* | fd] -> [*]
# Waits (up to 2 s) until fd can be read, then prints what it reads
# between brackets (more reads while more comes within 100 ms: a terminal's
# echo may come in pieces), carriage returns and newlines shown as \r and
# \n.
word take
    64 alloc
    with fd buf in
        fd @ 2000 sock_readable? drop
        fd @ buf @ 64 syscall.read
        dup 0 > if
            begin
                dup 64 >= if break end
                fd @ 100 sock_readable? not if break end
                fd @ buf @ 2 pick + 64 3 pick - syscall.read
                dup 0 <= if drop break end
                +
            again
        end
        91 putc
        dup 0 < if puti else
            buf @ swap
            for
                dup c@
                dup 13 == if drop "\\r" write_buf else
                dup 10 == if drop "\\n" write_buf else putc end end
                1 +
            end
            drop
        end
        93 putc cr
        buf @ 64 free
    end
end

word main
    open_pty
    with m s in
        m @ 0 >= s @ 0 >= and puti cr
        0 syscall.dup
        64 alloc 64 alloc 8 alloc
        with saved orig work old in
            s @ 0 syscall.dup2 drop
            0 isatty puti 32 putc
            lflag puti cr
            # raw: no newline needed, no echo
            orig @ work @ term_raw_on
            lflag puti 32 putc vmin_vtime puti cr
            m @ "ab" syscall.write drop
            0 take
            m @ 50 sock_readable? puti cr
            # back to lines, echoed
            orig @ term_raw_off
            lflag puti cr
            m @ "cd" syscall.write drop
            0 50 sock_readable? puti cr
            m @ "\n" syscall.write drop
            0 take
            m @ take
            # non-blocking reads
            0 F_GETFL 0 syscall.fcntl O_NONBLOCK band puti 32 putc
            old @ stdin_nonblock_on
            0 F_GETFL 0 syscall.fcntl O_NONBLOCK band 0 != puti 32 putc
            old @ @ O_NONBLOCK band puti 32 putc
            0 work @ 8 syscall.read puti cr
            m @ "e\n" syscall.write drop
            0 take
            old @ stdin_nonblock_off
            0 F_GETFL 0 syscall.fcntl O_NONBLOCK band puti cr
            # standard input as it was
            saved @ 0 syscall.dup2 drop
            saved @ syscall.close drop
            orig @ 64 free work @ 64 free old @ 8 free
        end
        s @ syscall.close drop m @ syscall.close drop
    end
    0
end
