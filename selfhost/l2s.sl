# l2s: a compiler of a subset of L2, written in that subset; it compiles
# itself.  It reads a program (the file named) and writes NASM
# x86-64 assembly on stdout:
#
#     l2s [-I DIR] [-D NAME] prog.sl > prog.asm
#     nasm -f elf64 prog.asm -o prog.o && ld prog.o -o prog
#
# (its own assembler writes the program or the object in place of nasm, unless
# --backend nasm is given: see "The own assembler")
#
# The subset:
#
#   word NAME ... end           a word; words may call words defined later
#   :asm NAME { ... } ;         a word of assembly, its body copied as it is
#   import PATH                 a file, once (next to the importing file, as
#                               the path says, in stdlib/, in the -I
#                               directories, in l2s's install: the nearest
#                               directory up from it with a stdlib/, and in
#                               that stdlib/)
#   import PATH as P            its names as P.NAME
#   cimport "H.h" [as P]        a C header, through the C preprocessor: its
#                               functions, structs, unions, enum constants
#                               and integer #defines
#   const NAME VALUE            NAME stands for the token VALUE
#   macro NAME (P ...) `...` emit ;
#                               a macro of a quotation: $P in it stands
#                               for the argument (a token or a quotation)
#   macro NAME (P ...) CODE ;   a macro of code, run in the compiler (see
#                               Compile-time code), as are the words marked
#   immediate, compile-only     immediate (run where the parser meets them)
#                               or compile-only, $( CODE ) in a quotation
#   compile-time NAME           and compile-time; they have built-ins
#                               for integers, strings, lists, maps, tokens,
#                               Syntax, source cursors, emit, the parser and
#                               the output's data and bss, and match tests
#                               the input that follows
#   inline word NAME ... end    a word whose body is compiled where it is
#                               called
#   inline :asm NAME { ... } ;  an :asm word copied where it is called
#   preserve, noinline          taken and ignored (every word is emitted,
#                               and only inline words are copied)
#   priority N                  the next definition's priority:
#                               a name's definition of the highest priority
#                               is the one used, the newest on a tie, seen
#                               from its end on (also by calls before it)
#   extern ...                  a C function (see C functions), structs
#                               passed and returned by value
#   callback RET NAME(...)      NAME.cb: a C function running the word
#   struct, cstruct, cunion     layouts and the words for their fields
#   if ... elif ... if ... else ... end
#                               the next if after an elif continues its
#                               chain, which one end closes
#   while ... do ... end, N for ... end (r@ the count, N down to 1),
#   begin ... again, break, continue, ret, label NAME, goto NAME
#   with A B ... in ... end     locals: a name pushes its cell's address
#   match [PATTERN] => ... end  integers, characters, consts, strings,
#                               ranges, alternatives, *, _, when guards
#   [ ... ]  { 1 2 }:N          lists: captured cells, or literals in .bss
#   &NAME                       the address of a word (for call)
#   42 -7 0xff 0b101 0o17 1_000 integers
#   1.5 -2.5e-3 .5              floats (their bits; correctly rounded)
#   'a' '\n' '\x41'             characters
#   "text\n"                    strings: their address, then their length
#   here, CT                    the place as a string; 0
#   ifdef, ifndef, elsedef, endif, define, flags "-I DIR -D NAME" (and
#                               -I, -D on l2s's command line)
#   # ...                       comments
#
# l2s is written with the stdlib (stdlib.sl and its imports), as the
# programs it compiles are: its system calls are the stdlib's syscall.NAME
# words, and its own :asm words are the entry points of the code it runs
# and the hot loops of its assembler.  syscall is built in, and an :asm _start
# replaces the start l2s writes.  `main` runs first; the value it leaves on
# the stack, if any, is the exit code.  The code's conventions: the data stack
# in r12, the return stack in r13, a let block's frame on the return stack
# and in rbp, and sys_argc and sys_argv set before main. A small :asm word
# defined before a call is copied there (up to 8 lines, no labels, no rsp; its
# comments left out), and a push of a value followed by a pop of it is left
# out.

# (a let block's frame is on the return stack: compile-time code's
# recursion, to --ct-max-depth's 1000 calls, takes more than 64 KiB of it;
# INL_MAX inline words in one another take 2.8 MB of it, and 80 KB of the
# data stack)
flags "--rstack-size 4194304 --stack-size 1048576"

# Built with -D L2S_FULL_EVAL, l2s carries its own word table (every word
# kept): compile-time code calls its words as l2s.NAME and compiles text
# into the program with l2s-eval (see fe-bound and fe-eval).  Without the
# define none of it is there.
ifdef L2S_FULL_EVAL
flags "--word-table --no-dce"
endif

import stdlib.sl
import hma.sl
import float.sl
import str.sl
import math.sl
import linedit.sl
import smap.sl
import lang/typetable.sl
import lang/short_circuit.sl
import lang/is.sl
import lang/fill.sl
import meta/options.sl
import meta/clean.sl
import meta/watch.sl

# The compiler's files, in layers: a file uses only its own layer and those before it
# (tools/l2tests/test_layers.sl reads the layers here, and has the list of what still
# calls up).

# ==== Base: what every part works with ==============================================

import l2s_records.sl           # the records more than one part reads
import l2s_vars.sl              # how variables and tables are declared
import l2s_base.sl              # memory, the state of a compile, output, the end at an error
import l2s_values.sl            # compile-time values: texts, lists, maps
import l2s_text.sl              # texts, numbers, paths, files
import l2s_options.sl           # the options as they were given
import l2s_notes.sl             # what the compile reads, noted for the build cache

# ==== Reading: the source, to each definition's operations ==========================

import l2s_tokens.sl            # tokens, integer and float literals
import l2s_emit_tokens.sl       # --emit-tokens
import l2s_words.sl             # the dictionary and what is recorded of each word
import l2s_log.sl               # the log of a definition's operations
import l2s_bodies.sl            # a body as a list of operations, which its code is made from
import l2s_places.sl            # the places of the source those keep
import l2s_reach.sl             # what main reaches
import l2s_spans.sl             # macros and locals, for --debug
import l2s_kinds.sl             # kinds: the types of cells
import l2s_follow.sl            # the types on the stack where the source is read
import l2s_effect.sl            # stack effects
import l2s_messages.sl          # events as JSON, errors and warnings
import l2s_blocks.sl            # code: loops, defer, blocks, lists, match
import l2s_macros.sl            # macros and their expansions
import l2s_decls.sl             # C functions, structs, directives, aliases, private names
import l2s_definitions.sl       # the forms that define words, and labels
import l2s_cimport.sl           # cimport: C headers
import l2s_ct.sl                # compile-time values on the stack, origins, cursors
import l2s_ct_body.sl           # compile-time code compiled
import l2s_ct_native.sl         # compile-time code run by the machine
import l2s_ct_quote.sl          # quotations, and the text and tokens they give
import l2s_ct_match.sl          # match, in compile-time code and in programs
import l2s_ct_frames.sl         # control frames of compile-time code
import l2s_blockwords.sl        # the words that open and close blocks
import l2s_rewrite.sl           # rewrites
import l2s_ctrun.sl             # the built-ins, language packs, compiled code run in the compiler
import l2s_defs.sl              # definitions cloned and renamed, C functions at compile time
import l2s_errors.sl            # errors compile-time code handles and raises, source origins
import l2s_handles.sl           # definitions by handle, parser positions, macro context
import l2s_events.sl            # events and their built-ins, definitions as values
import l2s_modifiers.sl         # the operands of :asm words, modifiers, the top level
import l2s_modwords.sl          # the language's own modifiers
import l2s_frontends.sl         # a file compiled, custom frontends
import l2s_structs.sl           # the structs read
import l2s_meta.sl              # the program's events, and the source their handlers add
import l2s_replace.sl           # words of l2s a program may replace
import l2s_fmt.sl               # printf's %v
import l2s_expand.sl            # what libraries that make definitions from others need
import l2s_hints.sl             # the library an unknown word is in
import l2s_habit_names.sl       # the names of other languages
import l2s_habits.sl            # what an unknown word was meant to be
import l2s_preview.sl           # --preview
import l2s_ctdebug.sl           # stepping through compile-time code
import l2s_image.sl             # the compiler's memory in a file
import l2s_prefix.sl            # the memory after a program's imports, for the next compile

# ==== Checking: the operations followed, nothing written ============================

import l2s_touch.sl           # what an :asm word does with memory, read off its text
import l2s_stack.sl             # the two stacks
import l2s_lints.sl             # the lints and the calls of C functions
import l2s_kind_check.sl        # the kinds
import l2s_infer.sl             # types found in the code
import l2s_suspect.sl           # -W suspicious
import l2s_memory.sl            # -W memory
import l2s_maybe.sl             # -W maybe
import l2s_fmt_kinds.sl         # the word that prints each value of a %v
import l2s_show.sl              # what definitions leave, and values shown by their types

# ==== Code: the operations made faster and written as assembly ======================

import l2s_ops.sl               # operations written, the stack cache
import l2s_team.sl              # the words' code made by several processes
import l2s_opt.sl               # the optimizer, hot words, dead code
import l2s_landing.sl           # the code a throw runs for a defer, a word of its own
import l2s_peep.sl              # the pass over the code written
import l2s_ssa.sl               # -O3's SSA form
import l2s_team_write.sl        # several processes at the words' code
import l2s_overflow.sl          # --check-overflow
import l2s_threads.sl           # --check-threads
import l2s_data.sl              # the data nothing names, left out
import l2s_asm.sl               # the own assembler and ELF writer

# ==== Output: programs, libraries and what goes with them ===========================

import l2s_checks.sl            # the run-time checks' code, libraries, --leak-check
import l2s_emit.sl              # the program's start and end
import l2s_link.sl              # what a program is linked with
import l2s_elf.sl               # the own linker
import l2s_debug.sl             # the frame table, DWARF, --dump-cfg
import l2s_dwarf.sl             # macros and locals in the debug information
import l2s_crash.sl             # --crash-handler
import l2s_header.sl            # --emit-header
import l2s_live.sl              # --live
import l2s_asm_told.sl          # a mistake in an :asm body, told at its place in the source
import l2s_build.sl             # the build cache, modules, nasm in parts, --build, --time-report

# ==== Tools: what people start ======================================================

import l2s_docs.sl              # --clean, --watch, --docs, --explain
import l2s_help.sl              # --help
import l2s_commandline.sl       # the options read
import l2s_phases.sl            # what follows the parse: the checks, the phases' events
import l2s_split.sl             # the stack checks beside the making of the code
import l2s_repl.sl              # --repl
import l2s_session.sl           # its session in a file

# l2s: the compile (l2s-main), then --time-report's report.
[*] -> [* | status:int]
word main l2s-main tr-report l2s-quit end noinline

# The pages of the tables every program that imports the standard library
# fills, given at once (half the cost of a fault for each).
[*] -> [*]
word tables-warm
    mem-fd @ -2 != if ret end
    # (the static heap, and the cells after it)
    heap-start -4096 band 0x100000 23 syscall.madvise drop
    srcbuf 184320 23 syscall.madvise drop
    ct-heap 184320 23 syscall.madvise drop
    dict -4096 band 180224 23 syscall.madvise drop
    lw-tab 90112 23 syscall.madvise drop
    fx-tab 90112 23 syscall.madvise drop
    taints 81920 23 syscall.madvise drop
    irecs 69632 23 syscall.madvise drop
end

# The program read: the plugins, then the source at the path.
[* | input:ptr] -> [*]
word read-source
    let input in
        tables-warm
        bw-load
        "parse" tr-in
        pg-comes 1 !
        plg-list@ lint-want @ or if
            plg-load
            # (ct-program-frame-table at -O3: the code's lines noted too)
            opt-prof @ opt-annot @ 4 band 0 == and if ssa-plain? if opt-annot dup @ 2 bor ! end end
            ops-places
        end
        live-begin
        input dup strlen
        let a n in
            a n src-open
            dup 0 < if
                # (an error of no place)
                drop ct-tb-n @
                let s in
                    "failed to read " tb-append a n tb-append
                    ct-tb s + ct-tb-n @ s - fail
                end
            end
            dup statbuf syscall.fstat 0 == and-if statbuf Stat.mode@ 0xf000 band 0x4000 == end if
                drop ct-tb-n @ let s in
                    "failed to read " tb-append a n tb-append ": it is a directory" tb-append
                    ct-tb s + ct-tb-n @ s - fail
                end
            end
            main-file nfiles @ files entry !
            pi-opens
            input-dirless a n "/" has-text? not !
            a n import-events
            a n 2 pick compile-begin-event
            a n rot compile-file
        end
    end
end

# Each option's file that is written, before any is opened (the input: 0 for none).
[* | input:ptr] -> [*]
word out-files-check
    let src in
        src "-o" out-path @ 0 out-file-check
        src "--events-stream" evs-pa @ 1 out-file-check
        src "--emit-model" pm-path @ 1 out-file-check
        src "--time-report=" tr@ dup if TimeState.path@ end 0 out-file-check
        src "--dump-cfg=" cfg-path @ 0 out-file-check
        src "--emit-header=" hd-file @ 0 out-file-check
    end
end

[*] -> [* | status:int]
word l2s-main
    drop-commented-args
    0 hw-seen!
    im-begin
    pi-begin
    heap-init
    t-start now-ns !
    lg-log-init
    out-fd 1 !
    &ad-wr-body wr-body-word!
    rec-limit 8 !
    # (must-use, the one lint on by default)
    lint-on 1792 !
    # (memory freed twice or used after it, and results that may be none)
    24 mz-on! 1 may-on!
    # (a `List` or a `Map` that does not say what it holds)
    2 ef-bare!
    gs-st 1 !
    nseps -1 !
    fault-init
    ct-init
    FX_MEMO 28 * 8 * zero-pages fx-memo!
    obuf code !
    src-free srcbuf !
    pool-free pool !
    "L2_ASM_PROBE" oa-getenv dup if oa-probe 0 ret end drop
    "syscall" tok-len swap ! tok swap !
    add-word
    dup syscall-entry swap !
    # (its body run by compile-time code too)
    dup syscall-body ct-str Entry.asmtext!
    publish
    add-own-dirs
    0 file!
    # (a metaprogram prints its own help)
    meta-given nip 0 == if
        argc 1 == if 0 usage end
        print-options
    end
    # l2s [options] [FILE] [-- ARGS] (see usage)
    meta-begin 0 swap
    let input take i in
        while i argc < do
            argv i 8 * + @ dup strlen
            over u8@ '-' == over 2 >= and if over 1 + u8@ else 0 end
            let a n opt in
                # (--macro-profile's value: the next argument, unless an option)
                take 7 == a u8@ '-' == and if 0 take! end
                # (--ct-profile's: the next argument, unless an option or a .sl file)
                take 8 == if a u8@ '-' == a n ".sl" has-text? or if 0 take! end end
                # (--dump-cfg's: the next argument, unless an option)
                take 9 == a u8@ '-' == and if 0 take! end
                # (--time-report's: as --ct-profile's)
                take 10 == if a u8@ '-' == a n ".sl" has-text? or if 0 take! end end
                a n "--" s= take 0 == and if
                    run-from i 1 + !
                    argc i!
                    continue
                end
                take 0 == opt 0 != and if a n note-option end
                take 5 == if
                    0 take!
                elif take 7 == if
                    mprof-to a ! mprof-ton n !
                    0 take!
                elif take 8 == if
                    ctp-to a !
                    0 take!
                elif take 9 == if
                    cfg-path a !
                    0 take!
                elif take 10 == if
                    tr@ a TimeState.path!
                    0 take!
                elif take 6 == if
                    take-a @ take-n @ a n long-value
                    0 take!
                elif take 1 == if
                    a n add-inc
                    0 take!
                elif take 2 == if
                    a n add-define
                    0 take!
                elif take 3 == if
                    a n set-artifact
                    0 take!
                elif take 4 == if
                    out-path a !
                    0 take!
                elif opt '-' == if
                    a n "--artifact" s= if
                        3 take!
                    elif a n "--include" s= if
                        1 take!
                    elif a n "--macro-profile" s= if
                        mprof-to "stderr" mprof-ton swap ! ! 4 tr-init 7 take!
                    elif a n "--ct-profile" s= if
                        ctp-on 1 ! 2 tr-init 8 take!
                    elif a n "--time-report" s= if
                        1 tr-init 10 take!
                    elif a n "--dump-cfg" s= if
                        opt-cfg 1 ! 9 take!
                    elif a n value-option? if
                        a n "--verbose" s= i verbose-value? not and if
                            opt-verbose 1 !
                        else
                            6 take! take-a a ! take-n n !
                        end
                    else
                        a n long-option
                    end
                elif opt 'o' == if
                    n 2 == if 4 take! else out-path a 2 + ! end
                elif opt 'I' == if
                    n 2 == if 1 take! else a 2 + n 2 - add-inc end
                elif opt 'D' == if
                    n 2 == if 2 take! else a 2 + n 2 - add-define end
                elif opt is? ['l' | 'L'] if
                    # (for the linker: read again when it runs)
                    n 2 == if 5 take! end
                elif a n "-Wl," starts_with? if
                elif a n "-h" s= if
                    0 usage
                elif a n "-v" s= a n "-W" s= or if
                    # (-v alone: level 1; -v N when N is a number)
                    a n "-v" s= i verbose-value? not and if
                        opt-verbose 1 !
                    else
                        6 take! take-a a ! take-n n !
                    end
                elif opt 'v' == if
                    # (-vN)
                    "-v" a 2 + n 2 - long-value
                elif opt 'W' == if
                    a 2 + n 2 - warn-option
                elif a n "-p" s= if
                    6 take! take-a a ! take-n n !
                elif opt 'p' == if
                    "-p" a 2 + n 2 - long-value
                elif opt 'O' == n 3 == and a 2 + u8@ '0' >= and a 2 + u8@ '3' <= and if
                    # (the last one counts: set after the options are read)
                    opt-oset 1 !
                    opt-olev a 2 + u8@ '0' - 1 + !
                elif opt 0 != if
                    a n unknown-option
                elif a n link-file? if
                    opt-linkf @ 0 == if opt-linkf a ! end
                elif input 0 != if
                    "more than one input file" die-opt
                else
                    a input!
                end
            end
            1 i+!
        end
        take 0 != take 7 != and take 8 != and take 9 != and take 10 != and if
            # (the option is the last argument: an error)
            argv argc 1 - 8 * + @ dup strlen ct-tb-n @
            let a n s in
                "[error] argument " tb-append
                a n tb-append
                ": expected one argument\n" tb-append
                ecap-end
                2 ct-tb s + ct-tb-n @ s - write-all
                2 exit
            end
        end
        # (the optimizer's levels, the last -O given; -O3: -O2 and the SSA
        # form)
        opt-olev @ 1 == if opt-nopass dup @ 7 bor ! opt-o0 1 ! end
        opt-olev @ 3 >= if opt-o2 1 ! end
        opt-olev @ 4 == if opt-o3 1 ! end
        # (--debug: the program as written, as -O0 whatever -O is given: no
        # assembly pass either)
        opt-debug @ if opt-nopass dup @ 7 bor ! opt-o0 1 ! opt-o2 0 ! opt-o3 0 ! end
        mc-options
        # (--check-threads: a program's)
        opt-tc @ art-kind @ 0 != and if tc-options-off end
        check-option-combinations
        input out-files-check
        live-options
        # (a program's stacks have a guard page each, asked for or not: an
        # overflow faults at its stack's end and leaves the other stack and
        # the program's data whole)
        opt-lib @ not if opt-sg 1 ! end
        debug-names? if "L2_DEBUG_NAMES" add-define end
        # (--check: everything that is checked without running the program,
        # nothing written: every definition's words, as --check-references,
        # and the return stack's effects, as --check-rstack, with the stack
        # effects and C functions' arguments, checked always)
        "--check" given? if opt-chkref 1 ! opt-rs 1 ! end
        put-runtime-globals
        # (--coverage: the ops' places kept, as for --dump-cfg (1), its
        # points written with the code)
        ops-places
        opt-build @ if input build-begin input! end
        input in-path swap !
        opt-watch @ input 0 != and if watch-run end
        opt-repl @ if repl-run end
        input 0 == if "no source file: l2s FILE.sl builds one (l2s --help tells more)" die-opt end
        # (stdout is the assembly's only when -o - asks for it)
        opt-asm @ opt-noart @ not and out-path @ 0 != and if
            out-path @ u8@ '-' == out-path @ 1 + u8@ 0 == and asm-out swap !
        end
        events-stream-open
        rstack-env
        cd-on @ if cd-wait end
        ct-limits-begin
        bc-begin
        1 live-reads!
        input and-if input pi-load end if pi-head@ pi-enter else input read-source end
    end
    compile-tail
    program-parsed
    check-as-library
    opt-lib @ ptr-reread @ or if nwords @ lib-reread if compile-tail lib-reread-done else drop end end
    fv-nv @ if fv-define end
    tr-out
    opt-verbose @ if t-parsed now-ns ! end
    prio-set @ if
        ct-tb-n @
        let s in
            "[parser-priority-invalid] dangling priority " tb-append prio @ tb-dec
            " without following definition" tb-append
            dsp pr-tok @ ! dsp-len pr-len @ ! dsp-line pr-line @ ! dsp-file pr-file @ !
            # (at the end of the input: terminal)
            s tb-take str-text
            let ma mn in
                dg-col dsp @ col-of ! dg-len dsp @ dsp-len @ cp-count ! dg-line dsp-line @ ! dg-noctx 1 !
                rec-f dsp-file @ ! rec-ln dsp-line @ !
                dg-n @
                ma 26 + mn 26 - ct-str 1 "parser-priority-invalid" "parser_error" rec-terminal
                rec-f 0 !
                dg-n @
                dg-col dsp @ col-of ! dg-len dsp @ dsp-len @ cp-count ! dg-line dsp-line @ ! dg-noctx 1 !
                ma mn 0 0 dsp-file @ dsp-line @ dg-error 2drop
                dg-first
            end
        end
    end
    dg-errs @ 0 > if
        dg-finish
    end
    ct-limits-end
    parse-done 1 !
    pd-tok
    let t:TokenPlace in ltok @ t.at! ltok-len @ t.len! ltok-line @ t.line! ltok-file @ t.file! end
    ctp-report
    # (stderr held back to the stack checks' end: theirs on stdout first)
    ecap-on 1 !
    # (the parse ends with the macros never expanded unregistered; the
    # emission finds the forms at the top level)
    drop-unused-macros
    "checks" tr-in "top-level forms" tr-in top-form-check tr-out tr-out
    # (--emit-ir: the ops taken as the program is read, printed when its
    # emission finds no errors; nothing built)
    opt-ir @ if ir-print opt-noart 1 ! end
    # (main looked for before the words are emitted)
    "main" tok-len swap ! tok swap !
    find-word 0 == opt-lib @ not and opt-eff @ not and if
        # (after the emission's passes)
        ev-quiet? not if emission-opt-events end
        main-near dup if main-near-help help+ else drop "a program starts at its word `main`: `word main ... 0 end`, the 0 its exit status" help+ end
        ltok-file @ 0 == if
            "[emission-main-missing] missing 'main' definition" fail
        end
        "[emission-main-missing] missing 'main' definition" ltok-at fail-at
    end
    # (the stack checks as the emission begins: before its errors)
    split-begin
    split-maker? if checks-left-out else program-checks end
    # (--ct-run-main among the source's flags: the command line's is
    # refused with the options)
    opt-ctmain @ opt-lib @ and if
        "--check" given? not if ecap-end "--ct-run-main requires --artifact exe" die-opt end
        opt-ctmain 0 !
    end
    pm-emit
    # (--emit-effects: what the check found, nothing built)
    # (--emit-kinds: the kinds; --emit-structs: the structs)
    opt-eff @ if
        ecap-end
        opt-eff @ match [2] => kd-emit [3] => sr-emit [4] => kx-emit [5] => at-show [_] => fx-emit-effects end
        0 exit
    end
    hd-plan
    vb-start
    # (the optimizer runs before the call-site checks)
    "optimize" tr-in
    ic-apply
    ov-apply
    tc-apply
    rc-off @ not if rc-optimize rc-optd 1 ! end
    tr-out
    vb-dce
    now-ns
    "checks" tr-in "call sites" tr-in split-maker? not if call-sites end tr-out tr-out
    opt-nofx @ opt-noext @ and not vb-level 1 >= and if "type/stack checking" rot vb-time else drop end
    split-decide
    ecap-end
    vb-emitting
    "emission" tr-in check-only? if rc-checked else rc-assemble end tr-out
    vb-emitted
    check-only? not if emission-events end
    "checks" tr-in
    "emission checks" tr-in
    ico-warnings
    ef-missing
    hides-word-late
    check-refs
    check-taints
    check-irecs
    match-late-check
    tr-out tr-out
    check-only? not if "emission" tr-in "unused code dropped" tr-in drop-unused 0 il-alias tr-out tr-out end
    # (without dead code removal the labels after the words stay, named
    # or not)
    dce-on? not if dce-ran 0 ! end
    # (once the code dropped is gone)
    vb-ao-report
    opt-ir @ if
        dg-errs @ 0 > if dg-finish end
        # (main run first, then --preview's report)
        opt-ctmain @ if
            rename-labels epilogue
            opt-prof @ opt-ch @ or opt-lib @ not and if frame-table end
            asm-out @ if 2 else out-fd @ end run-program drop
        end
        opt-prev-asked @ if pv-print end
        1 ir-text as Text text-of write-all
        0 ret
    end
    program-emitted
    check-only? not if
        "emission" tr-in "runtime and tables" tr-in
        rename-labels
        epilogue
        opt-prof @ opt-ch @ or opt-lib @ not opt-debug @ or and if frame-table end
        tr-out tr-out
    end
    ssa-fallbacks-end
    compile-end-event
    # (--preview's report: before the lints' and the diagnostics', after the
    # program --ct-run-main runs)
    opt-prev @ opt-ctmain @ not and opt-leak @ not and if pv-print end
    "checks" tr-in "lints and references" tr-in
    run-lints
    check-references
    tr-out tr-out
    # (the checkers' warnings --Werror made errors, counted with the lints')
    dg-errs dg-errs @ chk-errs @ + !
    dg-warns @ dg-errs @ or dg-n @ 0 > or if
        obuf @ on @ dg-finish on swap ! obuf swap !
    end
    sarif-log
    mprof-report
    opt-cfg @ 1 == if cfg-write end
    opt-leak @ if
        # (main run already by a compile-time directive: not again, and a
        # report of nothing)
        run-entry dup 0 != swap ct-ran-entry @ == and if
            "[ctvm] mmap leak check passed: leaked_regions=0 leaked_bytes=0 mmap_calls=0 munmap_calls=0 mremap_calls=0 anomalies=0\n"
            let a n in 1 a n write-all end
            info-skipped 0 ret
        end
        lk-run
        # (no line when the check found leaks)
        lk-issues @ not if info-skipped end
        ret
    end
    split-wait
    pi-check
    bc-save
    # (--emit-asm writes the assembly with --no-artifact too)
    opt-asm @ if opt-noart 0 ! end
    opt-noart @ not if
        "backend" tr-in
        write-output
        tr-out
        program-built
    end
    # (the program's output is l2s's, unless that is the assembly)
    opt-ctmain @ if
        asm-out @ if 2 else out-fd @ end run-program
        opt-prev @ if pv-print end
        info-built @ 2 == if
            "wrote " out-path @ dup strlen info-line
        else
            info-built @ if info-built-line end
        end
        opt-noart @ if info-skipped end
        ret
    end
    opt-noart @ if info-skipped end
    opt-run @ opt-dbg @ or opt-noart @ not and art-kind @ 0 == and opt-asm @ not and if
        tr-report
        run-built
        # (--dbg alone: the compile's status)
        opt-run @ not if drop 0 end
        ret
    end
    0
end

ifdef L2S_LIBRARY
    import libl2s_vars.sl
endif

# (the last: what is kept for each of libl2s's contexts ends here)
[*] -> [*]
word tables-all 0x34f800000 tables-laid end
compile-only
compile-time tables-all
global l2s-globals-end
compile-time vars-end
