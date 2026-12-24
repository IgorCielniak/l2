# The frame table of --crash-handler and --debug builds (as --profile's),
# and the DWARF call frame information the compiler makes from it
# (.debug_frame): the text recorded in tools/goldens/test_debug_frame.json,
# written by nasm and by the own assemblers, the labels it needs kept out
# of the symbols, and a default build without it.  gdb's backtrace (its own
# unwinder: the CFI) goes from the faulting word to _start at -O0 and -O3,
# through `with` locals, -O3's pushed registers (their values in the
# callers' frames) and a C function; `finish` returns to the caller; libdw
# (perf's unwinder) walks a running program the same way (a small L2
# program calling libdw, which starts the program it walks: ptrace needs a
# parent).  The compilers are selfhost/l2s and the compiler under test
# (debug_support.sl's debug-compilers).
#
#   selfhost/l2s tools/l2tests/test_debug_frame.sl -o build/l2tests/test_debug_frame
#   build/l2tests/test_debug_frame

import ./debug_support.sl

#program [*, name | name_len] -> [*, addr | len]
# The source of the program called NAME (deep, regs, ccall or calls).
word program
    2dup "deep" streq if 2drop DEEP ret end
    2dup "regs" streq if 2drop REGS ret end
    2dup "ccall" streq if 2drop CCALL ret end
    "calls" streq if CALLS ret end
    "no such program" fail-test ""
end

#source [*, name | name_len] -> [*, path | path_len]
# Writes the program NAME to NAME.sl in the scratch directory: its path.
word source 2dup ".sl" str_cat 2swap program write-scratch end

#debug-frame [*, asm | asm_len] -> [*, addr | len]
# The assembly's .debug_frame section, to its end ("" without one).
word debug-frame
    2dup "section .debug_frame" index_of
    dup 0 < if drop 2drop "" else tuck - -rot + swap end
end

#frame-rows [*, asm | asm_len] -> [*, addr | len]
# The distances of the frame table (its dq ..@l2pf_N, D lines), joined by
# spaces.
word frame-rows
    "^\\s*dq \\.\\.@l2pf_\\d+, (-?\\d+)$" REGEX_MULTILINE 1 find-groups show
end

test-each "the CFI as recorded" ( "deep" "-O0" ) ( "deep" "-O3" ) ( "regs" "-O0" ) ( "regs" "-O3" ) ( "ccall" "-O0" ) ( "ccall" "-O3" )
    require-binutils
    let nm nmn lv lvn in
        compiler-path 2dup "the compiler under test" require
        let c cn in
            nm nmn source
            let src srcn in
                c cn src srcn nm nmn ".asm" str_cat scratch-path
                "--crash-handler " lv lvn str_cat " --emit-asm" str_cat build-in
                nm nmn ".asm" str_cat read-scratch
                let a an in
                    a an debug-frame nip 0 assert>
                    nm nmn " " str_cat lv lvn str_cat
                    let ka kn in
                        "test_debug_frame" ka kn " .debug_frame" str_cat a an debug-frame golden
                        "test_debug_frame" ka kn " frame table" str_cat a an frame-rows golden
                    end
                end
            end
        end
    end
end

@timeout 600000
test-each "the sections" ( "--crash-handler" ) ( "--crash-handler --backend nasm" ) ( "--debug" ) ( "--profile -O3" ) ( "" )
    # .debug_frame in --crash-handler, --debug and --profile builds (native
    # and nasm), not in a default one; no frame table labels in the
    # symbols; readelf reads it all.
    require-binutils
    with f fn in
        debug-compilers "deep" source
        with cs src srcn in
            cs @ strlist_len upto
                cs @ swap strlist_get
                with c cn in
                    "deep_" c @ cn @ path_base str_cat scratch-path
                    with exe exen in
                        exe @ exen @ unlink drop
                        c @ cn @ src @ srcn @ exe @ exen @ f @ fn @ build-in
                        "readelf" "-S -W" exe @ exen @ tool ".debug_frame" contains? fn @ 0 != assert=
                        "nm" "" exe @ exen @ tool
                        2dup "l2pf" assert-not-contains "l2cfi" assert-not-contains
                        fn @ if
                            "--debug-dump=frames" "--debug-dump=frames-interp"
                            2 for
                                "readelf" 2swap exe @ exen @ tool err str_cat "Warning" assert-not-contains
                            end
                            # (_start's code ends the walk)
                            "readelf" "--debug-dump=frames" exe @ exen @ tool
                            "DW_CFA_undefined: r16" assert-contains
                        end
                    end
                end
            end
        end
    end
end

@timeout 600000
test-each "gdb's backtrace" ( "--crash-handler -O0" ) ( "--crash-handler -O3" ) ( "--debug -O0" ) ( "--debug -O3" ) ( "--profile -O2" )
    # gdb's bt from the faulting word to _start, its frames found with the
    # CFI alone.
    require-binutils require-gdb
    with f fn in
        debug-compilers "deep" source
        with cs src srcn in
            cs @ strlist_len upto
                cs @ swap strlist_get
                with c cn in
                    c @ cn @ path_base
                    with name namen in
                        "deep_" name @ namen @ str_cat scratch-path
                        with exe exen in
                            c @ cn @ src @ srcn @ exe @ exen @ f @ fn @ build-in
                            exe @ exen @ "run\nbt" gdb-out
                            let o on in
                                o on "SIGFPE" assert-contains
                                o on exe @ exen @ words-of backtrace show DEEP_WORDS assert-str=
                                o on "Backtrace stopped" assert-not-contains
                            end
                        end
                    end
                end
            end
        end
    end
end

#register-values [*, addr | len] -> [* | sl]
# The decimal values of gdb's "info registers rbx r14" lines in the text,
# in order.
word register-values
    "^(?:rbx|r14)\\s+0x[0-9a-f]+\\s+(-?\\d+)" REGEX_MULTILINE 1 find-groups
end

@timeout 600000
test "gdb's registers in callers' frames"
    # -O3's registers in a caller's frame: the values it pushed.
    require-binutils require-gdb
    debug-compilers "regs" source
    let cs src srcn in
        cs strlist_len upto
            cs swap strlist_get
            let c cn in
                "regs_" c cn path_base str_cat scratch-path
                let exe exen in
                    c cn src srcn exe exen "--crash-handler -O3" build-in
                    exe exen
                    "run\nbt\nframe 0\ninfo registers rbx r14\nframe 1\ninfo registers rbx r14\nframe 2\ninfo registers rbx r14\nframe 3\ninfo registers rbx r14"
                    gdb-out
                    let o on in
                        o on exe exen words-of backtrace show "leaf d3 d2 d1 main _start" assert-str=
                        # (rbx and r14 in leaf's and d3's frames are d3's; in
                        # d2's and d1's those d2 pushed, d1's own: without the
                        # CFI's DW_CFA_offset gdb would give d3's values in
                        # every frame)
                        o on register-values
                        let v in
                            v strlist_len 8 assert=
                            v strlist_len 8 == if
                                # frame i's pair: values 2i and 2i+1
                                v 0 strlist_get " " str_cat v 1 strlist_get str_cat
                                v 2 strlist_get " " str_cat v 3 strlist_get str_cat
                                v 4 strlist_get " " str_cat v 5 strlist_get str_cat
                                v 6 strlist_get " " str_cat v 7 strlist_get str_cat
                                let p0 p0n p1 p1n p2 p2n p3 p3n in
                                    p0 p0n p1 p1n assert-str=
                                    p2 p2n p3 p3n assert-str=
                                    p1 p1n p2 p2n assert-str!=
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

@timeout 600000
test-each "gdb's backtrace from a C function" ( "-O0" ) ( "-O3" )
    # From a fault in libc through the words that called it (the CFA in
    # the register that kept rsp).
    require-binutils require-gdb
    let lv lvn in
        debug-compilers "ccall" source
        let cs src srcn in
            cs strlist_len upto
                cs swap strlist_get
                let c cn in
                    "ccall_" c cn path_base str_cat scratch-path
                    let exe exen in
                        c cn src srcn exe exen "--crash-handler " lv lvn str_cat build-in
                        exe exen "run\nbt" gdb-out exe exen words-of backtrace
                        let ws in
                            ws strlist_len 4 assert>=
                            ""
                            ws strlist_len 4 >= if
                                4 for ws ws strlist_len r@ - strlist_get str_cat " " str_cat end
                            end
                            "measure outer main _start " assert-str=
                        end
                    end
                end
            end
        end
    end
end

#last-pc [*, addr | len] -> [* | pc]
# The value of the last "$N = 0x..." line of gdb's output (the test fails
# when there is none).
word last-pc
    "^\\$\\d+ = (0x[0-9a-f]+)" REGEX_MULTILINE 1 find-groups
    dup strlist_len 0 == if "gdb printed no $pc" fail-test end
    dup strlist_len 1 - strlist_get parse_int drop
end

@timeout 600000
test-each "gdb's finish" ( "--crash-handler -O0" ) ( "--debug -O0" )
    # finish returns to the caller (gdb finds the return address).
    require-binutils require-gdb
    with f fn in
        debug-compilers "calls" source
        with cs src srcn in
            cs @ strlist_len upto
                cs @ swap strlist_get
                with c cn in
                    "calls_" c @ cn @ path_base str_cat scratch-path
                    with exe exen in
                        c @ cn @ src @ srcn @ exe @ exen @ f @ fn @ build-in
                        exe @ exen @ words-of
                        exe @ exen @ "break w_inner\nrun\nfinish\np/x $pc" gdb-out last-pc
                        word-at "outer" assert-str=
                    end
                end
            end
        end
    end
end

# A program walking the stack of another with libdw, as perf record
# --call-graph dwarf does: it starts the program (argv[1]) with a pipe as
# its stdin, so it waits in read, attaches after 0.3 seconds and prints
# the pc of each frame libdw finds, a line each.  It exits with 3 when it
# cannot attach (ptrace).
const WALKER "import stdlib.sl
import process.sl
import time.sl

extern ptr dwfl_begin(ptr callbacks)
extern void dwfl_end(ptr dwfl)
extern int dwfl_linux_proc_report(ptr dwfl, int pid)
extern int dwfl_report_end(ptr dwfl, ptr removed, ptr arg)
extern int dwfl_linux_proc_attach(ptr dwfl, int pid, bool assume_ptrace_stopped)
extern int dwfl_getthread_frames(ptr dwfl, int tid, ptr callback, ptr arg)
extern bool dwfl_frame_pc(ptr state, ptr pc, ptr isactivation)
extern ptr dlsym(ptr handle, char* name)

global pcbuf
global actbuf

#on_frame [*, state | arg] -> [* | status]
# Prints the frame's pc; 0 (DWARF_CB_OK) goes on to the next frame.
word on_frame
    drop pcbuf @ actbuf @ dwfl_frame_pc if pcbuf @ @ puti cr end
    0
end
callback int on_frame(ptr state, ptr arg)

#walk_frames [* | pid] -> [* | status]
# Prints the frames of the process: 0, or 3 when it cannot attach.
word walk_frames
    32 alloc dup 32 memzero
    with pid cb in
        cb @ 0 \"dwfl_linux_proc_find_elf\" drop dlsym !
        cb @ 8 + 0 \"dwfl_standard_find_debuginfo\" drop dlsym !
        cb @ dwfl_begin
        with dwfl in
            3
            dwfl @ pid @ dwfl_linux_proc_report 0 == if
                dwfl @ 0 0 dwfl_report_end drop
                dwfl @ pid @ 0 dwfl_linux_proc_attach 0 == if
                    drop dwfl @ pid @ on_frame.cb 0 dwfl_getthread_frames drop 0
                end
            end
            dwfl @ dwfl_end
        end
    end
end

word main
    8 alloc pcbuf swap ! 8 alloc actbuf swap !
    1 arg cmd_new cmd_spawn_pipes
    with pid in_fd out_fd in
        pid @ 0 < if \"cannot start the program\" eputs ecr 2 ret end
        300 sleep_ms
        pid @ walk_frames
        pid @ 9 kill drop pid @ 0 waitpid 2drop
        in_fd @ close drop out_fd @ close drop
    end
end
"

#libdw-path [*] -> [*, addr | len]
# Where libdw.so.1 is (ldconfig's cache, else the usual directories), or
# "" when it is not installed.
word libdw-path
    "ldconfig" have? if
        "ldconfig" "-p" "" tool lines
        let sl in
            sl strlist_len upto
                sl swap strlist_get
                let a n in
                    a n trim "libdw.so.1 (" starts_with? a n "x86-64" contains? and if
                        a n "=> " index_of dup 0 >= if
                            3 + a over + n rot - trim ret
                        else drop end
                    end
                end
            end
        end
    end
    "/usr/lib64/libdw.so.1" 2dup exists? if ret end 2drop
    "/usr/lib/x86_64-linux-gnu/libdw.so.1" 2dup exists? if ret end 2drop
    "/lib64/libdw.so.1" 2dup exists? if ret end 2drop
    "/lib/x86_64-linux-gnu/libdw.so.1" 2dup exists? if ret end 2drop
    "/usr/lib/libdw.so.1" 2dup exists? if ret end 2drop
    ""
end

@timeout 600000
test-each "libdw walks a running program" ( "-O0" ) ( "-O3" )
    # libdw (perf's unwinder: perf record --call-graph dwarf) walks a
    # running program from the wait in libc's read to _start.
    require-binutils
    let lv lvn in
        libdw-path
        let dw dwn in
            dwn 0 == if "libdw is not installed" skip-test end
            "walker.sl" WALKER write-scratch
            let w wn in
                l2s w wn cmd_arg "-o" cmd_arg "walker" scratch-path cmd_arg "--no-cache -l" args
                dw dwn cmd_arg 300000 cmd_timeout run
                code 0 != if "building the libdw walker: " err str_cat fail-test end
            end
            debug-compilers "calls" source
            let cs src srcn in
                cs strlist_len upto
                    cs swap strlist_get
                    let c cn in
                        "calls_" c cn path_base str_cat scratch-path
                        let exe exen in
                            c cn src srcn exe exen "--crash-handler " lv lvn str_cat build-in
                            "walker" scratch-path cmd_new exe exen cmd_arg 60000 cmd_timeout run
                            code 3 == if "cannot attach to a process (ptrace)" skip-test end
                            code 0 assert=
                            out lines exe exen words-of
                            let sl words in
                                # (the frames in the program; a caller's by its
                                # return address less 1)
                                strlist_new
                                0
                                sl strlist_len upto
                                    sl swap strlist_get parse_int drop
                                    dup 0x7f0000000000 u< if
                                        over if 1 - end
                                        words swap word-at
                                        2swap >r -rot strlist_push r> 1 +
                                    else drop end
                                end
                                drop
                                let names in
                                    names strlist_len 4 assert>=
                                    ""
                                    names strlist_len 4 >= if
                                        4 for names names strlist_len r@ - strlist_get str_cat " " str_cat end
                                    end
                                    "block mid main _start " assert-str=
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# (an :asm body defining nasm macros, using them, and a %rep: a macro's
# body is no code where it stands, a %rep's lines are not once each)
const MACROS "import stdlib.sl
:asm twice {
%macro PUSHPOP 0
    push rbx
    pop rbx
%endmacro
%macro NOP2 0
    nop
    nop
%endmacro
    PUSHPOP
    NOP2
    PUSHPOP
%rep 2
    push rax
    pop rax
%endrep
} ;
word main twice 7 puti cr 0 end
"

test-each "nasm's macros in an :asm body" ( "--profile" ) ( "--crash-handler" ) ( "--crash-handler --backend nasm" ) ( "--debug" )
    with f fn in
        debug-compilers "macros.sl" MACROS write-scratch
        with cs src srcn in
            cs @ strlist_len upto
                cs @ swap strlist_get
                with c cn in
                    "macros_" c @ cn @ path_base str_cat scratch-path
                    with exe exen in
                        exe @ exen @ unlink drop
                        c @ cn @ src @ srcn @ exe @ exen @ f @ fn @ build-in
                        exe @ exen @ cmd_new scratch cmd_cwd run
                        code 0 assert= out "7\n" assert-str=
                    end
                end
            end
        end
    end
end

# ---- An uncaught throw's report -------------------------------------------

const THROWS "import stdlib.sl
import except.sl
import gen.sl
word deep 1 if ENOENT neg throw end end
word anew try deep catch dup err_code drop rethrow end end
word fin try anew finally 1 drop end end
word unwinds defer 1 drop end \"left\" throw_msg end
word inside \"in a generator\" throw_msg end
word gives 1 gen_yield inside end
word caught try 5 throw catch drop end end
word main
    argc 1 == if fin end
    argc 2 == if caught \"after\" throw_msg end
    argc 3 == if q( caught unwinds ) qcall end
    argc 4 == if &gives gen_new dup gen_next 2drop gen_next 2drop end
    0
end
"

#throws [*, exe, exe_len, args, args_len, want | want_len] -> [*]
# The program ends with 70 and reports that on stderr.
word throws
    let exe en a an w wn in
        exe en cmd_new a an args scratch cmd_cwd run
        code 70 assert= err w wn assert-str=
    end
end

test-each "an uncaught throw names its word" ( "--debug" ) ( "--debug --backend nasm" ) ( "--debug --check-rstack" ) ( "--debug --libc" )
    let f fn in
        "throws" scratch-path
        let exe en in
            compiler-path "throws.sl" THROWS write-scratch exe en f fn build-in
            # (caught, thrown again by rethrow and by finally: the first throw)
            exe en "" "uncaught error: No such file or directory (-2)\n  thrown in word deep\n" throws
            exe en "a" "uncaught error: after\n  thrown in word main\n" throws
            exe en "a b" "uncaught error: left\n  thrown in word unwinds\n" throws
            exe en "a b c" "uncaught error: in a generator\n  thrown in word inside\n" throws
        end
    end
end

test "an uncaught throw without --debug"
    "throws" scratch-path
    let exe en in
        compiler-path "throws.sl" THROWS write-scratch exe en "" build-in
        exe en "" "uncaught error: No such file or directory (-2)\n" throws
        exe en "a b c" "uncaught error: in a generator\n" throws
    end
end

test "an uncaught throw on a thread names its word"
    "throwt" scratch-path
    let exe en in
        compiler-path "throwt.sl" "import stdlib.sl
import except.sl
import threads.sl
word worker drop \"on a thread\" throw_msg 0 end
word main &worker 0 thread_spawn thread_join drop 0 end
" write-scratch exe en "--debug" build-in
        # (it ends the thread; its frames are the few cells at the stack's end)
        exe en cmd_new run
        err "uncaught error: on a thread\n  thrown in word worker\n" assert-str=
    end
end
