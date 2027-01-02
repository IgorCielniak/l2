# l2fail - what a program does when a system call fails (`l2 db --fail`).
#
#   l2fail [N:ERROR] PROGRAM [ARGS...]
#
# The program runs once as it is, and each system call its main makes is
# counted.  Then it runs again and again, and in each run one of these calls is
# not done but fails (a file that is not there, a full disk, no memory), or does
# only half of what it was asked for (a short read or write).  Told are the runs
# where the program crashed, did not end, or ended with exit code 0 as if nothing
# had happened.
#
# A call made at the same place again and again (the same words called one
# another) is tried the first and the last time.  N:ERROR (`7:ENOENT`, `7:short`)
# runs only that one and shows what the program wrote.
#
# Exit status: 0 when nothing was found, 1 when something was, 2 when the program
# could not be run.

import stdlib.sl
import str.sl
import dyn_arr.sl
import fs.sl
import process.sl
import errno.sl
import fmt.sl
import time.sl
import lang/is.sl
import elf.sl

const PT_TRACEME 0
const PT_PEEK 2
const PT_POKE 5
const PT_CONT 7
const PT_GETREGS 12
const PT_SETREGS 13
const PT_SYSCALL 24
const PT_SETOPTIONS 0x4200
const PT_SYSCALL_INFO 0x420e
const OPTIONS 0x100009          # exit with the tracer, follow threads, tell system calls
const INFO_BYTES 88
const OP_ENTRY 1

const R_RAX 80
const R_RDX 96
const R_RSI 104
const R_RDI 112
const R_ORIG_RAX 120
const R_RIP 128
const R_RSP 152

const WAIT_ALL 0x40000000
const SHORT 0                   # beside the errors: half of it is done
const STACK_LOOK 4096           # cells of the native stack looked at for return addresses
const TAIL_LINES 15
const CLOSE 3
const WRITTEN_FDS 1024
const LOST_OPEN 1               # the file it was to write to
const LOST_NAME 2               # what it was to give a new name
const LOST_WRITTEN 3            # what was written to the file it closes
const EARLY 8                   # a call this much before its number may be it

# A system call of the run in which none fails.
struct Call
    field nr int
    field n int                 # which one it is, from 1
    field site int              # the words that called one another (a hash)
    field fd int                # its first argument
    field size int              # its third
    field path str              # what it opens
    field lost int              # what nobody has when it fails (LOST_...; 0: nothing that is sure)
    field place str             # the word and line of the program that made it
    field first Call*           # the first call of its site (it itself for that one),
    field last int              # which has the number of the last one here
end

global g_elf:Elf
global g_lines:ElfLines
global g_inl:ElfInlines
global g_text_lo
global g_text_hi
global g_main                   # main's address
global g_base                   # the native stack's top there

global g_prog:List(ptr)      # the program's arguments (C strings, a 0 at its end)
global g_in:Fd               # what it reads, for each run from its start
global g_out:Fd              # what it writes
global g_err:Fd

global g_pid:Pid
global g_calls:List(Call)
global g_sites:List(Call)       # those that are the first of their site
sized_global g_regs 224
sized_global g_info 88
sized_global g_cell 8
sized_global g_sigs 8           # SIGCHLD, blocked
sized_global g_none 8
sized_global g_written 1024     # for each descriptor: 1 when a file has what the disk may not

# The run
global g_fail:Call              # the call that fails (0: none)
global g_how                    # its error, or SHORT
global g_state                  # 0 before it, 1 in it, 2 done and followed, 3 done
global g_tid:Pid                # the thread that made it
global g_nth
global g_same                   # it writes the same in each run (one that writes the time does not)
global g_size                   # SHORT: what it was asked for
global g_wfd                    # a write that was not all done: to where,
global g_wrest                  # and what is still to be written
global g_lost                   # 1: nobody wrote it again
global g_limit                  # how long a run may take, in ns
global g_hung
global g_status
global g_at                     # where it crashed or hung (a text's address,
global g_at_len                 # and its length)

[*, request:int, pid:Pid, addr:any | data:any] -> [* | n:int]
word pt syscall.ptrace end

[* | addr:int] -> [* | n:int]
word peek let a in g_cell 0 ! PT_PEEK g_pid@ a g_cell pt drop g_cell @ end end

[* | tid:Pid] -> [*]
word regs-get PT_GETREGS swap 0 g_regs pt drop end
[* | tid:Pid] -> [*]
word regs-set PT_SETREGS swap 0 g_regs pt drop end
[* | at:int] -> [* | n:int]
word reg g_regs + @ end

[* | text:str] -> [*]
word died-at! g_at_len! g_at! end

# ---- The calls that can fail

# Its name, and how it can fail; two empty texts for a call that is left alone.
[* | nr:int] -> [*, name:str | errors:str]
word failing
    match
        [0] => "read" "EIO EINTR short"
        [17] => "pread64" "EIO EINTR short"
        [45] => "recvfrom" "ECONNRESET EINTR short"
        [1] => "write" "ENOSPC EINTR short"
        [18] => "pwrite64" "ENOSPC short"
        [44] => "sendto" "EPIPE EINTR short"
        [2] => "open" "ENOENT EACCES EMFILE"
        [257] => "openat" "ENOENT EACCES EMFILE"
        [4] => "stat" "ENOENT"
        [5] => "fstat" "EIO"
        [6] => "lstat" "ENOENT"
        [262] => "newfstatat" "ENOENT"
        [8] => "lseek" "ESPIPE"
        [9] => "mmap" "ENOMEM"
        [25] => "mremap" "ENOMEM"
        [16] => "ioctl" "ENOTTY"
        [7] => "poll" "EINTR"
        [22] => "pipe" "EMFILE"
        [293] => "pipe2" "EMFILE"
        [32] => "dup" "EMFILE"
        [35] => "nanosleep" "EINTR"
        [230] => "clock_nanosleep" "EINTR"
        [41] => "socket" "EMFILE"
        [42] => "connect" "ECONNREFUSED"
        [43] => "accept" "EMFILE EINTR"
        [288] => "accept4" "EMFILE EINTR"
        [49] => "bind" "EADDRINUSE"
        [50] => "listen" "EADDRINUSE"
        [56] => "clone" "EAGAIN"
        [57] => "fork" "EAGAIN"
        [58] => "vfork" "EAGAIN"
        [435] => "clone3" "EAGAIN"
        [61] => "wait4" "EINTR"
        [74] => "fsync" "EIO"
        [75] => "fdatasync" "EIO"
        [76] => "truncate" "EACCES"
        [77] => "ftruncate" "ENOSPC"
        [79] => "getcwd" "ENOENT"
        [80] => "chdir" "ENOENT"
        [82] => "rename" "EACCES"
        [264] => "renameat" "EACCES"
        [316] => "renameat2" "EACCES"
        [CLOSE] => "close" "EIO ENOSPC"
        [83] => "mkdir" "EACCES"
        [84] => "rmdir" "EACCES"
        [87] => "unlink" "EACCES"
        [89] => "readlink" "ENOENT"
        [217] => "getdents64" "EIO"
        [232] => "epoll_wait" "EINTR"
        [291] => "epoll_create1" "EMFILE"
        [290] => "eventfd2" "EMFILE"
        [319] => "memfd_create" "EMFILE"
        [40] => "sendfile" "EIO"
        [53] => "socketpair" "EMFILE"
        [233] => "epoll_ctl" "ENOMEM"
        [283] => "timerfd_create" "EMFILE"
        [289] => "signalfd4" "EMFILE"
        [294] => "inotify_init1" "EMFILE"
        [434] => "pidfd_open" "EMFILE"
        [_] => "" ""
    end
end

[* | nr:int] -> [* | name:str]
word call-name failing 2drop end
[* | nr:int] -> [* | errors:str]
word call-errors failing let name:str errors:str in errors end end

[* | nr:int] -> [* | bool]
word writes? is? [1 | 18 | 44] end

# The argument that is a path: 1 or 2, 0 for none.
[* | nr:int] -> [* | n:int]
word path-arg
    match
        [2 | 4 | 6 | 76 | 80 | 82 | 83 | 84 | 87 | 89] => 1
        [257 | 262 | 264 | 316] => 2
        [_] => 0
    end
end

# The error of that name (`short`: SHORT), or -1.
[* | name:str] -> [* | how:int]
word how-of
    let name:str in
        name "short" streq if SHORT ret end
        133 for i in i 1 + as Err errno_name name streq if i 1 + ret end end
        -1
    end
end

[* | how:int] -> [* | name:str]
word how-name dup SHORT == if drop "short" else as Err errno_name end end

# ---- Where

# The word the code at the address is of; a new text.
[* | address:int] -> [* | own name:str]
word word-at
    let a in
        -1 0 let best at in
            g_elf@ elf_sym_count for i in
                g_elf@ i elf_sym_code? and-if g_elf@ i elf_sym_name elf_word_symbol? end if
                    g_elf@ i elf_sym_value as int let v in
                        v a <= v at > and if v at! i best! end
                    end
                end
            end
            best 0 < if "?" str_copy else g_elf@ best elf_sym_name elf_word_name end
        end
    end
end

# `NAME (FILE:LINE)`, a new text, when the file is not the stdlib's or any will
# do; else "".
[*, name:str, file:int, line:int | any:bool] -> [* | own text:str]
word place-in
    let name:str file line any in
        file 0 == g_lines@ 0 == or if any if name str_copy else "" str_copy end ret end
        g_lines@ file elf_line_file let path:str in
            path "/stdlib/" contains? any not and if "" str_copy ret end
            64 strbuf_new name strbuf_append " (" strbuf_append path path_base strbuf_append
            ":" strbuf_append line strbuf_append_int ")" strbuf_append strbuf_detach
        end
    end
end

# The place in the program of the code at the address: the word, or one written
# into it, that is not the stdlib's.
[*, address:int | any:bool] -> [* | own text:str]
word place-at
    let a any in
        g_lines@ if g_lines@ a elf_line_of else 0 0 end
        g_inl@ if g_inl@ a elf_inline_at else -1 end
        let file line i in
            begin
                i 0 < if a word-at else g_inl@ i elf_inline_name str_copy end let name:str in
                    name file line any place-in name str_free
                end
                let text:str in
                    text.len i 0 < or if text ret end
                    text str_free
                end
                g_inl@ i elf_inline_call line! file!
                g_inl@ i elf_inline_in i!
            again
        end
    end
end

[* | v:int] -> [* | bool]
word code? let v in v g_text_lo @ >= v g_text_hi @ < and end end

# Of the stopped thread (its registers are read): the program's own place that led
# here, a new text.
[*] -> [* | own text:str]
word place-now
    R_RIP reg R_RSP reg let rip p in
        rip code? if rip 0 place-at let t:str in t.len if t ret end t str_free end end
        STACK_LOOK for
            p g_base @ > if break end
            p peek let v in
                v code? if v 1 - 0 place-at let t:str in t.len if t ret end t str_free end end
            end
            8 p+!
        end
        rip code? if rip 1 place-at else "?" str_copy end
    end
end

# The return addresses on the stack, as one number.
[*] -> [* | hash:int]
word site-now
    R_RIP reg R_RSP reg let h p in
        STACK_LOOK for
            p g_base @ > if break end
            p peek let v in v code? if h 31 * v + h! end end
            8 p+!
        end
        h
    end
end

# The text at the program's address, up to its 0.
[* | addr:int] -> [* | own text:str]
word text-at
    64 strbuf_new let a sb in
        512 for
            a peek let v in
                8 for i in
                    v i 8 * shr 255 band dup 0 == if drop sb strbuf_detach ret end
                    sb swap strbuf_append_char sb!
                end
            end
            8 a+!
        end
        sb strbuf_detach
    end
end

# ---- A run

[* | fd:Fd] -> [* | own text:str]
word text-of dup 0 0 syscall.lseek drop fd_read_all ignore end

# The program started, and stopped where main begins; 0 when that fails.
[*] -> [* | ok:bool]
word start
    g_in@ 0 0 syscall.lseek drop
    g_out@ 0 syscall.ftruncate drop g_out@ 0 0 syscall.lseek drop
    g_err@ 0 syscall.ftruncate drop g_err@ 0 0 syscall.lseek drop
    fork if drop 0 ret end g_pid!
    g_pid@ 0 == if
        PT_TRACEME 0 0 0 pt drop
        g_in@ 0 syscall.dup2 drop g_out@ 1 syscall.dup2 drop g_err@ 2 syscall.dup2 drop
        2 g_none 0 8 syscall.rt_sigprocmask drop
        g_prog@ da_data @ as ptr g_prog@ da_data envp execve ignore
        127 syscall.exit_group drop
    end
    g_pid@ WAIT_ALL waitpid ignore nip 255 band 127 != if 0 ret end
    PT_SETOPTIONS g_pid@ 0 OPTIONS pt drop
    g_main @ peek let was in
        PT_POKE g_pid@ g_main @ was 255 bnot band 0xcc bor pt drop
        PT_CONT g_pid@ 0 0 pt drop
        g_pid@ WAIT_ALL waitpid ignore nip 255 band 127 != if 0 ret end
        PT_POKE g_pid@ g_main @ was pt drop
    end
    g_pid@ regs-get
    g_regs R_RIP + g_main @ !
    g_pid@ regs-set
    R_RSP reg g_base!
    1
end

# Any thread that says something until then (a time): it and its status; 0 0 when
# the time is over.
[* | end_ns:int] -> [*, tid:Pid | status:int]
word next-stop
    16 alloc let end_ns ts in
        begin
            g_cell 0 !
            -1 g_cell WAIT_ALL 1 bor 0 syscall.wait4 let tid in
                tid 0 != if tid g_cell @ 0xffffffff band ts 16 free ret end
            end
            end_ns monotonic_ns - let left in
                left 0 <= if ts 16 free 0 0 ret end
                ts left 1000000000 / ! ts 8 + left 1000000000 % !
                g_sigs 0 ts 8 syscall.rt_sigtimedwait drop
            end
        again
    end
end

# The run's time is over: where it is, and its end.
[*] -> [*]
word hung
    1 g_hung!
    g_pid@ 19 syscall.kill drop
    g_pid@ WAIT_ALL waitpid ignore nip 255 band 127 == if g_pid@ regs-get place-now died-at! end
    g_pid@ 9 syscall.kill drop
    begin g_pid@ WAIT_ALL waitpid rot drop let status err in err status 255 band 127 != or if break end end again
end

# The first call of the call's site, 0 when it is that itself.
[* | call:Call] -> [* | first:Call|0]
word site-of
    let c:Call in
        g_sites@ da_len for i in
            g_sites@ i da_get let o in
                o.site@ c.site@ == o.nr@ c.nr@ == and if o ret end
            end
        end
        0
    end
end

# The call the thread is about to make is noted.
[*, tid:Pid | nr:int] -> [*]
word note
    let tid nr in
        tid regs-get
        Call.size halloc let c:Call in
            nr c.nr! g_nth @ c.n! site-now c.site!
            R_RDI reg c.fd! R_RDX reg c.size!
            nr path-arg match
                [0] => "" str_copy
                [1] => R_RDI reg text-at
                [_] => R_RSI reg text-at
            end c.path!
            nr match [2] => R_RSI reg [257] => R_RDX reg [_] => 0 end 3 band 0 != c.lost!
            nr is? [82 | 264 | 316] if LOST_NAME c.lost! elif nr CLOSE == if LOST_WRITTEN c.lost! end
            c site-of dup 0 == if
                drop c g_sites@ c da_push g_sites!
                place-now c.place!
            end as Call c.first!
            c.first@ c.n@ Call.last!
            c.first@ Call.place@ c.place!
            g_calls@ c da_push g_calls!
        end
    end
end

# The call the thread is about to make fails (its registers are read).
[* | tid:Pid] -> [*]
word fail-it
    let tid in
        1 g_state! tid g_tid!
        g_fail@ Call.nr@ writes? if R_RDI reg g_wfd! R_RSI reg g_wrest! 1 g_lost! end
        g_how @ SHORT == if R_RDX reg g_size! g_regs R_RDX + g_size @ 2 / !
        elif g_fail@ Call.nr@ CLOSE == if # (it is closed all the same)
        else g_regs R_ORIG_RAX + -1 ! end
        tid regs-set
    end
end

# It is back from it.
[*] -> [*]
word failed-it
    g_tid@ regs-get
    g_how @ SHORT == if
        R_RAX reg 0 > if g_wrest R_RAX reg +! end
        # (the program has its length as it was)
        g_regs R_RDX + g_size @ !
    else
        g_regs R_RAX + g_how @ neg !
    end
    g_tid@ regs-set
    g_lost @ if 2 else 3 end g_state!
end

# What the call the thread is about to make does to its descriptor: a write, or an fsync,
# after which there is nothing more to lose.
[* | nr:int] -> [*]
word note-writes
    g_info 32 + @ let nr fd in
        fd 0 < fd WRITTEN_FDS >= or if ret end
        nr is? [1 | 18 | 20 | 40 | 77] if g_written fd + 1 u8! end
        nr is? [74 | 75] if g_written fd + 0 u8! end
    end
end

# Whether the descriptor about to be closed is of a file that was written to, and can still
# lose it.
[* | fd:int] -> [* | bool]
word written?
    let fd in
        fd 3 < fd WRITTEN_FDS >= or if 0 ret end
        g_written fd + dup u8@ swap 0 u8! not if 0 ret end
        # (no pipe, and no file without a name)
        g_pid@ as int fd "/proc/%d/fd/%d" sprintf let link:str in
            link realpath link str_free let path:str err in
                err if 0 ret end
                path is_file? path "/proc/" starts_with? not and path str_free
            end
        end
    end
end

# A system call's start or end.
[* | tid:Pid] -> [*]
word at-call
    let tid in
        PT_SYSCALL_INFO tid INFO_BYTES g_info pt drop
        g_info u8@ OP_ENTRY != if
            g_state @ 1 == tid g_tid@ == and if failed-it end ret
        end
        g_info 24 + @ let nr in
            nr note-writes
            nr call-errors nip 0 == if ret end
            nr CLOSE == and-if g_info 32 + @ written? not end if ret end
            g_nth 1 +!
            g_fail@ 0 == if tid nr note ret end
            g_state @ 0 == and-if nr g_fail@ Call.nr@ == g_nth @ EARLY + g_fail@ Call.n@ >= and end if
                tid regs-get
                site-now g_fail@ Call.site@ == if tid fail-it end ret
            end
            # (the rest of the write is written?)
            g_state @ 2 == nr writes? and and-if g_info 32 + @ g_wfd @ == end if
                g_info 40 + @ g_wrest @ == if 0 g_lost! end
                3 g_state!
            end
        end
    end
end

# The program from start to end, with that call failing so (0: none does); 0 when it
# could not be started.  (One that waits for others makes some calls more or less in each
# run: so it is the next call at that place, from a little before its number.)
[*, call:Call|0 | how:int] -> [* | ok:bool]
word run
    g_how! g_fail!
    g_written WRITTEN_FDS memzero
    0 g_state! 0 g_nth! 0 g_lost! 0 g_hung! 0 g_status! 0 g_tid!
    "" died-at!
    start not if 0 ret end
    PT_SYSCALL g_pid@ 0 0 pt drop
    monotonic_ns g_limit @ + let end_ns in
        begin
            end_ns next-stop let tid status in
                tid 0 == if hung 1 ret end
                tid 0 < if 1 ret end
                status 255 band 127 != if
                    tid g_pid@ == if status g_status! 1 ret end
                    continue
                end
                status 8 shr 255 band let sig in
                    sig 133 == if tid at-call 0 sig!
                    elif status 16 shr 0 != sig 19 == or sig 5 == or if 0 sig!
                    elif sig is? [4 | 6 | 7 | 8 | 11] if
                        g_at_len @ 0 == if tid regs-get place-now died-at! end
                    end
                    g_state @ 3 == if PT_CONT else PT_SYSCALL end tid 0 sig pt drop
                end
            end
        again
    end
end

# ---- What it says

# Why the last run is told, a new text; "" when it did well: it said that it could
# not go on, or did what it does else.
[*, want:str, same:bool | lost:int] -> [* | own why:str]
word verdict
    let want:str same lost in
        g_hung @ if "does not end, in " g_at @ g_at_len @ str_cat ret end
        g_status @ wifsignaled if g_status @ wtermsig else
            g_status @ wexitstatus dup 128 > g_at_len @ 0 > and if 128 - else drop 0 end
        end let sig in
            sig if
                "crashes (" sig signal_name str_cat let a:str in a ") in " str_cat a str_free end
                let b:str in b g_at @ g_at_len @ str_cat b str_free end ret
            end
        end
        g_status @ wexitstatus if "" str_copy ret end
        g_out@ text-of let out:str in
            g_err@ text-of let err:str in
                err trim nip if ""
                elif g_lost @ if "exit code 0, but what was not written is lost"
                elif same and-if out want streq not end if "exit code 0 and no word about it, but it writes something else"
                elif lost LOST_OPEN == if "exit code 0 and no word about it, but the file was not opened"
                elif lost LOST_NAME == if "exit code 0 and no word about it, but it has not got its new name"
                elif lost LOST_WRITTEN == if "exit code 0 and no word about it, but what was written may be lost"
                else "" end str_copy
                out str_free err str_free
            end
        end
    end
end

[*, name:str | text:str] -> [*]
word show-tail
    let name:str text:str in
        text trim let t:str in
            t.len 0 == if ret end
            "  " write_buf name puts
            t lines let l in
                l strlist_len TAIL_LINES - 0 max let from in
                    from if "    (the last " write_buf TAIL_LINES puti " lines)" puts end
                    l strlist_len from - for i in "    " write_buf l from i + strlist_get puts end
                end
                l strlist_free
            end
        end
    end
end

# `open of "data.txt" fails with ENOENT, in load (app.sl:12)`
[*, call:Call | how:int] -> [*]
word say-call
    let c:Call how in
        c.nr@ call-name write_buf
        c.path@ let p:str in
            p.len if " of \"" write_buf p write_buf "\"" write_buf
            elif c.nr@ call-errors " short" ends_with? if " on fd " write_buf c.fd@ puti end
        end
        how SHORT == if " does only half" else " fails with " write_buf how as Err errno_name end write_buf
        ", in " write_buf c.place@ write_buf
    end
end

# The run in which nothing fails once more, its calls not noted for good.
[*] -> [*]
word run-again
    g_calls@ g_sites@ 16 da_new g_calls! 16 da_new g_sites! 0 0 run drop
    g_calls@ da_free g_sites@ da_free g_sites! g_calls!
end

# Whether it still writes that when nothing fails, three times more.
[* | want:str] -> [* | bool]
word plain-again
    let want:str in
        3 for
            run-again
            g_out@ text-of let out:str in out want streq out str_free end
            not if 0 ret end
        end
        1
    end
end

# The run with that failure, told when it is to be; whether it was.
[*, call:Call, how:int, want:str, same:bool | always:bool] -> [* | found:bool]
word try-it
    let c:Call how want:str same always in
        c how run not if 0 ret end
        # (what an earlier run left may have spared it the call: then nothing failed)
        g_state @ 0 == if
            always if c.n@ puti ":" write_buf how how-name write_buf "  the program did not make that call this time" puts end
            0 ret
        end
        want same c.lost@ verdict let why:str in
            # (only what it writes is another: does it write the same each time at all?)
            why.len same and and-if want 0 c.lost@ verdict dup -rot str_free 0 == always not and end if
                want plain-again not if why str_free 0 g_same! 0 ret end
            end
            why.len always or if
                c.n@ puti ":" write_buf how how-name write_buf "  " write_buf c how say-call cr
                "    " write_buf
                why.len if why puts else "ends well (exit code " write_buf g_status @ wexitstatus puti ")" puts end
            end
            always if
                "its output:" g_out@ text-of show-tail
                "its stderr:" g_err@ text-of show-tail
            end
            why.len 0 != why str_free
        end
    end
end

# Whether the call is one to try: the first or the last of its site.
[* | call:Call] -> [* | bool]
word tried? let c:Call in c.first@ c == c.first@ Call.last@ c.n@ == or end end

# Whether that failure is of use for that call: what is written to the terminal has
# nobody to tell when the disk is full, and half of one byte is none.
[*, call:Call | how:int] -> [* | bool]
word useful?
    let c:Call how in
        how SHORT == if c.size@ 1 > ret end
        c.nr@ writes? c.fd@ 3 < and how EINTR != and not
    end
end

[*] -> [* | text:str]
word usage "usage: l2 db --fail [N:ERROR] FILE.sl [ARGS...]\n" end

[* | path:str] -> [* | ok:bool]
word load
    elf_open g_elf!
    g_elf@ 0 == if 0 ret end
    g_elf@ ".text" elf_section drop let off size addr in addr as int dup g_text_lo! size as int + g_text_hi! end
    g_elf@ "w_main" elf_sym_find not if drop 0 ret end as int g_main!
    g_elf@ elf_lines g_lines!
    g_lines@ if g_elf@ g_lines@ elf_inlines g_inl! end
    1
end

# What the program reads each time: all there is on stdin, nothing from a terminal.
[*] -> [* | fd:Fd]
word stdin-kept
    "l2fail-in" drop 1 syscall.memfd_create as Fd let fd in
        128 alloc let b in
            0 0x5401 b syscall.ioctl 0 != if
                0 as Fd fd_read_all ignore 2dup fd -rot write_all ignore str_free
            end
            b 128 free
        end
        fd
    end
end

word main
    1 let at in
        argc 2 < if usage eputs 2 ret end
        0 -1 let only how in
            1 arg let a n in
                a n 58 index_of_byte let colon in
                    colon 0 > if
                        a colon parse_int if
                            only! 2 at!
                            a colon + 1 + n colon - 1 - how-of how!
                            how 0 < if "l2 db --fail: no such error: " ewrite_buf a n eputs 2 ret end
                        else drop end
                    end
                end
            end
            argc at <= if usage eputs 2 ret end
            at arg load not if "l2 db --fail: cannot read " ewrite_buf at arg eputs 2 ret end
            16 da_new argc at - for i in at i + arg str_copy drop da_push end 0 da_push g_prog!
            stdin-kept g_in!
            "l2fail-out" drop 1 syscall.memfd_create g_out! "l2fail-err" drop 1 syscall.memfd_create g_err!
            g_sigs 1 16 shl ! 0 g_sigs 0 8 syscall.rt_sigprocmask drop
            256 da_new g_calls! 64 da_new g_sites!
            60000000000 g_limit!
            monotonic_ns let began in
                0 0 run not if "l2 db --fail: the program does not start" eputs 2 ret end
                monotonic_ns began -
            end
            let took in
                g_hung @ if "l2 db --fail: the program does not end in a minute" eputs 2 ret end
                took 20 * 3000000000 max g_limit!
            end
            g_status @ g_out@ text-of let status want:str in
                only if
                    g_calls@ da_len only < only 1 < or if
                        "l2 db --fail: it makes " ewrite_buf g_calls@ da_len int>str ewrite_buf " calls that can fail" eputs 2 ret
                    end
                    g_calls@ only 1 - da_get how want 1 1 try-it as int ret
                end
                status if "l2 db --fail: the program does not end with exit code 0 when nothing fails" eputs 2 ret end
                run-again
                g_out@ text-of want streq
                g_same! 0 0 let tried bad in
                    g_calls@ da_len for i in
                        g_calls@ i da_get let c in
                            c tried? if
                                c.nr@ call-errors split_ws let l in
                                    l strlist_len for j in
                                        l j strlist_get how-of let h in
                                            c h useful? if
                                                1 tried+!
                                                c h want g_same @ 0 try-it if 1 bad+! end
                                            end
                                        end
                                    end
                                    l strlist_free
                                end
                            end
                        end
                    end
                    bad if cr end
                    g_calls@ da_len puti " system calls that can fail, " write_buf tried puti " failures tried, " write_buf
                    bad puti " not handled" puts
                    bad if "(one again, with what it writes: l2 db --fail N:ERROR ...)" puts end
                    bad 0 != as int
                end
            end
        end
    end
end
