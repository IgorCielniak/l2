# save_start - what the words marked `prepared` made, saved in the program (see lang/prepared.sl)
#
#   l2s --script meta/save_start.sl -- PROGRAM
#
# lang/prepared.sl starts it once the program is built.  Why something cannot be saved is written to
# the descriptor 3, after the number of the word it is about (0: all of them) and a tab; the exit
# status is 1 then.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import hma.sl
import errno.sl
import lang/is.sl
import lang/foreach.sl
import lang/short_circuit.sl

const _PREP_MARK 0x50524550     # the number of lang/prepared.sl's system call

# ---- The program run -----------------------------------------------------

const __TRACEME 0
const __GETREGS 12
const __SETREGS 13
const __SYSCALL 24
const __SETOPTIONS 0x4200
const __GETSIGINFO 0x4202
const __ENV_TRAP 0xE000         # no memory is ever there: what the environment's pointers lead to
const __ARG_TRAP 0xE800
const __SAVED_MOST 1000000000   # bytes

struct __Regs
    field r15 int field r14 int field r13 int field r12 int field rbp int field rbx int field r11 int field r10 int
    field r9 int field r8 int field rax int field rcx int field rdx int field rsi int field rdi int field orig int
    field rip int field cs int field flags int field rsp int field rest int 7
end

# Memory the program had when its words were done.
struct __Piece
    field at int
    field len int
    field flags int             # a segment's: 4 read, 2 write, 1 run
    field data ptr
end

struct __Run
    field pid int
    field mem int               # /proc/PID/mem
    field base int              # what was added to the addresses in the file
    field behind int            # the address in the file that is behind all of it
    field zone int              # the memory it takes goes there: where the finished program has it
    field next int              # and the next piece there
    field entry int             # the file's
    field args int              # where its argument count is
    field at int                # the writable segment, in the file's addresses
    field size int
    field before ptr            # a copy of it, when the words began
    field after ptr
    field low int               # the data stack
    field high int
    field pieces List(__Piece)
    field files List(any)       # a descriptor that is open, its path's address, and the word that opened it: again and again
    field why ptr               # a strbuf: what went wrong, 0: nothing
    field word_ int             # the word that runs, from 1
end

[*, r:__Run | text:str] -> [*]
word __wrong
    let r:__Run text:str in
        r.why@ 0 == if 64 strbuf_new text strbuf_append r.why! end
    end
end

[*, r:__Run, to:ptr, len:int | at:int] -> [* | ok:bool]
word __read let r:__Run to len at in r.mem@ to len at syscall.pread64 len == end end
[*, r:__Run, value:int | at:int] -> [*]
word __put 8 halloc let r:__Run value at cell in cell value ! r.mem@ cell 8 at syscall.pwrite64 drop cell hfree end end
[*, r:__Run | at:int] -> [* | value:int]
word __get 8 halloc let r:__Run at cell in cell 0 ! r cell 8 at __read drop cell @ cell hfree end end

# The text there, which ends with a zero byte.
[*, r:__Run | at:int] -> [* | own s:str]
word __text
    4096 halloc let r:__Run at room in
        room 4096 memzero
        # (to the end of its page, and the next one where there is one)
        r.mem@ room 4095 at syscall.pread64 0 <= if r.mem@ room 4096 at 4095 band - at syscall.pread64 drop end
        room 4095 + 0 u8!
        room dup strlen str_copy room hfree
    end
end

# A system call that the words may make: 0, else what it is for.
[* | number:int] -> [* | what:str]
word __refused
    match
        [0 | 1 | 2 | 3 | 4 | 5 | 6 | 8 | 9 | 10 | 11 | 12 | 16 | 17 | 19 | 20 | 21 | 25 | 28 | 72 | 79 | 89 | 217 | 257 | 262 | 267 | 269 | 332 | 439] => ""
        [201 | 228 | 96 | 229] => "asks for the time"
        [35 | 230 | 7 | 232 | 271 | 281 | 283 | 286] => "waits"
        [318] => "asks for random numbers"
        [39 | 110 | 186 | 102 | 107 | 104 | 108] => "asks who the process is"
        [56 | 57 | 58 | 435] => "starts a process or a thread"
        [59 | 322] => "starts a program"
        [41 | 42 | 43 | 49 | 50 | 53] => "uses the network"
        [13 | 14 | 131] => "sets what a signal does"
        [22 | 293 | 290 | 284 | 291 | 319 | 425] => "opens something that cannot be saved"
        [32 | 33 | 292] => "gives an open file a second number"
        [60 | 231] => "ends the program"
        [82 | 83 | 84 | 85 | 86 | 87 | 88 | 90 | 76 | 77 | 74 | 40 | 258 | 263 | 264 | 265 | 266 | 268 | 316] => "changes files"
        [_] => "makes a system call that cannot be saved"
    end
end

# Whether the call opens a file to write it.
[* | g:__Regs] -> [* | bool]
word __writes?
    let g:__Regs in g.orig@ 2 == and-if g.rsi@ 0x43 band 0 != end or-if g.orig@ 257 == and-if g.rdx@ 0x43 band 0 != end end end
end

# The start of a call: what must not be is told, and memory is put in the zone.  Whether the
# registers were changed.
[*, r:__Run | g:__Regs] -> [* | changed:bool]
word __enter
    let r:__Run g:__Regs in
        # (one with no command changes nothing: --check-memory asks with it whether a place can be read)
        g.orig@ 14 == and-if g.rdi@ -1 == end if 0 ret end
        g.orig@ __refused let what:str in
            what.len if
                64 strbuf_new "it " strbuf_append what strbuf_append " (system call " strbuf_append g.orig@ strbuf_append_int ")" strbuf_append r.why! 0 ret
            end
        end
        g __writes? if
            r "it writes a file" __wrong 0 ret
        end
        g.orig@ 9 == if
            g.r10@ 1 band if r "it maps memory that is shared with a file or another process" __wrong 0 ret end
            g.r10@ 0x10 band if 0 ret end
            r.next@ g.rdi! g.rsi@ 4095 + -4096 band 4096 + r.next@ + r.next! 1 ret
        end
        # (the break stays: the C library takes its memory from mmap then)
        g.orig@ 12 == if 0 g.rdi! 1 ret end
        # (moved memory goes where the next piece would)
        g.orig@ 25 == and-if g.r10@ 1 band end if
            g.r10@ 3 bor g.r10! r.next@ g.r8! g.rdx@ 4095 + -4096 band 4096 + r.next@ + r.next! 1 ret
        end
        0
    end
end

# The end of a call: the files that are open.
[*, r:__Run | g:__Regs] -> [*]
word __leave
    let r:__Run g:__Regs in
        g.orig@ 2 == g.orig@ 257 == or and-if g.rax@ 0 >= end if
            r g.orig@ 2 == if g.rdi@ else g.rsi@ end __text let path:str in r.files@ g.rax@ da_push path.ptr da_push r.word_@ da_push r.files! end
        end
        # (when a file was read last is another time in the second run)
        g.orig@ is? [4 | 5 | 6] if r 0 g.rsi@ 72 + __put r 0 g.rsi@ 80 + __put end
        g.orig@ 262 == if r 0 g.rdx@ 72 + __put r 0 g.rdx@ 80 + __put end
        g.orig@ 332 == if r 0 g.r8@ 64 + __put r 0 g.r8@ 72 + __put end
        g.orig@ 3 == if
            r.files@ da_len 3 / for i in
                r.files@ i 3 * da_get as int g.rdi@ == if r.files@ 3 for i 3 * da_remove drop end drop break end
            end
        end
    end
end

# What the program died of.
[*, r:__Run | signal:int] -> [*]
word __died
    128 halloc 64 strbuf_new let r:__Run signal info sb in
        __GETSIGINFO r.pid@ 0 info syscall.ptrace drop
        info 16 + @ let at in
            signal 11 == and-if at __ENV_TRAP >= end and-if at __ARG_TRAP < end if sb "it looks at the environment" strbuf_append
            elif signal 11 == and-if at __ARG_TRAP >= end and-if at 0x10000 < end if sb "it looks at the program's arguments" strbuf_append
            else
                sb signal match
                    [11] => "it uses a bad address, 0x"
                    [8] => "it divides by zero"
                    [6] => "it ends the program"
                    [_] => "it was ended by a signal"
                end strbuf_append
                signal 11 == if at strbuf_append_hex end
            end r.why!
        end
        info hfree
    end
end

# Goes on to the program's next stop: its status as wait4 has it.
[* | r:__Run] -> [* | status:int]
word __go
    8 halloc let r:__Run cell in
        __SYSCALL r.pid@ 0 0 syscall.ptrace drop
        cell 0 ! r.pid@ cell 0x40000000 0 syscall.wait4 0 < if cell 0 ! end
        cell @ 0xffffffff band cell hfree
    end
end

# What the kernel put after the environment: where the file was put, and no clock without a system call.
[* | r:__Run] -> [*]
word __kernel-says
    let r:__Run in
        r.args@ dup r swap __get 2 + 8 * + let at in
            while r at __get do 8 at+! end
            8 at+!
            begin
                r at __get let what in
                    what 0 == if break end
                    what 9 == if r at 8 + __get r.entry@ - dup r.base! r.behind@ + dup r.zone! r.next! end
                    what 33 == if r 1 at __put end
                end
                16 at+!
            again
        end
    end
end

# The memory as it is now: the program's own, and the pieces of the zone.
[*, r:__Run | first:bool] -> [*]
word __copy
    let r:__Run first in
        r.size@ halloc let to in
            r to r.size@ r.at@ r.base@ + __read not if r "its memory cannot be read" __wrong end
            first if to r.before! ret end
            to r.after!
        end
        64 strbuf_new "/proc/" strbuf_append r.pid@ strbuf_append_int "/maps" strbuf_append let path in
            path strbuf_str file_read ignore let all:str in
                all.ptr let p in
                    all '\n' split_char let lines in
                        lines strlist_len for i in
                            lines i strlist_get let l:str in
                                l '-' cut_char ' ' cut_char let from:str to:str rest:str in
                                    from parse_hex drop to parse_hex drop let a b in
                                        a r.zone@ >= and-if a r.next@ < end and-if rest.ptr u8@ 'r' == end if
                                            r a b rest.ptr 1 + u8@ 'w' == if 6 else 4 end rest.ptr 2 + u8@ 'x' == if 1 bor end __piece
                                        end
                                    end
                                end
                            end
                        end
                        lines strlist_free
                    end
                end
                all str_free
            end
            path strbuf_free
        end
    end
end

[*, r:__Run, from:int, to:int | flags:int] -> [*]
word __piece
    let r:__Run from to flags in
        from r.zone@ - to from - + __SAVED_MOST > if r "it takes more than a gigabyte of memory" __wrong ret end
        __Piece.size halloc as __Piece let p:__Piece in
            from p.at! to from - p.len! flags p.flags! p.len@ halloc p.data!
            r p.data@ p.len@ p.at@ __read not if r "its memory cannot be read" __wrong end
            r.pieces@ p da_push r.pieces!
        end
    end
end

# Starts the program with its words traced, up to where they are done.
[*, r:__Run, path:str | quiet:bool] -> [*]
word __run
    __Regs.size halloc 32 halloc let r:__Run path:str quiet regs argv in
        regs as __Regs let g:__Regs in
            8 da_new as List(__Piece) r.pieces! 8 da_new r.files!
            argv path.ptr ! argv 8 + 0 ! argv 16 + "L2=\0" drop ! argv 24 + 0 !
            syscall.fork let pid in
                pid 0 < if r "no process can be started" __wrong ret end
                pid 0 == if
                    "/dev/null\0" drop 2 0 syscall.open let null in
                        null 0 syscall.dup2 drop quiet if null 1 syscall.dup2 drop null 2 syscall.dup2 drop else 2 1 syscall.dup2 drop end
                        null 2 > if null syscall.close drop end
                    end
                    # (its addresses are others each time, also where that was turned off: gdb does)
                    0xffffffff syscall.personality dup 0x40000 band if 0x40000 bxor syscall.personality drop else drop end
                    __TRACEME 0 0 0 syscall.ptrace 0 < if 126 syscall.exit_group drop end
                    path.ptr argv argv 16 + syscall.execve drop 127 syscall.exit_group drop
                end
                pid r.pid!
            end
            argv 0 ! r.pid@ argv 0x40000000 0 syscall.wait4 drop
            argv @ 0xffff band 0x057f != if
                r argv @ 0xff00 band 0x7e00 == if "this system does not let the compiler look into a program it started (ptrace)" else "the program cannot be started" end __wrong ret
            end
            # (it ends when the compiler does)
            __SETOPTIONS r.pid@ 0 0x100001 syscall.ptrace drop
            64 strbuf_new "/proc/" strbuf_append r.pid@ strbuf_append_int "/mem\0" strbuf_append let name in
                name strbuf_data 0x80002 0 syscall.open r.mem! name strbuf_free
            end
            r.mem@ 0 < if r "the program's memory cannot be read" __wrong ret end
            __GETREGS r.pid@ 0 regs syscall.ptrace drop g.rsp@ r.args!
            r __kernel-says
            0 0 let inside ours in
                begin
                    r __go let status in
                        status 0x7f band 0x7f != if
                            r "the program ended before it was done" __wrong ret
                        end
                        status 8 shr 0xff band let stop in
                            stop 0x85 == if
                                inside not inside!
                                __GETREGS r.pid@ 0 regs syscall.ptrace drop
                                inside and-if g.orig@ _PREP_MARK == end if
                                    g.rdx@ 3 >= if g.rdx@ 2 - r.word_! continue end
                                    g.rdi@ r.base@ - r.low! g.rsi@ r.base@ - r.high!
                                    r g.rdx@ 1 == __copy r.why@ if ret end
                                    g.rdx@ 2 == if ret end
                                    1 ours!
                                    # (who looks at the environment or the arguments from here on is found out)
                                    r.args@ let at in
                                        r at __get let n in r __ARG_TRAP at 8 + __put r __ENV_TRAP at n 2 + 8 * + __put end
                                    end
                                elif inside and-if ours not end and-if g __writes? end if
                                    # (what the program writes before them, as --profile does, is not for now)
                                    g.rsp@ 1024 - -16 band let at in
                                        r 0x6C756E2F7665642F at __put r 'l' at 8 + __put
                                        g.orig@ 2 == if at g.rdi! else at g.rsi! end
                                        __SETREGS r.pid@ 0 regs syscall.ptrace drop
                                    end
                                elif ours if
                                    inside if
                                        argv g.rdi@ ! argv 8 + g.r10@ ! argv 16 + g.r8@ !
                                        r g __enter if __SETREGS r.pid@ 0 regs syscall.ptrace drop 1 argv 24 + swap ! end
                                        r.why@ if ret end
                                    else
                                        argv 24 + @ and-if g.orig@ 12 != end and-if g.rax@ 0 >= end and-if g.rax@ g.orig@ 9 == if g.rdi@ else g.r8@ end != end if
                                            r "the system puts its memory somewhere else" __wrong ret
                                        end
                                        # (a call leaves these as they were)
                                        argv 24 + @ if argv @ g.rdi! argv 8 + @ g.r10! argv 16 + @ g.r8! __SETREGS r.pid@ 0 regs syscall.ptrace drop end
                                        argv 24 + 0 !
                                        r g __leave
                                    end
                                end
                            elif stop 5 != if
                                ours and-if stop is? [4 | 6 | 7 | 8 | 11 | 31] end if r stop __died ret end
                                # (others, as the timer of --profile, have nothing to tell here)
                            end
                        end
                    end
                again
            end
        end
    end
end

[* | r:__Run] -> [*]
word __end
    let r:__Run in
        r.pid@ if r.pid@ 9 syscall.kill drop r.pid@ 0 as ptr 0x40000000 0 syscall.wait4 drop end
        r.mem@ 0 > if r.mem@ syscall.close drop end
    end
end

# ---- Two runs compared -----------------------------------------------------------------------------

# The executable, and what becomes of it.
struct __Image
    field bytes ptr             # the file's
    field len int
    field base int              # the addresses of the new segments begin here
    field pie bool
    field a __Run*
    field b __Run*
    field segment int           # where the program header of the writable segment is in the file
    field moved List(int)       # of pairs: the address of a cell, and the address it has to hold
    field changed ptr           # a byte for each of the writable segment's cells: 1 when it is new
    field why ptr               # a strbuf: what went wrong, 0: nothing
end

[*, p:ptr | at:int] -> [* | n:int]
inline word __p16 + u16@ end
[*, p:ptr | at:int] -> [* | n:int]
inline word __p32 + u32@ end
[*, p:ptr | at:int] -> [* | n:int]
inline word __p64 + @ end

# The place in the file of what has this address there, -1: nothing.
[*, m:__Image | at:int] -> [* | place:int]
word __place
    let m:__Image at in
        m.bytes@ let f in
            f 56 __p16 for i in
                f f 32 __p64 + i 56 * + let h in
                    h 0 __p32 1 == and-if at h 16 __p64 >= end and-if at h 16 __p64 h 32 __p64 + < end if at h 16 __p64 - h 8 __p64 + ret end
                end
            end
        end
        -1
    end
end

# The name of what is at this address of the program: the last symbol before it.
[*, m:__Image | at:int] -> [*, name:str | past:int]
word __symbol
    let m:__Image at in
        m.bytes@ "" 0 let f name:str best in
            f 60 __p16 for i in
                f f 40 __p64 + i 64 * + let s in
                    s 4 __p32 2 == if
                        f f 40 __p64 + s 40 __p32 64 * + 24 __p64 f + let names in
                            s 32 __p64 24 / for k in
                                f s 24 __p64 + k 24 * + let y in
                                    y 8 __p64 let v in
                                        v at <= v best > and and-if y 6 __p16 0 != end and-if y 4 + u8@ 15 band 3 < end if
                                            v best! names y 0 __p32 + dup strlen name!
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            name at best -
        end
    end
end

# A cell that is no number both runs have and no address that is known.
[*, m:__Image, a:int, b:int, at:int | piece:__Piece|0] -> [*]
word __odd
    let m:__Image a b at piece:__Piece in
        m.why@ if ret end
        m.a@ let r:__Run in
            160 strbuf_new let sb in
                piece if
                    sb "in the memory it took, byte " strbuf_append at piece.at@ - strbuf_append_int " of " strbuf_append piece.len@ strbuf_append_int ", is " strbuf_append
                else
                    m at __symbol let name:str past in
                        sb "`" strbuf_append name strbuf_append "`" strbuf_append past if " (byte " strbuf_append past strbuf_append_int ")" strbuf_append end " is " strbuf_append
                    end
                end
                a r.args@ 0x800000 - >= a r.args@ 0x10000 + < and if "an address on the stack, which is gone when it is done" strbuf_append
                elif a 0x7f0000000000 >= a 0x800000000000 < and if "an address in a library of C's, which is elsewhere each time" strbuf_append
                else "not the same each time the program runs: it was made from an address, or from something the compiler cannot see" strbuf_append end
                m.why!
            end
        end
    end
end

# The bytes at a[0..len) made right, where the two runs differ: they are at the address `at` of
# the program's new file.
[*, m:__Image, pa:ptr, pb:ptr, len:int, at:int | piece:__Piece|0] -> [*]
word __settle
    let m:__Image pa pb len at piece:__Piece in
        m.a@ m.b@ let a:__Run b:__Run in
            a.base@ b.base@ - 0 let moved i in
                while i 8 + len <= do
                    pa i + @ pb i + @ let x y in
                        x y == if 8 i+! continue end
                        # (a byte that differs, and the addresses that hold it: most are in cells of their own)
                        i while dup pa + u8@ over pb + u8@ == do 1 + end let odd in
                            0 let found in
                                8 for k in
                                    k 0 == if i else odd 8 - k + end let s in
                                        s 0 < s 8 + len > or if continue end
                                        pa s + @ pb s + @ - let d in
                                            d moved == moved 0 != and if
                                                pa s + @ a.base@ - let to in pa s + to ! pb s + to ! m.moved@ at s + da_push to da_push m.moved! end
                                                1 found! break
                                            end
                                        end
                                    end
                                end
                                found not if m x y piece if piece.at@ i + else at i + end piece __odd ret end
                            end
                        end
                    end
                end
            end
        end
    end
end

# Whether the two runs took the same memory.
[*, a:__Run | b:__Run] -> [* | bool]
word __alike?
    let a:__Run b:__Run in
        a.pieces@ da_len b.pieces@ da_len != if 0 ret end
        a.pieces@ da_len for i in
            a.pieces@ i da_get b.pieces@ i da_get let p:__Piece q:__Piece in
                p.at@ a.base@ - q.at@ b.base@ - != p.len@ q.len@ != or if 0 ret end
            end
        end
        1
    end
end

# The writable segment as the new file has it: the file's bytes, and over them the cells that changed.
[* | m:__Image] -> [* | own data:ptr]
word __own-memory
    let m:__Image in
        m.a@ m.b@ let a:__Run b:__Run in
            a.size@ halloc a.size@ 8 / 1 + halloc let out changed in
                out a.size@ memzero changed a.size@ 8 / 1 + memzero changed m.changed!
                m.bytes@ m.segment@ + let h in out m.bytes@ h 8 __p64 + h 32 __p64 memcpy 2drop end
                # (what did not change stays as it is in the file: a loader may have to fill it in)
                a.size@ 8 / for i in
                    i 8 * let k in
                        a.at@ k + dup a.low@ >= swap a.high@ < and not
                        and-if a.before@ k + @ a.after@ k + @ != b.before@ k + @ b.after@ k + @ != or end if
                            changed i + 1 u8!
                        else
                            # (both are made the same, so that it is no address to look for)
                            a.after@ k + 0 ! b.after@ k + 0 !
                        end
                    end
                end
                m a.after@ b.after@ a.size@ a.at@ 0 as __Piece __settle
                a.size@ 8 / for i in changed i + u8@ if out i 8 * + a.after@ i 8 * + @ ! end end
                out
            end
        end
    end
end

# ---- The new file ------------------------------------------------------------------------------------

# How many of the bytes are left when the pages of zeros at the end are not.
[*, p:ptr | len:int] -> [* | n:int]
word __trimmed
    let p len in
        begin
            len 0 == if 0 ret end
            len 1 - -4096 band let from in
                from while dup len < and-if dup p + u8@ 0 == end do 1 + end
                len < if len ret end
                from len!
            end
        again
    end
end

# A program header.
[*, sb:ptr, kind:int, flags:int, place:int, at:int, size:int, whole:int | align:int] -> [* | sb:ptr]
word __header
    let sb kind flags place at size whole align in
        sb kind 4 strbuf_append_le flags 4 strbuf_append_le place 8 strbuf_append_le at 8 strbuf_append_le at 8 strbuf_append_le
        size 8 strbuf_append_le whole 8 strbuf_append_le align 8 strbuf_append_le
    end
end

# The value of the dynamic section's entry, 0: it has none.
[*, m:__Image, h:ptr | tag:int] -> [* | value:int]
word __dynamic
    let m:__Image h tag in
        m.bytes@ h 8 __p64 + h 32 __p64 16 / let d n in
            n for i in d i 16 * + 0 __p64 tag == if d i 16 * + 8 __p64 ret end end
        end
        0
    end
end

# The relocations with those of the saved cells, and the dynamic section that leads to them, at the
# file's end, which is at the address `at`; its header is h.
[*, m:__Image, out:ptr, heads:ptr, h:ptr | at:int] -> [*, out:ptr | heads:ptr]
word __relocations
    let m:__Image out heads h at in
        out strbuf_len let place in
            0 let count in
                m h 7 __dynamic m h 8 __dynamic let from size in
                    size if
                        m from __place m.bytes@ + let r in
                            size 24 / for i in
                                r i 24 * + let e in
                                    # (one for a cell that is another now)
                                    e 0 __p64 m.a@ __Run.at@ - let k in
                                        k 0 < k m.a@ __Run.size@ >= or or-if m.changed@ k 8 / + u8@ not end if out e 24 strbuf_append out! 1 count+! end
                                    end
                                end
                            end
                        end
                    end
                end
                0 let i in
                    while i m.moved@ da_len < do
                        out m.moved@ i da_get 8 strbuf_append_le 8 8 strbuf_append_le m.moved@ i 1 + da_get 8 strbuf_append_le out!
                        2 i+! 1 count+!
                    end
                end
                out strbuf_len let dynamic in
                    m.bytes@ h 8 __p64 + h 32 __p64 16 / let d n in
                        n for i in
                            d i 16 * + let e in
                                e 0 __p64 is? [0 | 7 | 8 | 9 | 0x6ffffff9] not if out e 16 strbuf_append out! end
                            end
                        end
                        out 7 8 strbuf_append_le at 8 strbuf_append_le 8 8 strbuf_append_le count 24 * 8 strbuf_append_le 9 8 strbuf_append_le 24 8 strbuf_append_le
                        0 8 strbuf_append_le 0 8 strbuf_append_le out!
                    end
                    out strbuf_len dynamic - let size in heads 2 6 dynamic at dynamic place - + size size 8 __header heads! end
                end
            end
        end
        out heads
    end
end

# The executable with the memory in it.
[*, m:__Image | data:ptr] -> [* | own out:ptr]
word __file
    let m:__Image data in
        m.len@ 65536 + strbuf_new m.bytes@ m.len@ strbuf_append 1024 strbuf_new m.a@ let out heads a:__Run in
            m.bytes@ let f in
                f m.segment@ + let h in
                    # (a byte's place in the file and its address are the same in their pages)
                    out out strbuf_len 4095 + -4096 band h 16 __p64 4095 band + 0 strbuf_pad_to out!
                    data a.size@ __trimmed let len in
                        out strbuf_len let place in
                            out data len strbuf_append out!
                            # (the headers there are: the writable segment's with its new place)
                            f 56 __p16 for i in
                                f f 32 __p64 + i 56 * + let p in
                                    p h == if heads 1 p 4 __p32 place p 16 __p64 len a.size@ p 48 __p64 __header
                                    elif p 0 __p32 is? [6 | 2] if heads
                                    elif p 0 __p32 is? [0x6474e552 | 0x6474e550] and-if p 16 __p64 a.at@ >= end if
                                        heads p 0 __p32 p 4 __p32 p 16 __p64 a.at@ - place + p 16 __p64 p 32 __p64 p 40 __p64 p 48 __p64 __header
                                    else heads p 56 strbuf_append end heads!
                                end
                            end
                            # (the sections in it: a debugger reads them there)
                            f 60 __p16 for i in
                                out strbuf_data f 40 __p64 + i 64 * + let s in
                                    s 4 __p32 8 != s 16 __p64 a.at@ >= and and-if s 16 __p64 a.at@ h 32 __p64 + < end if
                                        s 24 + s 16 __p64 a.at@ - place + !
                                    end
                                end
                            end
                        end
                    end
                end
                a.pieces@ foreach let p:__Piece in
                    out out strbuf_len 4095 + -4096 band 0 strbuf_pad_to out!
                    p.data@ p.len@ __trimmed let len in
                        heads 1 p.flags@ out strbuf_len p.at@ a.base@ - len p.len@ 4096 __header heads!
                        out p.data@ len strbuf_append out!
                    end
                end end
                # (the last segment: what a loader looks for.  The dynamic section stays where its header says
                # without relocations)
                out out strbuf_len 4095 + -4096 band 0 strbuf_pad_to out!
                out strbuf_len a.next@ a.base@ - 4095 + -4096 band 0 let place at first in
                    f 56 __p16 for i in
                        f f 32 __p64 + i 56 * + let p in
                            p 0 __p32 6 == if p first! end
                            p 0 __p32 2 == if
                                m.pie@ if m out heads p at __relocations heads! out!
                                else heads 2 p 4 __p32 m p 16 __p64 __place p 16 __p64 p 32 __p64 p 40 __p64 p 48 __p64 __header heads! end
                            end
                        end
                    end
                    out out strbuf_len 15 + -16 band 0 strbuf_pad_to out!
                    out strbuf_len heads strbuf_len 56 + first if 56 + end let table size in
                        out strbuf_data 32 + table ! out strbuf_data 56 + size 56 / u16!
                        first if out 6 4 table at table place - + size size 8 __header out! end
                        table size + place - let whole in
                            out heads strbuf_str strbuf_append 1 6 place at whole whole 4096 __header
                        end
                    end
                end
            end
        end
    end
end

[* | m:__Image] -> [* | r:__Run]
word __new-run
    __Run.size halloc dup __Run.size memzero as __Run let m:__Image r:__Run in
        m.base@ r.behind! -1 r.mem! m.bytes@ 24 __p64 r.entry!
        m.bytes@ m.segment@ + let h in h 16 __p64 r.at! h 40 __p64 r.size! end
        r
    end
end

# The file at the path replaced by one with these bytes; pages of zeros take no room on the disk.
[*, path:str | data:str] -> [* | failed:bool]
word __write
    let path:str data:str in
        path ".new\0" str_cat path "\0" str_cat let fresh:str old:str in
            fresh.ptr 0x80241 493 syscall.open let fd in
                fd 0 < if 1 ret end
                0 let at in
                    while at data.len < do
                        data.ptr at + 65536 data.len at - min let p n in
                            p n __trimmed if
                                fd p n at syscall.pwrite64 n != if fd syscall.close drop fresh.ptr syscall.unlink drop 1 ret end
                            end
                            n at+!
                        end
                    end
                end
                fd data.len syscall.ftruncate 0 != fd syscall.close 0 != or if fresh.ptr syscall.unlink drop 1 ret end
            end
            fresh.ptr old.ptr syscall.rename 0 !=
        end
    end
end

# What the program's prepared words made is saved in its file: "", or why it cannot be; and the number of
# the word it is about, 0 for all of them.
[* | path:str] -> [*, own why:str | word_:int]
word save-start
    __Image.size halloc dup __Image.size memzero as __Image let path:str m:__Image in
        path file_read if 2drop "the program cannot be read" str_copy 0 ret end m.len! m.bytes!
        m.bytes@ 0 let f last in
            f 16 __p16 3 == m.pie!
            f 56 __p16 for i in
                f f 32 __p64 + i 56 * + let h in
                    h 0 __p32 1 == if
                        h 16 __p64 h 40 __p64 + last max last!
                        h 4 __p32 2 band if h f - m.segment! end
                    end
                end
            end
            m.segment@ 0 == if "the program has no memory of its own" str_copy 0 ret end
            # (1100 MB further: in between is where the system may have put the program's break)
            last 0x44c00000 + 0x1fffff + -0x200000 band m.base!
        end
        64 da_new as List(int) m.moved!
        m __new-run m.a! m __new-run m.b!
        m.a@ m.b@ let a:__Run b:__Run in
            a path 0 __run a __end
            a.why@ if a.why@ strbuf_detach a.word_@ ret end
            a.files@ da_len if
                64 strbuf_new "a file is still open at the end: " strbuf_append a.files@ 1 da_get dup strlen strbuf_append strbuf_detach a.files@ 2 da_get as int ret
            end
            b path 1 __run b __end
            b.why@ if b.why@ strbuf_detach b.word_@ ret end
            # (addresses are found by being others the second time)
            a.args@ b.args@ == m.pie@ and-if a.base@ b.base@ == end or if "this system gives a program the same addresses each time (kernel.randomize_va_space)" str_copy 0 ret end
            a b __alike? not if "it does not take the same memory each time the program runs" str_copy 0 ret end
            m __own-memory let data in
                a.pieces@ da_len for i in
                    a.pieces@ i da_get b.pieces@ i da_get let p:__Piece q:__Piece in
                        m p.data@ q.data@ p.len@ p.at@ a.base@ - p __settle
                    end
                end
                m.why@ if m.why@ strbuf_detach 0 ret end
                m data __file let out in
                    path out strbuf_str __write if "the program cannot be written" str_copy 0 ret end
                end
            end
        end
        "" str_copy 0
    end
end

[*] -> [* | code:int]
word main
    argc 2 != if "usage: save_start PROGRAM" eputs 2 ret end
    1 argv@ dup strlen let path:str in
        path save-start let why:str word_ in
            why.len 0 == if 0 ret end
            64 strbuf_new word_ strbuf_append_int "\t" strbuf_append why strbuf_append let sb in 3 sb strbuf_str syscall.write drop end 1
        end
    end
end
