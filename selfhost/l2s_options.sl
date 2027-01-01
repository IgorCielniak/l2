# Of l2s.sl, the compiler: the options as the command line, or the flags of a source, set
# them (l2s_commandline.sl reads them; what only one part of the compiler asks for is there).

var opt-rs                      # --check-rstack, --check-dstack,
var opt-ds                      # --stack-guard, --crash-handler,
var opt-sg                      # --source-embed, --word-table
var opt-ch
var opt-se
var opt-wt
var opt-lib                     # a library (--artifact), --c-abi,
var opt-cabi                    # -o's path
var opt-noart                   # --no-artifact: no output
var opt-script                  # --script (no [info] line for it)
var opt-ctdepth                 # --ct-max-depth (0: 1000)
var opt-dsz                     # --stack-size, --rstack-size (0: 64 KiB)
var opt-rsz
var opt-strip                   # --strip, --small: ld -s
var opt-tokens                  # --emit-tokens
var opt-dfmt                    # --diagnostics-format: 0 text, 1 json, 2 sarif
var opt-ctmain                  # --ct-run-main
var opt-leak                    # --leak-check, and its ledgers
var opt-asm                     # --emit-asm: the assembly written
var opt-run                     # --run: the program run once built
var opt-build                   # --build: the source is a build script, run once built
var art-kind                    # 0 exe, 1 shared, 2 static, 3 obj
var opt-mprev                   # --macro-preview
var mprof-to                    # --macro-profile's destination (addr,
var mprof-ton                   # length; 0: none)
var opt-clean                   # --clean
var opt-tmp                     # --temp-dir (a C string; 0: build)

# --dump-cfg: the control flow graph of each definition emitted.  While it is
# asked for, each op's place (its line above bit 47, its file record below) is
# kept beside it: rc-ln for the ops being made, rc-wl and rc-ol for those a
# pass reads and makes, rc-dl for each definition's (by its entry's number).
var opt-cfg                     # --dump-cfg
var cfg-path                    # its path (a C string; 0: TEMP/STEM.cfg.dot)
var opt-force                   # --force
var opt-oset                    # -O on the command line (a flags pragma's not taken)
var opt-o0                      # -O0 (or --fast-build): no optimization
var opt-o2                      # -O2: larger words inlined
var opt-align                   # --align: words and for loops' heads at 16-byte boundaries
var opt-pgo                     # --profile-use's file (the address of its bytes, their count, --profile-layout given)
var opt-annot                   # --annotate-asm
var opt-pie                     # --pie
var opt-libc                    # --libc
var ct-breaks:CtList                   # --ct-break's names (a list; 0: none)
var ctp-on                      # --ct-profile, and its destination (a
var ctp-to                      # C string; 0: stderr)
var opt-debug                   # --debug
var opt-dbg                     # --dbg
var opt-cov                     # points are written (ct-program-point-code): recorded
var opt-prof                    # ct-program-frame-table (--profile's plugin)
var opt-watch                   # --watch
var opt-repl                    # --repl, and its inputs run so far
var opt-given                   # the options given, by name (a list; see note-option)
var opt-linkf                   # the first link file given (FILE.o, .a, .so), 0 for none
var opt-olev                    # the last -O given, plus 1 (0: none)
var opt-werror                  # --Werror
var opt-nofx                    # --no-stack-check, --fast-build
var opt-noext                   # --no-extern-type-check, --fast-build
var opt-eff                     # --emit-effects (1), --emit-kinds (2), --emit-structs (3), --emit-types (4), --emit-touches (5)
var opt-noai                    # --no-auto-inline
var opt-noasm                   # --no-asm-opt
var opt-nodedup                 # --no-string-dedup
var opt-libdce                  # --library-dce: a library's dead code left
                                # out (its roots its preserve words)
var opt-prev                    # --preview
var opt-ir                      # --emit-ir
var opt-prev-asked              # --preview given (--emit-ir takes the preview's records too)
var opt-backend                 # --backend: 0 not given, 1 nasm,
                                # 3 native
var opt-verbose                 # -v, --verbose
global opt-hdr          # --emit-header
global opt-ov           # --check-overflow
global opt-tc           # 1: --check-threads, 2: --check-threads=order
global opt-live         # --live
var opt-irrep                   # --ir-report: each definition's fate on stderr
var opt-irdump                  # --dump-ir: the form of each on stderr
var opt-o3                      # -O3: the SSA form
var opt-nopass                  # the optimization passes turned off
var opt-chkref                  # --check-references
var opt-rtx                     # --extern-runtime

# The program can name the word an address is in (--debug, whose crash
# handler has the table): L2_DEBUG_NAMES is defined then, for except.sl.
[*] -> [* | bool]
word debug-names? opt-debug @ opt-lib @ opt-repl @ or opt-ctmain @ or not and and-if opt-ch @ 0 != end end

var lint-on                     # the lints on, a bit each (lint-bit)

# The bit of a lint of l2s's own (0: it is none).
[*, addr:ptr | n:int] -> [* | bit:int]
word lint-bit
    let a n in
        a n "must-use" s= if 256 ret end
        a n "null-read" s= if 512 ret end
        a n "suspicious" s= if 1024 ret end
        a n "suspicious=all" s= if 3072 ret end
        0
    end
end

# A warning that is no lint.
[*, addr:ptr | n:int] -> [* | bool]
word warn-name?
    let a n in
        a n "implicit-compile-only" s= a n "kinds" s= or a n "typed-effects" s= or a n "redefine" s= or a n "skipped-else" s= or
        a n "effect-missing" s= or a n "bare-types" s= or
        a n "local-hides-word" s= or
        a n "memory" s= or a n "memory=all" s= or a n "memory=marks" s= or a n "maybe" s= or a n "maybe=all" s= or a n "maybe=count" s= or
    end
end

global warn-groups  # the names -W gave: 1 on, 0 off (a smap; "all": those not named)

# -W's NAME or no-NAME, for the warnings of libraries.
[*, addr:ptr, n:int | on:bool] -> [*]
word warn-group-set
    let a n on in
        a n "typed-effects" s= if "kinds" n! a! end
        # (all: those named before too)
        warn-groups @ 0 == a n "all" s= or if 8 smap_new warn-groups! end
        warn-groups @ a n on smap_set drop
    end
end

# A library's warning is off: -W no-CODE, else no-GROUP (group-n 0: it has
# none), else no-all.
[*, code:ptr, code-n:int, group:ptr | group-n:int] -> [* | bool]
word warn-off?
    warn-groups @ 0 == if 2drop 2drop 0 ret end
    let a n ga gn in
        warn-groups @ a n smap_find not if
            drop warn-groups @ ga gn smap_find not if
                drop warn-groups @ "all" smap_find not if drop 1 end
            end
        end
        0 ==
    end
end

# Whether the option was given (note-option's name).
[*, addr:ptr | n:int] -> [* | bool]
word given?
    let a n in
        opt-given @ 0 == if 0 ret end
        0 opt-given @ CtList.count@ for opt-given @ opt-given @ CtList.count@ r@ - list-text a n s= or end
    end
end

# The artifact asked for, as --artifact names it.
[*] -> [*, addr:ptr | n:int]
word art-text
    art-kind @ 0 == if "exe" ret end
    art-kind @ 1 == if "shared" ret end
    art-kind @ 2 == if "static" ret end
    mod-on @ if "module" else "obj" end
end

# -O3's SSA form may write the code: --annotate-asm's build is a plain one
# then, the form writing its notes from the ops' places.
[*] -> [* | bool]
word ssa-plain?
    opt-o3 @ opt-o0 @ opt-noai @ or not and opt-nopass @ 2 band 0 == and
end

# A plain build with the stack checks: -O3's, whose words get them at their
# labels (see ssa-chk-enter), not as the parser reads them.
[*] -> [* | bool]
word ssa-chk? opt-rs @ opt-ds @ or and-if ssa-plain? end end

global kd-off           # -W no-kinds
global mz-on                # -W memory: 1, =all: 2, =marks: 4 (the marks in the comments checked), -W maybe: 8,
                            # without any option 16: as memory, but not what is never freed at all
global may-on                # -W maybe: 1, =all: 2 (the library's words too), =count: 4 (lines to count with, may-tell)

var mod-on                      # --artifact module

global hot-tab          # by entry number: 1 a word the form writes, 2 one another
                        # of them calls (0: none chosen)
global hot-off          # a flags line gives a level

# Whether the argument after argv[i] is a number (-v's level).
[* | i:int] -> [* | bool]
word verbose-value?
    1 + dup argc >= if drop 0 ret end
    argv swap 8 * + @ dup strlen num-text?
end

# The error of an option that would write over a file: "OPT writes to the
# file it is given, 'PATH' WHY", and the right order; exit 2.
[*, opt:ptr, opt_n:int, path:ptr, why:ptr | why_n:int] -> [*]
word out-file-refused
    let on onn p w wn in
        ct-tb-n @
        let s in
            on onn tb-append " writes to the file it is given, and '" tb-append
            p dup strlen tb-append "' " tb-append w wn tb-append
            ": l2s SOURCE.sl " tb-append on onn tb-append
            on onn + 1 - u8@ '=' != if " " tb-append end "FILE" tb-append
            ct-tb s + ct-tb-n @ s - die-opt
        end
    end
end

# An option's file is not a source (NAME.sl, or the input whatever its
# name) nor, for a file of JSON, one that was not made so.
[*, input:ptr, opt:ptr, opt_n:int, path:ptr | json:bool] -> [*]
word out-file-check
    let src on onn p json in
        p 0 == if ret end
        p dup strlen im-source-name? if on onn p "is a source" out-file-refused end
        src if src p rp-same-file? if on onn p "is the source" out-file-refused end end
        json if p json-file? not if on onn p "is there already, with something else in it" out-file-refused end end
    end
end
