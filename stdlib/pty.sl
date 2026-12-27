# pty - pseudo-terminals: a program run as if on a terminal
#
#   "sh" cmd_new "-c" cmd_arg "ls --color=auto" cmd_arg
#   24 80 pty_spawn                       # pid master (or 0 and a negative errno)
#   with pid m in
#       ... m @ buf 4096 syscall.read ... # its output, colours and all
#       m @ "q" write_all drop            # what it reads, as if typed
#       m @ 40 120 pty_resize drop        # a new size (it gets SIGWINCH)
#       m @ close ignore  pid @ wait_code
#   end
#
# A pseudo-terminal is a pair of descriptors: what is written to the
# master the program on the other side (the slave) reads as typed input,
# and what it writes the master reads, after the terminal's processing
# (a newline is read as \r\n).  pty_spawn starts a process.sl command in a
# session of its own with the slave as its stdin, stdout, stderr and
# controlling terminal.  Once the program has ended and every descriptor
# of the slave is closed, reading the master gives -5 (EIO): the end of
# its output.  Errors are negative errnos.

import stdlib.sl
import linux.sl
import fs.sl
import process.sl
import poll.sl
import str.sl
import strbuf.sl

const TIOCSWINSZ 21524
const TIOCGWINSZ 21523
const TIOCSCTTY 21518
const TIOCSPTLCK 1074025521
const TIOCGPTN 2147767344

#pty_open [*] -> [*, master:Fd | slave:Fd]
# A new pseudo-terminal's two descriptors (close-on-exec), or 0 and a
# negative errno.
word pty_open
    "/dev/ptmx" O_RDWR O_NOCTTY bor O_CLOEXEC bor 0 open_file
    dup 0 < if 0 swap ret end
    0 0 with m zero n in
        # unlocked, then the slave's name: /dev/pts/N
        m @ TIOCSPTLCK zero syscall.ioctl dup 0 < if m @ close ignore 0 swap ret end drop
        m @ TIOCGPTN n syscall.ioctl dup 0 < if m @ close ignore 0 swap ret end drop
        "/dev/pts/" n u32@ int>str str_cat
        2dup O_RDWR O_NOCTTY bor O_CLOEXEC bor 0 open_file
        -rot str_free
        dup 0 < if m @ close ignore 0 swap ret end
        m @ swap
    end
end
must-use

#pty_resize [*, fd:Fd, rows:int | cols:int] -> [* | res:int]
# Sets the size of the pseudo-terminal (either descriptor); the program on
# it gets SIGWINCH.  0 or a negative errno.
word pty_resize
    0 with fd rows cols ws in
        # struct winsize: rows, cols, then two unused 16-bit fields
        ws rows @ u16! ws 2 + cols @ u16!
        fd @ TIOCSWINSZ ws syscall.ioctl
    end
end

#pty_size [* | fd:Fd] -> [*, rows:int | cols:int]
# The size of the pseudo-terminal (or terminal), or 0 0.
word pty_size
    0 with fd ws in
        fd @ TIOCGWINSZ ws syscall.ioctl 0 == if
            ws u16@ ws 2 + u16@
        else
            0 0
        end
    end
end

#pty_spawn [*, cmd:ptr, rows:int | cols:int] -> [*, pid:int | master:Fd]
# Starts the command (process.sl's cmd_new ...) on a new pseudo-terminal
# of the size: its pid (wait for it with wait_code) and the master, or 0
# and a negative errno.  The command's environment, working directory
# and time limit count; its stdin text does not (write to the master).
word pty_spawn
    let cmd rows cols in
        pty_open ?ret
        let m s in
            m rows cols pty_resize drop
            cmd _cmd_path cmd _cmd_argv cmd _cmd_envp
            let path argv env in
                path 0 == if
                    argv hfree env envp != if env hfree end
                    m close ignore s close ignore
                    0 -2 ret
                end
                cmd _cmd_fork
                dup 0 == if
                    drop
                    # a session of its own, the slave its terminal
                    syscall.setsid drop
                    s TIOCSCTTY 0 syscall.ioctl drop
                    s 0 syscall.dup2 drop s 1 syscall.dup2 drop s 2 syscall.dup2 drop
                    cmd 32 + @ if
                        cmd 32 + @ strbuf_data syscall.chdir 0 < if 127 exit end
                    end
                    cmd _cmd_child
                    path argv env execve ignore
                    127 exit
                end
                path hfree argv hfree
                env envp != if env hfree end
                s close ignore
                dup 0 < if m close ignore 0 swap as Fd ret end
                m
            end
        end
    end
end
must-use

#pty_read_all [*, fd:Fd | ms:int] -> [*, own addr:ptr | len:int]
# What the master reads until the program's side closes (EIO), or ms
# milliseconds pass with nothing to read (-1: no limit), as a new string
# (free it with str_free).
word pty_read_all
    let fd ms in
        256 strbuf_new
        tls TLS_PTY_BUF +
        with sb buf in
            begin
                fd POLLIN ms wait_fd 0 <= if sb @ strbuf_detach ret end
                fd buf @ 4096 syscall.read
                dup 0 <= if drop sb @ strbuf_detach ret end
                sb @ buf @ rot strbuf_append sb swap !
            again
        end
    end
end
