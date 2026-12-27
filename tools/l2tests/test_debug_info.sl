# The DWARF debugging information of --debug and --crash-handler builds
# (.debug_info, .debug_abbrev and, with --debug, .debug_line): one
# subprogram per word, named as the word (-O3's register body and the
# plain one alike), and --debug's source lines.  The compiler writes it
# as text in the assembly, the text recorded in
# tools/goldens/test_debug_info.json, that nasm and the own assemblers (an
# executable, and an object ld links) assemble alike; a default or
# --profile build is without it.  gdb names
# the frames of bt by their words, breaks at a word (break WORD) and at a
# line (break FILE:LINE), and steps through the source lines (step into a
# word, next over it).  The compilers are selfhost/l2s and the compiler
# under test (debug_support.sl's debug-compilers).
#
#   selfhost/l2s tools/l2tests/test_debug_info.sl -o build/l2tests/test_debug_info
#   build/l2tests/test_debug_info

import ./tools_support.sl
import ./debug_support.sl

# (a word a line, sq called twice from sumsq)
const LINES "import stdlib.sl
word sq
    dup *
end noinline
word sumsq
    sq
    swap sq
    +
end noinline
word main
    3 4
    sumsq
    puti cr
    0
end
"

#program [*, name | name_len] -> [*, addr | len]
# The source of the program called NAME (deep, regs, ccall or lines).
word program
    2dup "deep" streq if 2drop DEEP ret end
    2dup "regs" streq if 2drop REGS ret end
    2dup "ccall" streq if 2drop CCALL ret end
    "lines" streq if LINES ret end
    "no such program" fail-test ""
end

#source [*, name | name_len] -> [*, path | path_len]
# Writes the program NAME to NAME.sl in the scratch directory: its path.
word source 2dup ".sl" str_cat 2swap program write-scratch end

#dwarf-text [*, asm | asm_len] -> [*, addr | len]
# The assembly's DWARF information: from its .debug_info section (after
# .debug_frame) to its end ("" without one).
word dwarf-text
    2dup "section .debug_info" index_of
    dup 0 < if drop 2drop "" else tuck - -rot + swap end
end

#subprograms [*, exe | exe_len] -> [* | sl]
# The names of .debug_info's subprograms (readelf --debug-dump=info).
word subprograms
    let e en in "readelf" "--debug-dump=info" e en tool end
    "DW_AT_name\\s*:\\s*(?:\\(indirect string, offset: 0x[0-9a-f]+\\): )?(\\S+)" 0 1 find-groups
end

#frame-names [*, addr | len] -> [* | sl]
# The function names of gdb's bt.
word frame-names
    "^#\\d+\\s+(?:0x[0-9a-f]+ in )?(\\S+) \\(" REGEX_MULTILINE 1 find-groups
end

#first [*, sl | n] -> [*, addr | len]
# The list's first n strings joined by spaces (all when it has fewer).
word first
    let sl n in
        ""
        sl strlist_len n min upto
            dup if >r " " str_cat r> end
            sl swap strlist_get str_cat
        end
    end
end

test-each "the text as recorded" ( "deep" "-O0" ) ( "deep" "-O3" ) ( "regs" "-O0" ) ( "regs" "-O3" ) ( "ccall" "-O0" ) ( "ccall" "-O3" ) ( "lines" "-O0" ) ( "lines" "-O3" )
    require-binutils
    let nm nmn lv lvn in
        compiler-path 2dup "the compiler under test" require
        let c cn in
            nm nmn source
            let src srcn in
                c cn src srcn nm nmn ".asm" str_cat scratch-path
                "--crash-handler " lv lvn str_cat " --emit-asm" str_cat build-in
                nm nmn ".asm" str_cat read-scratch dwarf-text
                let a an in
                    an 0 assert>
                    "test_debug_info" nm nmn " " str_cat lv lvn str_cat a an golden
                end
            end
        end
    end
end

#hex-dump [*, exe, exe_len, section | section_len] -> [*, addr | len]
# readelf's hex dump of the section, or "" when the file has none (no
# "Hex dump" in what readelf prints).
word hex-dump
    let e en s sn in
        "readelf" "-x " s sn str_cat e en tool
        2dup "Hex dump" contains? not if 2drop "" end
    end
end

#__sec [*, acc, acc_len, exe, exe_len, section | section_len] -> [*, addr | len]
# Appends "SECTION=LENGTH" (the length of its hex dump) to the text, after
# a space when it is not empty, when the file has the section.
word __sec
    let e en s sn in
        e en s sn hex-dump nip
        dup if
            let l in
                dup if " " str_cat end
                s sn str_cat "=" str_cat l int>s str_cat
            end
        else drop end
    end
end

#dwarf-sections [*, exe | exe_len] -> [*, addr | len]
# The DWARF sections the file has, of .debug_info, .debug_abbrev and
# .debug_line, joined by spaces (in that order), each with the length of
# its dump: ".debug_info=1234 ...".
word dwarf-sections
    let e en in
        "" e en ".debug_info" __sec e en ".debug_abbrev" __sec e en ".debug_line" __sec
    end
end

#names-of [*, addr | len] -> [*, addr | len]
# A dwarf-sections text without the lengths.
word names-of
    32 split_char
    let sl in
        ""
        sl strlist_len upto
            sl swap strlist_get 61 str_cut drop 2drop
            2swap dup if " " str_cat end 2swap str_cat
        end
    end
end

#has-all? [*, sl, names | names_len] -> [* | flag]
# Whether the list holds each word of NAMES (a string, split at spaces).
word has-all?
    32 split_char
    let sl want in
        1
        want strlist_len upto
            want swap strlist_get sl -rot strlist_contains? and
        end
    end
end

#backend-sections [*, compiler, compiler_len, src, src_len, flags, flags_len, want, want_len, backend | backend_len] -> [*, addr | len]
# Builds SRC with the flags and --backend BACKEND (into
# lines_COMPILER_BACKEND) and checks it: the DWARF sections WANT (names
# joined by spaces), none of their labels in the symbols, and, when it has
# them, readelf reading them without a warning and a subprogram for each
# of sq, sumsq and main.  Its dwarf-sections text.
word backend-sections
    with c cn s sn f fn w wn b bn in
        "lines_" c @ cn @ path_base str_cat "_" str_cat b @ bn @ str_cat scratch-path
        with exe exen in
            c @ cn @ s @ sn @ exe @ exen @ f @ fn @ " --backend " str_cat b @ bn @ str_cat build-in
            "nm" "" exe @ exen @ tool
            2dup "l2ln" assert-not-contains "l2dw" assert-not-contains
            wn @ if
                "readelf" "--debug-dump=info,abbrev,line" exe @ exen @ tool err str_cat
                "Warning" assert-not-contains
                exe @ exen @ subprograms "sq sumsq main" has-all? assert-true
            end
            exe @ exen @ dwarf-sections
            2dup names-of w @ wn @ assert-str=
        end
    end
end

@timeout 600000
test-each "the sections" ( "--crash-handler" ) ( "--debug" ) ( "--debug -O3" ) ( "--profile" ) ( "" )
    # .debug_info and .debug_abbrev in --crash-handler and --debug builds,
    # .debug_line in --debug's, the same from nasm and the own assembler
    # (but for the addresses); none in a default or --profile build; no
    # labels of theirs in the symbols; readelf reads them.
    require-binutils
    with f fn in
        # (what the flags give)
        f @ fn @ "--crash-handler" starts_with? if ".debug_info .debug_abbrev"
        elif f @ fn @ "--debug" starts_with? if ".debug_info .debug_abbrev .debug_line"
        else ""
        end
        debug-compilers "lines" source
        with want wantn cs src srcn in
            cs @ strlist_len upto
                cs @ swap strlist_get
                with c cn in
                    # the same sections from both, their dumps of the same length
                    c @ cn @ src @ srcn @ f @ fn @ want @ wantn @ "native" backend-sections
                    c @ cn @ src @ srcn @ f @ fn @ want @ wantn @ "nasm" backend-sections
                    assert-str=
                    # .debug_abbrev's bytes the same
                    "lines_" c @ cn @ path_base str_cat "_native" str_cat scratch-path ".debug_abbrev" hex-dump
                    "lines_" c @ cn @ path_base str_cat "_nasm" str_cat scratch-path ".debug_abbrev" hex-dump
                    assert-str=
                end
            end
        end
    end
end

# (a branch and a loop, whose blocks have labels, and an :asm word with
# two of its own)
const BLOCKS "import stdlib.sl
import quot.sl
:asm spin [*, n:rax | m:rcx] -> [* | r:rax] {
.again:
    add rax, rcx
    dec rcx
    jnz .again
L_mine_1:
    nop
}
;
word pick
    let n in
        n 3 > if n 2 * else 0 with i in while i @ n < do i @ putc i i @ 1 + ! end i @ end end
    end
end noinline
word twice let q in 3 q qcall q qcall end end noinline
word main 5 pick 3 spin puti cr q( 1 + ) twice puti cr 0 39 argc + 1 - syscall drop 0 end
"

const EXPORTED "import stdlib.sl
preserve :asm out {
    ret
global L_out_2:function
L_out_2:
    ret
}
;
word main 0 end
"

#symbol-names [*, exe | exe_len] -> [* | sl]
# The file's symbols by name (nm -p), sorted.
word symbol-names
    let e en in "nm" "" e en tool end "^[0-9a-f ]{16} \\w (\\S+)$" REGEX_MULTILINE 1 find-groups
end

@timeout 300000
test-each "the symbol table has the words, not their blocks" ( "" ) ( "-O3" ) ( "--artifact obj" ) ( "-O3 --artifact obj" ) ( "--debug" )
    # nm shows the same names from both assemblers: a block's label (L_,
    # qcall_ or syscall_ and a number) only with --debug, and none with a
    # dot; a global one stays
    require-binutils
    "exported.sl" EXPORTED write-scratch 2drop
    "blocks.sl" BLOCKS write-scratch
    let f fn src srcn in
        debug-compilers dup strlist_len upto
            over swap strlist_get
            let c cn in
                "native nasm" 32 split_char
                let bs in
                    2 upto
                        bs swap strlist_get
                        let b bn in
                            f fn " --backend " str_cat b bn str_cat
                            let o on in
                                c cn src srcn "blocks_" b bn str_cat scratch-path o on build-in
                                c cn "exported.sl" scratch-path "exported" scratch-path o on build-in
                            end
                            "exported" scratch-path symbol-names "L_out_2" strlist_contains? assert-true
                        end
                    end
                end
                "blocks_native" scratch-path symbol-names
                "blocks_nasm" scratch-path symbol-names
                let own nasm in
                    own show nasm show assert-str=
                    own "w_spin" strlist_contains? assert-true
                    own "L_mine_1" strlist_contains? f fn "--debug" streq assert=
                    own show 2dup "w_spin." assert-not-contains
                    f fn "--debug" streq if 2drop else "L_[a-z0-9_]*[0-9]|qcall_[0-9]|syscall_[0-9]" 0 0 find-groups strlist_len 0 assert= end
                end
            end
        end drop
    end
end

#obj-sections [*, compiler, compiler_len, src, src_len, backend | backend_len] -> [*, addr | len]
# Builds SRC as an object with --crash-handler and --backend BACKEND: the
# names of its DWARF sections and their relocation sections (readelf -S),
# sorted, joined by spaces.
word obj-sections
    let c cn s sn b bn in
        "lines_" c cn path_base str_cat "_" str_cat b bn str_cat ".o" str_cat scratch-path
        let obj objn in
            c cn s sn obj objn "--crash-handler --artifact obj --backend " b bn str_cat build-in
            "readelf" "-S -W" obj objn tool
            "\\] (\\.(?:rela\\.)?debug_\\w+)" 0 1 find-groups strlist_sort show
        end
    end
end

#build-id [*, args | args_len] -> [*, addr | len]
# id.sl built with the arguments as id: what readelf says of its build id ("":
# it has none, and no other notes).
word build-id
    "id.sl --no-cache --force -o id " 2swap str_cat comp ok
    "readelf -nW id" sh-ok out let a n in
        n if a n "GNU" assert-contains a n "Build ID: " index_of let i in i 0 assert>= a i + 10 + n i - 10 - trim end else "" end
    end
end

const ID_C "import stdlib.sl
extern int abs(int x)
word main -5 abs puti cr 0 end
"

# A debugger tells by it whether a core file is the program's: --debug programs
# have one, computed from their contents, by each linker.
test-each "the build id" ( "" ) ( "--pie" ) ( "--backend nasm" ) ( "--linker ld" ) ( "--artifact shared" ) ( "--artifact shared --linker ld" ) ( "--libc" ) ( "-O3 --crash-handler" )
    require-binutils
    let o on in
        "id.sl" "import stdlib.sl\nword main 7 puti cr 0 end\n" write-scratch 2drop
        # (cc gives one by itself)
        "--debug " o on str_cat build-id let a n in
            n 32 assert>=
            "--debug " o on str_cat build-id a n assert-str=
            "id.sl" "import stdlib.sl\n\nword main 7 puti cr 0 end\n" write-scratch 2drop
            "--debug " o on str_cat build-id a n assert-str!=
        end
        o on build-id "" assert-str=
        # (with C functions the linkers link it)
        "id.sl" ID_C write-scratch 2drop
        "--debug " o on str_cat build-id nip 32 assert>=
        o on "shared" contains? not if "./id" sh-ok out "5\n" assert-str= end
        o on build-id "" assert-str=
    end
end

# (it was given the bytes of the section after it, which a PIE cannot have)
test "an empty .rodata before other sections"
    require-binutils
    "id.sl" ID_C write-scratch 2drop
    "id.sl --no-cache --profile -o id" comp ok
    "readelf -SW id" sh-ok out let a n in a n ".debug_frame" assert-contains a n ".rodata" assert-not-contains end
end

test "the object's sections"
    # The own assembler's object and nasm's carry the same DWARF sections,
    # their relocations ld applies (--artifact obj).
    require-binutils
    debug-compilers "lines" source
    let cs src srcn in
        cs strlist_len upto
            cs swap strlist_get
            let c cn in
                c cn src srcn "native" obj-sections
                c cn src srcn "nasm" obj-sections
                assert-str=
            end
        end
    end
end

test-each "a subprogram for every word" ( "-O0" ) ( "-O3" )
    # A subprogram for each word's code: its w_ body and, at -O3, its
    # register body (wr_), both named as the word.
    require-binutils
    let lv lvn in
        debug-compilers "regs" source
        let cs src srcn in
            cs strlist_len upto
                cs swap strlist_get
                let c cn in
                    "regs_" c cn path_base str_cat scratch-path
                    let exe exen in
                        c cn src srcn exe exen "--crash-handler " lv lvn str_cat build-in
                        exe exen subprograms
                        "nm" "" exe exen tool " [tT] wr?_(\\w+)$" REGEX_MULTILINE 1 find-groups
                        let names words in
                            words strlist_len 0 assert>
                            words strlist_len upto
                                words swap strlist_get
                                2dup names -rot strlist_contains? if 2drop else
                                    "no subprogram " 2swap str_cat " in: " str_cat names show str_cat fail-test
                                end
                            end
                            names strlist_len upto
                                names swap strlist_get
                                let a n in
                                    a n "w_" starts_with? a n "wr_" starts_with? or a n "L_" starts_with? or
                                    if "an internal label named: " a n str_cat fail-test end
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
test-each "gdb's frame names" ( "--debug -O0" ) ( "--debug -O3" ) ( "--crash-handler -O3" )
    # gdb's bt names each frame by its word (no internal labels).
    require-binutils require-gdb
    with f fn in
        debug-compilers "deep" source
        with cs src srcn in
            cs @ strlist_len upto
                cs @ swap strlist_get
                with c cn in
                    "deep_" c @ cn @ path_base str_cat scratch-path
                    with exe exen in
                        c @ cn @ src @ srcn @ exe @ exen @ f @ fn @ build-in
                        exe @ exen @ "run\nbt" gdb-out frame-names show DEEP_WORDS assert-str=
                    end
                end
            end
        end
    end
end

#pcs [*, addr | len] -> [* | sl]
# The values of gdb's "$N = 0x..." lines, in order.
word pcs "^\\$\\d+ = (0x[0-9a-f]+)" REGEX_MULTILINE 1 find-groups end

@timeout 600000
test-each "gdb's break WORD" ( "--debug -O0" ) ( "--crash-handler -O3" )
    # break WORD stops at the word's entry (-O3's register body when it
    # has one).
    require-binutils require-gdb
    with f fn in
        debug-compilers "regs" source
        with cs src srcn in
            cs @ strlist_len upto
                cs @ swap strlist_get
                with c cn in
                    "regs_" c @ cn @ path_base str_cat scratch-path
                    with exe exen in
                        c @ cn @ src @ srcn @ exe @ exen @ f @ fn @ build-in
                        exe @ exen @ "break d2\nrun\np/x $pc\nbt" gdb-out
                        let o on in
                            o on pcs
                            dup strlist_len 0 == if "gdb printed no $pc" fail-test end
                            dup strlist_len 1 - strlist_get parse_int drop
                            # (the entries of w_d2 and wr_d2)
                            "nm" "" exe @ exen @ tool "^([0-9a-f]+) [tT] wr?_d2$" REGEX_MULTILINE 1 find-groups
                            let pc entries in
                                0
                                entries strlist_len upto
                                    entries swap strlist_get parse_hex drop pc == or
                                end
                                assert-true
                            end
                            o on frame-names 3 first "d2 d1 main" assert-str=
                        end
                    end
                end
            end
        end
    end
end

@timeout 600000
test-each "gdb's source lines" ( "-O0" ) ( "-O3" ) ( "-O0 --backend nasm" )
    # break FILE:LINE, list, step into a word and next over one, at -O0
    # and -O3, from nasm's assembly and the own assembler's.
    require-binutils require-gdb
    with f fn in
        debug-compilers "lines" source
        with cs src srcn in
            cs @ strlist_len upto
                cs @ swap strlist_get
                with c cn in
                    "lines_" c @ cn @ path_base str_cat scratch-path
                    with exe exen in
                        c @ cn @ src @ srcn @ exe @ exen @ "--debug " f @ fn @ str_cat build-in
                        exe @ exen @
                        "break lines.sl:12\nrun\ninfo line *$pc\nstep\ninfo line *$pc\nstep\ninfo line *$pc\nfinish\ninfo line *$pc\nnext\ninfo line *$pc\nbt\nlist 2,4"
                        gdb-out
                        let o on in
                            # (12 in main; step into sumsq at 6, into sq at 3;
                            # finish back in sumsq at 7 (the call ended 6), next
                            # to 8)
                            o on "^Line (\\d+) of \"\\S*lines\\.sl\"" REGEX_MULTILINE 1 find-groups show
                            "12 6 3 7 8" assert-str=
                            o on frame-names 3 first "sumsq main _start" assert-str=
                            o on "dup *" assert-contains
                        end
                        # (break at a word's name and its file's line agree)
                        exe @ exen @ "break sq\nbreak lines.sl:3\ninfo breakpoints" gdb-out
                        "^\\d+\\s+breakpoint\\s+keep\\s+y\\s+(0x[0-9a-f]+)" REGEX_MULTILINE 1 find-groups
                        let bp in
                            bp strlist_len 2 assert=
                            bp strlist_len 2 == if
                                bp 0 strlist_get bp 1 strlist_get assert-str=
                            end
                        end
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Macros: functions inlined where they are called
# ---------------------------------------------------------------------------

# (mac.sl's, one calling another twice, with arguments between)
const MACROS "macro sq `
    dup
    *` emit
;

macro sumsq (a b) `$a
    sq
    $b
    sq
    +` emit
;
"

const EXPANDED "import stdlib.sl
import mac.sl
const LIMIT 5

macro unless (body) `if else
    $body end` emit
;

macro defw (n) `word $n
    7
    puti cr
end noinline` emit
;

defw made

word main
    3
    sq
    puti cr
    sumsq 3 4
    puti cr
    2 for
        LIMIT sq drop
    end
    0 unless `\"none\" puts
        LIMIT puti cr`
    made
    0
end
"

#macro-program [*, flags | flags_len] -> [*, exe | exe_len]
# EXPANDED built with --debug and the flags.
word macro-program
    let f fn in
        "mac.sl" MACROS write-scratch 2drop
        compiler-path "expanded.sl" EXPANDED write-scratch "expanded" scratch-path
        "--debug " f fn str_cat build-in
        "expanded" scratch-path
    end
end

#inlined [*, exe | exe_len] -> [*, addr | len]
# The inlined functions of .debug_info: "DEPTH NAME FILE:LINE" of the
# function and of its call, joined by ", ".
word inlined
    let e en in "readelf" "--debug-dump=info" e en tool end
    lines
    let sl in
        strlist_new strlist_new
        let refs names in
            # (the macros' own entries, by their places)
            sl strlist_len upto
                let i in
                    sl i strlist_get "(DW_TAG_subprogram)" contains? if
                        refs sl i strlist_get "<[0-9a-f]+><([0-9a-f]+)>" 0 1 find-groups 0 strlist_get strlist_push refs!
                        names sl i 1 + strlist_get ":\\s*(\\S+)\\s*$" 0 1 find-groups 0 strlist_get strlist_push names!
                    end
                end
            end
            ""
            sl strlist_len upto
                let i in
                    sl i strlist_get "(DW_TAG_inlined_subroutine)" contains? if
                        dup if ", " str_cat end
                        sl i strlist_get "<([0-9a-f]+)><" 0 1 find-groups 0 strlist_get str_cat " " str_cat
                        refs sl i 1 + strlist_get "<0x([0-9a-f]+)>" 0 1 find-groups 0 strlist_get strlist_index_of
                        names swap strlist_get str_cat " " str_cat
                        sl i 4 + strlist_get ":\\s*(\\d+)" 0 1 find-groups 0 strlist_get str_cat ":" str_cat
                        sl i 5 + strlist_get ":\\s*(\\d+)" 0 1 find-groups 0 strlist_get str_cat
                    end
                end
            end
        end
    end
end

@timeout 600000
test-each "a macro's code is a function inlined at its call" ( "" ) ( "--backend nasm" )
    require-binutils
    macro-program
    # (file 2 is mac.sl; an argument is the caller's code: sumsq's in two
    # pieces.  The macro that makes a word is not called in one)
    inlined "2 sq 1:19, 2 sumsq 1:21, 3 sq 2:7, 2 sumsq 1:21, 3 sq 2:9, 2 sq 1:24, 2 unless 1:26" assert-str=
end

test "without --debug nothing is said of macros"
    "mac.sl" MACROS write-scratch 2drop
    compiler-path "expanded.sl" EXPANDED write-scratch "expanded.asm" scratch-path "--crash-handler --emit-asm" build-in
    "expanded.asm" read-scratch
    2dup "l2at" assert-not-contains "l2dw_m" assert-not-contains
end

@timeout 600000
test-each "gdb shows a macro as a frame" ( "" ) ( "--backend nasm" )
    require-binutils require-gdb
    macro-program
    let e en in
        # (step goes in, next over; the frames of nested ones)
        e en "break expanded.sl:21\nrun\nnext\nbt 1\nrun\nbt 1\nstep\nbt\nstep\nbt\nfinish\n" gdb-out
        let o on in
            o on "22\t    puti cr\n#0  main () at " assert-contains
            o on "#0  sq () at " assert-contains
            o on "mac.sl:2\n#1  " assert-contains
            o on "sumsq () at " assert-contains
            o on "#2  " assert-contains
        end
        # (a breakpoint at a macro, and at a line of one, is at each expansion)
        e en "break sq\nbreak mac.sl:3\nrun\nbt" gdb-out
        let o on in
            o on "Breakpoint 1 at 0x" assert-contains
            o on "sq. (4 locations)" assert-contains
            o on "mac.sl:3. (4 locations)" assert-contains
            o on frame-names 3 first "sq main _start" assert-str=
        end
        # (a call alone on its line has code for a breakpoint)
        e en "break expanded.sl:19\nrun\nbt 1" gdb-out
        "expanded.sl:19\n" assert-contains
        # (the word a macro made has the lines of its text)
        e en "break made\nrun" gdb-out "expanded.sl:10\n" assert-contains
    end
end

const LOCALS "import stdlib.sl
macro twice `dup +` emit ;
word leaf
    7 for 1 drop
        dup drop
    end
end
word g
    let s:str n in
        3 for i in
            n i + leaf drop
        end
        with n in n @ drop
            n @ drop
        end
        s puts 1 twice drop
    end
end
word main
    2 for j in
        4 for k in
            9 \"abc\" j k + g
        end
    end
    0
end
"

test-each "gdb's info locals: let, with and named for, in the callers too" ( "" ) ( "--backend nasm" )
    require-gdb
    let fl fn in
        "locals.sl" LOCALS write-scratch 2drop
        compiler-path "locals.sl" scratch-path "locals" scratch-path "--debug " fl fn str_cat build-in
        # (the third turn of g's loop the fifth time, j 1 and k 0)
        "locals" scratch-path "break 5\nrun\ncontinue 100\ninfo locals\nup\ninfo locals\nup\ninfo locals\n" gdb-out
        let o on in
            o on "No locals." assert-contains
            o on "\ni = 2\nn = 1\ns = {len = 3, ptr = 0x" assert-contains
            o on "\nk = 0\nj = 1\n" assert-contains
        end
        # (a with's n hides the let's)
        "locals" scratch-path "break 14\nrun\ninfo locals\n" gdb-out
        "\nn = 9\ns = {len = 3, ptr = 0x" assert-contains
    end
end

test "a defer that a ret in a foreach runs does not see the loop's locals"
    # (their names are hidden there: the compiler read past them)
    "deferred.sl" "import stdlib.sl
import arr.sl
word f
    let l in
        defer 1 puti end
        l foreach i in 5 if ret end end
    end
end
word main 0 end
" write-scratch 2drop
    compiler-path "deferred.sl" scratch-path "deferred" scratch-path "--debug" build-in
end

const FIELDS "import stdlib.sl
import float.sl
struct P field x 8 field y i32 end
struct Q field p P field tags u8 4 field next Q* field w f64 end
word f
    let q:Q r:float in
        q.p.x@ drop
    end
end
word main
    Q.size alloc as Q
    let q:Q in
        q 5 Q.p.x! -7 q.p.y! q q.next! 1.5 q.w! q 2.5 f
    end
    0
end
"

test-each "gdb prints a struct a local has the address of" ( "" ) ( "--backend nasm" )
    require-gdb
    let fl fn in
        "fields.sl" FIELDS write-scratch 2drop
        compiler-path "fields.sl" scratch-path "fields" scratch-path "--debug " fl fn str_cat build-in
        # (one place at line 7: the words of the structs' fields have no line)
        "fields" scratch-path "break 7\nrun\nprint *q->next\nprint r\nstep\n" gdb-out
        let o on in
            o on "Breakpoint 1, f () at " assert-contains
            o on "$1 = {p = {x = 5, y = -7}, tags = " assert-contains
            o on ", w = 1.5}\n$2 = 2.5\n" assert-contains
            o on "\n8\t    end\n" assert-contains
        end
    end
end

const TYPED "import stdlib.sl
import enum.sl
enum Color red green 5 blue end
bits Perm r w x end
variant Shape case dot case rect w:int h:float c:Color end
struct T field c Color field pay 5 field q char* end
word f
    let c:Color m:Perm s:Shape t:T in
        c drop
    end
end
word main
    T.size alloc as T let t:T in
        t T.size memzero Color.blue t.c! \"zero\" drop t.q!
        Color.green Perm.r Perm.x bor as Perm 2 2.5 Color.red Shape.rect t f
    end
    0
end
"

test-each "gdb has the names of enums and bits, and a variant's case" ( "" ) ( "-O3" ) ( "--backend nasm" )
    require-gdb
    let fl fn in
        "typed.sl" TYPED write-scratch 2drop
        compiler-path "typed.sl" scratch-path "typed" scratch-path "--debug " fl fn str_cat build-in
        "typed" scratch-path "break 9\nrun\nprint c\nprint m\nprint *s\nprint t->c\nprint sizeof(t->pay)\nprint t->q\n" gdb-out
        let o on in
            o on "$1 = green\n$2 = (r | x)\n$3 = {tag = 1, rect = {w = 2, h = 2.5, c = red}}\n$4 = blue\n$5 = 5\n$6 = 0x" assert-contains
            o on " \"zero\"\n" assert-contains
        end
    end
end
