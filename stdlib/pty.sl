# pty - pseudo-terminals: a program run as if on a terminal
#
#   "sh" cmd_new "-c" cmd_arg "ls --color=auto" cmd_arg
#   24 80 pty_spawn ?fail "no terminal"   # pid master
#   let pid m in
#       ... m buf 4096 syscall.read ...   # its output, colours and all
#       m "q" write_all ignore            # what it reads, as if typed
#       m 40 120 pty_resize ignore        # a new size (it gets SIGWINCH)
#       m close ignore  pid wait_code
#   end
#
# A pseudo-terminal is a pair of descriptors: what is written to the
# master the program on the other side (the slave) reads as typed input,
# and what it writes the master reads, after the terminal's processing
# (a newline is read as \r\n).  pty_spawn starts a process.sl command in a
# session of its own with the slave as its stdin, stdout, stderr and
# controlling terminal.  Once the program has ended and every descriptor
# of the slave is closed, reading the master gives -5 (EIO): the end of
# its output.

import stdlib.sl
import core/linux.sl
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

# A new pseudo-terminal's two descriptors (close-on-exec).
[*] -> [*, master:Fd, slave:Fd | err:Err]
word pty_open
    "/dev/ptmx" O_RDWR O_NOCTTY bor O_CLOEXEC bor 0 open_file ?ret
    0 0 let m zero n in
        # unlocked, then the slave's name: /dev/pts/N
        m TIOCSPTLCK &zero syscall.ioctl dup 0 < if m close ignore fail-ret end drop
        m TIOCGPTN &n syscall.ioctl dup 0 < if m close ignore fail-ret end drop
        "/dev/pts/" &n u32@ int>str str_cat
        2dup O_RDWR O_NOCTTY bor O_CLOEXEC bor 0 open_file
        2swap str_free
        dup if m close ignore fail-ret end drop
        m swap 0
    end
end

# Sets the size of the pseudo-terminal (either descriptor); the program on
# it gets SIGWINCH.
[*, fd:Fd, rows:int | cols:int] -> [* | err:Err]
word pty_resize
    0 let fd rows cols ws in
        # struct winsize: rows, cols, then two unused 16-bit fields
        &ws rows u16! &ws 2 + cols u16!
        fd TIOCSWINSZ &ws syscall.ioctl
    end
end

# The size of the pseudo-terminal (or terminal), or 0 0.
[* | fd:Fd] -> [*, rows:int | cols:int]
word pty_size
    0 let fd ws in
        fd TIOCGWINSZ &ws syscall.ioctl 0 == if
            &ws u16@ &ws 2 + u16@
        else
            0 0
        end
    end
end

# pty_spawn's child: rec has the command, its path, arguments and environment and the slave.
[* | rec:ptr] -> [*]
word __pty_child
    let rec in
        rec @ rec 32 + @ as Fd _cmd_fd_aside as Fd let cmd s in
            # a session of its own, the slave its terminal
            syscall.setsid drop
            s TIOCSCTTY 0 syscall.ioctl drop
            3 for i in s i syscall.dup2 0 < if _cmd_child_over end end
            cmd 32 + @ if
                cmd 32 + @ strbuf_data syscall.chdir 0 < if _cmd_child_over end
            end
            cmd _cmd_child
            rec 8 + @ rec 16 + @ rec 24 + @ execve ignore
            _cmd_child_over
        end
    end
end

# Starts the command (process.sl's cmd_new ...) on a new pseudo-terminal
# of the size: its pid (wait for it with wait_code) and the master.  The
# command's environment, working directory and time limit count; its stdin
# text does not (write to the master).  The error is -22 for a command in a
# sandbox.
[*, cmd:ptr, rows:int | cols:int] -> [*, pid:Pid, master:Fd | err:Err]
word pty_spawn
    let cmd rows cols in
        cmd _cmd_start_own? if -22 fail-ret end
        pty_open ?ret
        let m s in
            m rows cols pty_resize ignore
            cmd _cmd_path cmd _cmd_argv cmd _cmd_envp
            let path argv env in
                path 0 == if
                    argv hfree env envp != if env hfree end
                    m close ignore s close ignore
                    -2 fail-ret
                end
                40 halloc let rec in
                rec cmd ! rec 8 + path ! rec 16 + argv ! rec 24 + env ! rec 32 + s !
                cmd &__pty_child rec _cmd_fork let pid err in
                rec hfree
                path hfree argv hfree
                env envp != if env hfree end
                s close ignore
                err if m close ignore err fail-ret end
                pid m 0 end end
            end
        end
    end
end

# What the master reads until the program's side closes (EIO), or ms
# milliseconds pass with nothing to read (-1: no limit), as a new string
# (free it with str_free).
[*, fd:Fd | ms:int] -> [*, own addr:ptr | len:int]
word pty_read_all
    let fd ms in
        256 strbuf_new
        tls TLS_PTY_BUF +
        let sb buf in
            begin
                fd POLLIN ms wait_fd drop 0 <= if sb strbuf_detach ret end
                fd buf 4096 syscall.read
                dup -4 == if drop continue end
                dup 0 <= if drop sb strbuf_detach ret end
                sb buf rot strbuf_append sb!
            again
        end
    end
end
