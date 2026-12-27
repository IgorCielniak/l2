# l2db_core - a program that crashed, looked at afterwards (a part of
# tools/l2db.sl): core files read (`core FILE [PROGRAM]`, l2 db --core) and
# written (`gcore [FILE]`).
#
# A core file is an ELF file with the memory of a process and notes about it:
# the registers of each thread, the signal, where files were mapped.  The rest
# of l2db reads a program with ptrace's requests only: `pt` answers them from
# the file here (core-pt), so all that only looks works as on a live program.
# The kernel leaves out what it can find in the files again, the code first of
# all: that is read from the program.
#
# There is no process: g_pid is the number it had, and nothing may be done to
# the process that has it now (g_core is asked before a kill, a wait, /proc).

const NOTE_PRSTATUS 1           # a thread: its signal at 12, its number at 32, its registers at 112
const NOTE_FPREGS 2
const NOTE_PRPSINFO 3           # the process: its number at 24, its name at 40, its command at 56
const NOTE_AUXV 6
const NOTE_FILE 0x46494c45      # the files mapped: count, page size, {start, end, page}, names
const NOTE_SIGINFO 0x53494749
const PRSTATUS_SIZE 336
const PRPSINFO_SIZE 136
const PT_GETFPREGS 14

const AT_PHNUM 5
const AT_ENTRY 9

global g_core                   # the file's bytes (0: no core file is looked at), and how many
global g_core_n
global g_core_segs              # its memory: 4 cells each, the address, how much, how much of it is in the
                                # file, and where there (a dyn_arr)
global g_core_last              # the one used last
global g_core_threads           # each thread's NOTE_PRSTATUS (a dyn_arr of addresses in the file)
global g_core_info              # its NOTE_SIGINFO, NOTE_PRPSINFO, NOTE_AUXV (and its length) and NOTE_FILE, or 0
global g_core_ps
global g_core_auxv
global g_core_auxn
global g_core_files
global g_core_prog              # the program's file (its bytes; 0: not known yet), how far from where it
global g_core_bias              # says it was
global g_core_path              # the core file's name
global g_core_pathn

# ---------------------------------------------------------------------------
#  The memory and the registers
# ---------------------------------------------------------------------------

#core-seg [* | address] -> [* | i]
# The core's segment with the address, or -1.
word core-seg
    let a in
        g_core_last @ let i in a g_core_segs @ i da_get - dup 0 >= swap g_core_segs @ i 1 + da_get < and if i ret end end
        g_core_segs @ da_len 4 / for i in
            a g_core_segs @ i 4 * da_get - let o in
                o 0 >= o g_core_segs @ i 4 * 1 + da_get < and if i 4 * g_core_last! i 4 * ret end
            end
        end
        -1
    end
end

#elf-u64 [*, elf:Elf | off] -> [* | x]
word elf-u64 swap Elf.data@ + @ end
#elf-u32 [*, elf:Elf | off] -> [* | x]
word elf-u32 swap Elf.data@ + u32@ end
#elf-u16 [*, elf:Elf | off] -> [* | x]
word elf-u16 swap Elf.data@ + u16@ end

#core-code [* | address] -> [*, at | bytes]
# Where the program's file has the address, when it is in what the program cannot
# write, and how many bytes there are from there (0: it is not in it).
word core-code
    g_core_prog @ 0 == if drop 0 0 ret end
    g_core_bias @ - let a in
        g_core_prog @ let e:Elf in
            e 32 elf-u64 e 56 elf-u16 let off n in
                n for i in
                    off i 56 * + let h in
                        e h elf-u32 1 == e h 4 + elf-u32 2 band 0 == and if
                            a e h 16 + elf-u64 - let o in
                                o 0 >= o e h 32 + elf-u64 < and if
                                    e h 8 + elf-u64 o + dup e.len@ < if
                                        e.data@ + e h 32 + elf-u64 o -
                                    else drop 0 0 end ret
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    0 0
end

#core-bytes [* | address] -> [*, at | bytes]
# Where the byte at the address is here, and how many follow it there (0: it
# is not known).
word core-bytes
    let a in
        a core-seg let i in
            i 0 >= if
                a g_core_segs @ i da_get - let o in
                    g_core_segs @ i 2 + da_get o - let n in
                        g_core_segs @ i 3 + da_get o + let at in
                            g_core_n @ at - n min n!
                            n 0 > if g_core @ at + n ret end
                        end
                    end
                end
            end
        end
        a core-code
    end
end

#core-cell [* | address] -> [*, cell | ok]
word core-cell
    let a in
        a core-bytes let at n in
            n 8 >= if at @ 1 ret end
        end
        # (at the end of a part: a byte after the other)
        0 8 for i in
            a i + core-bytes 0 == if 2drop 0 0 ret end
            u8@ i 8 * shl bor
        end
        1
    end
end

#core-context [*, regs | context] -> [*]
# The registers a signal's handler was given (a ucontext, at its address in the
# program) put into the room for a thread's.
word core-context
    let to at in
        { 72 64 56 48 24 16 8 0 112 104 32 40 96 80 88 152 128 144 } let order in
            18 for i in
                at 40 + i 8 * + core-cell if to order i 1 + 8 * + @ + swap ! else drop end
            end
        end
    end
end

#core-note-of [* | tid] -> [* | note]
# The thread's NOTE_PRSTATUS, or 0.
word core-note-of
    let id in
        g_core_threads @ da_len for i in
            g_core_threads @ i da_get dup 32 + i32@ id == if ret end drop
        end
        0
    end
end

#core-in-report? [* | note] -> [* | flag]
# The thread is in the report that --debug's handler makes of a crash, which
# gives the signal again: rbx has the place of the crash (a ucontext), the
# siginfo is after it.
word core-in-report? 112 + R_RIP + @ word-at "__l2_crash" streq end

#core-pt [*, request:int, pid:Pid, addr:int | data:ptr] -> [* | result:int]
# ptrace's requests that only look; the others fail.
word core-pt
    let what id a to in
        what PT_PEEKDATA == if
            a core-cell if to swap ! 0 else drop -5 end ret
        end
        what PT_GETREGS == if
            id core-note-of let s in
                s if
                    to s 112 + 216 memcpy 2drop
                    s core-in-report? if to s 112 + R_RBX + @ core-context end
                    0 ret
                end
            end
        end
        -1
    end
end

# ---------------------------------------------------------------------------
#  Why it ended
# ---------------------------------------------------------------------------

#core-copy [*, address, n | to] -> [* | ok]
# n bytes (whole cells) of the program copied.
word core-copy
    let a n to in
        n 8 / for i in a i 8 * + core-cell not if drop 0 ret end to i 8 * + swap ! end
        1
    end
end

#core-first-info [*, from:int, to:int, room | rip] -> [* | found]
# An L2 program's own report of a fault ends by giving itself the signal again,
# so the kernel's last word is not the first: that one is still where the
# handler ran, a siginfo after the ucontext that has the place of the crash.
word core-first-info
    let a stop room rip in
        a 304 + a!
        while a stop < do
            a core-cell if
                0xffffffff band dup 4 == over 7 == or over 8 == or swap 11 == or if
                    a 304 - 168 + core-cell if rip == else drop 0 end if
                        a 128 room core-copy if room 8 + i32@ -6 != if 1 ret end end
                    end
                end
            else drop end
            a 8 + a!
        end
        0
    end
end

#core-siginfo [* | room] -> [* | known]
# What the kernel said of the signal that ended it (a siginfo, 128 bytes).
word core-siginfo
    let room in
        g_core_threads @ 0 da_get let s in
            s core-in-report? if s 112 + R_RBX + @ 304 + 128 room core-copy if 1 ret end end
            g_core_info @ 0 == if 0 ret end
            room g_core_info @ 128 memcpy 2drop
            # (sent by itself)
            room 8 + i32@ -6 == room 16 + i32@ g_pid @ == and if
                128 alloc let first in
                    s 112 + R_RIP + @ s 112 + R_GS + @ let rip gs in
                        g_elf @ "__l2_fault_stack" elf_sym_find if dup 16384 + first rip core-first-info else drop 0 end
                        dup 0 == gs 0 != and if drop gs 20480 - gs first rip core-first-info end
                    end
                    if room first 128 memcpy 2drop end
                    first 128 free
                end
            end
            1
        end
    end
end

#signal-why [*, sig | info] -> [*]
# What a siginfo says of the signal (": address 0x10, where nothing is mapped"), put.
word signal-why
    let sig info in
        info 8 + i32@ info 16 + @ let code at in
            code 0 <= if
                code 0 == code -6 == or if
                    info 16 + i32@ let who in
                        who g_pid @ == if ", which it gave itself" put else ", sent by process " put who say-int end
                    end
                end
            elif sig 11 == code 128 == and if ": an address that cannot be one (or the kernel's)" put
            elif sig 11 == if
                ": address " put at say-hex
                code match
                    [1] => ", where nothing is mapped" put
                    [2] => ", where this is not allowed (written where one can only read, or run as code)" put
                    [_] =>
                end
            elif sig 7 == if ": address " put at say-hex code 2 == if ", past the end of a mapped file" put end
            elif sig 8 == if ": " put code 1 == code 2 == or if "a division by 0, or whose result does not fit" else "in arithmetic" end put
            elif sig 4 == if ": no instruction at " put at say-hex end
        end
    end
end

#core-why [* | sig] -> [*]
# "Ended by SIGSEGV: ..." said.
word core-why
    let sig in
        sig 0 == if "No signal ended it: the file was made while it ran (gcore)" say ret end
        "Ended by " put sig signal_name put
        128 alloc let info in
            info core-siginfo if sig info signal-why end
            info 128 free
        end
        "" say
    end
end

# ---------------------------------------------------------------------------
#  Opening one
# ---------------------------------------------------------------------------

#core-u64 [* | off] -> [* | x]
word core-u64 g_core @ + @ end
#core-u32 [* | off] -> [* | x]
word core-u32 g_core @ + u32@ end

#core-notes [*, off | size] -> [*]
# The notes there taken.
word core-notes
    let at size in
        g_core @ at + g_core_n @ at - size min let p left in
            while left 12 > do
                p u32@ p 4 + u32@ p 8 + u32@ let nn dn kind in
                    12 nn 3 + -4 band + let head in
                        head dn + left > if break end
                        p head + let d in
                            kind match
                                [NOTE_PRSTATUS] => dn PRSTATUS_SIZE >= if g_core_threads @ d da_push g_core_threads! end
                                [NOTE_PRPSINFO] => dn PRPSINFO_SIZE >= if d g_core_ps! end
                                [NOTE_AUXV] => d g_core_auxv! dn g_core_auxn!
                                [NOTE_FILE] => d g_core_files!
                                [NOTE_SIGINFO] => g_core_info @ 0 == if d g_core_info! end
                                [_] =>
                            end
                        end
                        head dn 3 + -4 band + dup p + p! left swap - left!
                    end
                end
            end
        end
    end
end

#core-aux [* | what] -> [* | x]
# A value the kernel gave the program (0: it did not).
word core-aux
    let what in
        g_core_auxn @ 16 / for i in g_core_auxv @ i 16 * + dup @ what == if 8 + @ ret end drop end
        0
    end
end

#core-file-at [* | address:int] -> [*, path | len]
# The file mapped at the address ("": none, or not known).
word core-file-at
    let a in
        g_core_files @ 0 == if "" ret end
        g_core_files @ dup @ let f n in
            f 16 + n 24 * + let name in
                n for i in
                    name dup strlen let na nn in
                        a f 16 + i 24 * + @ >= a f 24 + i 24 * + @ < and if na nn ret end
                        na nn + 1 + name!
                    end
                end
            end
        end
        ""
    end
end

#core-forget [*] -> [*]
# The core file is looked at no more.
word core-forget
    g_core @ if g_core @ g_core_n @ syscall.munmap drop end
    0 g_core! 0 g_core_n! 0 g_core_info! 0 g_core_ps! 0 g_core_auxv! 0 g_core_auxn! 0 g_core_files! 0 g_core_prog! 0 g_core_bias!
end

#core-read [*, path | len] -> [* | ok]
# The file mapped and taken apart; why not is said.
word core-read
    let a n in
        a n O_RDONLY 0 open_file let fd in
            fd 0 < if "cannot read " put a n put ": " put fd strerror say 0 ret end
            a n file_size let size in
                size 64 < if fd close ignore a n put size 0 <= if " is empty: the core file was not written (ulimit -c, or a full disk)" else " is not a core file" end say 0 ret end
                0 size 1 2 fd 0 syscall.mmap fd close ignore
                dup 0 < over -4096 > and if "cannot map " put a n put ": " put strerror say 0 ret end
                g_core! size g_core_n!
            end
        end
        0 core-u32 let magic in
            magic 0x464c457f != 16 core-u32 0xffff band 4 != or 18 core-u32 0xffff band 62 != or if
                a n put
                magic 0xfd2fb528 == if " is compressed: `zstd -d`, or `coredumpctl dump PID -o core`, gives the core file"
                elif magic 0xffff band 0x8b1f == magic 0x184d2204 == or magic 0x587a37fd == or if " is compressed: unpack it first"
                elif magic 0x464c457f == if " is not a core file of an x86-64 program"
                else " is not a core file" end say
                core-forget 0 ret
            end
        end
        32 core-u64 56 core-u32 0xffff band let off count in
            # (more than 65534 parts: how many is in the first section header)
            count 0xffff == if 40 core-u64 dup if 44 + core-u32 count! else drop end end
            0 count for i in
                off i 56 * + let h in
                    h 56 + g_core_n @ > if break end
                    h core-u32 4 == if h 8 + core-u64 h 32 + core-u64 core-notes end
                    h core-u32 1 == if
                        g_core_segs @ h 16 + core-u64 da_push h 40 + core-u64 da_push h 32 + core-u64 da_push h 8 + core-u64 da_push g_core_segs!
                        h 8 + core-u64 h 32 + core-u64 + max
                    end
                end
            end
            let all in
                all g_core_n @ > if
                    a n put " was cut short (" put g_core_n @ 1024 / say-int " KB of " put all 1024 / say-int
                    " are there; ulimit -c unlimited lets it be whole): some of the memory cannot be read" say
                end
            end
        end
        g_core_threads @ da_len 0 == if a n put " has no notes of a process: it is no core file, or was cut short" say core-forget 0 ret end
        1
    end
end

#core-build-id [* | elf] -> [* | same]
# The program's build id is the core's: 1; it is another: 0; one has none: -1.
word core-build-id
    elf_build_id let a n at found in
        found not if -1 ret end
        at g_core_bias @ + let from in
            from core-seg let i in
                i 0 < if -1 ret end
                from g_core_segs @ i da_get - let o in
                    g_core_segs @ i 3 + da_get o + let there in
                        # (not all of a part is in the file)
                        o n + g_core_segs @ i 2 + da_get > there n + g_core_n @ > or if -1 ret end
                        a g_core @ there + n memeq
                    end
                end
            end
        end
    end
end

#core-misfit [* | elf] -> [*, addr | len]
# Why the program is not the core's (""): it is).  The kernel wrote where the
# program started and the first page of its code, which begins with the sizes
# of all its parts; a build id is there too, when it has one.
word core-misfit
    let e:Elf in
        e 24 elf-u64 AT_ENTRY core-aux let own was in
            was 0 == if "" ret end
            e 16 elf-u16 3 == if was own - g_core_bias! else 0 g_core_bias! end
            own g_core_bias @ + was != g_core_bias @ 4095 band 0 != or if "it starts at another address" ret end
        end
        e 56 elf-u16 AT_PHNUM core-aux != if "it has other parts" ret end
        e core-build-id dup 0 == if drop "it was made of something else (its build id is another)" ret end
        1 == if e g_core_prog! "" ret end
        e g_core_prog!
        g_core_segs @ da_len 4 / for i in
            g_core_segs @ i 4 * da_get g_core_segs @ i 4 * 2 + da_get g_core_segs @ i 4 * 3 + da_get let a n at in
                n 0 == at n + g_core_n @ > or if continue end
                a core-code let own m in
                    m if own g_core @ at + n m min memeq not if 0 g_core_prog! "its code is another" ret end end
                end
            end
        end
        ""
    end
end

#core-program [*, path, len, core | core_len] -> [*, path, len | ok]
# The program of the core (path "": the one the core names) looked at; why it
# cannot be it is said.
word core-program
    let a n ca cn in
        n 0 == let named in
            named if AT_ENTRY core-aux core-file-at n! a! end
            n 0 == if "the core file does not name its program: core FILE PROGRAM" say "" 0 ret end
            a n elf_open let e in
                e 0 == if
                    named if "the program of the core file, " put a n put ", is not there any more: give the program, core FILE PROGRAM" say
                    else "not an x86-64 program: " put a n say end
                    "" 0 ret
                end
                e core-misfit let ma mn in
                    mn if
                        a n put " is not the program that made this core file: " put ma mn put
                        named if ".  It was built again since" put end
                        ".  Give the one that ran, or build it from the source it had: core FILE PROGRAM" say
                        "" 0 ret
                    end
                end
                e "dstack_top" elf_sym_find nip not if a n put " is not an L2 program l2db knows: it has no symbols of one (or was built with --strip)" say "" 0 ret end
            end
            a n 1
        end
    end
end

#core-argv [*, prog | prog_len] -> [*]
# run's program and arguments: those the program had.
word core-argv
    cmd_new let c in
        g_elf @ "sys_argc" elf_sym_find if core-cell if else drop 0 end else drop 0 end
        g_elf @ "sys_argv" elf_sym_find if core-cell if else drop 0 end else drop 0 end
        let n argv in
            n 1 - 0 max 4096 min for i in
                argv i 1 + 8 * + core-cell not if drop break end
                core-text c -rot cmd_arg drop
            end
        end
        c g_prog!
    end
end

#core-text [* | address:int] -> [*, addr | len]
# The program's text there, up to its NUL (a new string).
word core-text
    64 strbuf_new let a sb in
        begin
            a core-bytes if u8@ else drop 0 end
            dup 0 == if drop break end
            sb swap strbuf_append_char sb! a 1 + a!
        again
        sb strbuf_detach
    end
end

#core-stack-start [*] -> [* | address]
# Where the main thread's native stack started: the arguments' count, or the
# end of its memory.
word core-stack-start
    g_elf @ "sys_argv" elf_sym_find if core-cell if else drop 0 end else drop 0 end
    dup if dup core-seg 0 >= if 8 - ret end end drop
    R_RSP g_core_threads @ 0 da_get 112 + + @ dup core-seg let sp i in
        i 0 < if sp else g_core_segs @ i da_get g_core_segs @ i 1 + da_get + end
    end
end

#core-tid [* | i] -> [* | tid]
word core-tid g_core_threads @ swap da_get 32 + i32@ end

#core-open [*, path, path_len, prog | prog_len] -> [* | ok]
# The core file looked at, with the program ("": the one it names).
word core-open
    let a n pa pn in
        g_pid @ if "a program is debugged already (detach or kill ends that)" say 0 ret end
        64 da_new g_core_segs! 8 da_new g_core_threads! 0 g_core_last!
        a n core-read not if 0 ret end
        pa pn a n core-program not if 2drop core-forget 0 ret end pn! pa!
        # (the names are the core file's: kept)
        pa pn str_copy pn! pa!
        g_core_bias @ let by in
            unload pa pn load not if core-forget 0 ret end
            g_elf @ g_core_prog!
            by if by program-moved end
        end
        a n str_copy g_core_pathn! g_core_path!
        g_core_ps @ if g_core_ps @ 24 + i32@ else 0 core-tid end g_pid!
        frames-old 0 g_hide! 0 g_resumed!
        core-stack-start g_main_rsp!
        # (thread 1 is the main one, the others as they were made)
        g_pid @ core-note-of if g_pid @ thr-new drop end
        g_core_threads @ da_len for
            0 g_core_threads @ da_len for i in
                i core-tid let id in id thr-find not if dup 0 == if drop id else id min end end end
            end
            dup if thr-new drop else drop end
        end
        # (the first is the one that got the signal)
        0 core-tid dup g_said! thr-find look-at
        g_tid @ thr-find rip Thr.at!
        pa pn core-argv
        "Core file of process " put g_pid @ say-int
        g_core_ps @ if ": " put g_core_ps @ 56 + 80 0 index_of_byte dup 0 < if drop 80 end g_core_ps @ 56 + swap trim put end
        thr-count 1 > if " (" put thr-count say-int " threads)" put end "" say
        a n file_mtime_ns let made in
            pa pn file_mtime_ns made > g_elf @ core-build-id 1 != and if pa pn put " was built again since: if it changed, what follows is wrong" say
            else made said-sources end
        end
        g_core_threads @ 0 da_get 12 + u16@ dup g_sig! core-why
        1 g_ran! "core" reason
        rip show-place
        1
    end
end

#cmd-core [*, addr | len] -> [*]
# core FILE [PROGRAM].
word cmd-core
    split_ws let f in
        f strlist_len 1 < f strlist_len 2 > or if core-help say ret end
        f 0 strlist_get f strlist_len 2 == if f 1 strlist_get else "" end core-open drop
    end
end

#core-help [*] -> [*, addr | len]
# How to get a core file on this machine.
word core-help
    512 strbuf_new "core FILE [PROGRAM]: a program that crashed, from its core file.\n" strbuf_append
    "/proc/sys/kernel/core_pattern" file_read not if 2drop "core" end trim let pa pn in
        pa pn "|" starts_with? if
            pa pn "systemd-coredump" contains? if
                "Here systemd keeps them: `coredumpctl list`, then `coredumpctl dump PID -o core`.\n" strbuf_append
            else
                "Here the kernel gives them to " strbuf_append pa 1 + pn 1 - strbuf_append ".\n" strbuf_append
            end
        else
            "Here the kernel writes them as \"" strbuf_append pa pn strbuf_append "\"" strbuf_append
            pa pn "/" contains? not if " in the program's directory" strbuf_append end
            ", after `ulimit -c unlimited` in the shell that starts the program.\n" strbuf_append
        end
    end
    "gcore FILE writes one of the program l2db has." strbuf_append
    strbuf_str
end

#core-refuses? [*, command | len] -> [* | flag]
# A command that needs a process, with a core file: said.
word core-refuses?
    let a n in
        g_core @ 0 == if 0 ret end
        "continue c step s next n finish f stepi si until u record rec rstep rs rnext rn rstepi rsi rfinish rf rcontinue rc last-write lw goto g history hist gcore"
        a n word-index 0 < if 0 ret end
        a n put ": a core file is what was left of a program, nothing runs any more.  `run` starts the program anew, with the arguments it had" put
        a n "gcore" streq if "" say
        else "; to go back from the crash: `kill` (closes the core file), `record`, `run`" say end
        1
    end
end

# ---------------------------------------------------------------------------
#  Writing one
# ---------------------------------------------------------------------------

global g_gc_notes               # the notes (a strbuf)
global g_gc_maps                # the memory: 5 cells each, the start, the end, what may be done there (1 run,
                                # 2 write, 4 read; 8: all of it is read, what the program did not touch
                                # too), how much is written, where in the file
global g_gc_buf                 # room for what is copied

const GC_BUF 0x100000

#gc-note [*, kind, data | len] -> [*]
word gc-note
    let kind a n in
        g_gc_notes @ 20 strbuf_append_zeros let sb in
            sb strbuf_str + 20 - let p in p 5 u32! p 4 + n u32! p 8 + kind u32! p 12 + 0x45524f43 u32! end
            sb a n strbuf_append 0 n - 3 band strbuf_append_zeros g_gc_notes!
        end
    end
end

#gc-thread [* | thr] -> [*]
# A thread's notes.
word gc-thread
    let t:Thr in
        PRSTATUS_SIZE 512 + alloc let b in
            b PRSTATUS_SIZE 512 + memzero
            PT_GETREGS t.tid@ 0 b 112 + pt 0 < if b PRSTATUS_SIZE 512 + free ret end
            t.tid@ g_tid @ == if g_sig @ else 0 end let sig in b sig u32! b 12 + sig u16! end
            b 32 + t.tid@ u32! b 328 + 1 u32!
            NOTE_PRSTATUS b PRSTATUS_SIZE gc-note
            PT_GETFPREGS t.tid@ 0 b PRSTATUS_SIZE + pt 0 == if NOTE_FPREGS b PRSTATUS_SIZE + 512 gc-note end
            b PRSTATUS_SIZE 512 + free
        end
    end
end

#gc-process [*] -> [*]
# The process's notes: its command, the kernel's word of the signal, what it
# gave the program at the start.
word gc-process
    PRPSINFO_SIZE alloc let b in
        b PRPSINFO_SIZE memzero
        b 24 + g_pid @ u32!
        g_pid @ "cmdline" proc-path file_read not if 2drop "" end let a n in
            n 0 max 79 min for i in a i + u8@ dup 0 == if drop 32 end b 56 + i + swap u8! end
        end
        g_pid @ "comm" proc-path file_read not if 2drop "" end trim let a n in b 40 + a n 15 min memcpy 2drop end
        NOTE_PRPSINFO b PRPSINFO_SIZE gc-note
        b PRPSINFO_SIZE free
    end
    g_sig @ if
        128 alloc let b in
            b 128 memzero
            PT_GETSIGINFO g_tid @ 0 b pt 0 == if NOTE_SIGINFO b 128 gc-note end
            b 128 free
        end
    end
    g_pid @ "auxv" proc-path file_read if NOTE_AUXV -rot gc-note else 2drop end
end

#gc-map [*, line | len] -> [*, path, len | ok]
# A line of /proc/PID/maps taken into g_gc_maps, and the file mapped there
# ("": none; ok 0: the line is none for a core file).
word gc-map
    let a n in
        a n 45 index_of_byte a n 32 index_of_byte let dash sp in
            dash 0 < sp 0 < or if "" 0 ret end
            a dash parse_hex drop a dash + 1 + sp dash - 1 - parse_hex drop a sp + 1 + let from to perm in
                a n "/" index_of a n "[" index_of let slash br in
                    br 0 >= slash 0 < and if a br + n br - "[vv" starts_with? a br + n br - "[vsys" starts_with? or if "" 0 ret end end
                    slash 0 < if "" else a slash + n slash - end let pa pn in
                        pa pn "/dev/" starts_with? pa pn "/dev/shm/" starts_with? not and pa pn "/dev/zero" starts_with? not and if "" 0 ret end
                        perm u8@ 'r' == if 4 else 0 end perm 1 + u8@ 'w' == if 2 bor end perm 2 + u8@ 'x' == if 1 bor end
                        let may in
                            pn br 0 >= if a br + n br - "[vdso]" starts_with? or end if may 8 bor may! end
                            to from -
                            may 4 band not if drop 0
                            elif pn may 2 band 0 == and if
                                # (what the files have: of all but the program's the first page is enough)
                                pa pn g_pid @ exe-of streq not if drop 4096 end
                            end
                            let bytes in
                                g_gc_maps @ from da_push to da_push may da_push bytes da_push 0 da_push g_gc_maps!
                            end
                        end
                        pa pn 1
                    end
                end
            end
        end
    end
end

#gc-memory [*] -> [*]
# What memory the program has, and the note of the files in it.
word gc-memory
    64 strbuf_new 256 strbuf_new 0 let ranges names count in
        g_pid @ "maps" proc-path file_read not if 2drop "" end 2dup lines let ma mn ls in
            ls strlist_len for i in
                ls i strlist_get 2dup let la ln in
                    gc-map if
                        let pa pn in
                            pn if
                                g_gc_maps @ dup da_len 5 - let m k in
                                    ranges m k da_get strbuf_append_u64 m k 1 + da_get strbuf_append_u64
                                    la ln split_ws dup 2 strlist_get parse_hex drop 12 shr swap strlist_free strbuf_append_u64 ranges!
                                end
                                names pa pn strbuf_append 0 strbuf_append_char names!
                                count 1 + count!
                            end
                        end
                    else 2drop end
                end
            end
            ls strlist_free
            mn if ma mn str_free end
        end
        16 strbuf_new count strbuf_append_u64 4096 strbuf_append_u64 ranges strbuf_str strbuf_append names strbuf_str strbuf_append
        let sb in NOTE_FILE sb strbuf_str gc-note sb strbuf_free end
        ranges strbuf_free names strbuf_free
    end
end

#strbuf_append_u64 [*, sb | x] -> [* | sb]
word strbuf_append_u64 g_cell @ swap ! g_cell @ 8 strbuf_append end

#gc-headers [* | fd] -> [* | ok]
# The file's header, its parts' and the notes written; where each part is to
# be is put in g_gc_maps.
word gc-headers
    g_gc_maps @ da_len 5 / let fd count in
        256 strbuf_new 127 strbuf_append_char "ELF" strbuf_append 2 strbuf_append_char 1 strbuf_append_char 1 strbuf_append_char 9 strbuf_append_zeros
        0x3e0004 1 32 shl bor strbuf_append_u64 0 strbuf_append_u64 64 strbuf_append_u64 0 strbuf_append_u64
        # (no flags; the sizes of a header and of a part's; how many parts)
        64 32 shl 56 48 shl bor strbuf_append_u64
        count 1 + 0xffff band strbuf_append_u64
        4 strbuf_append_u64 count 1 + 56 * 64 + strbuf_append_u64 0 strbuf_append_u64 0 strbuf_append_u64
        g_gc_notes @ strbuf_len strbuf_append_u64 0 strbuf_append_u64 4 strbuf_append_u64
        count 1 + 56 * 64 + g_gc_notes @ strbuf_len + 4095 + -4096 band
        let sb at in
            count for i in
                i 5 * let k in
                    g_gc_maps @ k 2 + da_get let may in sb 1 may 7 band 32 shl bor strbuf_append_u64 sb! end
                    g_gc_maps @ k 4 + at da_set_at
                    sb at strbuf_append_u64 g_gc_maps @ k da_get strbuf_append_u64 0 strbuf_append_u64
                    g_gc_maps @ k 3 + da_get strbuf_append_u64
                    g_gc_maps @ k 1 + da_get g_gc_maps @ k da_get - strbuf_append_u64 4096 strbuf_append_u64 sb!
                    at g_gc_maps @ k 3 + da_get + at!
                end
            end
            sb g_gc_notes @ strbuf_str strbuf_append sb!
            fd at syscall.ftruncate 0 == if fd sb strbuf_str write_all sb strbuf_len == else 0 end
            sb strbuf_free
        end
    end
end

#gc-touched? [*, marks | offset] -> [* | flag]
# The program has the page (/proc/PID/pagemap: it is there, or swapped out).
word gc-touched? 12 shr 8 * + @ 62 shr 0 != end

#gc-part [*, fd:Fd, mem:Fd, pagemap:Fd | k:int] -> [* | bytes]
# A part of the memory written; the pages the program never touched are left
# out (the file has a hole there, which reads as zeros).
word gc-part
    let fd mem map k in
        g_gc_maps @ k da_get g_gc_maps @ k 3 + da_get g_gc_maps @ k 4 + da_get 0
        g_gc_buf @ GC_BUF +
        let a left at sum marks in
            while left 0 > do
                left GC_BUF min let n in
                    # (256 pages at a time, 8 bytes a page; without marks all is read)
                    map 0 >= g_gc_maps @ k 2 + da_get 8 band 0 == and if map marks n 4095 + 12 shr 8 * a 12 shr 8 * syscall.pread64 n 4095 + 12 shr 8 * == else 0 end
                    let known in
                        0 let from in
                            while from n < do
                                known if marks from gc-touched? else 1 end let want in
                                    from 4096 + let to in
                                        while to n < if known if marks to gc-touched? else 1 end want == else 0 end do to 4096 + to! end
                                        to n min to!
                                        want if
                                            mem g_gc_buf @ to from - a from + syscall.pread64 let got in
                                                got 0 > if
                                                    fd g_gc_buf @ got at from + syscall.pwrite64 got != if -1 ret end
                                                    sum got + sum!
                                                end
                                            end
                                        end
                                        to from!
                                    end
                                end
                            end
                        end
                    end
                    a n + a! at n + at! left n - left!
                end
            end
            sum
        end
    end
end

#gc-bytes-back [* | fd] -> [*]
# What the breakpoints' int3s are instead of, in the file too.
word gc-bytes-back
    let fd in
        bp-count for i in
            g_bps @ i 4 * 2 + da_get let b in
                b 0 < if continue end
                g_gc_maps @ da_len 5 / for j in
                    i bp-addr g_gc_maps @ j 5 * da_get - let o in
                        o 0 >= o g_gc_maps @ j 5 * 3 + da_get < and if
                            g_cell @ b u8! fd g_cell @ 1 g_gc_maps @ j 5 * 4 + da_get o + syscall.pwrite64 drop
                        end
                    end
                end
            end
        end
    end
end

#size-put [* | bytes] -> [*]
# "389 KB", "12 MB".
word size-put
    dup 10485760 < if 1023 + 1024 / say-int " KB" else 1048575 + 1048576 / say-int " MB" end put
end

#gc-write [*, addr, n, fd | mem:Fd] -> [*]
# The core file: what was gathered, and the memory from mem (/proc/PID/mem).
word gc-write
    let a n fd mem in
        g_pid @ "pagemap" proc-path O_RDONLY 0 open_file GC_BUF 4096 + alloc g_gc_buf!
        let map in
            fd gc-headers let ok in
                0 g_gc_maps @ da_len 5 / for k in
                    ok if fd mem map k 5 * gc-part dup 0 < if drop 0 ok! else + end end
                end
                ok if
                    fd gc-bytes-back
                    "Core file of " put g_pid @ say-int " written: " put a n put " (" put size-put ")" say
                else drop "cannot write " put a n put ": the disk is full, or a limit (ulimit -f)" say end
            end
            map 0 >= if map close ignore end
        end
        g_gc_buf @ GC_BUF 4096 + free
    end
end

#cmd-gcore [*, addr | len] -> [*]
# gcore [FILE]: a core file of the program as it is now (core.PID).
word cmd-gcore
    trim dup 0 == if 2drop "core." g_pid @ int>str str_cat end
    let a n in
        # (the program first: a core file without its memory is none, and a file that is there stays)
        g_pid @ "mem" proc-path O_RDONLY 0 open_file let mem in
            mem 0 < if "cannot write " put a n put ": the program's memory cannot be read: " put mem strerror say ret end
            1024 strbuf_new g_gc_notes! 64 da_new g_gc_maps!
            # (first the thread looked at: the one it is about)
            g_tid @ thr-find gc-thread
            gc-process gc-memory
            thr-count for i in i thr-at let t:Thr in t.tid@ g_tid @ != t.run@ 2 != and if t gc-thread end end end
            g_gc_maps @ da_len 0 == if
                "cannot write " put a n put ": where the program has memory (/proc/PID/maps) cannot be read" say
            else
                a n O_RDWR O_CREAT bor O_TRUNC bor 384 open_file let fd in
                    fd 0 < if "cannot write " put a n put ": " put fd strerror say
                    else a n fd mem gc-write fd close ignore end
                end
            end
            mem close ignore
            g_gc_notes @ strbuf_free g_gc_maps @ da_free
        end
    end
end
