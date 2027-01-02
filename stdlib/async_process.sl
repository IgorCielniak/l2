# async_process - programs run by a task of async.sl, while the other tasks go on
#
#   import async_process.sl
#
#   "git" cmd_new "log" cmd_arg 1000000 async_output let out:str code in ... out str_free end
#
#   cmd process_start let p:Process in          # with its input and output in hand
#       defer p process_end end
#       p text process_write                    # 0: it reads no more
#       p process_no_more                       # its input ends
#       p buf n process_read                    # 0: its output ends
#       p process_wait                          # its exit code
#   end
#
# The commands are process.sl's.  A process that is still running when process_end is called
# (a task that was cancelled, a client that is gone) is asked to end, and waited for; one that
# has not ended 5 seconds later is killed.

import stdlib.sl
import errno.sl
import lang/on_failure.sl
import except.sl
import hma.sl
import str.sl
import strbuf.sl
import process.sl
import async.sl
import taskgroup.sl
import lang/quot.sl
import lang/short_circuit.sl

struct Process
    field pid Pid
    field fd Fd             # its pidfd
    field in_ Fd            # -1: closed
    field out Fd
    field code int          # -1: it runs
    field text ptr          # of process_line: a strbuf, 0 before it
    field room ptr
    field at int            # and where its next line begins
end

# Starts the command, which is freed.  Throws an errno when it cannot be started (an
# unknown program runs, and ends with 127; in a sandbox it is an errno too).
[* | own cmd:ptr] -> [* | own p:Process]
word process_start
    dup cmd_spawn_pipes let cmd pid in_ out err in
        err if
            cmd cmd_error dup 0 == if 2drop "a program cannot be started" end
            err as int -rot err_copy cmd cmd_free throw
        end
        cmd cmd_free
        pid pidfd_open let fd no in
            # (nothing would tell its end: it does not go on)
            no if in_ close ignore out close ignore pid SIGKILL kill ignore pid wait_code drop no as int throw end
            Process.size halloc as Process let p:Process in
                pid p.pid! in_ p.in_! out p.out! -1 p.code! 0 p.text! 0 p.room! 0 p.at! fd p.fd!
                in_ set_nonblocking ignore out set_nonblocking ignore
                p
            end
        end
    end
end

# One write to a pipe, without the SIGPIPE that would end this program when nobody reads it.
[*, fd:Fd, buf:ptr | len:int] -> [* | n:int]
word __pipe_write
    4096 0 let fd buf len pipe before in
        0 &pipe &before 8 syscall.rt_sigprocmask drop
        fd buf len syscall.write let n in
            before pipe band 0 == if
                n EPIPE neg == if
                    16 blk_alloc let no_time in
                        no_time 16 memzero
                        &pipe 0 no_time 8 syscall.rt_sigtimedwait drop
                        no_time 16 blk_free
                    end
                end
                1 &pipe 0 8 syscall.rt_sigprocmask drop
            end
            n
        end
    end
end

# All of the text: 0 when the process takes no more.
[*, p:Process | s:str] -> [* | ok:bool]
word process_write
    0 let p:Process s:str done in
        while done s.len < do
            p.in_@ s.ptr done + s.len done - __pipe_write let n in
                n EAGAIN neg == if p.in_@ await_writable continue end
                n EINTR neg == if continue end
                n 0 < if 0 ret end
                n done+!
            end
        end
        1
    end
end

[* | p:Process] -> [*]
word process_no_more let p:Process in p.in_@ as int 0 >= if p.in_@ close ignore -1 as Fd p.in_! end end end

# The next bytes it prints, n at the most; 0 at the end.
[*, p:Process, buf:ptr | n:int] -> [* | n:int]
word process_read let p:Process buf n in p.out@ buf n async_read ignore 0 max end end

# The next line it prints, without its end: there until the next one is asked for.  0: there is none.
[* | p:Process] -> [*, line:str | there:bool]
word process_line
    let p:Process in
        p.text@ 0 == if 65536 strbuf_new p.text! 65536 halloc p.room! end
        begin
            p.text@ strbuf_data p.at@ + p.text@ strbuf_len p.at@ - let s:str in
                s '\n' index_of_byte let i in
                    i 0 >= if p.at@ i + 1 + p.at! s.ptr i 1 ret end
                end
                # (what is left goes to the front, and more is read after it)
                p.at@ if p.text@ strbuf_data s.ptr s.len memmove p.text@ s.len strbuf_truncate drop 0 p.at! end
                p p.room@ 65536 process_read let n in
                    n 0 == if
                        p.text@ strbuf_data s.len s.len 0 != let last:str there in
                            p.text@ s.len strbuf_truncate drop s.len p.at! last there ret
                        end
                    end
                    p.text@ p.room@ n strbuf_append p.text!
                end
            end
        again
    end
end

[* | p:Process] -> [* | code:int]
word process_wait
    let p:Process in
        p.code@ -1 == if p.fd@ await_readable p.fd@ pidfd_reap p.code! end
        p.code@
    end
end

[* | own p:Process] -> [*]
word process_end
    let p:Process in
        p process_no_more
        p.code@ -1 == if p.pid@ SIGTERM kill ignore end
        p.out@ close ignore
        # (it may take a moment to clean up)
        p.code@ -1 == if
            try 5000 task-group-ms p process_wait drop end
            catch drop p.pid@ SIGKILL kill ignore p process_wait drop end
        end
        p.fd@ close ignore
        p.text@ if p.text@ strbuf_free p.room@ hfree end
        p hfree
    end
end

# Runs the command, which is freed: what it prints, most bytes of it at the most (str_free),
# and its exit code, -E2BIG when it printed more.
[*, own cmd:ptr | most:int] -> [*, own out:str | code:int]
word async_output
    swap process_start let most p:Process in
        defer p process_end end
        p process_no_more
        4096 strbuf_new 65536 halloc let sb buf in
            defer buf hfree end
            defer on-failure sb strbuf_free end
            begin
                p buf 65536 process_read let n in
                    n 0 == if break end
                    sb strbuf_len n + most > if sb strbuf_detach E2BIG neg ret end
                    sb buf n strbuf_append sb!
                end
            again
            p process_wait let code in sb strbuf_detach code end
        end
    end
end
must-use
