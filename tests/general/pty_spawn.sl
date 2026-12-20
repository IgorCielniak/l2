# pty.sl: a shell on a pseudo-terminal of 24 rows and 80 columns sees a
# terminal of that size, reads what is written to the master as typed
# (echoed, as a terminal does), and ends; a resize is read back.

import stdlib.sl
import str.sl
import process.sl
import pty.sl

word main
    "sh" cmd_new "-c" cmd_arg "read x; stty size; [ -t 0 ] && echo tty; echo got $x" cmd_arg
    with cmd in
        cmd @ 24 80 pty_spawn
        with pid m in
            m @ pty_size swap puti " " write_buf puti cr
            # (sh reads first: the echo of the line comes before its output)
            m @ "hello\n" write_all drop
            # (the terminal's \r\n read as \n)
            m @ 10000 pty_read_all
            2dup "\r" "" replace 2dup write_buf str_free
            str_free
            pid @ wait_code puti cr
            m @ 40 120 pty_resize puti " " write_buf
            m @ pty_size swap puti " " write_buf puti cr
            m @ close drop
        end
        cmd @ cmd_free
    end
    # a program PATH does not have: 0 and -2 (ENOENT)
    "no-such-program-of-l2s" cmd_new
    with cmd in
        cmd @ 24 80 pty_spawn swap puti " " write_buf puti cr
        cmd @ cmd_free
    end
    0
end
