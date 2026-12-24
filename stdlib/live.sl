# live - the running side of --live: takes new definitions for the program's
# words while it runs
#
#   l2s --live app.sl -o app; ./app &
#   l2 live $! app.sl               # the changed file's words, into it
#
# l2s --live imports this file into the program and calls live-start before
# main: no program imports it itself.  A thread listens on the socket
# $XDG_RUNTIME_DIR/l2-live-PID, which only the program's user can open (mode
# 0600), and asks the kernel who connected: a process of any other user is
# refused, root's too.
#
# A client sends a line `L2LIVE 1 PATH_BYTES LINE TEXT_BYTES`, the path of the
# file the text is a part of and the text, whose first line is that line of
# it.  The answer is a line `ok` or `error`, then what there is to say: the
# words replaced, or the errors as the compiler prints them.  The text is
# compiled in this process by l2s's library and taken whole or not at all.
#
# The thread has descriptors, a directory and a signal mask of its own: it
# keeps none of the program's files or pipes open and handles none of its
# signals.  It ends with the program's last thread (`exit` ends only the one
# calling it) and removes the socket's file; a program ended by a signal or
# exit_process leaves it, and `l2 live` removes it.

import stdlib.sl
import gvars.sl
import linux.sl
import threads.sl

const __LIVE_PATH_MAX 107           # a socket's path (sockaddr_un)
const __LIVE_TEXT_MAX 67108864      # a text sent
const __LIVE_POLL_MS 50             # how often the program's end is looked for

sized_global __live_sa 112          # the socket's address,
global __live_sa_n                  # its path's length
global __live_pid                   # the program's
global __live_out                   # what the compiler says is written here
global __live_ready                 # 1: the thread has its descriptors
sized_global __live_buf 512         # a stat's, a line's, a poll's bytes

#__live_patch [* | req] -> [* | status]
# The request (text, length, path, length, line) taken in: 0 when it is.
:asm __live_patch {
extern l2s_live_patch
    call l2s_live_patch
}
;

#__live_note [*, addr | n] -> [*]
# Why the program cannot be changed, on stderr: it runs without.
word __live_note
    let a n in
        2 "live: the program cannot be changed while it runs: " syscall.write drop
        2 a n syscall.write drop
        2 "\n" syscall.write drop
    end
end

#__live_put [*, addr | n] -> [*]
# Appended to the socket's path.
word __live_put
    let a n in
        __live_sa 2 + __live_sa_n @ + a n memcpy 2drop
        __live_sa_n n +!
    end
end

#__live_put_int [* | n] -> [*]
word __live_put_int
    dup 9 > if dup 10 / __live_put_int end
    10 % '0' + __live_sa 2 + __live_sa_n @ + swap c!
    __live_sa_n 1 +!
end

#__live_dir_ok? [* | dir] -> [* | flag]
# The directory (a C string) is the user's, and only they write in it.
word __live_dir_ok?
    __live_buf syscall.stat 0 < if 0 ret end
    __live_buf 28 + u32@ syscall.geteuid ==
    __live_buf 24 + u32@ 18 band 0 == and
end

#live-peer-ok? [*, uid | mine] -> [* | flag]
# A client of that user may change a program of mine.
word live-peer-ok? == end

#__live_peer? [* | fd] -> [* | flag]
# Who connected, as the kernel has it, is the program's user.
word __live_peer?
    __live_buf 16 + 12 !
    1 17 __live_buf __live_buf 16 + syscall.getsockopt 0 < if 0 ret end
    __live_buf 4 + u32@ syscall.geteuid live-peer-ok?
end

#__live_listen [*] -> [* | fd]
# The socket, listening (-1, told why: none).
word __live_listen
    "XDG_RUNTIME_DIR" getenv not if 2drop "XDG_RUNTIME_DIR is not set" __live_note -1 ret end
    let d dn in
        dn __LIVE_PATH_MAX 20 - > if "XDG_RUNTIME_DIR is too long for a socket's path" __live_note -1 ret end
        # (0 ends it: it is in the environment)
        d __live_dir_ok? not if "XDG_RUNTIME_DIR is not a directory only its user writes in" __live_note -1 ret end
        d dn __live_put "/l2-live-" __live_put __live_pid @ __live_put_int
    end
    AF_UNIX SOCK_STREAM O_CLOEXEC bor 0 syscall.socket
    let fd in
        fd 0 < if "no socket can be made" __live_note -1 ret end
        # (one left by a program that had this id)
        __live_sa 2 + syscall.unlink drop
        127 syscall.umask
        fd __live_sa __live_sa_n @ 3 + syscall.bind
        swap syscall.umask drop
        0 < if "its socket cannot be made in XDG_RUNTIME_DIR" __live_note fd syscall.close drop -1 ret end
        fd 4 syscall.listen drop
        fd
    end
end

#__live_field [*, i, n | k] -> [* | value]
# The number k fields after the one that ends at i, in the n bytes read
# (-1: none).
word __live_field
    0 0
    let i n k v found in
        while i n < k 0 > and do
            __live_buf i + c@ ' ' == if k 1 - k! end
            i 1 + i!
        end
        while i n < if __live_buf i + c@ '0' - dup 0 >= swap 10 < and else 0 end do
            v 10 * __live_buf i + c@ + '0' - v!
            1 found! i 1 + i!
        end
        found if v else -1 end
    end
end

#__live_ended [*] -> [* | status]
# The exit status the program ends with when this thread is its last (-1:
# it is not): main's thread has ended (its state Z in /proc/self/stat, the
# status there too) and no other is left.
word __live_ended
    "/proc/self/stat" drop O_RDONLY O_CLOEXEC bor 0 syscall.open
    let fd in
        fd 0 < if -1 ret end
        fd __live_buf 511 syscall.read
        fd syscall.close drop
        let n in
            # (past the name, which may hold anything)
            n 1 -
            let i in
                while i 0 > if __live_buf i + c@ ')' != else 0 end do i 1 - i! end
                i 0 <= if -1 ret end
                i 2 + i!
                __live_buf i + c@ 'Z' != if -1 ret end
                # (the state is the 3rd field, how many threads there are the
                # 20th, the exit code the 52nd)
                i n 17 __live_field 2 > if -1 ret end
                i n 49 __live_field 0 max 8 shr 255 band
            end
        end
    end
end

#__live_send [*, fd, addr | n] -> [*]
word __live_send
    let fd a n in
        while n 0 > do
            fd a n 0x4000 0 0 syscall.sendto
            dup 0 <= if drop ret end
            dup a + a! n swap - n!
        end
    end
end

#__live_read [*, fd, addr | n] -> [* | ok]
# n bytes read.
word __live_read
    let fd a n in
        while n 0 > do
            fd a n syscall.read
            dup 0 <= if drop 0 ret end
            dup a + a! n swap - n!
        end
    end
    1
end

#__live_num [* | at] -> [*, value | at']
# A number of the first line and the place after it and one byte (-1: none).
word __live_num
    0 0
    let p v k in
        while p c@ '0' - dup 0 >= swap 10 < and k 12 < and do
            v 10 * p c@ + '0' - v!
            p 1 + p! k 1 + k!
        end
        k 0 == if -1 else v end p 1 +
    end
end

#__live_answer [*, fd | status] -> [*]
# The status and what the compiler said: in one piece, as the program, which
# goes on meanwhile, may end after any (its new code is in force by now).
word __live_answer
    __live_out @ 0 SEEK_END syscall.lseek 0 max
    let fd status n in
        n 8 + dup map_alloc
        let size m in
            status 0 == if m "ok\n" memcpy 2drop 3 else m "error\n" memcpy 2drop 6 end
            let k in
                __live_out @ m k + n 0 syscall.pread64 0 max
                fd m rot k + __live_send
            end
            m size map_free
        end
    end
end

#__live_request [* | fd] -> [*]
# A client's request read, taken in and answered.
word __live_request
    let fd in
        # (one that stops sending does not hold the others up for good)
        __live_buf 5 ! __live_buf 8 + 0 !
        fd 1 20 __live_buf 16 syscall.setsockopt drop
        fd 1 21 __live_buf 16 syscall.setsockopt drop
        # (the line, a byte at a time: the path is after it)
        0
        let k in
            begin
                k 80 >= if ret end
                fd __live_buf k + 1 __live_read not if ret end
                __live_buf k + c@ '\n' == if break end
                k 1 + k!
            again
            __live_buf k + 0 c!
            k 9 < if ret end
            __live_buf "L2LIVE 1 " memeq not if fd "error\nlive: another version of the protocol\n" __live_send ret end
        end
        __live_buf 9 + __live_num __live_num __live_num drop
        let pn line n in
            pn 0 <= pn 4096 > or line 0 < or n 0 < or n __LIVE_TEXT_MAX > or if
                fd "error\nlive: a request out of bounds\n" __live_send ret
            end
            pn n + 64 + dup map_alloc
            let size m in
                fd m 40 + pn n + __live_read if
                    m m 40 + pn + ! m 8 + n !
                    m 16 + m 40 + ! m 24 + pn ! m 32 + line !
                    __live_out @ 0 syscall.ftruncate drop
                    __live_out @ 0 SEEK_SET syscall.lseek drop
                    fd m __live_patch __live_answer
                end
                m size map_free
            end
        end
    end
end

#__live_own [* | fd] -> [* | fd]
# This thread's own descriptors: the socket's, and the compiler's output for
# 1 and 2; none of the program's.
word __live_own
    let fd in
        # CLONE_FS | CLONE_FILES
        0x600 syscall.unshare 0 < if -1 ret end
        fd 3 != if fd 3 O_CLOEXEC syscall.dup3 drop end
        4 0x7fffffff 0 syscall.close_range 0 < if
            1024 for i in i 4 >= if i syscall.close drop end end
        end
        "/dev/null" drop O_RDWR 0 syscall.open 0 syscall.dup2 drop
        "l2-live" drop 1 syscall.memfd_create
        let out in
            out 0 < if -1 ret end
            __live_out out !
            out 1 syscall.dup2 drop out 2 syscall.dup2 drop
        end
        3
    end
end

#__live_main [* | fd] -> [*]
# The thread.
word __live_main
    __live_own
    __live_ready 1 atomic_store
    __live_ready 1 futex_wake drop
    let fd in
        fd 0 < if ret end
        begin
            __live_buf 256 + fd ! __live_buf 260 + 1 u16! __live_buf 262 + 0 u16!
            __live_buf 256 + 1 __LIVE_POLL_MS syscall.poll 0 > if
                fd 0 0 O_CLOEXEC syscall.accept4
                let c in
                    c 0 >= if
                        c __live_peer? if c __live_request
                        else c "error\nlive: refused: another user's process\n" __live_send end
                        c syscall.close drop
                    end
                end
            end
            __live_ended dup 0 >= if
                __live_sa 2 + syscall.unlink drop
                syscall.exit_group
            end
            drop
        again
    end
end

#live-start [*] -> [*]
# Listens, from a thread of its own; the program's main runs after it.
word live-start
    __live_pid syscall.getpid !
    __live_sa AF_UNIX u16!
    __live_listen
    let fd in
        fd 0 < if ret end
        # (none of the program's signals is the thread's, from its first
        # instruction on; the faults, SIGILL to SIGSEGV, stay)
        __live_buf 0xffffffffffffffff 0x4f8 bnot band !
        2 __live_buf __live_buf 8 + 8 syscall.rt_sigprocmask drop
        &__live_main fd 65536 65536 16777216 thread_spawn_sized
        2 __live_buf 8 + 0 8 syscall.rt_sigprocmask drop
        0 < if "no thread can be made" __live_note fd syscall.close drop ret end
        while __live_ready atomic_load 0 == do __live_ready 0 futex_wait drop end
        # (the program's descriptors are as they would be without it)
        fd syscall.close drop
    end
end

#live-stop [*] -> [*]
# The socket's file removed, as the program ends (main has returned).
word live-stop
    # (not by a process the program made)
    syscall.getpid __live_pid @ == if __live_sa 2 + syscall.unlink drop end
end
