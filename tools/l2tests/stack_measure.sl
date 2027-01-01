# How deep a program took its stacks: one built with the plugin
# stack_paint.sl is run to its end, and what of the pattern in its stacks is
# left is read then.

import stdlib.sl
import core/linux.sl
import fs.sl
import str.sl
import lang/gvars.sl
import process.sl
import lang/short_circuit.sl

const PAINT_PAGE 0x7e0000000000

# Bytes of the stopped process.
[*, pid:Pid, at:int, to:ptr | size:int] -> [* | ok:bool]
word read_mem
    let pid at to size in
        "/proc/" pid as int int>str str_cat "/mem" str_cat let p pn in
            p pn 0 0 open_file let fd err in
                p pn str_free
                err if 0 ret end
                fd to size at syscall.pread64 fd close ignore size ==
            end
        end
    end
end

# From top down to the last cell that is not the pattern's any more.
[*, pid:Pid, low:int | top:int] -> [* | bytes:any]
word deepest
    dup 2 pick - let pid low top size in
        size halloc let b in
            pid low b size read_mem not if b hfree -1 ret end
            0 while dup size < and-if b over + @ 0xa5c35a3ca5c35a3c == end do 8 + end
            size swap - b hfree
        end
    end
end

sized_global measured 32     # the bytes taken of the data, return and native stacks, and
                        # the program's wait status

const PTRACE_TRACEME 0
const PTRACE_CONT 7
const PTRACE_SETOPTIONS 0x4200
const PTRACE_O_TRACEEXIT 0x40
const PTRACE_O_EXITKILL 0x100000
const STOP_AT_EXIT 0x605        # SIGTRAP, PTRACE_EVENT_EXIT

# measured's depths, from the stopped process.
[* | pid:Pid] -> [* | ok:bool]
word read_stacks
    64 halloc let pid b in
        pid PAINT_PAGE b 64 read_mem and-if b @ 0x544e494150 == end not if b hfree 0 ret end
        3 for i in
            measured i 8 * + pid b 32 + i 8 * + @ b 8 + i 8 * + @ deepest !
        end
        b hfree 1
    end
end

# The child: the program, traced, its output dropped, in its own directory
# (where a build with --coverage or --profile writes), ended after 10 s.
[*, path:ptr | null:any] -> [*]
word child_of
    let path null in
        null 0 syscall.dup2 drop null 1 syscall.dup2 drop null 2 syscall.dup2 drop
        10 syscall.alarm drop
        path dup strlen path_dir chdir ignore
        PTRACE_TRACEME 0 0 0 syscall.ptrace drop
        path 16 halloc dup path ! dup 8 + 0 ! envp execve ignore
        127 exit
    end
end

# Runs the program (an absolute path; its output dropped, its input empty) to its end; 0 when
# it was not painted or could not be read.
[*, path:ptr | path_len:int] -> [* | ok:bool]
word measure
    "/dev/null" drop 2 0 syscall.open 0 0 let path n null ok started in
        path n "\0" str_cat drop path!
        fork let pid err in
            err if path hfree 0 ret end
            pid 0 == if path null child_of end
            null syscall.close drop
            begin
                pid 0 waitpid ignore let got st in
                    got pid != if break end
                    measured 24 + st !
                    st 127 band 127 != if break end
                    st 8 shr let why in
                        why STOP_AT_EXIT == if pid read_stacks ok! 0 why! end
                        # (the stop at its exec)
                        why 5 == started not and if 1 started! PTRACE_SETOPTIONS pid 0 PTRACE_O_TRACEEXIT PTRACE_O_EXITKILL bor syscall.ptrace drop 0 why! end
                        PTRACE_CONT pid 0 why 255 band syscall.ptrace drop
                    end
                end
            again
        end
        path hfree
        ok
    end
end
