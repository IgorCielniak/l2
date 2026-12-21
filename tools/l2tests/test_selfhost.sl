# The self-hosted compilers in selfhost/ compile themselves.
#
# selfhost/l2s_min.sl (the smallest: definitions, :asm, if/else, while,
# integers, strings; source on stdin) and selfhost/l2s.sl (the whole
# language; the source file named):
#
# * stage 0 (built by build/l2c with its own assembler) compiles the
#   compiler to stage 1, stage 1 compiles it again, and the two assembly
#   texts are the same;
# * stage 0 built by l2c at -O0..-O3 writes the same text as well;
# * programs compiled by stage 1 run as l2c builds them
#   (selfhost/tests/features.sl for l2s);
# * errors name the file and the line, and exit with status 1;
# * l2s compiles selfhost/hello.sl with the repository's stdlib, every
#   test program of tests/, extra_tests/ and examples/ it takes prints what
#   the test expects, and its options, diagnostics, optimizer, events,
#   tools and library do as l2c's.
#
# The reference is always build/l2c (whatever L2_TARGET or L2C name: the
# same checks run in both matrices).  Each bootstrap is built once, by the
# before-all of its suite, in the runner's scratch directory
# (build/l2tests/scratch/RUNNER/RUNNER/boot-min and boot-l2s): the tests'
# processes inherit where it is; stage 1 is never written over
# selfhost/l2s.  The long loops of the Python test are split into tests
# that run at once (shards: the suite's programs, whose count of passes
# programs-total adds up after the suite, --emit-tokens, --emit-ir, the
# compile error suite).  The eval library test builds l2s's library with
# tools/build_libl2s.sh into its own scratch directory (L2S_OUT), not
# build/.  Needs build/l2c, nasm and ld (else the tests are skipped).
#
#   build/l2c tools/l2tests/test_selfhost.sl -o build/l2tests/test_selfhost
#   build/l2tests/test_selfhost -j 2
#   L2_TARGET=l2s L2C=$PWD/selfhost/l2s tools/l2tests/run.sh tools/l2tests/test_selfhost.sl -- -j 2

import ./support.sl
import json.sl
import regex.sl
import dyn_arr.sl
import set.sl

# ---------------------------------------------------------------------------
#  Commands
# ---------------------------------------------------------------------------

#cmd-in [*, dir, dir_len, prog | prog_len] -> [* | cmd]
# PROG run in DIR as support.sl runs a command (env(1), NO_COLOR=1), with
# L2_ROOT set to the root: the stages live far from selfhost/ and take this
# checkout's stdlib, as selfhost/l2s finds it by looking up from its own
# directory.
word cmd-in _sup_command "L2_ROOT" root cmd_env end

#ref-path [*] -> [*, addr | len]
# build/l2c, the reference (whatever the target), as an absolute path.
word ref-path "build/l2c" root-path end

#ref-in [*, dir | dir_len] -> [* | cmd]
# build/l2c run in DIR.
word ref-in ref-path cmd-in end

#own [* | cmd] -> [* | cmd]
# Adds -I ROOT -I ROOT/stdlib (l2s's include directories for a program
# outside the root).
word own "-I" cmd_arg root cmd_arg "-I" cmd_arg "stdlib" root-path cmd_arg end

#ran-ok [*] -> [*]
# Ends the test, with its stderr, unless the last run exited with 0.
word ran-ok
    code 0 == if ret end
    "exit " code int>s str_cat ":\n" str_cat err str_cat out str_cat fail-test
end

#rep-all [*] -> [*, addr | len]
# The last run's status, stdout and stderr in one text (a new string), to
# compare two runs.
word rep-all
    "exit " rc int>s str_cat "\n--- stdout\n" str_cat out str_cat "--- stderr\n" str_cat err str_cat
end

#rep-err [*] -> [*, addr | len]
# The last run's status and stderr in one text.
word rep-err "exit " rc int>s str_cat "\n--- stderr\n" str_cat err str_cat end

#rep-out [*] -> [*, addr | len]
# The last run's status and stdout in one text.
word rep-out "exit " rc int>s str_cat "\n--- stdout\n" str_cat out str_cat end

#labelled [*, label, label_len, text | text_len] -> [*, addr | len]
# "LABEL\n" before the text: a comparison in a loop names its case.
word labelled 2swap "\n" str_cat 2swap str_cat end

#same [*, label, label_len, actual, actual_len, expected | expected_len] -> [*]
# assert-str= of the two texts, each after the label; when they differ,
# a first failure names the case (a long diff may not show the label).
word same
    with l ln a an e en in
        a @ an @ e @ en @ streq not if
            "differs: " l @ ln @ str_cat "differs: (none)" assert-str=
        end
        l @ ln @ a @ an @ labelled l @ ln @ e @ en @ labelled assert-str=
    end
end

#vs [*, expected, expected_len, label, label_len, actual | actual_len] -> [*]
# same, with the expected text first (it was there before the label and
# the actual one).
word vs
    with e en l ln a an in l @ ln @ a @ an @ e @ en @ same end
end

#semi-args [*, cmd, addr | len] -> [* | cmd]
# Adds the parts of the text between semicolons as arguments (for
# arguments with spaces).
word semi-args
    59 split_char
    with cmd sl in
        sl @ strlist_len for
            sl @ sl @ strlist_len r@ - strlist_get
            dup if cmd @ -rot cmd_arg drop else 2drop end
        end
        cmd @
    end
end

#write-at [*, path, path_len, text | text_len] -> [*]
# Writes the text to the file, making its directory first.
word write-at
    with p pn t tn in
        p @ pn @ path_dir str_copy mkdir_p drop
        p @ pn @ t @ tn @ file_write 0 < if "cannot write " p @ pn @ str_cat fail-test end
    end
end

#read-at [*, path | path_len] -> [*, addr | len]
# The file's contents ("" when it cannot be read).
word read-at file_read not if 2drop "" end end

#shell [*, dir, dir_len, script | script_len] -> [*]
# Runs the sh script in DIR (for cp, ln and the like); the test fails when
# it fails.
word shell
    with d dn s sn in
        d @ dn @ "sh" cmd-in "-c" cmd_arg s @ sn @ cmd_arg run
        code if "sh -c " s @ sn @ str_cat " failed:\n" str_cat err str_cat fail-test end
    end
end

#q [*, addr | len] -> [*, addr | len]
# The text quoted for sh.
word q shell_quote end

#line-list [*, addr | len] -> [* | sl]
# The text's lines (as Python's splitlines: no empty last line).
word line-list
    dup 0 == if 2drop strlist_new ret end
    2dup + 1 - c@ 10 == if 1 - end
    lines
end

#joined [* | sl] -> [*, addr | len]
# The list's strings, a line each (a new string).
word joined
    with sl in
        256 strbuf_new
        sl @ strlist_len for
            sl @ sl @ strlist_len r@ - strlist_get strbuf_append 10 strbuf_append_char
        end
        strbuf_detach
    end
end

#sorted-unique [* | sl] -> [* | sl]
# A new list of the strings, sorted, each once (Python's sorted(set(...))).
word sorted-unique
    with sl in
        strlist_new
        sl @ strlist_len for
            sl @ sl @ strlist_len r@ - strlist_get
            2 pick 2 pick 2 pick strlist_has? if 2drop else strlist_push end
        end
        strlist_sort
    end
end

#missing-of [*, a | b] -> [*, addr | len]
# The strings of list a that list b lacks, a line each (to show what a
# subset check missed).
word missing-of
    with a b in
        strlist_new
        a @ strlist_len for
            a @ a @ strlist_len r@ - strlist_get
            b @ 2 pick 2 pick strlist_has? if 2drop else strlist_push end
        end
        joined
    end
end

# ---------------------------------------------------------------------------
#  The bootstraps
# ---------------------------------------------------------------------------

global g_min_dir
global g_min_dirn
global g_min_fail
global g_min_failn
global g_l2s_dir
global g_l2s_dirn
global g_l2s_fail
global g_l2s_failn

#tools-ok? [*] -> [* | flag]
# Whether build/l2c, nasm and ld are there.
word tools-ok? ref-path exists? "nasm" have? and "ld" have? and end

#need-tools [*] -> [*]
# Skips the test without build/l2c, nasm or ld (as the Python test did,
# whatever L2_REQUIRE_TARGET says: the reference is not the target).
word need-tools tools-ok? not if "needs build/l2c, nasm and ld" skip-test end end

#assemble-in [*, dir, dir_len, asm, asm_len, name, name_len, objects | libs] -> [*, path, path_len | status]
# Writes the assembly to DIR/NAME.asm, assembles it with nasm and links it
# with ld into DIR/NAME, with the objects (a list of paths, or 0); a
# program that calls C functions (its text has "\nextern ") is linked
# with libc, libm and the libs (a list of ld options, or 0).  The
# program's path and 0, or 1 when nasm failed, 2 when ld did (err says
# why).
word assemble-in
    with d dn a an nm nmn objs libs in
        d @ dn @ nm @ nmn @ path_join
        with p pn in
            p @ pn @ ".asm" str_cat a @ an @ write-at
            d @ dn @ "nasm" cmd-in "-f" cmd_arg "elf64" cmd_arg p @ pn @ ".asm" str_cat cmd_arg
            "-o" cmd_arg p @ pn @ ".o" str_cat cmd_arg run
            code if p @ pn @ 1 ret end
            d @ dn @ "ld" cmd-in p @ pn @ ".o" str_cat cmd_arg
            objs @ if
                objs @ strlist_len for objs @ objs @ strlist_len r@ - strlist_get cmd_arg end
            end
            "-o" cmd_arg p @ pn @ cmd_arg
            a @ an @ "\nextern " contains? if
                "-dynamic-linker" cmd_arg "/lib64/ld-linux-x86-64.so.2" cmd_arg "-lc" cmd_arg "-lm" cmd_arg
                libs @ if
                    libs @ strlist_len for libs @ libs @ strlist_len r@ - strlist_get cmd_arg end
                end
            end
            run
            p @ pn @ code if 2 else 0 end
        end
    end
end

#link [*, asm, asm_len, name | name_len] -> [*, path | path_len]
# The assembly assembled and linked in the scratch directory (assemble-in):
# the program's path; the test fails when nasm or ld fails.
word link
    with a an nm nmn in
        scratch a @ an @ nm @ nmn @ 0 0 assemble-in
        dup if drop 2drop "building " nm @ nmn @ str_cat " failed:\n" str_cat err str_cat fail-test 0 0 0 end
        drop
    end
end

#compile-file [*, compiler, compiler_len, source, source_len | by_path] -> [*]
# Runs the compiler on the source file (an absolute path): l2s by path,
# from the file's directory, its assembly on stdout (--emit-asm -o -);
# l2s_min with the file's text on stdin.  code, out and err give what it
# did.
word compile-file
    with c cn s sn bp in
        bp @ if
            s @ sn @ path_dir c @ cn @ cmd-in "--emit-asm" cmd_arg "-o" cmd_arg "-" cmd_arg
            s @ sn @ path_base cmd_arg
        else
            scratch c @ cn @ cmd-in s @ sn @ read-at cmd_stdin
        end
        300000 cmd_timeout run
    end
end

#compile-text [*, compiler, compiler_len, text, text_len | by_path] -> [*]
# Runs the compiler on the text (stdin), its assembly on stdout (l2s
# asked for it: it builds the program by default).
word compile-text
    with c cn t tn bp in
        scratch c @ cn @ cmd-in
        bp @ if "--emit-asm" cmd_arg "-o" cmd_arg "-" cmd_arg end
        t @ tn @ cmd_stdin 300000 cmd_timeout run
    end
end

#bootstrap [*, source, source_len, dir, dir_len | by_path] -> [*, msg | msg_len]
# Builds, in DIR: stage 0 of the compiler SOURCE (a path from the root)
# by build/l2c with its own assembler (nasm takes many minutes on l2s.sl's
# assembly), stage 1's assembly by stage 0 (stage1.asm), and stage 1 (by
# stage 0 itself for l2s, which builds programs; from that assembly with
# nasm and ld for l2s_min).  "" when it went well, else what failed.
word bootstrap
    with s sn d dn bp in
        d @ dn @ mkdir_p drop
        s @ sn @ root-path
        with src srcn in
            root ref-in src @ srcn @ cmd_arg "--no-cache" cmd_arg "--backend" cmd_arg "native" cmd_arg
            "-o" cmd_arg d @ dn @ "stage0" path_join cmd_arg
            "--temp-dir" cmd_arg d @ dn @ "tmp_stage0" path_join cmd_arg run
            code if "build/l2c " s @ sn @ str_cat " failed:\n" str_cat err str_cat ret end
            d @ dn @ "stage0" path_join src @ srcn @ bp @ compile-file
            code if "stage 0 failed on " s @ sn @ str_cat ":\n" str_cat err str_cat ret end
            d @ dn @ "stage1.asm" path_join out file_write drop
            bp @ if
                src @ srcn @ path_dir d @ dn @ "stage0" path_join cmd-in
                src @ srcn @ path_base cmd_arg "-o" cmd_arg d @ dn @ "stage1" path_join cmd_arg
                "--temp-dir" cmd_arg d @ dn @ "tmp_stage1" path_join cmd_arg 600000 cmd_timeout run
                code if "stage 0 did not build stage 1:\n" err str_cat ret end
            else
                d @ dn @ out "stage1" 0 0 assemble-in nip nip
                if "stage 1 did not assemble:\n" err str_cat ret end
            end
            ""
        end
    end
end

#boot-min [*] -> [*]
# The bootstrap of selfhost/l2s_min.sl, once (before-all: in the runner).
word boot-min
    g_min_dir @ if ret end
    tools-ok? not if ret end
    "boot-min" scratch-path
    with d dn in
        g_min_dir d @ ! g_min_dirn dn @ !
        "selfhost/l2s_min.sl" d @ dn @ 0 bootstrap
        g_min_failn swap ! g_min_fail swap !
    end
end

#boot-l2s [*] -> [*]
# The bootstrap of selfhost/l2s.sl, once (before-all: in the runner).
word boot-l2s
    g_l2s_dir @ if ret end
    tools-ok? not if ret end
    "boot-l2s" scratch-path
    with d dn in
        g_l2s_dir d @ ! g_l2s_dirn dn @ !
        "selfhost/l2s.sl" d @ dn @ 1 bootstrap
        g_l2s_failn swap ! g_l2s_fail swap !
    end
end

#need-boot [*, dir, fail | fail_len] -> [*]
# Skips the test without the tools; fails it when its bootstrap failed.
word need-boot
    with d f fn in
        need-tools
        d @ 0 == if "the bootstrap did not run (its suite's before-all)" fail-test end
        fn @ if "the bootstrap failed: " f @ fn @ str_cat fail-test end
    end
end

#need-min [*] -> [*]
# need-boot for l2s_min.
word need-min g_min_dir @ g_min_fail @ g_min_failn @ need-boot end

#need-l2s [*] -> [*]
# need-boot for l2s.
word need-l2s g_l2s_dir @ g_l2s_fail @ g_l2s_failn @ need-boot end

#min-s1 [*] -> [*, addr | len]
# l2s_min's stage 1.
word min-s1 g_min_dir @ g_min_dirn @ "stage1" path_join end

#s1 [*] -> [*, addr | len]
# l2s's stage 1.
word s1 g_l2s_dir @ g_l2s_dirn @ "stage1" path_join end

#s1-in [*, dir | dir_len] -> [* | cmd]
# l2s's stage 1 run in DIR.
word s1-in s1 cmd-in end

#s1-own-in [*, dir | dir_len] -> [* | cmd]
# l2s's stage 1 run in DIR, with -I ROOT -I ROOT/stdlib.
word s1-own-in s1-in own end

#boot-asm [*, dir | dir_len] -> [*, addr | len]
# The bootstrap's stage 1 assembly.
word boot-asm "stage1.asm" path_join read-at end

#build-ref [*, source, source_len, out, out_len, flags | flags_len] -> [*]
# build/l2c builds the source (an absolute path) into OUT from the root,
# with --no-cache and the flags (split at spaces), its intermediate files
# in a directory of their own (OUT_tmp); the test fails when it fails.
word build-ref
    with s sn o on f fn in
        root ref-in s @ sn @ cmd_arg "--no-cache" cmd_arg f @ fn @ args
        "-o" cmd_arg o @ on @ cmd_arg "--temp-dir" cmd_arg o @ on @ "_tmp" str_cat cmd_arg run
        code if "build/l2c " s @ sn @ str_cat " failed:\n" str_cat err str_cat fail-test end
    end
end

#run-both [*, source, source_len, args, args_len, compiler, compiler_len | by_path] -> [*, out, out_len | rc]
# The program built by l2c and by the stage 1 compiler run with the
# arguments (split at spaces), from the root: the same stdout and status.
# The stage 1 program's stdout and status.
word run-both
    with s sn a an c cn bp in
        s @ sn @ s @ sn @ path_stem "_l2c" str_cat scratch-path "" build-ref
        root s @ sn @ path_stem "_l2c" str_cat scratch-path cmd-in a @ an @ args run
        rep-out
        with expected expectedn in
            c @ cn @ s @ sn @ bp @ compile-file ran-ok
            out s @ sn @ path_stem link
            with p pn in root p @ pn @ cmd-in a @ an @ args run end
            rep-out expected @ expectedn @ assert-str=
            out rc
        end
    end
end

# ---------------------------------------------------------------------------
#  selfhost/l2s_min.sl
# ---------------------------------------------------------------------------

#min-sample [*] -> [*, addr | len]
# A program in l2s_min's language: its own :asm primitives, recursion, a
# while loop, a string holding a #, and an exit status.
word min-sample
    ":asm dup { mov rax, [r12]
 sub r12, 8
 mov [r12], rax } ;
:asm drop { add r12, 8 } ;
:asm swap { mov rax, [r12]
 mov rbx, [r12 + 8]
 mov [r12], rbx
 mov [r12 + 8], rax } ;
:asm over { mov rax, [r12 + 8]
 sub r12, 8
 mov [r12], rax } ;
:asm + { mov rax, [r12]
 add r12, 8
 add [r12], rax } ;
:asm - { mov rax, [r12]
 add r12, 8
 sub [r12], rax } ;
:asm * { mov rax, [r12]
 add r12, 8
 imul rax, [r12]
 mov [r12], rax } ;
:asm < { mov rax, [r12]
 add r12, 8
 cmp [r12], rax
 setl al
 movzx eax, al
 mov [r12], rax } ;
:asm type { mov rsi, [r12 + 8]
 mov rdx, [r12]
 add r12, 16
 mov eax, 1
 mov edi, 1
 syscall } ;
:asm emit { mov rax, [r12]
 mov [rsp - 8], al
 lea rsi, [rsp - 8]
 add r12, 8
 mov eax, 1
 mov edi, 1
 mov edx, 1
 syscall } ;

# n -- n!
word fact
    dup 2 < if
        drop 1
    else
        dup 1 - fact *
    end
end

# a digit for each of 0..n-1
word digits
    0
    while over over swap < do
        dup 48 + emit
        1 +
    end
    drop drop
end

word main
    \"five! is \" type
    5 fact 120 - if \"wrong\" else \"120\" end type 10 emit
    7 digits 10 emit
    \"# not a comment\" type 10 emit
    -3 10 +
end
"
end

suite "min"

before-all boot-min end

@timeout 300000
#vars-cells [*, seen, dups, addr | len] -> [*]
# The l2s_vars cells the text's inline :asm words name (`inline :asm NAME
# { lea rax, [rel l2s_vars + 0xN]`) added to seen; the line of one at the
# place of another added to dups.
word vars-cells
    with seen dups a n in
        0
        with i in
            begin
                a @ i @ + n @ i @ - "\ninline :asm " index_of
                dup 0 < if drop break end
                i @ + 1 + i swap !
                a @ i @ + n @ i @ - "\n" index_of dup 0 < if drop n @ i @ - end
                with ll in
                    a @ i @ + ll @ "{ lea rax, [rel l2s_vars + 0x" index_of
                    dup 0 >= if
                        i @ + 29 + 0
                        with p v in
                            while a @ p @ + c@ hex_digit_value dup 0 >= do v v @ 16 * rot + ! p p @ 1 + ! end drop
                            # (text-floor is libl2s's m-nwords on purpose)
                            seen @ v @ iset_add nip not
                            a @ i @ + ll @ "inline :asm m-nwords " starts_with? not and if
                                dups @ a @ i @ + ll @ strbuf_append "\n" strbuf_append drop
                            end
                        end
                    else
                        drop
                    end
                    i i @ ll @ + !
                end
            again
        end
    end
end

#vars-file [*, seen, dups, path | len] -> [*]
# vars-cells of the file under the tree.
word vars-file
    root-path file_read not if 2drop "" "" str_cat end
    with seen dups a n in
        seen @ dups @ a @ n @ vars-cells
        a @ n @ str_free
    end
end

test "l2s_vars: each cell of the compiler's sources at a place of its own"
    4096 iset_new 256 strbuf_new
    with seen dups in
        seen @ dups @ "selfhost/l2s.sl" vars-file
        seen @ dups @ "selfhost/l2s_ssa.sl" vars-file
        seen @ dups @ "selfhost/libl2s.sl" vars-file
        dups @ strbuf_str "" assert-str=
        # (and some there: the pattern still finds them)
        seen @ iset_len 100 > assert-true
    end
end

test "fixed point"
    need-min
    min-s1 "selfhost/l2s_min.sl" root-path 0 compile-file ran-ok
    out g_min_dir @ g_min_dirn @ boot-asm assert-str=
end

@timeout 300000
test-each "stage 0 builds agree" ( "-O0" ) ( "-O1" ) ( "-O2" ) ( "-O3" )
    need-min
    with lv lvn in
        "selfhost/l2s_min.sl" root-path
        "stage0" lv @ lvn @ "-" "_" replace str_cat scratch-path
        with s sn o on in
            s @ sn @ o @ on @ lv @ lvn @ " --backend native" str_cat build-ref
            o @ on @ s @ sn @ 0 compile-file
            out g_min_dir @ g_min_dirn @ boot-asm assert-str=
        end
    end
end

@timeout 300000
test "a sample program"
    need-min
    "sample.sl" min-sample write-scratch "" min-s1 0 run-both
    7 assert=
    "five! is 120\n0123456\n# not a comment\n" assert-str=
end

@timeout 300000
test-each "errors" ( "word main frob end\n" "l2s: unknown word: frob\n" )
    ( ":asm nop { } ;\n" "l2s: unknown word: main\n" )
    need-min
    with t tn m mn in
        "err.sl" t @ tn @ write-scratch min-s1 2swap 0 compile-file
        rep-err "exit 1\n--- stderr\n" m @ mn @ str_cat assert-str=
    end
end

end-suite

# ---------------------------------------------------------------------------
#  Text, files and JSON
# ---------------------------------------------------------------------------

#drop-front [*, addr, len | k] -> [*, addr | len]
# The string without its first k bytes (a slice).
word drop-front with a n k in a @ k @ + n @ k @ - end end

#rel [*, path | path_len] -> [*, addr | len]
# The absolute path relative to the root (a slice).
word rel root nip 1 + drop-front end

#rstrip-nl [*, addr | len] -> [*, addr | len]
# The string without the newlines at its end.
word rstrip-nl while dup 0 > if 2dup + 1 - c@ 10 == else 0 end do 1 - end end

#strip-nl [*, addr | len] -> [*, addr | len]
# The string without newlines at either end.
word strip-nl
    while dup 0 > if over c@ 10 == else 0 end do 1 drop-front end
    rstrip-nl
end

#norm [*, addr | len] -> [*, addr | len]
# The text with \r\n read as \n and no newlines at its end (a new string),
# as the Python test compared outputs.
word norm "\r\n" "\n" replace rstrip-nl end

#one-of? [*, addr, len, words | words_len] -> [* | flag]
# Whether the string is one of the words (split at spaces; the list freed:
# a list is a page of its own, and clean asks for each key of each event).
word one-of?
    32 split_char
    with a n sl in
        0 sl @ strlist_len upto sl @ swap strlist_get a @ n @ streq or end
        sl @ strlist_free
    end
end

#re-search? [*, text, text_len, pattern, pattern_len | flags] -> [* | flag]
# Whether the regular expression (regex.sl's, Python's syntax) matches
# somewhere in the text.
word re-search?
    regex_compile dup 0 == if nip nip ret end
    with re in re @ -rot regex_search re @ regex_free end
end

#group [*, re, text | g] -> [*, addr | len]
# Group g of the regex's last match in the text ("" when it did not take
# part).
word group
    with re t g in
        re @ g @ regex_group over 0 < if 2drop "" ret end
        over - swap t @ + swap
    end
end

#find-all [*, text, text_len, pattern, pattern_len, flags | g] -> [* | sl]
# Group g of each match of the pattern in the text, in order (as
# re.findall).
word find-all
    with t tn p pn f g in
        strlist_new
        p @ pn @ f @ regex_compile
        dup 0 == if drop ret end
        0
        with re pos in
            while pos @ tn @ <= if re @ t @ tn @ pos @ regex_search_from else 0 end do
                re @ t @ g @ group strlist_push
                re @ 0 regex_group
                with ms me in
                    me @ ms @ == if me @ 1 + else me @ end pos swap !
                end
            end
            re @ regex_free
        end
    end
end

#re-replace [*, text, text_len, pattern, pattern_len, flags, repl | repl_len] -> [*, addr | len]
# The text with every match of the pattern replaced (regex_replace: \1 and
# \g<1> for a group), as re.sub.
word re-replace
    with t tn p pn f r rn in
        p @ pn @ f @ regex_compile
        dup 0 == if drop "bad pattern " p @ pn @ str_cat fail-test "" ret end
        with re in
            re @ t @ tn @ r @ rn @ regex_replace
            re @ regex_free
        end
    end
end

#read-json [*, path | path_len] -> [* | node]
# The file's JSON, or an empty object when there is none.
word read-json
    file_read if json_parse else 2drop 0 end
    dup 0 == if drop json_new_object end
end

#truthy? [* | node] -> [* | flag]
# Whether the JSON value (0: none) is true as Python sees it.
word truthy?
    dup 0 == if ret end
    dup json_type match
        [JSON_NULL] => drop 0
        [JSON_BOOL] => json_bool
        [JSON_INT] => json_int 0 !=
        [JSON_STRING] => json_str nip 0 !=
        [_] => json_len 0 !=
    end
end

#int-of [*, node, key, key_len | default] -> [* | n]
# The object's integer member, or the default when it has none.
word int-of
    with n k kn d in
        n @ k @ kn @ json_get dup if json_int else drop d @ end
    end
end

#add-list [*, cmd | sl] -> [* | cmd]
# Adds the list's strings (0: none) as arguments.
word add-list
    dup 0 == if drop ret end
    with sl in
        sl @ strlist_len upto sl @ swap strlist_get cmd_arg end
    end
end

#add-json-args [*, cmd | node] -> [* | cmd]
# Adds the strings of the JSON array (0: none) as arguments.
word add-json-args
    dup 0 == if drop ret end
    with a in
        a @ json_len upto a @ swap json_at json_str cmd_arg end
    end
end

global g_walk_sl
global g_walk_sfx
global g_walk_sfxn

#__collect [*, path, path_len | type] -> [*]
# walk's callback: keeps a file whose name ends with the suffix and whose
# path from the root has no directory named build.
word __collect
    with p pn t in
        t @ DT_DIR == if ret end
        p @ pn @ g_walk_sfx @ g_walk_sfxn @ ends_with? not if ret end
        p @ pn @ root nip drop-front "/build/" contains? if ret end
        g_walk_sl @ p @ pn @ str_copy strlist_push g_walk_sl swap !
    end
end

#files-under [*, dir, dir_len, suffix | suffix_len] -> [* | sl]
# The files under DIR (a path from the root, at any depth; none under a
# directory named build) whose names end with the suffix: absolute paths,
# sorted (Path.rglob).
word files-under
    with d dn x xn in
        strlist_new g_walk_sl swap !
        g_walk_sfx x @ ! g_walk_sfxn xn @ !
        d @ dn @ root-path &__collect walk drop
        g_walk_sl @ strlist_sort
    end
end

#files-in [*, dir, dir_len, suffix | suffix_len] -> [* | sl]
# The files of DIR itself (a path from the root) whose names end with the
# suffix: absolute paths, sorted (Path.glob).
word files-in
    with d dn x xn in
        strlist_new
        d @ dn @ root-path listdir
        dup 0 < if drop ret end
        with dl in
            dl @ dl_len upto
                dl @ swap dl_name
                2dup x @ xn @ ends_with? if
                    d @ dn @ root-path 2swap path_join strlist_push
                else 2drop end
            end
        end
        strlist_sort
    end
end

#__tree [*, sl, dir, dir_len, prefix | prefix_len] -> [* | sl]
# Adds the paths under DIR, PREFIX before each, to the list.
word __tree
    with sl d dn p pn in
        d @ dn @ listdir
        dup 0 < if drop sl @ ret end
        with dl in
            dl @ dl_len upto
                dl @ swap dl_name
                with e en in
                    p @ pn @ e @ en @ str_cat
                    with r rn in
                        sl @ r @ rn @ strlist_push sl swap !
                        d @ dn @ e @ en @ path_join
                        with j jn in
                            j @ jn @ is_dir? j @ jn @ is_symlink? not and if
                                sl @ j @ jn @ r @ rn @ "/" str_cat __tree sl swap !
                            end
                        end
                    end
                end
            end
        end
        sl @
    end
end

#tree [*, dir | dir_len] -> [* | sl]
# Every file and directory under DIR, relative to it, sorted (as
# sorted(p.relative_to(dir) for p in dir.rglob("*"))).
word tree strlist_new -rot "" __tree strlist_sort end

# ---------------------------------------------------------------------------
#  Test programs (the test runner's way of building and running them)
# ---------------------------------------------------------------------------

#program-options [* | flags] -> [* | sl]
# The options l2s takes from a test's compile_args (a JSON array, or 0):
# -D and --artifact with their values, and the run-time checks and tables;
# the options of l2c's optimizer and cache, which l2s does without, are
# dropped.  0 when another is there (the test is not one l2s builds).
word program-options
    with f in
        strlist_new
        f @ 0 == if ret end
        0
        with sl i in
            while i @ f @ json_len < do
                f @ i @ json_at json_str
                i @ 1 + i swap !
                with a n in
                    a @ n @ "-D --artifact" one-of? i @ f @ json_len < and if
                        sl @ a @ n @ strlist_push f @ i @ json_at json_str strlist_push sl swap !
                        i @ 1 + i swap !
                    else
                        a @ n @ "--check-rstack --check-dstack --stack-guard --crash-handler --source-embed --word-table --c-abi"
                        one-of? if
                            sl @ a @ n @ strlist_push sl swap !
                        else
                            a @ n @ "--no-cache --no-auto-inline --fast-build --no-dce" one-of? not if 0 ret end
                        end
                    end
                end
            end
            sl @
        end
    end
end

#lib-present? [*, name | name_len] -> [* | flag]
# Whether the library a test requires is there, as tools/l2test.sl looks
# for it: libNAME.a or .so in tools/vendor, $L2_KEYSTONE_PATH for
# keystone, or libNAME.so in the system's library directories.
word lib-present?
    with a n in
        "lib" a @ n @ str_cat
        with la ln in
            la @ ln @ ".a" str_cat "tools/vendor" root-path 2swap path_join exists?
            la @ ln @ ".so" str_cat "tools/vendor" root-path 2swap path_join exists? or
            a @ n @ "keystone" streq if
                "L2_KEYSTONE_PATH" getenv if exists? else 2drop 0 end or
            end
            "/usr/lib/x86_64-linux-gnu" la @ ln @ ".so" str_cat path_join exists? or
            "/usr/lib64" la @ ln @ ".so" str_cat path_join exists? or
            "/usr/lib" la @ ln @ ".so" str_cat path_join exists? or
            "/usr/local/lib" la @ ln @ ".so" str_cat path_join exists? or
        end
    end
end

#requires-ok? [* | meta] -> [* | flag]
# Whether every library the test requires is there.
word requires-ok?
    "requires" json_get
    with r in
        1 r @ if r @ json_len upto r @ swap json_at json_str lib-present? and end end
    end
end

#run-built [*, program, program_len, base, base_len | meta] -> [* | result]
# Runs a test's program as the test runner does (from the root, argv[0]
# ./build/NAME, its .args or args, its .stdin, its env, 30 s): 1 when its
# output (or stdout_regex), status and stderr_regex are the expected ones,
# else 2.
word run-built
    with p pn b bn m in
        root "bash" cmd-in "-c" cmd_arg "exec -a \"$0\" \"$@\"" cmd_arg
        "./build/" b @ bn @ path_base str_cat cmd_arg p @ pn @ cmd_arg
        b @ bn @ ".args" str_cat 2dup exists? if
            read-at split_ws add-list
        else
            2drop m @ "args" json_get add-json-args
        end
        b @ bn @ ".stdin" str_cat 2dup exists? if read-at else 2drop "" end cmd_stdin
        m @ "env" json_get
        with e in
            e @ if e @ json_len upto e @ over json_key_at rot e @ swap json_at json_str cmd_env end end
        end
        30000 cmd_timeout run
        out norm
        with a an in
            m @ "stdout_regex" json_get
            dup if
                json_str a @ an @ 2swap 0 re-search?
            else
                drop a @ an @ b @ bn @ ".expected" str_cat read-at norm streq
            end
            rc m @ "expected_exit" 0 int-of == and
            m @ "stderr_regex" json_get dup if json_str err 2swap 0 re-search? and else drop end
            if 1 else 2 end
        end
    end
end

#external-caller [*, source, source_len, base, base_len, meta | options] -> [* | result]
# A shared library stage 1 builds (and its C header beside it), called by
# the test's C program, as the test runner builds them: 1 when the program
# prints what the test expects, else 2.
word external-caller
    with s sn b bn m opts in
        m @ "binary" json_get json_str scratch-path
        with lib libn in
            root s1-in opts @ add-list "-o" cmd_arg lib @ libn @ cmd_arg s @ sn @ rel cmd_arg
            60000 cmd_timeout run ran-ok
            lib @ libn @ path_stem 2dup "lib" starts_with? if 3 drop-front end
            with nm nmn in
                scratch "cc" cmd-in "-O2" cmd_arg "-I" cmd_arg scratch cmd_arg
                s @ sn @ path_dir m @ "external_caller" json_get json_str path_join cmd_arg
                "-L" cmd_arg scratch cmd_arg "-l" nm @ nmn @ str_cat cmd_arg
                "-Wl,-rpath," scratch str_cat cmd_arg "-o" cmd_arg "caller" scratch-path cmd_arg run ran-ok
            end
            scratch "caller" scratch-path cmd-in 30000 cmd_timeout run
            rc m @ "expected_exit" 0 int-of ==
            out norm b @ bn @ ".expected" str_cat read-at norm streq and
            if 1 else 2 end
        end
    end
end

#run-program [*, source, source_len, base, base_len, meta | options] -> [* | result]
# Builds the test's program with stage 1 (its assembly, then nasm and ld
# with its C fixture, libl2 and its libraries, as the test runner links
# it) and runs it (run-built); 0 when stage 1 or ld refuses it, or libl2
# is not built.
word run-program
    with s sn b bn m opts in
        root s1-in "--emit-asm" cmd_arg "-o" cmd_arg "-" cmd_arg opts @ add-list s @ sn @ rel cmd_arg
        60000 cmd_timeout run
        code if 0 ret end
        out strlist_new strlist_new
        with asm asmn objs libs in
            b @ bn @ ".c" str_cat
            with c cn in
                c @ cn @ exists? if
                    scratch "cc" cmd-in "-O2" cmd_arg "-fno-stack-protector" cmd_arg "-c" cmd_arg c @ cn @ cmd_arg
                    "-o" cmd_arg "fixture.o" scratch-path cmd_arg run ran-ok
                    objs @ "fixture.o" scratch-path strlist_push objs swap !
                end
            end
            m @ "use_l2" json_get dup 0 == if drop m @ "use_l2eval" json_get end truthy? if
                "build/libl2.a" root-path exists? not if 0 ret end
                objs @ "build/libl2.a" root-path strlist_push objs swap !
            end
            m @ "libs" json_get
            with ls in
                ls @ if
                    ls @ json_len upto
                        ls @ swap json_at json_str
                        with l ln in
                            l @ ln @ "/" contains? if
                                l @ ln @ root-path
                                objs @ 2 pick 2 pick strlist_has? if 2drop else objs @ -rot strlist_push objs swap ! end
                            else
                                l @ ln @ "libc.so.6 libm.so.6 c m" one-of? not if
                                    libs @ l @ ln @ "lib" starts_with? if "-l:" else "-l" end l @ ln @ str_cat
                                    strlist_push libs swap !
                                end
                            end
                        end
                    end
                end
            end
            scratch asm @ asmn @ "suite" objs @ libs @ assemble-in
            with p pn st in
                st @ 1 == if "nasm failed on " s @ sn @ rel str_cat ":\n" str_cat err str_cat fail-test end
                st @ 2 == if
                    asm @ asmn @ "\nextern " contains? not if
                        "ld failed on " s @ sn @ rel str_cat ":\n" str_cat err str_cat fail-test
                    end
                    0 ret
                end
                p @ pn @ b @ bn @ m @ run-built
            end
        end
    end
end

#check-program [*, source | source_len] -> [* | result]
# A test program (an absolute path) built by stage 1 and run as the test
# runner does: 0 when it is not one l2s builds (no expected output, a
# compile error or compile-only test, a Python module it requires
# missing, a compile flag of l2c's own, stage 1 or ld refusing it), 1 when
# it prints what it expects, 2 when it does not.
word check-program
    with s sn in
        s @ sn @ ".sl" strip_suffix drop
        with b bn in
            b @ bn @ ".expected" str_cat exists? not if 0 ret end
            b @ bn @ ".meta.json" str_cat read-json
            with m in
                m @ "expect_compile_error" json_get m @ "compile_only" json_get or if 0 ret end
                m @ requires-ok? not if 0 ret end
                m @ "compile_args" json_get program-options
                dup 0 == if ret end
                with opts in
                    m @ "external_caller" json_get if
                        s @ sn @ b @ bn @ m @ opts @ external-caller
                    else
                        s @ sn @ b @ bn @ m @ opts @ run-program
                    end
                end
            end
        end
    end
end

#program-sources [*] -> [* | sl]
# The programs of tests/ (at any depth), extra_tests/ and examples/.
word program-sources
    "tests" ".sl" files-under
    "extra_tests" ".sl" files-in strlist_extend
    "examples" ".sl" files-in strlist_extend
end

# How many of the programs the four shards together must pass.
const PASSING 333
const SHARDS 4

#programs-total [*] -> [*]
# after-all: the shards' counts of passing programs (written to the
# bootstrap's directory) add up to PASSING at least, when every shard ran.
word programs-total
    g_l2s_dir @ 0 == if ret end
    0 1
    with sum all in
        SHARDS upto
            with i in
                g_l2s_dir @ g_l2s_dirn @ "programs-" i @ int>s str_cat path_join
                2dup exists? if read-at parse_int drop sum @ + sum swap ! else 2drop 0 all swap ! end
            end
        end
        all @ if sum @ PASSING assert>= end
    end
end

# ---------------------------------------------------------------------------
#  Documentation examples (test.py's: the l2 blocks of README.md and docs/
#  with an ```output block after them)
# ---------------------------------------------------------------------------

global g_doc_texts
global g_doc_outs

#looks-like-l2? [*, addr | len] -> [* | flag]
# test.py's _looks_like_l2_example: a keyword of L2, no <placeholder>,
# not a shell command.
word looks-like-l2?
    trim
    with a n in
        n @ 0 == if 0 ret end
        a @ n @ "<[A-Za-z_][^>\\n]*>" 0 re-search? if 0 ret end
        a @ n @ "$" starts_with? a @ n @ "python " starts_with? or a @ n @ "python3 " starts_with? or
        a @ n @ "cc " starts_with? or a @ n @ "./" starts_with? or if 0 ret end
        a @ n @ "\\b(word|macro|:asm|:py|compile-time|compile-only|runtime|runtime-only|extern|import|struct|cstruct)\\b" 0 re-search?
    end
end

#doc-source [*, addr | len] -> [*, addr, len | ok]
# test.py's _normalize_doc_example_source: the example as a program (an
# import of the standard library before it when it has none), or 0 0 0.
word doc-source
    dedent trim
    2dup looks-like-l2? not if 2drop 0 0 0 ret end
    lines 256 strbuf_new
    with sl sb in
        sl @ strlist_len upto
            sl @ over strlist_get
            with i a n in
                while n @ 0 > if a @ n @ + 1 - c@ is_space? else 0 end do n @ 1 - n swap ! end
                sb @ a @ n @ strbuf_append drop
                i @ sl @ strlist_len 1 - < if sb @ 10 strbuf_append_char drop end
            end
        end
        sb @ strbuf_str trim
        dup 0 == if 2drop 0 0 0 ret end
        2dup "^\\s*import\\s+" REGEX_MULTILINE re-search? not if
            "import stdlib/stdlib.sl\n\n" 2swap str_cat
        end
        "\n" str_cat 1
    end
end

#md-outputs [*, path | path_len] -> [*]
# Adds the l2 (or sl) blocks of the Markdown file that an ```output block
# follows, and that output, to g_doc_texts and g_doc_outs (test.py's
# README_EXPECTED_OUTPUT).
word md-outputs
    read-at
    "```([^\\n`]*)\\n(.*?)```" REGEX_DOTALL regex_compile
    "\\A\\s*\\n```output\\n(.*?)```" REGEX_DOTALL regex_compile
    0
    with t tn re ore pos in
        while re @ t @ tn @ pos @ regex_search_from do
            re @ 0 regex_group nip pos swap !
            re @ t @ 1 group trim to_lower
            2dup "l2" streq 2swap "sl" streq or if
                re @ t @ 2 group strip-nl
                2dup "^\\s*(?:#\\s*)?(?:docs:skip-check|l2-test:skip)\\b" REGEX_MULTILINE REGEX_ICASE bor
                re-search? if 2drop else
                    doc-source if
                        with x xn in
                            ore @ t @ pos @ + tn @ pos @ - regex_search if
                                g_doc_texts @ x @ xn @ strlist_push g_doc_texts swap !
                                g_doc_outs @ ore @ t @ pos @ + 1 group strlist_push g_doc_outs swap !
                            end
                        end
                    else 2drop end
                end
            end
        end
    end
end

#shown-later? [* | i] -> [* | flag]
# Whether example i's text is shown with an output again later (the last
# one counts, as in test.py's dict).
word shown-later?
    with i in
        0
        i @ 1 + g_doc_texts @ strlist_len range
            g_doc_texts @ swap strlist_get g_doc_texts @ i @ strlist_get streq or
        end
    end
end

# ---------------------------------------------------------------------------
#  Comparisons of l2s with l2c
# ---------------------------------------------------------------------------

#vs-err [*, dir, dir_len, l2c_args, l2c_args_len, l2s_args | l2s_args_len] -> [*]
# build/l2c and stage 1 (with -I ROOT -I ROOT/stdlib) run in DIR with
# their arguments (split at spaces): the same stderr and status.
word vs-err
    with d dn ca can sa san in
        d @ dn @ ref-in ca @ can @ args run rep-err
        d @ dn @ s1-own-in sa @ san @ args run
        d @ dn @ " " str_cat sa @ san @ str_cat 2swap rep-err 2swap same
    end
end

#stack-check-run [*, dir, dir_len, args | args_len] -> [*]
# l2c and stage 1 with --no-artifact and the arguments in DIR: the same
# stderr and status, and stage 1's stdout the stack and extern-type check
# lines (and the skipped artifact's) of l2c's.
word stack-check-run
    with d dn a an in
        d @ dn @ ref-in "--no-cache --no-artifact" args a @ an @ args run
        rep-err out
        with e en o on in
            d @ dn @ s1-own-in "--no-artifact" cmd_arg a @ an @ args run
            a @ an @ rep-err e @ en @ same
            strlist_new o @ on @ line-list
            with keep sl in
                sl @ strlist_len upto
                    sl @ swap strlist_get
                    with x xn in
                        x @ xn @ "[stack-check]" starts_with? x @ xn @ "[extern-type-check]" starts_with? or
                        x @ xn @ "[info] skipped artifact generation" starts_with? or
                        if keep @ x @ xn @ strlist_push keep swap ! end
                    end
                end
                a @ an @ out line-list joined keep @ joined same
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  selfhost/l2s.sl
# ---------------------------------------------------------------------------

#features-output [*] -> [*, addr | len]
# What selfhost/tests/features.sl prints.
word features-output
    "10 5 300 110172111
0 42 125 521
1 14 111
11762 15 40 2
42 3 -1 1000 -2 6
41 42 0 42 144 12 5
3 2 1359 4609434218613702656 -4631501856787818086 4567911030049346683 4771362005757984768
2 2 16 16 8 2 1 5 3 8 0
0 12 1020 97 1020 100 -1
1 2 0 1
1 2 3 1 12 13
120 25 81
1 10 2 11 1
3 -1
54321
21 21 21 
5
531
321
98654
43
255 5 15 1000000 -7 7 -1 -16
65 10 65 39 92 233 0 34
tab\there \"q\" back\\slash
multi
line
1 3 0
3
3
10 hi
7 42 0 7 6 100
8642 3
"
end

suite "l2s"

before-all boot-l2s end
after-all programs-total end

@timeout 600000
test "fixed point"
    need-l2s
    s1 "selfhost/l2s.sl" root-path 1 compile-file ran-ok
    out g_l2s_dir @ g_l2s_dirn @ boot-asm assert-str=
end

@timeout 900000
test-each "stage 0 builds agree" ( "-O0" ) ( "-O1" ) ( "-O2" ) ( "-O3" )
    need-l2s
    with lv lvn in
        "selfhost/l2s.sl" root-path
        "stage0" lv @ lvn @ "-" "_" replace str_cat scratch-path
        with s sn o on in
            s @ sn @ o @ on @ lv @ lvn @ " --backend native" str_cat build-ref
            o @ on @ s @ sn @ 1 compile-file ran-ok
            out g_l2s_dir @ g_l2s_dirn @ boot-asm assert-str=
        end
    end
end

@timeout 300000
test "features"
    need-l2s
    "selfhost/tests/features.sl" root-path "a b" s1 1 run-both
    1 assert=
    features-output assert-str=
end

@timeout 300000
test "hello"
    need-l2s
    s1 "selfhost/hello.sl" root-path 1 compile-file ran-ok
    out "hello" link
    with p pn in root p @ pn @ cmd-in run end
    rep-out "exit 0\n--- stdout\nhello\n" assert-str=
end

# The programs of tests/, extra_tests/ and examples/ that have an expected
# output print it built by l2s: in four shards that run at once (each
# program goes to the shard of its index), at least PASSING of them in all
# (programs-total, after the suite).
@timeout 1800000
test-each "suite programs" ( 0 ) ( 1 ) ( 2 ) ( 3 )
    need-l2s
    with shard in
        program-sources 0 strlist_new
        with srcs passed wrong in
            srcs @ strlist_len upto
                dup SHARDS % shard @ == if
                    srcs @ swap strlist_get
                    with p pn in
                        p @ pn @ check-program
                        dup 1 == if passed @ 1 + passed swap ! end
                        2 == if wrong @ p @ pn @ rel strlist_push wrong swap ! end
                    end
                else drop end
            end
            wrong @ joined "" assert-str=
            g_l2s_dir @ g_l2s_dirn @ "programs-" shard @ int>s str_cat path_join passed @ int>s file_write drop
        end
    end
end

@timeout 900000
test "doc examples"
    need-l2s
    strlist_new g_doc_texts swap ! strlist_new g_doc_outs swap !
    "README.md" root-path md-outputs
    "docs" ".md" files-under
    with mds in mds @ strlist_len upto mds @ swap strlist_get md-outputs end end
    0 strlist_new
    with checked wrong in
        g_doc_texts @ strlist_len upto
            with i in
                i @ shown-later? not if
                    checked @ 1 + checked swap !
                    "doc_example.sl" g_doc_texts @ i @ strlist_get write-scratch
                    with p pn in
                        root s1-in "--emit-asm" cmd_arg "-o" cmd_arg "-" cmd_arg p @ pn @ cmd_arg 60000 cmd_timeout run
                        code 0 == if
                            scratch out "doc" 0 0 assemble-in
                            dup 1 == if "nasm failed on a doc example:\n" err str_cat fail-test end
                            0 == if
                                root 2swap cmd-in "" cmd_stdin 30000 cmd_timeout run
                                out rstrip-nl g_doc_outs @ i @ strlist_get rstrip-nl streq
                            else 2drop 0 end
                        else 0 end
                        not if
                            wrong @ g_doc_texts @ i @ strlist_get 100 min str_copy strlist_push wrong swap !
                        end
                    end
                end
            end
        end
        wrong @ joined "" assert-str=
        checked @ 0 assert>
    end
end

@timeout 300000
test "asm required"
    need-l2s
    "tests" ".asm.require" files-under strlist_new
    with reqs missing in
        reqs @ strlist_len upto
            reqs @ swap strlist_get
            with r rn in
                r @ rn @ ".asm.require" strip_suffix drop ".sl" str_cat
                with s sn in
                    root s1-in "--emit-asm" cmd_arg "-o" cmd_arg "-" cmd_arg
                    s @ sn @ ".sl" strip_suffix drop ".meta.json" str_cat read-json "compile_args" json_get
                    with f in
                        f @ if
                            f @ json_len upto
                                f @ swap json_at json_str
                                2dup "--emit-asm" streq if 2drop else cmd_arg end
                            end
                        end
                    end
                    s @ sn @ rel cmd_arg 60000 cmd_timeout run ran-ok
                    out r @ rn @ read-at line-list
                    with a an ls in
                        ls @ strlist_len upto
                            ls @ swap strlist_get trim
                            with pt ptn in
                                ptn @ 0 == pt @ ptn @ "#" starts_with? or not if
                                    pt @ ptn @ "re:" starts_with? if
                                        a @ an @ pt @ ptn @ 3 drop-front REGEX_MULTILINE re-search?
                                    else
                                        a @ an @ pt @ ptn @ contains?
                                    end
                                    not if
                                        missing @ r @ rn @ rel ": " str_cat pt @ ptn @ str_cat strlist_push
                                        missing swap !
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        missing @ joined "" assert-str=
    end
end

@timeout 300000
test "leak check"
    need-l2s
    root s1-in "--leak-check" cmd_arg "tests/ct/ctvm_leak_check_fail.sl" cmd_arg 60000 cmd_timeout run
    code 1 assert=
    err "0x[0-9a-f]+" 0 "0x<addr>" re-replace
    "tests/ct/ctvm_leak_check_fail.compile.expected" root-path read-at assert-str=
    out "[ctvm] fd leak check passed: leaked_fds=0 opened=0 closed=0 anomalies=0" assert-contains
end

@timeout 300000
test "build"
    need-l2s
    "build/hello.sl" scratch-path "import stdlib.sl\nword main \"hello\" puts 0 end\n" write-at
    "build/args.sl" scratch-path
    "import stdlib.sl\nword main 1 argv@ dup strlen puts 2 argv@ dup strlen puts 5 end\n" write-at
    "build" scratch-path
    with w wn in
        "hello.sl\ta.out" "--artifact obj hello.sl\thello.o" "--artifact static hello.sl\tlibhello.a"
        "--artifact shared hello.sl\tlibhello.so" "--emit-asm hello.sl\thello.asm"
        5 for
            9 str_cut drop
            with o on f fn in
                w @ wn @ s1-in "-I" cmd_arg "stdlib" root-path cmd_arg o @ on @ args run
                o @ on @ rep-err "exit 0\n--- stderr\n" same
                w @ wn @ f @ fn @ path_join exists? assert-true
            end
        end
        root w @ wn @ "a.out" path_join cmd-in run
        rep-out "exit 0\n--- stdout\nhello\n" assert-str=
        w @ wn @ s1-in "-I" cmd_arg "stdlib" root-path cmd_arg "args.sl -o args --run -- one" args "it's" cmd_arg run
        rep-out "exit 5\n--- stdout\n[info] built args\none\nit's\n" assert-str=
        root s1-in "--help" cmd_arg run
        code 0 assert=
        out "--emit-asm" assert-contains
    end
end

# --emit-tokens: every program of tests/ and the stdlib, and l2s.sl, in
# two shards.
@timeout 900000
test-each "options: --emit-tokens" ( 0 ) ( 1 )
    need-l2s
    with shard in
        "tests" ".sl" files-under "stdlib" ".sl" files-in strlist_extend
        "selfhost/l2s.sl" root-path strlist_push
        with sl in
            sl @ strlist_len upto
                dup 2 % shard @ == if
                    sl @ swap strlist_get
                    with p pn in
                        root ref-in "--emit-tokens" cmd_arg p @ pn @ cmd_arg run rep-all
                        root s1-in "--emit-tokens" cmd_arg p @ pn @ cmd_arg run
                        p @ pn @ rel rep-all vs
                    end
                else drop end
            end
        end
    end
end

@timeout 600000
test "options: --explain"
    need-l2s
    "main.c" root-path read-at
    "diag_explain[] = {" split dup strlist_len 2 assert>=
    1 strlist_get "\n};" split 0 strlist_get
    "^    \\{\"([a-z0-9-]+)\",$" REGEX_MULTILINE 1 find-all
    with codes in
        codes @ strlist_len 100 assert>
        codes @ "parser-control-mismatc" strlist_push "no-such-code" strlist_push
        with all in
            all @ strlist_len upto
                all @ swap strlist_get
                with c cn in
                    root ref-in "--explain" cmd_arg c @ cn @ cmd_arg run rep-all
                    root s1-in "--explain" cmd_arg c @ cn @ cmd_arg run
                    c @ cn @ rep-all vs
                end
            end
        end
    end
end

@timeout 300000
test-each "options: limits" ( "deep.sl" "--ct-max-depth 50 deep.sl" ) ( "k.sl" "--macro-expansion-limit=10 k.sl" )
    need-l2s
    with f fn o on in
        "deep.sl" "word r r end\ncompile-time r\nword main 0 end\n" write-scratch 2drop
        "k.sl" "const k k\nword main k 0 end\n" write-scratch 2drop
        scratch ref-in "--no-cache" cmd_arg o @ on @ args run rep-err
        scratch s1-in o @ on @ args run
        o @ on @ rep-err vs
    end
end

@timeout 300000
test-each "options: diagnostics as records" ( "const_address_unknown" "json" ) ( "const_address_unknown" "sarif" )
    ( "compile_error_handler_bad_source" "json" ) ( "compile_error_handler_bad_source" "sarif" )
    need-l2s
    with nm nmn fm fmn in
        "--diagnostics-format " fm @ fmn @ str_cat " " str_cat nm @ nmn @ str_cat ".sl -o " str_cat
        "x" scratch-path str_cat
        with a an in
            "tests/general" root-path ref-in "--no-cache" cmd_arg a @ an @ args run rep-err
            "tests/general" root-path s1-in "-I" cmd_arg root cmd_arg a @ an @ args run
            a @ an @ rep-err vs
        end
    end
end

@timeout 300000
test "options: --script, --check, the stacks' sizes and --strip"
    need-l2s
    "argv.sl" "import stdlib.sl\nword main argc puti cr 1 argv@ dup strlen puts 4 end\n" write-scratch 2drop
    "ok.sl" "import stdlib.sl\nword main 1 2 + puti cr 0 end\n" write-scratch 2drop
    scratch s1-in "-I" cmd_arg "stdlib" root-path cmd_arg "--script --ct-argv one" args "--ct-argv=it's" cmd_arg
    "argv.sl" cmd_arg run
    rep-out "exit 4\n--- stdout\n3\none\n" assert-str=
    scratch s1-in "-I" cmd_arg "stdlib" root-path cmd_arg "--check ok.sl" args run ran-ok
    "a.out" scratch-path exists? assert-false
    scratch s1-in "-I" cmd_arg "stdlib" root-path cmd_arg "--emit-asm -o - --stack-size 4096 --rstack-size=8192 ok.sl" args
    run
    out "dstack: resb 4096\n" assert-contains
    out "rstack: resb 8192\n" assert-contains
    scratch s1-in "-I" cmd_arg "stdlib" root-path cmd_arg "-O3 --no-peephole -v 2 --strip --run ok.sl -o stripped" args
    run
    rep-out "exit 0\n--- stdout\n[info] built stripped\n3\n" assert-str=
    scratch "nm" cmd-in "stripped" scratch-path cmd_arg run
    err "no symbols" assert-contains
end

@timeout 300000
test-each "lints"
    ( "tools/diagnostic_cases" "lints.sl --lint" )
    ( "tools/diagnostic_cases" "lints.sl -W all --diagnostics-format json" )
    ( "tools/diagnostic_cases" "lints.sl -W idiom --diagnostics-format json" )
    ( "tools/diagnostic_cases" "lints.sl -W unused --Werror" )
    ( "tools/diagnostic_cases" "lints.sl --lint --diagnostics-format sarif" )
    ( "tools/diagnostic_cases" "did_you_mean.sl --diagnostics-format json" )
    ( "tools/lint_cases" "main.sl --lint --diagnostics-format json" )
    ( "tests/ct" "ct_handler_named_stack_word.sl -W redefine" )
    ( "tests/ct" "meta_more_test.sl" )
    ( "tests/general" "cimport_features.sl --lint" )
    ( "tests/general" "custom_control_structures.sl --lint" )
    ( "tests/general" "match_guard_word_only.sl --lint" )
    ( "tests" "alloc.sl --lint" )
    ( "tests/ct" "meta_test.sl --check-references" )
    ( "tests/macros" "quotation_unquote.sl --check-references --lint" )
    ( "" "refs.sl --check-references" )
    ( "" "refs.sl --check-references --diagnostics-format json" )
    need-l2s
    with d dn a an in
        "refs.sl" "import stdlib.sl\nword f dupp frob &mian end\nword main 0 end\n" write-scratch 2drop
        dn @ if d @ dn @ root-path else scratch end
        "--no-cache --no-artifact " a @ an @ str_cat "--no-artifact " a @ an @ str_cat vs-err
    end
end

@timeout 300000
test "stack checks: the cases"
    need-l2s
    "tools/stack_check_cases" ".sl" files-in
    with sl in
        sl @ strlist_len upto
            sl @ swap strlist_get path_base
            2dup "effects_compile_time.sl" streq if 2drop else
                with nm nmn in
                    "tools/stack_check_cases" root-path nm @ nmn @ stack-check-run
                    "tools/stack_check_cases" root-path nm @ nmn @ " --check-rstack" str_cat stack-check-run
                end
            end
        end
    end
end

@timeout 300000
test-each "stack checks"
    ( "tools/stack_check_cases" "effects_definitions.sl --diagnostics-format json" )
    ( "tools/stack_check_cases" "effects_return_stack.sl --check-rstack --diagnostics-format sarif" )
    ( "tools/stack_check_cases" "effects_definitions.sl --no-stack-check" )
    ( "tools/stack_check_cases" "effects_externs.sl --no-extern-type-check" )
    ( "tools/stack_check_cases" "effects_externs.sl --fast-build" )
    ( "tests/general" "rstack_check.sl --check-rstack" )
    ( "" "first.sl" )
    need-l2s
    with d dn a an in
        "first.sl" "import stdlib.sl\n# bad [* | a] -> [*]\nword bad dup end\nword main frob 0 end\n"
        write-scratch 2drop
        dn @ if d @ dn @ root-path else scratch end a @ an @ stack-check-run
    end
end

@timeout 300000
test "housekeeping: --check-integrity"
    need-l2s
    root ref-in "--check-integrity" cmd_arg run
    rep-all "exit 0\n--- stdout\nok\n--- stderr\n" assert-str=
    root s1-in "--check-integrity" cmd_arg run
    rep-all "exit 0\n--- stdout\nok\n--- stderr\n" assert-str=
end

#clean-runs [*, dir, dir_len, prog | prog_len] -> [*, addr | len]
# A tree of build directories (and others) in DIR, then PROG's --clean
# runs there and in its subdirectories, with --temp-dir: each run's
# status and output, then the tree left, in one text.
word clean-runs
    with d dn p pn in
        "build/sub/deep/c" "build/a" "kept/build/l2c" "kept/build/x/y" "t/elsewhere/z"
        5 for d @ dn @ 2swap path_join "x" write-at end
        256 strbuf_new
        d @ dn @ p @ pn @ cmd-in "--clean" cmd_arg run rep-all strbuf_append
        d @ dn @ p @ pn @ cmd-in "--clean" cmd_arg run rep-all strbuf_append
        d @ dn @ "kept" path_join p @ pn @ cmd-in "--clean" cmd_arg run rep-all strbuf_append
        d @ dn @ "t" path_join p @ pn @ cmd-in "--temp-dir elsewhere --clean" args run rep-all strbuf_append
        d @ dn @ "t" path_join p @ pn @ cmd-in "--clean --temp-dir none" args run rep-all strbuf_append
        "--- tree\n" strbuf_append d @ dn @ tree joined strbuf_append
        strbuf_detach
    end
end

@timeout 300000
test "housekeeping: --clean"
    need-l2s
    "c" scratch-path ref-path clean-runs
    "s" scratch-path s1 clean-runs assert-str=
end

#annotations [*, addr | len] -> [* | sl]
# The lines of the assembly that are --annotate-asm's comments for fib.sl.
word annotations
    line-list
    with sl in
        strlist_new
        sl @ strlist_len upto
            sl @ swap strlist_get 2dup "    ; fib.sl:" starts_with? if strlist_push else 2drop end
        end
    end
end

@timeout 300000
test "housekeeping: --annotate-asm"
    need-l2s
    "tests" root-path ref-in "--no-cache fib.sl --emit-asm --annotate-asm -o" args "fib0.asm" scratch-path cmd_arg
    run ran-ok
    "tests" root-path s1-own-in "fib.sl --emit-asm --annotate-asm -o" args "fib1.asm" scratch-path cmd_arg
    run ran-ok
    "fib0.asm" scratch-path read-at annotations "fib1.asm" scratch-path read-at annotations
    "tests/fib.sl" root-path read-at line-list strlist_new
    with c s src bad in
        # (each comment of l2s's is the source line it names)
        s @ strlist_len upto
            s @ swap strlist_get
            with ln lnn in
                ln @ lnn @ 6 drop-front
                2dup "  " index_of
                with t tn i in
                    i @ 0 < if t @ tn @ "" else t @ i @ t @ tn @ i @ 2 + drop-front end
                    with pl pln tx txn in
                        pl @ pln @ 58 str_cut drop 2swap 2drop parse_int drop 1 -
                        dup 0 >= over src @ strlist_len < and if
                            src @ swap strlist_get trim tx @ txn @ streq
                        else drop 0 end
                        not if bad @ ln @ lnn @ strlist_push bad swap ! end
                    end
                end
            end
        end
        bad @ joined "" assert-str=
        # (l2c's comments are some of l2s's: its optimizer merges some
        # lines' code)
        c @ s @ missing-of "" assert-str=
        # (none twice)
        s @ strlist_len s @ sorted-unique strlist_len assert=
    end
end

@timeout 300000
test "housekeeping: --annotate-asm builds the same program"
    need-l2s
    "tests" root-path s1-own-in "fib.sl -o" args "fib0" scratch-path cmd_arg run ran-ok
    "tests" root-path s1-own-in "fib.sl --annotate-asm -o" args "fib1" scratch-path cmd_arg run ran-ok
    root "fib1" scratch-path cmd-in run out
    root "fib0" scratch-path cmd-in run out assert-str=
end

#c-source [*] -> [*, addr | len]
# A program calling two C functions (a C function chosen over a word of
# its name: puts).
word c-source
    "import stdlib.sl\nextern int puts(char* s)\nextern long strlen(char* s)\nword main \"hi\" drop puts drop \"abc\" drop strlen puti cr 0 end\n"
end

#pie-case [*, dir, dir_len, name, name_len, options, options_len | l2s] -> [*, addr | len]
# l2c or stage 1 builds the program NAME in DIR with the options: its
# output and status run there, and whether `file` calls it a pie
# executable, in one text.
word pie-case
    with d dn nm nmn o on l in
        "p" l @ int>s str_cat scratch-path
        with p pn in
            l @ if d @ dn @ s1-own-in else d @ dn @ ref-in "--no-cache" cmd_arg end
            nm @ nmn @ cmd_arg o @ on @ args "-o" cmd_arg p @ pn @ cmd_arg run ran-ok
            scratch "file" cmd-in "-b" cmd_arg p @ pn @ cmd_arg run out "pie executable" contains?
            d @ dn @ p @ pn @ cmd-in 30000 cmd_timeout run
            rep-out "pie: " str_cat rot int>s str_cat
        end
    end
end

@timeout 300000
test-each "--pie and --libc" ( "" "c.sl" ) ( "tests" "fib.sl" ) ( "examples" "game_of_life.sl" )
    need-l2s
    with d dn nm nmn in
        "c.sl" c-source write-scratch 2drop
        dn @ if d @ dn @ root-path else scratch end
        with w wn in
            "" "--pie" "--libc" "--libc --pie"
            4 for
                with o on in
                    w @ wn @ nm @ nmn @ o @ on @ 0 pie-case
                    nm @ nmn @ " " str_cat o @ on @ str_cat
                    w @ wn @ nm @ nmn @ o @ on @ 1 pie-case vs
                end
            end
        end
    end
end

@timeout 300000
test "--pie and --libc: a library calling C functions, --libc --ct-run-main"
    need-l2s
    "c.sl" c-source write-scratch 2drop
    scratch s1-in "-I" cmd_arg "stdlib" root-path cmd_arg "c.sl --artifact shared -o" args
    "libc1.so" scratch-path cmd_arg run ran-ok
    scratch ref-in "c.sl --libc --ct-run-main" args run rep-err
    scratch s1-in "-I" cmd_arg "stdlib" root-path cmd_arg "c.sl --libc --ct-run-main" args run
    "--libc --ct-run-main" rep-err vs
end

#beside-stdlib [*] -> [*]
# Copies stage 1 into the scratch directory (as l2s) with a link to the
# root's stdlib beside it: the stdlib l2s's --docs and the REPL's :doc
# read.
word beside-stdlib
    scratch "cp " s1 q str_cat " l2s && ln -s " str_cat "stdlib" root-path q str_cat " stdlib" str_cat shell
end

@timeout 300000
test-each "docs" ( "" ) ( "--docs-query;list" ) ( "--docs-query;nothing such" )
    need-l2s
    with x xn in
        beside-stdlib
        scratch ref-in "--docs" cmd_arg x @ xn @ semi-args run rep-all
        scratch "l2s" scratch-path cmd-in "--docs" cmd_arg x @ xn @ semi-args run
        x @ xn @
        "exit " rc int>s str_cat "\n--- stdout\n" str_cat
        out "stdlib" scratch-path "stdlib" root-path replace str_cat "--- stderr\n" str_cat err str_cat
        vs
    end
end

# (the Python compiler's options, gone with it: unknown to both)
@timeout 300000
test-each "docs: --docs-html and --docs-serve" ( "--docs-html" ) ( "--docs-serve" )
    need-l2s
    with o on in
        beside-stdlib
        scratch ref-in o @ on @ cmd_arg "x.html" cmd_arg run
        code 0 assert!= err "unknown option: " o @ on @ str_cat assert-contains
        scratch "l2s" scratch-path cmd-in o @ on @ cmd_arg "x.html" cmd_arg run
        code 0 assert!= err "unknown option: " o @ on @ str_cat assert-contains
    end
end

@timeout 300000
test-each "--backend" ( "nasm" ) ( "keystone" ) ( "native" ) ( "bogus" )
    need-l2s
    with c cn in
        "tests" root-path ref-in "--no-cache fib.sl --backend" args c @ cn @ cmd_arg "-o" cmd_arg
        "c" scratch-path cmd_arg run
        rc err
        with erc e en in
            "tests" root-path s1-own-in "fib.sl --backend" args c @ cn @ cmd_arg "-o" cmd_arg
            "s" scratch-path cmd_arg run
            rc erc @ assert=
            erc @ if
                err e @ en @ assert-str=
            else
                root "s" scratch-path cmd-in run out
                root "c" scratch-path cmd-in run out assert-str=
            end
        end
    end
end

#native-build [*, source, source_len, out, out_len, options, options_len, env | env_len] -> [*, addr | len]
# Stage 1 builds the source (an absolute path) into OUT with the options,
# without L2_BACKEND in its environment but for ENV ("NAME=VALUE", or ""):
# from the root with -I ROOT -I ROOT/stdlib, a program of selfhost/tests/
# from its directory as features is built.  Its stdout; the test fails
# when it fails.
word native-build
    with s sn o on f fn e en in
        s @ sn @ path_dir "selfhost/tests" root-path streq if
            s @ sn @ path_dir s1-in
        else
            root s1-own-in
        end
        s @ sn @ cmd_arg f @ fn @ args "-o" cmd_arg o @ on @ cmd_arg
        "L2_BACKEND" cmd_unset_env
        en @ if e @ en @ 61 str_cut drop cmd_env end
        120000 cmd_timeout run ran-ok
        out
    end
end

#section [*, obj, obj_len, name | name_len] -> [*, addr | len]
# The bytes of the object's section (objcopy).
word section
    with o on nm nmn in
        scratch "objcopy" cmd-in "-O" cmd_arg "binary" cmd_arg "--only-section=" nm @ nmn @ str_cat cmd_arg
        o @ on @ cmd_arg "section.bin" scratch-path cmd_arg run ran-ok
        "section.bin" scratch-path read-at
    end
end

#layout [*, obj | obj_len] -> [*, addr | len]
# The object's .bss size and its relocations (offset and type), as
# readelf shows them, in one text.
word layout
    with o on in
        256 strbuf_new "bss:" strbuf_append
        scratch "readelf" cmd-in "-SW" cmd_arg o @ on @ cmd_arg run out line-list
        with sb sl in
            sl @ strlist_len upto
                sl @ swap strlist_get
                2dup " .bss " contains? if
                    93 str_cut drop 2swap 2drop split_ws 4 strlist_get
                    sb @ -rot strbuf_append 32 strbuf_append_char drop
                else 2drop end
            end
            sb @ "\nrelocations:\n" strbuf_append drop
            scratch "readelf" cmd-in "-rW" cmd_arg o @ on @ cmd_arg run out line-list
            with rl in
                rl @ strlist_len upto
                    rl @ swap strlist_get
                    2dup " R_X86_64_" contains? if
                        split_ws dup 0 strlist_get sb @ -rot strbuf_append 32 strbuf_append_char drop
                        2 strlist_get sb @ -rot strbuf_append 10 strbuf_append_char drop
                    else 2drop end
                end
            end
            sb @ strbuf_detach
        end
    end
end

# --backend native (or L2_BACKEND=native): l2s's own assembler writes a
# static program itself, and the object ld links for a program calling C
# functions or for --artifact obj; the programs run as nasm's do, and an
# object's .text, .data, .bss size and relocations are nasm's (byte for
# byte only with the nasm the own assembler's encodings are of: NASM 2.x,
# nasm-reference?; else that part is left out, as the Python test did).
@timeout 300000
test-each "native backend" ( "tests/fib.sl" ) ( "tests/alloc.sl" ) ( "tests/general/hash_test.sl" )
    ( "tests/general/threads_test.sl" ) ( "tests/general/extern_implicit_int.sl" )
    ( "selfhost/tests/features.sl" )
    need-l2s
    with r rn in
        "native" scratch-path 2dup mkdir_p drop r @ rn @ path_stem path_join
        with b bn in
            r @ rn @ root-path b @ bn @ ".nasm" str_cat "--backend nasm" "" native-build
            "[info] built " b @ bn @ str_cat ".nasm\n" str_cat assert-str=
            r @ rn @ root-path b @ bn @ ".own" str_cat "--backend native" "" native-build
            "[info] built " b @ bn @ str_cat ".own\n" str_cat assert-str=
            root b @ bn @ ".nasm" str_cat cmd-in "a b" args 30000 cmd_timeout run rep-out
            r @ rn @ root b @ bn @ ".own" str_cat cmd-in "a b" args 30000 cmd_timeout run rep-out vs
            # (features's compile-only words are not a library's)
            r @ rn @ path_stem "features" streq not if
                r @ rn @ root-path b @ bn @ ".nasm.o" str_cat "--artifact obj --backend nasm" "" native-build 2drop
                r @ rn @ root-path b @ bn @ ".own.o" str_cat "--artifact obj" "L2_BACKEND=native" native-build 2drop
                nasm-reference? if
                    b @ bn @ ".own.o" str_cat ".text" section b @ bn @ ".nasm.o" str_cat ".text" section assert-str=
                    b @ bn @ ".own.o" str_cat ".data" section b @ bn @ ".nasm.o" str_cat ".data" section assert-str=
                    b @ bn @ ".own.o" str_cat layout b @ bn @ ".nasm.o" str_cat layout assert-str=
                end
            end
        end
    end
end

@timeout 300000
test "native backend: libraries, the default, what goes to nasm"
    need-l2s
    "selfhost/hello.sl" root-path "native" scratch-path 2dup mkdir_p drop
    with h hn w wn in
        "PATH=" w @ wn @ "none" path_join str_cat
        with nopath nopathn in
            # (a library, linked from the own object)
            h @ hn @ w @ wn @ "libhello.so" path_join "--artifact shared --backend native" "" native-build 2drop
            h @ hn @ w @ wn @ "libhello.a" path_join "--artifact static --backend native" "" native-build 2drop
            scratch "nm" cmd-in w @ wn @ "libhello.a" path_join cmd_arg run
            out "w_main" assert-contains
            # (the default: no nasm for a static program, nothing said when
            # it goes to nasm)
            h @ hn @ w @ wn @ "dflt" path_join "" nopath @ nopathn @ native-build
            "[info] built " w @ wn @ "dflt" path_join str_cat "\n" str_cat assert-str=
            h @ hn @ w @ wn @ "dflt_dbg" path_join "--debug" "" native-build
            "[info] built " w @ wn @ "dflt_dbg" path_join str_cat "\n" str_cat assert-str=
            # (a --debug program and object carry their own DWARF information:
            # no nasm)
            h @ hn @ w @ wn @ "dbg" path_join "--backend native --debug" nopath @ nopathn @ native-build
            "[info] built " w @ wn @ "dbg" path_join str_cat "\n" str_cat assert-str=
            h @ hn @ w @ wn @ "dbg.o" path_join "--backend native --debug --artifact obj" "" native-build
            line-list 0 strlist_get "[info] built " w @ wn @ "dbg.o" path_join str_cat assert-str=
            # (keystone: the own assembler with keystone's encodings, no nasm;
            # an instruction keystone encodes otherwise than the native
            # encoder: its bytes)
            h @ hn @ w @ wn @ "ks" path_join "--backend keystone" "" native-build
            "[info] built " w @ wn @ "ks" path_join str_cat "\n" str_cat assert-str=
            scratch w @ wn @ "ks" path_join cmd-in run
            code 0 assert=
            w @ wn @ "ks.sl" path_join ":asm z8 {\n    mov r8, 0\n} ;\nword main z8 0 end\n" write-at
            w @ wn @ "ks.sl" path_join w @ wn @ "ks.o" path_join "--backend keystone --artifact obj" "" native-build 2drop
            w @ wn @ "ks.sl" path_join w @ wn @ "kn.o" path_join "--backend native --artifact obj" "" native-build 2drop
            w @ wn @ "ks.o" path_join ".text" section str_copy
            w @ wn @ "kn.o" path_join ".text" section
            streq assert-false
            # (an instruction outside the hand-written cases: nasm's table, no
            # nasm run)
            w @ wn @ "odd.sl" path_join ":asm odd {\n    fsqrt\n    vpaddq ymm0, ymm1, ymm2\n} ;\nword main odd 0 end\n"
            write-at
            w @ wn @ "odd.sl" path_join w @ wn @ "odd" path_join "--backend native" nopath @ nopathn @ native-build
            "[info] built " w @ wn @ "odd" path_join str_cat "\n" str_cat assert-str=
            root s1-own-in h @ hn @ cmd_arg "-o" cmd_arg w @ wn @ "bad" path_join cmd_arg
            "L2_BACKEND" "bogus" cmd_env run
            rep-err "exit 1\n--- stderr\n[error] unknown backend 'bogus' (nasm, keystone or native)\n" assert-str=
        end
    end
end

@timeout 900000
test "native backend: l2s itself, a fixed point through its own assembler"
    need-l2s
    "selfhost/l2s.sl" root-path "native" scratch-path 2dup mkdir_p drop
    with s sn w wn in
        s @ sn @ w @ wn @ "l2s_own" path_join "--backend native" "" native-build
        "[info] built " w @ wn @ "l2s_own" path_join str_cat "\n" str_cat assert-str=
        s @ sn @ w @ wn @ "l2s_own2" path_join "--backend native" "" native-build 2drop
        root w @ wn @ "l2s_own2" path_join cmd-in own s @ sn @ cmd_arg "--backend native -o" args
        w @ wn @ "l2s_own3" path_join cmd_arg 120000 cmd_timeout run ran-ok
        w @ wn @ "l2s_own3" path_join read-at w @ wn @ "l2s_own2" path_join read-at streq assert-true
    end
end

# l2s built as a PIE (its variables rip-relative, its tables in a region
# at an address the kernel gives) builds the same l2s and runs C functions
# and :asm words at compile time.
@timeout 900000
test "pie self"
    need-l2s
    "selfhost/l2s.sl" root-path "pie" scratch-path 2dup mkdir_p drop
    with s sn w wn in
        root s1-in "-I" cmd_arg "selfhost" root-path cmd_arg "-I" cmd_arg "stdlib" root-path cmd_arg
        s @ sn @ cmd_arg "--pie --backend native -o" args w @ wn @ "l2s_pie" path_join cmd_arg
        "L2_BACKEND" cmd_unset_env 180000 cmd_timeout run ran-ok
        scratch "readelf" cmd-in "-h" cmd_arg w @ wn @ "l2s_pie" path_join cmd_arg run
        out "DYN" assert-contains
        s1 "by_exec" w @ wn @ "l2s_pie" path_join "by_pie" 2 for
            with c cn nm nmn in
                root c @ cn @ cmd-in "-I" cmd_arg "selfhost" root-path cmd_arg "-I" cmd_arg "stdlib" root-path cmd_arg
                s @ sn @ cmd_arg "--backend native -o" args w @ wn @ nm @ nmn @ path_join cmd_arg
                "L2_BACKEND" cmd_unset_env 180000 cmd_timeout run ran-ok
            end
        end
        w @ wn @ "by_pie" path_join read-at w @ wn @ "by_exec" path_join read-at streq assert-true
        "ct/ct_extern_libm.sl" "ct/ct_halloc.sl" "ct/ct_globals.sl" 3 for
            "tests/" 2swap str_cat root-path
            with p pn in
                root w @ wn @ "l2s_pie" path_join cmd-in p @ pn @ cmd_arg "-o" cmd_arg w @ wn @ "prog" path_join cmd_arg
                "L2_BACKEND" cmd_unset_env 180000 cmd_timeout run ran-ok
                root w @ wn @ "prog" path_join cmd-in 30000 cmd_timeout run
                p @ pn @ rel out p @ pn @ ".sl" strip_suffix drop ".expected" str_cat read-at same
            end
        end
    end
end

# Each of l2s's tables has a slot of its own: a program with more
# definitions than its dictionary once held builds and runs, and a write
# into a slot's guard page stops l2s with the table's name.
@timeout 300000
test "table slots"
    need-l2s
    1048576 strbuf_new "import stdlib.sl\n" strbuf_append
    40000 upto
        with i in "word w" strbuf_append i @ strbuf_append_int 32 strbuf_append_char i @ strbuf_append_int " end\n" strbuf_append end
    end
    "word main w39999 w123 + puti cr 0 end\n" strbuf_append strbuf_detach
    "many.sl" 2swap write-scratch
    with m mn in
        root s1-in "-I" cmd_arg "stdlib" root-path cmd_arg m @ mn @ cmd_arg "-o" cmd_arg "many" scratch-path cmd_arg
        120000 cmd_timeout run ran-ok
        root "many" scratch-path cmd-in run out "40122\n" assert-str=
    end
    # (the dictionary's guard page, where l2s's region is when the kernel
    # gives the address it asks for)
    "selfhost/l2s.sl" root-path read-at
    "dup (0x[0-9a-f]+) >= over 0x[0-9a-f]+ < and if drop \"dict\" ret end" 0 1 find-all
    dup strlist_len 0 assert>
    0 strlist_get 2 drop-front parse_hex drop 536870912 +
    "import stdlib.sl\nword poke " rot int>s str_cat " 1 ! end\ncompile-time poke\nword main 0 end\n" str_cat
    "poke.sl" 2swap write-scratch
    with p pn in
        root s1-in "-I" cmd_arg "stdlib" root-path cmd_arg p @ pn @ cmd_arg "--no-artifact" cmd_arg 60000 cmd_timeout run
        rep-err "exit 2\n--- stderr\nl2s: out of room: its table 'dict' is full\n" assert-str=
    end
end

#repl-session [*] -> [*, addr | len]
# A REPL session: definitions and values kept between inputs, a definition
# over several lines, the commands.
word repl-session
    "1 2 +\n:stack\nword sq dup * end\n5 sq\n:stack\n\"hi\" puts\nword two\n  2\nend\ntwo\n:stack\n:clear\n:stack\n:effect puti\n:doc puti\n:doc nosuch\n:words sq\n:bogus\n:help\n"
end

#repl-run [*, prog, prog_len, input | input_len] -> [*, addr | len]
# PROG --repl in the scratch directory with the input: its stdout (l2s's
# prompt written as l2c's), status, and whether it wrote to stderr.
word repl-run
    with p pn t tn in
        scratch p @ pn @ cmd-in "--repl" cmd_arg t @ tn @ cmd_stdin 120000 cmd_timeout run
        rep-out "(l2s)" "(l2c)" replace "stderr: " str_cat err nip 0 != int>s str_cat
    end
end

@timeout 300000
test-each "repl" ( "" ) ( ":quit\n:stack\n" ) ( "frobnicate\n:stack\n4 sq\n:stack\n" )
    need-l2s
    with t tn in
        beside-stdlib
        ref-path repl-session t @ tn @ str_cat repl-run
        t @ tn @
        "l2s" scratch-path repl-session t @ tn @ str_cat repl-run vs
    end
end

#repl-run-with [*, prog, prog_len, args, args_len, color, input | input_len] -> [*, addr | len]
# As repl-run, with the arguments (separated by semicolons) and, when
# color is not 0, L2_FORCE_COLOR=1.
word repl-run-with
    with p pn a an col t tn in
        scratch p @ pn @ cmd-in a @ an @ semi-args
        col @ if "L2_FORCE_COLOR" "1" cmd_env end
        t @ tn @ cmd_stdin 120000 cmd_timeout run
        rep-out "(l2s)" "(l2c)" replace "stderr: " str_cat err nip 0 != int>s str_cat
    end
end

#repl-files [*] -> [*]
# The files the REPL sessions load and edit, in the scratch directory.
word repl-files
    "lib.sl" "# A cube.\n# cube [* | x] -> [* | x*x*x]\nword cube dup dup * * end\n" write-scratch 2drop
    "ed.sh" "printf 'word tw 2 * end\\n' >> \"$1\"\n" write-scratch 2drop
end

@timeout 300000
test-each "repl commands"
    ( "--repl" 0 "word sq dup * end\n:type sq\n:type puts\n:type dup\n:show\n:asm sq\n:call sq\n:stack\n-1 70000\n:stack\n" )
    ( "--repl" 0 "const K 5\nextern int abs(int x)\nextern labs2 1 1\n:type K\n:type abs\n:type labs2\n:effect abs\n:effect labs2\n:reset\n:show\n:stack\n" )
    ( "--repl" 0 ":load lib.sl\n:type cube\n:doc cube\n:effect cube\n:load nosuch.sl\n:call main\n:type\n:seteditor ed\n:seteditor\n:show\n" )
    ( "--repl" 0 "word f\n  1 if\n    2\n  else\n    3\n  end\nend\nf f \\\n+\n:stack\n:show\n" )
    ( "--repl" 0 ":seteditor sh ed.sh\nword three 3 end\n:edit\n:show\n4 tw three\n:stack\n" )
    ( "--repl;lib.sl" 0 "3 cube\n:stack\n:show\n" )
    ( "--repl" 1 "word sq dup * end\n:type sq\n:stack\n4 sq\n:stack\n:words sq\n:doc nosuch\n:help\n:frob\n" )
    ( "--repl" 0 "word sq dup * end 3 sq\n:stack\nword decl \"sq\" 1 1 ct-definition-set-effect drop end\ncompile-time decl\n:effect sq\nword h '#' '\"' + end h\n:stack\n:type syscall\n:type ct-definition-set-effect\n:doc ct-definition-set-effect\n" )
    ( "--repl" 0 "import str.sl\n\"ab\" drop c@ puti cr\n\"ab\" str_copy puts\n\"abc\" \"def\" str_cat puts\nword f \"x\" \"y\" str_cat puts end\nf\n\"hi\" puti cr drop\n1 1 + puti cr\n" )
    need-l2s
    with aa an col ia in_ in
        beside-stdlib
        repl-files
        ref-path aa @ an @ col @ ia @ in_ @ repl-run-with
        ia @ in_ @
        "l2s" scratch-path aa @ an @ col @ ia @ in_ @ repl-run-with vs
    end
end

#vb-report [*, prog, prog_len, file, file_len, level | level_len] -> [*, addr | len]
# PROG's -v LEVEL report of the file's compile (its assembly written to
# the scratch directory): the [vN] lines, their times as T, without the
# steps only one compiler reports and the asm post-opt's counts (of its
# own assembly).
word vb-report
    with p pn f fn l ln in
        scratch p @ pn @ cmd-in f @ fn @ root-path cmd_arg "--no-cache" cmd_arg "--emit-asm" cmd_arg
        "-o" cmd_arg "vb.asm" scratch-path cmd_arg "-v" cmd_arg l @ ln @ cmd_arg 300000 cmd_timeout run
        err line-list
        with sl in
            strlist_new
            sl @ strlist_len for
                sl @ sl @ strlist_len r@ - strlist_get
                with a n in
                    a @ n @ "^\\[v[1-4]\\] " 0 re-search?
                    a @ n @ "^\\[v1\\] (load and preprocess|parse and code emission|compilation|assembly size|backend|assemble|link|total)|asm post-opt" 0 re-search? not and
                    if a @ n @ "[0-9.]+ms$" 0 "Tms" re-replace strlist_push end
                end
            end
            joined
        end
    end
end

# -v 2 to 4 (the definitions, the passes, the ops emitted and the
# passes' diffs) as l2c's, on programs whose ops l2s keeps as l2c's (a
# list literal, a match and a variadic call's count are l2s's own code).
@timeout 600000
test-each "verbose levels"
    ( "tests/general/for_with_unroll.sl" "4" ) ( "tests/general/goto.sl" "4" )
    ( "tests/general/callbacks.sl" "3" ) ( "tests/general/float_compare_nan.sl" "4" )
    ( "tests/general/custom_control_structures.sl" "4" ) ( "tests/general/cimport_structs.sl" "2" )
    ( "tests/optimizer/ir_dead_stores.sl" "4" ) ( "tests/general/rstack_effects.sl" "4" )
    need-l2s
    with f fn l ln in
        beside-stdlib
        ref-path f @ fn @ l @ ln @ vb-report
        2dup "[v1] definitions: " assert-contains
        f @ fn @
        "l2s" scratch-path f @ fn @ l @ ln @ vb-report vs
    end
end

#ao-report [*, prog, prog_len, file, file_len, level | level_len] -> [*, addr | len]
# PROG's -v LEVEL asm post-opt lines of the file's compile, without its
# time.
word ao-report
    with p pn f fn l ln in
        scratch p @ pn @ cmd-in f @ fn @ root-path cmd_arg "--no-cache" cmd_arg "--emit-asm" cmd_arg
        "-o" cmd_arg "ao.asm" scratch-path cmd_arg "-v" cmd_arg l @ ln @ cmd_arg 300000 cmd_timeout run
        err line-list
        with sl in
            strlist_new
            sl @ strlist_len for
                sl @ sl @ strlist_len r@ - strlist_get
                with a n in
                    a @ n @ "asm post-opt" 0 re-search? a @ n @ "ms$" 0 re-search? not and
                    if a @ n @ strlist_push end
                end
            end
            joined
        end
    end
end

# The asm post-opt's counts as l2c's, whose pass is over the whole text
# once the dead code is gone: the code of the words dropped not counted, a
# jump to the word written next gone (programs whose code l2s writes as
# l2c's, with data: l2c's empty data has a label the pass drops).
@timeout 600000
test-each "asm post-opt counts"
    ( "examples/calc.sl" "4" ) ( "tests/general/bigint_test.sl" "2" ) ( "tests/general/vt_screen.sl" "2" )
    need-l2s
    with f fn l ln in
        beside-stdlib
        ref-path f @ fn @ l @ ln @ ao-report
        2dup "[v1] asm post-opt: " assert-contains
        f @ fn @
        "l2s" scratch-path f @ fn @ l @ ln @ ao-report vs
    end
end

#diag-files [*] -> [*]
# The programs the diagnostics tests build, in the scratch directory: an
# error, a checker's warning, two headers declaring labs differently.
word diag-files
    "err.sl" "import stdlib.sl\nword main\n  1 if 2 end\n  frob 0\nend\n" write-scratch 2drop
    "warn.sl" "import stdlib.sl\nword main 1 + puti cr 0 end\n" write-scratch 2drop
    "a.h" "long labs(long x);\n" write-scratch 2drop
    "b.h" "int labs(int x);\n" write-scratch 2drop
    "redef.sl" "import stdlib.sl\ncimport \"a.h\"\ncimport \"b.h\"\nword main -5 labs puti cr 0 end\n" write-scratch 2drop
end

#diag-run [*, prog, prog_len, file, file_len, name, name_len, value | value_len] -> [*, addr | len]
# PROG building the file in the scratch directory with NAME=VALUE (none
# when NAME is empty) in its environment: its status and stderr.
word diag-run
    with p pn f fn k kn v vn in
        scratch p @ pn @ cmd-in f @ fn @ cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "out" cmd_arg
        kn @ if k @ kn @ v @ vn @ cmd_env end
        120000 cmd_timeout run
        rep-err
    end
end

# Diagnostics in l2c's colours (L2_FORCE_COLOR, CLICOLOR_FORCE, NO_COLOR,
# CLICOLOR, else whether stderr is a terminal), byte for byte, and the
# warning of an extern declared again with another signature.
@timeout 300000
test-each "diagnostics"
    ( "err.sl" "L2_FORCE_COLOR" "1" ) ( "err.sl" "CLICOLOR_FORCE" "1" ) ( "err.sl" "L2_FORCE_COLOR" "0" )
    ( "err.sl" "CLICOLOR" "0" ) ( "warn.sl" "L2_FORCE_COLOR" "yes" ) ( "redef.sl" "" "" )
    need-l2s
    with f fn k kn v vn in
        beside-stdlib
        diag-files
        ref-path f @ fn @ k @ kn @ v @ vn @ diag-run
        f @ fn @
        "l2s" scratch-path f @ fn @ k @ kn @ v @ vn @ diag-run vs
    end
end

@timeout 300000
test "--ct-break"
    need-l2s
    "ct_store_values.sl --no-artifact --ct-break ct-store-set --ct-break _ct-store-save"
    with a an in
        "tests/ct" root-path ref-in a @ an @ args "--no-cache" cmd_arg run err
        "tests/ct" root-path s1-own-in a @ an @ args run err 2swap assert-str=
    end
end

#digits? [*, addr | len] -> [* | flag]
# Whether the string is not empty and all digits.
word digits?
    dup 0 == if 2drop 0 ret end
    with a n in 1 n @ upto a @ + c@ is_digit? and end end
end

#profile-rows [*, addr | len] -> [*, addr | len]
# A --ct-profile report as the Python test compared them: its head lines,
# then each word's calls and name, sorted (the times, and the order they
# decide, are the clock's).
word profile-rows
    line-list strlist_new strlist_new
    with sl head body in
        sl @ strlist_len upto
            sl @ swap strlist_get
            with l ln in
                l @ ln @ "[ct-profile]" starts_with? l @ ln @ "     calls" starts_with? or if
                    head @ l @ ln @ strlist_push head swap !
                else
                    l @ ln @ 10 min trim digits? l @ ln @ split_ws strlist_len 3 == and if
                        l @ ln @ split_ws
                        with f in
                            body @ f @ 0 strlist_get "\t" str_cat f @ 2 strlist_get str_cat strlist_push body swap !
                        end
                    end
                end
            end
        end
        head @ joined "--- rows\n" str_cat body @ strlist_sort joined str_cat
    end
end

#ct-profile-case [*, where, where_len | l2s] -> [*, addr | len]
# l2c or stage 1 with --ct-profile (to stderr, stdout or a file) on
# tests/ct/ct_store_values.sl: the rows of each stream and of the file,
# and the status, in one text.
word ct-profile-case
    with w wn l in
        "p.txt" scratch-path unlink drop
        "tests/ct" root-path l @ if s1-own-in else ref-in "--no-cache" cmd_arg end
        "--ct-profile" cmd_arg w @ wn @ args "ct_store_values.sl --no-artifact" args run
        "exit " rc int>s str_cat "\n--- stderr\n" str_cat err profile-rows str_cat
        "--- stdout\n" str_cat out profile-rows str_cat
        "--- file\n" str_cat "p.txt" read-scratch profile-rows str_cat
    end
end

@timeout 300000
test-each "--ct-profile" ( "" ) ( "stdout" ) ( "FILE" )
    need-l2s
    with w wn in
        w @ wn @ "FILE" streq if "p.txt" scratch-path else w @ wn @ end
        with x xn in
            x @ xn @ 0 ct-profile-case w @ wn @ x @ xn @ 1 ct-profile-case vs
        end
    end
end

#dwarf-lines [*, program | program_len] -> [* | sl]
# The lines of fib.sl the program's DWARF line table names (objdump; a
# sequence's end, "-", left out), each once.
word dwarf-lines
    with p pn in
        scratch "objdump" cmd-in "--dwarf=decodedline" cmd_arg p @ pn @ cmd_arg run
        out line-list strlist_new
        with sl keep in
            sl @ strlist_len upto
                sl @ swap strlist_get split_ws
                with f in
                    f @ strlist_len 2 > if
                        f @ 0 strlist_get "fib.sl" ends_with? f @ 1 strlist_get "-" streq not and if
                            keep @ f @ 1 strlist_get parse_int drop int>s strlist_push keep swap !
                        end
                    end
                end
            end
            keep @ sorted-unique
        end
    end
end

@timeout 300000
test "--debug"
    need-l2s
    "tests" root-path ref-in "--no-cache fib.sl --debug -o" args "c" scratch-path cmd_arg run ran-ok
    "tests" root-path s1-own-in "fib.sl --debug -o" args "s" scratch-path cmd_arg run ran-ok
    "c" scratch-path dwarf-lines "s" scratch-path dwarf-lines
    with c s in
        c @ strlist_len 0 assert>
        c @ s @ missing-of "" assert-str=
    end
    "tests" root-path s1-own-in "fib.sl -o" args "p" scratch-path cmd_arg run
    code 0 assert=
    root "s" scratch-path cmd-in run out root "p" scratch-path cmd-in run out assert-str=
    "gdb" have? if
        "tests" root-path s1-own-in "fib.sl --dbg -o" args "g" scratch-path cmd_arg "run\n" cmd_stdin
        120000 cmd_timeout run
        out "numbers printed from the fibonaci sequence" assert-contains
        code 0 assert=
    end
end

@timeout 300000
test-each "--debug: --run and --dbg without an executable" ( "--dbg --no-artifact" ) ( "--run --no-artifact" )
    ( "--run --artifact obj" ) ( "--dbg --artifact static" )
    need-l2s
    with x xn in
        "tests" root-path ref-in "--no-cache fib.sl" args x @ xn @ args "-o" cmd_arg "x" scratch-path cmd_arg run
        rep-err x @ xn @
        "tests" root-path s1-own-in "fib.sl" args x @ xn @ args "-o" cmd_arg "x" scratch-path cmd_arg run
        rep-err vs
    end
end

#coverage-of [* | l2s] -> [*, report, report_len, points | points_len]
# l2c or stage 1 builds tests/fib.sl with --coverage, the program runs and
# writes l2cov.out: the coverage tool's (tools/l2cov.sl) report, and the points of the program
# its covmap lists (sorted, each once, a line each).
word coverage-of
    with l in
        l @ if "s" else "c" end scratch-path
        with p pn in
            scratch l @ if s1-own-in else ref-in "--no-cache" cmd_arg end
            "tests/fib.sl" root-path cmd_arg "--coverage -o" args p @ pn @ cmd_arg run ran-ok
            "l2cov.out" scratch-path unlink drop
            scratch p @ pn @ cmd-in run code 0 assert=
            "l2cov.out" scratch-path exists? assert-true
            l2cov-cmd p @ pn @ cmd_arg "l2cov.out" scratch-path cmd_arg run
            out
            p @ pn @ ".covmap" str_cat read-at line-list strlist_new
            with sl keep in
                sl @ strlist_len upto
                    sl @ swap strlist_get 2dup "/tests/fib.sl" contains? if keep @ -rot strlist_push keep swap ! else 2drop end
                end
                keep @ sorted-unique joined
            end
        end
    end
end

@timeout 300000
test "--coverage"
    need-l2s
    0 coverage-of 1 coverage-of
    with cr crn cp cpn sr srn sp spn in
        cr @ crn @ "lines" assert-contains
        sr @ srn @ cr @ crn @ assert-str=
        sp @ spn @ cp @ cpn @ assert-str=
    end
end

@timeout 300000
test "--coverage without an executable"
    need-l2s
    "tests" root-path ref-in "--no-cache fib.sl --coverage --artifact obj -o" args "x.o" scratch-path cmd_arg run
    rep-err
    "tests" root-path s1-own-in "fib.sl --coverage --artifact obj -o" args "x.o" scratch-path cmd_arg run
    rep-err 2swap assert-str=
end

#busy-source [*] -> [*, addr | len]
# A program that spends its time in one word.
word busy-source
    "import stdlib/stdlib.sl\nword spin 0 200000000 for 1 + end end\nword main spin puti cr 0 end\n"
end

#field [*, line, line_len | i] -> [*, addr | len]
# Field i of the line split at white space ("" when it has fewer).
word field
    with a n i in
        a @ n @ split_ws
        dup strlist_len i @ > if i @ strlist_get else drop "" end
    end
end

@timeout 300000
test "--profile"
    need-l2s
    "busy.sl" busy-source write-scratch 2drop
    scratch s1-own-in "busy.sl --profile -o busy" args run ran-ok
    scratch "busy" scratch-path cmd-in run out "200000000\n" assert-str=
    l2prof-cmd "busy" scratch-path cmd_arg "l2prof.out" scratch-path cmd_arg run
    out line-list
    with sl in
        # (the rows after the two lines of the head: spin first, no branch
        # label of l2s's among them)
        sl @ strlist_len 2 assert>
        strlist_new
        2 sl @ strlist_len range
            sl @ swap strlist_get 2dup trim nip if strlist_push else 2drop end
        end
        with rows in
            rows @ strlist_len 0 assert>
            rows @ 0 strlist_get 2 field "spin" assert-str=
            0 rows @ strlist_len upto rows @ swap strlist_get 2 field "L" starts_with? or end assert-false
        end
        sl @ 0 strlist_get "with their whole call chain" assert-contains
    end
    # (each sample with the words it was called from, walked with l2s's
    # frame table)
    l2prof-cmd "busy" scratch-path cmd_arg "l2prof.out" scratch-path cmd_arg
    "--callers spin" args run
    out "callers of spin" split
    with sl in
        sl @ strlist_len 1 assert>
        sl @ 1 strlist_get line-list
        with ls in
            ls @ strlist_len 2 assert>
            ls @ 2 strlist_get 3 field "main" assert-str=
        end
    end
end

@timeout 300000
test-each "--hot-words" ( "hot.txt" ) ( "missing.txt" )
    need-l2s
    with h hn in
        "busy.sl" busy-source write-scratch 2drop
        "hot.txt" "# hot\nspin\n" write-scratch 2drop
        scratch ref-in "--no-cache busy.sl --hot-words" args h @ hn @ cmd_arg "-o h" args run
        rc err
        with erc e en in
            scratch s1-own-in "busy.sl --hot-words" args h @ hn @ cmd_arg "-o h" args run
            rc erc @ assert=
            err "[error]" count_of e @ en @ "[error]" count_of assert=
            erc @ if err e @ en @ assert-str= end
        end
    end
end

global g_wbuf
global g_wtmp
global g_wlog

#next-line [* | fd] -> [*, addr, len | ok]
# The next line read from fd (a new string, without its newline), or
# 0 0 0 at the end of its output.
word next-line
    with fd in
        g_wtmp @ 0 == if 4096 alloc g_wtmp swap ! end
        begin
            g_wbuf @ strbuf_str 10 index_of_byte
            dup 0 >= if
                with i in
                    g_wbuf @ strbuf_str drop i @ str_copy
                    256 strbuf_new g_wbuf @ strbuf_str i @ 1 + drop-front strbuf_append g_wbuf swap !
                    1 ret
                end
            end
            drop
            fd @ g_wtmp @ 4096 read
            dup 0 <= if drop 0 0 0 ret end
            g_wbuf @ g_wtmp @ rot strbuf_append drop
        again
    end
end

#watch-until [*, fd, text | text_len] -> [*]
# Reads the watcher's lines (keeping those of [watch] in g_wlog) up to one
# holding the text; the test fails when the output ends first.
word watch-until
    with fd t tn in
        begin
            fd @ next-line not if
                2drop "--watch stopped before '" t @ tn @ str_cat "': " str_cat g_wlog @ joined str_cat fail-test ret
            end
            with l ln in
                l @ ln @ "[watch]" starts_with? if g_wlog @ l @ ln @ strlist_push g_wlog swap ! end
                l @ ln @ t @ tn @ contains? if ret end
            end
        again
    end
end

#watch-log [*, dir, dir_len | l2s] -> [*, addr | len]
# l2c (with -I ROOT -I ROOT/stdlib) or stage 1 runs --watch on a program
# in DIR, which then changes: a file under build/, under a hidden
# directory, then under sub/, then the program itself.  The [watch] lines
# it wrote, a line each.
word watch-log
    with d dn l in
        "sub" "build" ".hidden" 3 for d @ dn @ 2swap path_join "x.sl" path_join "" write-at end
        d @ dn @ "a.sl" path_join "import stdlib/stdlib.sl\nword main 7 puti cr 0 end\n" write-at
        l @ if d @ dn @ s1-own-in else d @ dn @ ref-in "--no-cache" cmd_arg own end
        "a.sl --watch -o prog" args
        open_pipe "/dev/null" O_RDWR 0 open_file
        with cmd r w nul in
            cmd @ nul @ w @ nul @ _cmd_fork3
            w @ syscall.close drop nul @ syscall.close drop
            with pid in
                256 strbuf_new g_wbuf swap ! strlist_new g_wlog swap !
                r @ "watching" watch-until
                "build/x.sl" ".hidden/x.sl" "sub/x.sl" 3 for d @ dn @ 2swap path_join "# changed\n" write-at end
                r @ "changed" watch-until
                r @ "watching" watch-until
                d @ dn @ "a.sl" path_join "# more\n" file_append drop
                r @ "changed" watch-until
                r @ "watching" watch-until
                pid @ 9 kill drop pid @ 0 waitpid 2drop
                r @ syscall.close drop
                g_wlog @ joined
            end
        end
    end
end

# --watch builds, then builds again each time a .sl file under the
# source's directory or an -I directory changes (its build and hidden
# directories left out), with l2c's messages and count of files.
@timeout 400000
test "--watch"
    need-l2s
    "c" scratch-path 0 watch-log
    2dup "[watch] sub/x.sl changed; building again" assert-contains
    "s" scratch-path 1 watch-log 2swap assert-str=
end

#preview-lines [*, addr | len] -> [*, addr | len]
# The lines of a report but for the [warn] and [info] ones, a line each.
word preview-lines
    line-list strlist_new
    with sl keep in
        sl @ strlist_len upto
            sl @ swap strlist_get
            with l ln in
                l @ ln @ "[warn]" starts_with? l @ ln @ "[info]" starts_with? or not if
                    keep @ l @ ln @ strlist_push keep swap !
                end
            end
        end
        keep @ joined
    end
end

#rsplit3 [*, addr | len] -> [*, addr | len]
# Python's line.rsplit(" ", 3)[0]: the line without its last three fields
# (separated by single spaces), or up to its first space when it has
# fewer (a slice).
word rsplit3
    with a n in
        n @ 3
        with pos k in
            while k @ 0 > pos @ 0 > and do
                pos @ 1 - pos swap !
                a @ pos @ + c@ 32 == if k @ 1 - k swap ! end
            end
            k @ 0 == if
                a @ pos @
            else
                a @ n @ 32 index_of_byte dup 0 < if drop a @ n @ else a @ swap end
            end
        end
    end
end

#macro-profile-rows [*, addr | len] -> [*, addr | len]
# A --macro-profile report as the Python test compared them: its first
# row, then the others sorted, each without its last three fields (its
# times; the order of the rows they decide is the clock's).
word macro-profile-rows
    line-list strlist_new
    with sl rows in
        sl @ strlist_len upto
            sl @ swap strlist_get
            2dup "[macro-profile]" starts_with? if rsplit3 rows @ -rot strlist_push rows swap ! else 2drop end
        end
        rows @ strlist_len 0 == if "" ret end
        rows @ 0 strlist_get "\n--- rows\n" str_cat
        strlist_new 1 rows @ strlist_len range rows @ swap strlist_get strlist_push end
        strlist_sort joined str_cat
    end
end

#macro-profile-case [*, dir, dir_len, name, name_len, where, where_len | l2s] -> [*, addr | len]
# l2c or stage 1 with --macro-profile (to stderr, stdout or a file) on the
# program NAME in DIR: the rows of each stream and of the file, and
# whether stdout says it wrote the file, in one text.
word macro-profile-case
    with d dn nm nmn w wn l in
        "p.txt" scratch-path unlink drop
        d @ dn @ l @ if s1-own-in else ref-in "--no-cache" cmd_arg end
        nm @ nmn @ cmd_arg "--no-artifact --macro-profile" args w @ wn @ args run
        "--- stderr\n" err macro-profile-rows str_cat "\n--- stdout\n" str_cat out macro-profile-rows str_cat
        "\n--- file\n" str_cat "p.txt" read-scratch macro-profile-rows str_cat
        "\nwrote: " str_cat out "[info] wrote macro profile to" contains? int>s str_cat
    end
end

@timeout 300000
test-each "--macro-preview and --macro-profile" ( "tests" "fib.sl" ) ( "tests/ct" "ct_store_values.sl" )
    ( "tests/macros" "macro_variadic_args.sl" ) ( "tests/macros" "match_alternatives.sl" )
    need-l2s
    with d dn nm nmn in
        d @ dn @ root-path
        with w wn in
            w @ wn @ ref-in nm @ nmn @ cmd_arg "--no-cache --no-artifact --macro-preview" args run err preview-lines
            w @ wn @ s1-own-in nm @ nmn @ cmd_arg "--no-artifact --macro-preview" args run err preview-lines
            2swap assert-str=
            "" "stdout" "p.txt" scratch-path
            3 for
                with x xn in
                    w @ wn @ nm @ nmn @ x @ xn @ 0 macro-profile-case
                    x @ xn @ w @ wn @ nm @ nmn @ x @ xn @ 1 macro-profile-case vs
                end
            end
        end
    end
end

#nested-source [*] -> [*, addr | len]
# Macros named in macros' bodies: they run when the body does, their
# arguments read from the input then, their text the body's output.
word nested-source
    "import stdlib.sl
macro pair (a b) `$a $b +` emit ;
macro gen0 () `100` emit ;
macro gen1 (x) `$x 1000 +` emit ;
macro dbl (x) 0 drop `$x $x +` emit ;
macro cm0 () 0 drop `200` emit `1 +` emit ;
macro outer1 () pair ;
macro outer2 () gen0 `5 +` emit ;
macro outer3 () gen1 ;
macro outer4 () dbl ;
macro outer5 () cm0 `5 +` emit ;
macro outer6 () 1 if pair end ;
macro outer7 () `1` emit dbl `+` emit ;
word main
    outer1 3 4 puti cr outer2 puti cr outer3 7 puti cr outer4 5 puti cr
    outer5 puti cr outer6 6 7 puti cr outer7 8 puti cr 0
end
"
end

@timeout 300000
test "--macro-preview: a macro named in a macro's body"
    need-l2s
    "nested.sl" nested-source write-scratch 2drop
    scratch ref-in "nested.sl --no-cache --macro-preview -o nested_c" args run err preview-lines
    scratch s1-in "-I" cmd_arg "stdlib" root-path cmd_arg "nested.sl --macro-preview -o nested_s" args run
    err preview-lines 2swap assert-str=
    scratch "nested_s" scratch-path cmd-in run out
    2dup split_ws " " join "7 105 1007 10 206 13 17" assert-str=
    scratch "nested_c" scratch-path cmd-in run out assert-str=
end

# ---------------------------------------------------------------------------
#  Assembly compared word by word (l2test's golden-asm way)
# ---------------------------------------------------------------------------

#safe-label [*, name | name_len] -> [*, addr | len]
# The name as an asm label's part (the compilers' sanitize_label): a
# letter, digit or _ as itself, another byte as _XX (hex), _ before a
# leading digit.
word safe-label
    with a n in
        n @ 3 * 2 + strbuf_new
        n @ upto
            a @ + c@
            with c in
                c @ 128 < if c @ is_alnum? c @ 95 == or else 0 end if
                    c @ strbuf_append_char
                else
                    95 strbuf_append_char c @ 4 shr hex_char strbuf_append_char c @ 15 band hex_char strbuf_append_char
                end
            end
        end
        strbuf_detach
        dup if over c@ is_digit? if "_" 2swap str_cat end end
    end
end

#word-names [*, source | source_len] -> [* | sl]
# The names the source defines with word (inline too) or :asm.
word word-names "^\\s*(?:inline\\s+)?(?:word|:asm)\\s+(\\S+)" REGEX_MULTILINE 1 find-all end

#number-of [*, nums, kind, kind_len, key | key_len] -> [*, nums | n]
# The key's number among the keys of its kind, in the order they were
# first seen; nums is a list of "KIND\tKEY\tN" (a new key is added: use
# the list returned).
word number-of
    with nums k kn y yn in
        k @ kn @ "\t" str_cat
        with kp kpn in
            kp @ kpn @ y @ yn @ str_cat "\t" str_cat
            with p pn in
                -1 0
                with found cnt in
                    nums @ strlist_len upto
                        nums @ swap strlist_get
                        2dup p @ pn @ starts_with? if
                            pn @ drop-front parse_int drop found swap !
                        else
                            kp @ kpn @ starts_with? if cnt @ 1 + cnt swap ! end
                        end
                    end
                    found @ 0 >= if
                        nums @ found @
                    else
                        nums @ p @ pn @ cnt @ int>s str_cat strlist_push cnt @
                    end
                end
            end
        end
    end
end

#renumber [*, nums, line, line_len, re | mode] -> [*, nums, addr | len]
# The line with each label the regex matches numbered in order of first
# sight (nums keeps the numbers given).  Mode 0: golden-asm's (PREFIX_N
# of L_..., str and flt); 1: the stack cache test's (syscall and bss_list
# too, a match followed by a letter or digit not taken, and __inlN,
# __unrN); 2: the SSA test's (KIND#N; str and S one kind).
word renumber
    with nums a n re mode in
        n @ 16 + strbuf_new 0
        with sb pos in
            while pos @ n @ <= if re @ a @ n @ pos @ regex_search_from else 0 end do
                re @ 0 regex_group
                with ms me in
                    sb @ a @ pos @ + ms @ pos @ - strbuf_append drop
                    re @ 1 regex_group drop 0 >= if
                        re @ a @ 1 group re @ a @ 2 group
                        with g1 g1n g2 g2n in
                            mode @ 1 == me @ n @ < and if a @ me @ + c@ is_alnum? else 0 end if
                                # (the lookahead (?=\b|_) fails: the match is not taken)
                                sb @ a @ ms @ + c@ strbuf_append_char drop
                                ms @ 1 + pos swap !
                            else
                                mode @ 2 == if
                                    g1 @ g1n @ "str" streq g1 @ g1n @ "S" streq or if "str" else g1 @ g1n @ end
                                    with kd kdn in
                                        nums @ kd @ kdn @ g1 @ g1n @ " " str_cat g2 @ g2n @ str_cat number-of
                                        swap nums swap !
                                        sb @ kd @ kdn @ strbuf_append "#" strbuf_append swap strbuf_append_int drop
                                    end
                                else
                                    nums @ g1 @ g1n @ g2 @ g2n @ number-of swap nums swap !
                                    sb @ g1 @ g1n @ strbuf_append "_" strbuf_append swap strbuf_append_int drop
                                end
                                me @ pos swap !
                            end
                        end
                    else
                        re @ a @ 3 group re @ a @ 4 group
                        with g3 g3n g4 g4n in
                            nums @ g3 @ g3n @ g4 @ g4n @ number-of swap nums swap !
                            sb @ "__" strbuf_append g3 @ g3n @ strbuf_append swap strbuf_append_int drop
                        end
                        me @ pos swap !
                    end
                end
            end
            pos @ n @ < if sb @ a @ pos @ + n @ pos @ - strbuf_append drop end
            nums @ sb @ strbuf_detach
        end
    end
end

#asm-head [*, line | line_len] -> [*, head, head_len | flag]
# A label line's label (the part before its first colon) and 1, for a
# line ending (but for white space) with a colon; else 0 0 0.
word asm-head
    2dup rtrim ":" ends_with? if 58 str_cut drop 2drop 1 else 2drop 0 0 0 end
end

#golden-word-asm [*, asm, asm_len, source | source_len] -> [*, addr | len]
# tools/l2test.sl's golden-asm: the code of the words the source
# defines (each w_NAME: block still written, with the branch labels and
# directives that follow it), its labels L_..., str_N and flt_N numbered
# in order.
word golden-word-asm
    with a an s sn in
        strlist_new
        s @ sn @ word-names
        with wanted names in
            names @ strlist_len upto
                names @ swap strlist_get safe-label dup 0 == if 2drop "anon" end "w_" 2swap str_cat
                wanted @ -rot strlist_push wanted swap !
            end
            wanted @
        end
        "\\b(L_[A-Za-z_]*?|str|flt)_(\\d+)\\b" 0 regex_compile
        a @ an @ line-list 0 strlist_new 256 strbuf_new
        with wanted re sl keep nums sb in
            sl @ strlist_len upto
                sl @ swap strlist_get
                with l ln in
                    ln @ if l @ c@ is_space? not else 0 end if
                        l @ ln @ asm-head
                        with h hn hd in
                            hd @ h @ hn @ "w_" starts_with? and if
                                wanted @ h @ hn @ strlist_has? keep swap !
                            else
                                hd @ not h @ hn @ "L_" starts_with? h @ hn @ "." starts_with? or not or if
                                    0 keep swap !
                                end
                            end
                        end
                    end
                    keep @ if
                        nums @ l @ ln @ rtrim re @ 0 renumber
                        sb @ -rot strbuf_append 10 strbuf_append_char drop
                        nums swap !
                    end
                end
            end
            re @ regex_free
            sb @ strbuf_detach
        end
    end
end

#pairs-get [*, pairs, name | name_len] -> [*, addr, len | found]
# The text kept under the name in a list of name, text pairs (the last
# one).
word pairs-get
    with ps nm nmn in
        0 0 0
        ps @ strlist_len 2 / upto
            2 * with i in
                ps @ i @ strlist_get nm @ nmn @ streq if drop 2drop ps @ i @ 1 + strlist_get 1 end
            end
        end
    end
end

#pairs-names [* | pairs] -> [* | sl]
# The names of a list of name, text pairs, sorted, each once.
word pairs-names
    with ps in
        strlist_new
        ps @ strlist_len 2 / upto 2 * ps @ swap strlist_get strlist_push end
        sorted-unique
    end
end

#cache-words [*, asm, asm_len, source | source_len] -> [* | pairs]
# The stack cache test's words(): l2s's string labels (S12) as l2c's
# (str_12), golden-word-asm, then each w_ block (name, text pairs) with
# its labels and copies (__inlN, __unrN) numbered in order on its own.
word cache-words
    with a an s sn in
        a @ an @ "\\bS(\\d+)\\b" 0 "str_\\1" re-replace s @ sn @ golden-word-asm line-list
        strlist_new 0 0 0
        "\\b(L_[A-Za-z_]*?|str|flt|syscall|bss_list)_(\\d+)|__(inl|unr)(\\d+)" 0 regex_compile
        strlist_new
        with sl ps cur curn sb re nums in
            sl @ strlist_len upto
                sl @ swap strlist_get
                with l ln in
                    l @ ln @ "w_" starts_with? l @ ln @ ":" ends_with? and if
                        sb @ if ps @ cur @ curn @ strlist_push sb @ strbuf_detach strlist_push ps swap ! end
                        l @ ln @ 1 - curn swap ! cur swap !
                        256 strbuf_new sb swap ! strlist_new nums swap !
                    else
                        sb @ if
                            nums @ l @ ln @ re @ 1 renumber
                            sb @ -rot strbuf_append 10 strbuf_append_char drop nums swap !
                        end
                    end
                end
            end
            sb @ if ps @ cur @ curn @ strlist_push sb @ strbuf_detach strlist_push ps swap ! end
            re @ regex_free
            ps @
        end
    end
end

#after-underscore [*, addr | len] -> [*, addr | len]
# The part of the string after its first _ ("" when it has none; a slice).
word after-underscore 95 str_cut drop 2swap 2drop end

#ssa-words [*, asm, asm_len, source | source_len] -> [* | pairs]
# The SSA test's words(): the w_ and wr_ blocks of the source's words
# (name, text pairs), the form's labels L_irN_ as L_ir_, each block's
# labels and strings numbered in order on its own (KIND#N).
word ssa-words
    with a an s sn in
        strlist_new s @ sn @ word-names
        with wanted names in
            names @ strlist_len upto
                names @ swap strlist_get safe-label wanted @ -rot strlist_push wanted swap !
            end
            wanted @
        end
        a @ an @ line-list strlist_new 0 0 0
        "\\b(L_[A-Za-z_]*?|str|flt|S)_?(\\d+)\\b" 0 regex_compile
        "\\bL_ir\\d+_" 0 regex_compile
        strlist_new
        with wanted sl ps cur curn sb re irre nums in
            sl @ strlist_len upto
                sl @ swap strlist_get
                with l ln in
                    0
                    ln @ if l @ c@ is_space? not else 0 end if
                        l @ ln @ asm-head
                        with h hn hd in
                            hd @ h @ hn @ "w_" starts_with? h @ hn @ "wr_" starts_with? or and if
                                drop 1
                                sb @ if ps @ cur @ curn @ strlist_push sb @ strbuf_detach strlist_push ps swap ! end
                                0 sb swap !
                                wanted @ h @ hn @ after-underscore strlist_has? if
                                    h @ hn @ curn swap ! cur swap !
                                    256 strbuf_new sb swap ! strlist_new nums swap !
                                end
                            else
                                hd @ not h @ hn @ "L_" starts_with? h @ hn @ "." starts_with? or not or if
                                    sb @ if ps @ cur @ curn @ strlist_push sb @ strbuf_detach strlist_push ps swap ! end
                                    0 sb swap !
                                end
                            end
                        end
                    end
                    not sb @ 0 != and if
                        l @ ln @ rtrim irre @ -rot "L_ir_" irre-replace
                        nums @ -rot re @ 2 renumber
                        sb @ -rot strbuf_append 10 strbuf_append_char drop nums swap !
                    end
                end
            end
            sb @ if ps @ cur @ curn @ strlist_push sb @ strbuf_detach strlist_push ps swap ! end
            re @ regex_free irre @ regex_free
            ps @
        end
    end
end

#irre-replace [*, re, text, text_len, repl | repl_len] -> [*, addr | len]
# regex_replace with a compiled regex.
word irre-replace regex_replace end

#same-words [*, label, label_len, expected, actual | names] -> [*]
# Each of the words (a list of names) has the same text in both lists of
# name, text pairs; the label and the word's name name a failure.
word same-words
    with l ln e ac nms in
        nms @ strlist_len upto
            nms @ swap strlist_get
            with w wn in
                l @ ln @ " " str_cat w @ wn @ str_cat
                ac @ w @ wn @ pairs-get drop e @ w @ wn @ pairs-get drop same
            end
        end
    end
end

#common-names [*, a | b] -> [* | sl]
# The names both lists of pairs have, sorted.
word common-names
    with a b in
        strlist_new a @ pairs-names
        with out an in
            an @ strlist_len upto
                an @ swap strlist_get b @ 2 pick 2 pick pairs-get nip nip if out @ -rot strlist_push out swap ! else 2drop end
            end
            out @
        end
    end
end

#asm-of [*, dir, dir_len, name, name_len, options, options_len | l2s] -> [*, addr | len]
# The assembly l2c or stage 1 (with -I ROOT/stdlib, and -I ROOT for l2s)
# writes for the program NAME in DIR with the options; the test fails
# when stage 1 fails.
word asm-of
    with d dn nm nmn o on l in
        d @ dn @ l @ if s1-in "-I" cmd_arg "stdlib" root-path cmd_arg "-I" cmd_arg root cmd_arg else ref-in end
        l @ not if "-I" cmd_arg "stdlib" root-path cmd_arg end
        nm @ nmn @ cmd_arg "--emit-asm -o -" args o @ on @ args run
        l @ if ran-ok end
        out
    end
end

@timeout 300000
test-each "optimizer: the peephole's snapshots" ( "peephole_words" ) ( "peephole_literals" )
    need-l2s
    with nm nmn in
        "tests/optimizer/" nm @ nmn @ str_cat root-path
        with b bn in
            "tests/optimizer" root-path s1-in "-I" cmd_arg "stdlib" root-path cmd_arg "--emit-asm -o -" args
            nm @ nmn @ ".sl" str_cat cmd_arg
            b @ bn @ ".meta.json" str_cat exists? if
                b @ bn @ ".meta.json" str_cat read-json "compile_args" json_get add-json-args
            end
            run ran-ok
            out b @ bn @ ".sl" str_cat read-at golden-word-asm
            b @ bn @ ".asm.golden" str_cat read-at assert-str=
        end
    end
end

#opt-source [*] -> [*, addr | len]
# A program with something for each pass of the optimizer.
word opt-source
    "import stdlib.sl
word sq dup * end
word sum3 0 3 for r@ + end end
word f 1.5 drop 0.1 drop \"a\\tb\" drop 2 3 + drop 1 if 2 else 3 end drop &sq drop end
word g with a b in a @ b @ + end end
word h 5 match [1] => 2 [_] => 3 end end
word k [ 1 2 ] drop begin 1 again end
word w while 1 do 2 drop end 3 for break end end
word tw 3 sq puti end noinline
word main 3 sq puti cr sum3 puti cr tw cr 0 end
"
end

#body [*, asm, asm_len, word | word_len] -> [*, addr | len]
# The code of w_WORD in the assembly, up to the next w_ label ("" when
# it is not there).
word body
    with a an w wn in
        "\nw_" w @ wn @ str_cat ":\n" str_cat
        with h hn in
            a @ an @ h @ hn @ index_of
            dup 0 < if drop "" ret end
            a @ an @ rot hn @ + drop-front
            2dup "\nw_" index_of dup 0 >= if nip else drop end
        end
    end
end

@timeout 300000
test "optimizer: its switches"
    need-l2s
    "opt.sl" opt-source write-scratch 2drop
    strlist_new
    with outs in
        "" "-O0" "-O2" "--no-peephole" "--no-auto-inline" "--no-asm-opt" "--no-loop-unroll --no-folding"
        "--no-string-dedup"
        8 for
            with o on in
                scratch "opt.sl" o @ on @ 1 asm-of outs @ o @ on @ strlist_push -rot strlist_push outs swap !
                scratch s1-in "-I" cmd_arg "stdlib" root-path cmd_arg "--run opt.sl -o opt" args o @ on @ args run
                o @ on @ out line-list
                with sl in
                    "" sl @ strlist_len 3 - 0 max sl @ strlist_len range sl @ swap strlist_get str_cat "\n" str_cat end
                end
                "9\n6\n9\n" same
            end
        end
        # (a jmp in tail position, as l2c's at each level, tw noinline so
        # that it is called and written, not copied into main and left out;
        # and the copy of sq, not at -O0)
        outs @ "" pairs-get drop "tw" body "    jmp w_puti" assert-contains
        outs @ "-O0" pairs-get drop "tw" body "    jmp w_puti" assert-contains
        outs @ "" pairs-get drop "main" body "call w_sq" assert-not-contains
        outs @ "-O0" pairs-get drop "main" body "call w_sq" assert-contains
        outs @ "" pairs-get drop outs @ "--no-asm-opt" pairs-get drop assert-str!=
        scratch s1-in "-I" cmd_arg "stdlib" root-path cmd_arg "--emit-asm -o - opt.sl" args
        "L2_OPT_DISABLE" "asm nop,asm self-move,asm trivial-arith,asm thread-jumps,asm jump-to-next,asm unreachable,asm invert-branch,asm label-collapse,asm forward-loads,asm dead-stores,asm blank-runs"
        cmd_env run
        out outs @ "--no-asm-opt" pairs-get drop assert-str=
    end
end

@timeout 300000
test-each "optimizer: --emit-ir" ( "" "opt.sl" ) ( "tests/optimizer" "codegen.sl" ) ( "tests/general" "else_if_chains.sl" )
    ( "tests/general" "str_test.sl" )
    need-l2s
    with d dn nm nmn in
        "opt.sl" opt-source write-scratch 2drop
        dn @ if d @ dn @ root-path else scratch end
        with w wn in
            w @ wn @ ref-in nm @ nmn @ cmd_arg "--emit-ir" cmd_arg run rep-out
            nm @ nmn @
            w @ wn @ s1-in "-I" cmd_arg "stdlib" root-path cmd_arg "-I" cmd_arg root cmd_arg nm @ nmn @ cmd_arg
            "--emit-ir" cmd_arg run rep-out vs
        end
    end
end

# --emit-ir prints l2c's ops for every program of tests/, extra_tests/,
# examples/ and docs/ (in four shards).
@timeout 1200000
test-each "--emit-ir" ( 0 ) ( 1 ) ( 2 ) ( 3 )
    need-l2s
    with shard in
        "tests" ".sl" files-under "extra_tests" ".sl" files-under strlist_extend
        "examples" ".sl" files-under strlist_extend "docs" ".sl" files-under strlist_extend
        with sl in
            sl @ strlist_len 0 assert>
            sl @ strlist_len upto
                dup 4 % shard @ == if
                    sl @ swap strlist_get
                    with p pn in
                        root ref-in p @ pn @ cmd_arg "--emit-ir" cmd_arg 60000 cmd_timeout run out
                        p @ pn @ rel
                        root s1-in p @ pn @ cmd_arg "--emit-ir" cmd_arg 60000 cmd_timeout run out vs
                    end
                else drop end
            end
        end
    end
end

#cfg-labels [*, addr | len] -> [*, addr | len]
# The graph with its branch labels' numbers taken out (L_x_N).
word cfg-labels "L_([a-z_]+)_\\d+" 0 "L_\\1_N" re-replace end

@timeout 300000
test "--dump-cfg"
    need-l2s
    root ref-in "selfhost/hello.sl" root-path cmd_arg "--no-artifact --dump-cfg" args "c.dot" scratch-path cmd_arg
    run ran-ok
    root s1-in "selfhost/hello.sl" root-path cmd_arg "--no-artifact --dump-cfg" args "s.dot" scratch-path cmd_arg
    run ran-ok
    out "[info] wrote " "s.dot" scratch-path str_cat assert-contains
    "s.dot" read-scratch cfg-labels "c.dot" read-scratch cfg-labels assert-str=
end

#dce-source [*] -> [*, addr | len]
# Words main does not reach, one copied inline, ones reached through a
# word pointer, an :asm body's call, and preserve.
word dce-source
    "import stdlib.sl
word unused 1 2 + puti cr end
word unused_too unused end
word used 40 + end noinline
word tiny 1 + end
word pointed 7 end
word asm_called 5 end
:asm calls_it {
    call w_asm_called
} ;
preserve word kept 3 end
word main 2 used tiny puti cr &pointed call puti cr calls_it puti cr 0 end
"
end

#asm-words [*, addr | len] -> [* | sl]
# The w_ labels the assembly defines, sorted, each once.
word asm-words "^(w_\\S+):" REGEX_MULTILINE 1 find-all sorted-unique end

#dce-words [*, dir, dir_len, name, name_len, options, options_len | l2s] -> [* | sl]
# The words l2c (--no-cache) or stage 1 (-I ROOT/stdlib -I ROOT) writes
# for the program NAME in DIR with the options; the test fails when it
# fails.
word dce-words
    with d dn nm nmn o on l in
        d @ dn @ l @ if
            s1-in "-I" cmd_arg "stdlib" root-path cmd_arg "-I" cmd_arg root cmd_arg
        else
            ref-in "--no-cache" cmd_arg
        end
        "--emit-asm -o -" args nm @ nmn @ cmd_arg o @ on @ args run ran-ok
        out asm-words
    end
end

@timeout 300000
test "dce"
    need-l2s
    "dce.sl" dce-source write-scratch 2drop
    scratch "dce.sl" "" 1 dce-words
    with written in
        "w_main w_used w_pointed w_asm_called w_kept" 32 split_char
        with sl in sl @ strlist_len upto sl @ swap strlist_get written @ -rot strlist_has? assert-true end end
        "w_unused w_unused_too w_tiny w_calls_it" 32 split_char
        with sl in sl @ strlist_len upto sl @ swap strlist_get written @ -rot strlist_has? assert-false end end
        written @ joined scratch "dce.sl" "" 0 dce-words joined assert-str=
    end
    "w_unused\nw_unused_too\nw_tiny\n" line-list scratch "dce.sl" "--no-dce" 1 dce-words missing-of "" assert-str=
    scratch s1-in "-I" cmd_arg "stdlib" root-path cmd_arg "--run dce.sl -o dce" args run
    out line-list
    with sl in
        "" sl @ strlist_len 3 - 0 max sl @ strlist_len range sl @ swap strlist_get str_cat "\n" str_cat end
        "43\n7\n5\n" assert-str=
    end
end

#but-syscall [* | sl] -> [*, addr | len]
# The list but w_syscall, a line each.
word but-syscall
    with sl in
        strlist_new
        sl @ strlist_len upto sl @ swap strlist_get 2dup "w_syscall" streq if 2drop else strlist_push end end
        joined
    end
end

@timeout 300000
test-each "dce: the words of test programs" ( "tests" "hashmap.sl" ) ( "tests/general" "callback_narrow.sl" )
    ( "tests/general" "inline_preserve.sl" ) ( "tests/optimizer" "peephole_words.sl" )
    ( "tests/general" "else_if_chains.sl" )
    need-l2s
    with d dn nm nmn in
        d @ dn @ root-path nm @ nmn @ "" 1 dce-words but-syscall
        d @ dn @ root-path nm @ nmn @ "" 0 dce-words but-syscall assert-str=
    end
end

#eliminated [*, dir, dir_len, name, name_len | l2s] -> [*, addr | len]
# The payloads of the dce.eliminate events l2c (--no-cache) or stage 1
# (-I ROOT/stdlib -I ROOT) writes for the program NAME in DIR, a line each
# (with sorted keys: Python's dicts compare so).
word eliminated
    with d dn nm nmn l in
        "dce.jsonl" scratch-path unlink drop
        d @ dn @ l @ if
            s1-in "-I" cmd_arg "stdlib" root-path cmd_arg "-I" cmd_arg root cmd_arg
        else
            ref-in "--no-cache" cmd_arg
        end
        nm @ nmn @ cmd_arg "--no-artifact --events-stream" args "dce.jsonl" scratch-path cmd_arg
        "--events-filter dce.*" args run
        "dce.jsonl" read-scratch line-list 256 strbuf_new
        with sl sb in
            sl @ strlist_len upto
                sl @ swap strlist_get json_parse "payload" json_get py-json sb @ -rot strbuf_append
                10 strbuf_append_char drop
            end
            sb @ strbuf_detach
        end
    end
end

@timeout 300000
test-each "dce: dce.eliminate" ( "" "dce.sl" ) ( "tests" "core_bitops.sl" ) ( "tests" "arr_dynamic.sl" )
    need-l2s
    with d dn nm nmn in
        "dce.sl" dce-source write-scratch 2drop
        dn @ if d @ dn @ root-path else scratch end
        with w wn in
            w @ wn @ nm @ nmn @ 0 eliminated
            dup 0 assert>
            w @ wn @ nm @ nmn @ 1 eliminated 2swap assert-str=
        end
    end
end

#sys-source [*] -> [*, addr | len]
# The builtin syscall with literals before it: a count out of [0, 6]
# stays on the stack for the code that clamps it, -1 too.
word sys-source
    "import stdlib.sl
word main
    -1 39 syscall 0 > puti cr
    0 0 0 0 0 0 7 39 syscall 0 > puti cr
    0 39 syscall 0 > puti cr
    39 0 swap syscall 0 > puti cr
    depth puti cr
    0
end
"
end

@timeout 300000
test-each "stack cache: the builtin syscall" ( 0 ) ( 1 )
    need-l2s
    with l in
        "sys.sl" sys-source write-scratch 2drop
        scratch l @ if s1-in else ref-in end "-I" cmd_arg "stdlib" root-path cmd_arg "sys.sl -o sys" args run ran-ok
        root "sys" scratch-path cmd-in run out "1\n1\n1\n1\n0\n" assert-str=
    end
end

# A plain build's code is l2c's, its stack cache's (values in registers
# and constants, loop heads, the builtin syscall in place, else-chains to
# their first if's end, lists, floats from their data): each word the
# program defines and both write is l2c's word for word (labels and data
# numbered in order), with the options that turn the cache off (-O0,
# --no-peephole, --no-auto-inline) and the others.
@timeout 300000
test-each "stack cache" ( "" ) ( "-O0" ) ( "-O2" ) ( "--no-peephole" ) ( "--no-auto-inline" ) ( "--no-asm-opt" )
    need-l2s
    with o on in
        "sys.sl" sys-source write-scratch 2drop
        "tests/optimizer/codegen.sl" "tests/optimizer/peephole_words.sl" "tests/optimizer/peephole_literals.sl"
        "tests/general/else_if_chains.sl" "tests/general/unsigned.sl" "SCRATCH/sys.sl"
        "tests/general/cimport_builtin_syscall.sl" "tests/general/bss_list_literal.sl"
        "tests/optimizer/ir_list_literals.sl" "tests/general/extern_float.sl" "tests/general/callbacks.sl"
        "tests/general/inline_word_pointer.sl"
        12 for
            2dup "SCRATCH/" starts_with? if 8 drop-front scratch-path else root-path end
            with p pn in
                p @ pn @ read-at
                with src srcn in
                    p @ pn @ path_dir p @ pn @ path_base o @ on @ 0 asm-of src @ srcn @ cache-words
                    p @ pn @ path_dir p @ pn @ path_base o @ on @ 1 asm-of src @ srcn @ cache-words
                    with want got in
                        want @ got @ common-names
                        with common in
                            common @ strlist_len 0 assert>
                            p @ pn @ rel " " str_cat o @ on @ str_cat want @ got @ common @ same-words
                        end
                        # (the cache's registers in a plain build: not with it off)
                        p @ pn @ "/codegen.sl" ends_with? if
                            got @ "w_count_2din_2drange" pairs-get assert-true
                            o @ on @ "" streq if
                                "r10" assert-contains
                            else
                                o @ on @ "-O0 --no-peephole --no-auto-inline" one-of? if
                                    "r10" assert-not-contains
                                else 2drop end
                            end
                        end
                    end
                end
            end
        end
    end
end

#ir-labels [*, addr | len] -> [* | sl]
# The labels of the words l2c's --ir-report says its SSA form compiled.
word ir-labels
    "^\\[ir\\] (\\S+): compiled" REGEX_MULTILINE 1 find-all
    with sl in
        strlist_new sl @ strlist_len upto sl @ swap strlist_get safe-label strlist_push end
    end
end

#ssa-cmd [*, name, name_len | l2s] -> [* | cmd]
# l2c (--no-cache) or stage 1 (-I ROOT/stdlib) on tests/optimizer/NAME
# at -O3 with --ir-report, its assembly on stdout.
word ssa-cmd
    with nm nmn l in
        "tests/optimizer" root-path l @ if s1-in "-I" cmd_arg "stdlib" root-path cmd_arg else ref-in end
        nm @ nmn @ cmd_arg l @ not if "--no-cache" cmd_arg end "-O3 --ir-report --emit-asm -o -" args
    end
end

#ssa-asm [*, name, name_len | l2s] -> [*]
# Runs ssa-cmd.
word ssa-asm ssa-cmd run end

# -O3: l2c's SSA form (main.c's, in selfhost/l2s_ssa_c.sl): the
# code of the words of l2c's tests of it is l2c's, word for word (branch
# labels and string literals renumbered), --ir-report tells what l2c's
# tells of them, and the programs run as l2c builds them.
@timeout 300000
test-each "SSA form"
    ( "ir_bounds" ) ( "ir_close_loops" ) ( "ir_cmp_floor" ) ( "ir_copy_loops" ) ( "ir_count_loops" )
    ( "ir_dead_stores" ) ( "ir_div_nonneg" ) ( "ir_divmod" ) ( "ir_fold_addr" ) ( "ir_forward_puts" )
    ( "ir_hoist_common" ) ( "ir_known_branches" ) ( "ir_late_saves" ) ( "ir_lea_arith" ) ( "ir_licm" )
    ( "ir_load_ops" ) ( "ir_low_bits" ) ( "ir_memory_ops" ) ( "ir_minmax_regs" ) ( "ir_mod_div" )
    ( "ir_mul_steps" ) ( "ir_pre_loads" ) ( "ir_rotate" ) ( "ir_rswap" ) ( "ir_shrink_wrap" )
    ( "ir_sign_flags" ) ( "ir_sink_adj" ) ( "ir_sink_counts" ) ( "ir_slot_ops" ) ( "ir_thread_known" )
    ( "ir_asm_regs" )
    need-l2s
    with nm nmn in
        "tests/optimizer/" nm @ nmn @ str_cat ".sl" str_cat root-path
        with s sn in
            s @ sn @ read-at
            with src srcn in
                s @ sn @ path_base 0 ssa-asm out src @ srcn @ ssa-words err
                s @ sn @ path_base 1 ssa-asm ran-ok out src @ srcn @ ssa-words err
                with exp ee een act ae aen in
                    exp @ strlist_len 0 assert>
                    nm @ nmn @ exp @ act @ exp @ act @ common-names same-words
                    # (what l2c's report says of the program's own words is in l2s's)
                    src @ srcn @ word-names ee @ een @ line-list strlist_new
                    with own sl report in
                        sl @ strlist_len upto
                            sl @ swap strlist_get
                            with l ln in
                                l @ ln @ "[ir] " starts_with? if
                                    own @ l @ ln @ 5 drop-front 58 str_cut drop 2drop strlist_has? if
                                        report @ l @ ln @ strlist_push report swap !
                                    end
                                end
                            end
                        end
                        report @ strlist_len 0 assert>
                        report @ ae @ aen @ line-list missing-of "" assert-str=
                    end
                end
            end
            "tests/optimizer" root-path s1-in "-I" cmd_arg "stdlib" root-path cmd_arg s @ sn @ path_base cmd_arg
            "-O3 --run -o" args nm @ nmn @ "_o3" str_cat scratch-path cmd_arg run
            out line-list
            with sl in
                256 strbuf_new
                sl @ strlist_len upto
                    sl @ swap strlist_get 2dup "[info]" starts_with? if 2drop else strbuf_append 10 strbuf_append_char end
                end
                strbuf_detach
            end
            s @ sn @ ".sl" strip_suffix drop ".expected" str_cat read-at assert-str=
        end
    end
end

# The form's testing switches (L2_IR_OFF, L2_IR_REGS, L2_IR_SKIP,
# L2_IR_NO_REGISTER_CALLS, L2_IR_VERIFY): the words l2c's form compiled
# have l2c's code.
@timeout 300000
test-each "SSA form: its switches" ( "L2_IR_OFF=ir_rotate,ir_late_saves,ir_slot_ops,ir_split_frame,ir_gvn_keep_loads" )
    ( "L2_IR_REGS=3" ) ( "L2_IR_NO_REGISTER_CALLS=1" ) ( "L2_IR_SKIP=ack,is_even" ) ( "L2_IR_VERIFY=1" )
    need-l2s
    with e en in
        e @ en @ 61 str_cut drop
        with k kn v vn in
            "ir_rotate" "ir_late_saves" "ir_register_calls"
            3 for
                ".sl" str_cat
                with nm nmn in
                    "tests/optimizer/" nm @ nmn @ str_cat root-path read-at
                    with src srcn in
                        nm @ nmn @ 0 ssa-cmd k @ kn @ v @ vn @ cmd_env run
                        out src @ srcn @ ssa-words err ir-labels
                        nm @ nmn @ 1 ssa-cmd k @ kn @ v @ vn @ cmd_env run ran-ok
                        out src @ srcn @ ssa-words
                        with exp compiled act in
                            strlist_new exp @ act @ common-names
                            with checked common in
                                common @ strlist_len upto
                                    common @ swap strlist_get
                                    2dup after-underscore compiled @ -rot strlist_has? if
                                        checked @ -rot strlist_push checked swap !
                                    else 2drop end
                                end
                                checked @ strlist_len 0 assert>
                                nm @ nmn @ " " str_cat e @ en @ str_cat exp @ act @ checked @ same-words
                            end
                        end
                    end
                end
            end
        end
    end
end

# --preview prints l2c's report: the compile-time code the parse ran (a
# compile-time word, the immediate words a macro and the stdlib run) and
# the transformed source; a flags pragma turns it on as --preview does;
# a DSL's rewrites and macros: the tokens read through the inputs under
# an expansion, the places the macros' text gives.
@timeout 300000
test-each "--preview" ( "tests/ct" "ct_store_values.sl" "--preview" )
    ( "tests/macros" "macro_variadic_args.sl" "--preview" ) ( "tests/general" "flags_preview.sl" "" )
    ( "extra_tests" "fn_dsl_test.sl" "--preview" )
    need-l2s
    with d dn nm nmn f fn in
        d @ dn @ root-path ref-in nm @ nmn @ cmd_arg "--no-cache --no-artifact" args f @ fn @ args run
        out "[preview] end" assert-contains
        rep-out "\n--- stderr\n" str_cat err preview-warnless str_cat
        nm @ nmn @
        d @ dn @ root-path s1-own-in nm @ nmn @ cmd_arg "--no-artifact" args f @ fn @ args run
        rep-out "\n--- stderr\n" str_cat err preview-warnless str_cat vs
    end
end

#preview-warnless [*, addr | len] -> [*, addr | len]
# The lines but for the [warn] ones, a line each.
word preview-warnless
    line-list strlist_new
    with sl keep in
        sl @ strlist_len upto
            sl @ swap strlist_get 2dup "[warn]" starts_with? if 2drop else keep @ -rot strlist_push keep swap ! end
        end
        keep @ joined
    end
end

# ---------------------------------------------------------------------------
#  The event stream (tools/c_events_parity.py's cleaning)
# ---------------------------------------------------------------------------

#without-keys [*, object, keys | keys_len] -> [* | object]
# A new object with the members of the object but those whose key is one
# of the keys (split at spaces); the node itself when it is not an
# object.
word without-keys
    with o k kn in
        o @ json_type JSON_OBJECT != if o @ ret end
        json_new_object
        o @ json_len upto
            with i in
                o @ i @ json_key_at
                with key keyn in
                    key @ keyn @ k @ kn @ one-of? not if key @ keyn @ o @ i @ json_at json_set end
                end
            end
        end
    end
end

#clean [* | node] -> [* | node]
# c_events_parity.py's _clean: the value without timestamps, durations,
# handle ids, the intrinsic flags, a restore point's id and position; a
# string starting with byte 1 starts with byte 0 instead.
word clean
    with v in
        v @ json_type match
            [JSON_STRING] =>
                v @ json_str dup if over c@ 1 == else 0 end if
                    with a n in 16 strbuf_new 0 strbuf_append_char a @ n @ 1 drop-front strbuf_append strbuf_detach end
                    json_new_str
                else 2drop v @ end
            [JSON_ARRAY] =>
                json_new_array v @ json_len upto v @ swap json_at clean json_push end
            [JSON_OBJECT] =>
                v @ "kind" json_get dup if
                    json_str "DefinitionHandle RewriteHandle TokenHookHandle EventSubscriptionHandle" one-of?
                else drop 0 end
                if
                    json_new_object "kind" v @ "kind" json_get json_str json_new_str json_set
                else
                    json_new_object
                    v @ json_len upto
                        with i in
                            v @ i @ json_key_at
                            with key keyn in
                                key @ keyn @
                                "timestamp_ns duration_ns restore-point-id compile-time-intrinsic? runtime-intrinsic? emission-intrinsic?"
                                one-of? not if
                                    key @ keyn @ v @ i @ json_at clean
                                    key @ keyn @ "restore-point" streq if "id pos" without-keys end
                                    json_set
                                end
                            end
                        end
                    end
                end
            [_] => v @
        end
    end
end

#event-names [*, spec | spec_len] -> [*, addr | len]
# The event names a row of the test selects (split at spaces; * for all):
# @events, @ct, @recovery and @defs stand for the Python test's sets.
word event-names
    "@events" "import.begin import.end word.compile.begin compile word.compile.end definition.candidates.changed definition.selection.changed compile.begin compile.end rewrite.applied compiler.error macro.expansion" replace
    "@recovery" "ct.execute.begin ct.execute.end compile.recovery.start compile.recovery.end" replace
    "@ct" "ct.execute.begin ct.execute.end" replace
    "@defs" "word.compile.begin definition.candidates.changed definition.selection.changed compile.begin" replace
end

#event-rows [*, dir, dir_len, args, args_len, names, names_len | l2s] -> [*, addr | len]
# l2c (--no-cache) or stage 1 (-I ROOT -I ROOT/stdlib) with --no-artifact
# and --events-stream on the arguments (split at semicolons) in DIR: the
# events of the names (event-names), a line each, each NAME and its
# cleaned payload (sorted keys; without size_bytes and bytes_appended, a
# rewrite's start and end) after a word.compile.end of the emission left
# out.
word event-rows
    with d dn a an nm nmn l in
        "e.jsonl" scratch-path unlink drop
        d @ dn @ l @ if s1-own-in else ref-in "--no-cache" cmd_arg end
        a @ an @ semi-args "--no-artifact --events-stream" args "e.jsonl" scratch-path cmd_arg 120000 cmd_timeout run
        "e.jsonl" read-scratch line-list 0 1024 strbuf_new
        with sl emitting sb in
            sl @ strlist_len upto
                sl @ swap strlist_get json_parse
                with row in
                    row @ "event" json_get json_str
                    with e en in
                        e @ en @ "optimization.begin dce.eliminate emit.section compile.end" one-of? if 1 emitting swap ! end
                        nm @ nmn @ "*" streq e @ en @ nm @ nmn @ one-of? or
                        emitting @ e @ en @ "word.compile.end" streq and not and if
                            row @ "payload" json_get clean "size_bytes bytes_appended" without-keys
                            e @ en @ "rewrite.applied" streq if "start end" without-keys end
                            sb @ e @ en @ strbuf_append 32 strbuf_append_char swap py-json strbuf_append
                            10 strbuf_append_char drop
                        end
                    end
                end
            end
            sb @ strbuf_detach
        end
    end
end

#defs-source [*] -> [*, addr | len]
# A program with each kind of definition, and a macro left unused.
word defs-source
    "import stdlib.sl
const K 3
const UNUSED 4
inline word twice dup + end
word helper K twice end
word probe 1 end compile-only
macro unused_macro 0 ;
macro used_macro 2 ;
:asm raw { nop } ;
word main helper used_macro + drop 0 end
"
end

# --events-stream writes l2c's events: the import graph's walk, the
# parse's (each definition begun, ended and registered, a const at its
# first use, the unused macros unregistered after the parse, macro
# expansions, rewrites, errors), compile.begin and compile.end, as
# tools/c_events_parity.py compares them (no timestamps, durations or
# handle ids), and with -O0 (no optimizer to make words reachable)
# dce.eliminate, the words compile-time code runs (ct.execute.*) and the
# recoveries (compile.recovery.*); --events-filter limits it.  A row:
# the directory ("" for the scratch one, with defs.sl), the arguments
# (split at semicolons) and the events compared (event-names).
@timeout 300000
test-each "--events-stream"
    ( "extra_tests" "c_extern_structs.sl;-O0" "@defs" )
    ( "tests/general" "cimport_structs.sl;-O0" "@defs" )
    ( "tests/general" "cimport_system_headers.sl;-O0" "@defs" )
    ( "tests/general" "cimport_builtin_syscall.sl;-O0" "@defs" )
    ( "tests/general" "import_alias.sl" "*" )
    ( "tests" "defer_test.sl" "@defs" )
    ( "tests/ct" "meta_test.sl" "@defs" )
    ( "tests/macros" "macro_engine_superpowers.sl" "@defs" )
    ( "tests/ct" "meta_rewrite_superpowers.sl" "@defs" )
    ( "tests/general" "ifdef.sl" "compile.begin" )
    ( "tests/general" "flags_pragma.sl" "compile.begin" )
    ( "tests/general" "builtin_form_shadowed.sl;-O0" "dce.eliminate" )
    ( "tests/general" "callback_narrow.sl;-O0" "dce.eliminate" )
    ( "tests" "fib.sl;-O0" "emit.section word.compile.end" )
    ( "tests" "fib.sl" "@events" )
    ( "tests/general" "with_frames.sl" "@events" )
    ( "tests/ct" "event_handler.sl" "@events" )
    ( "tests/ct" "event_objects.sl" "@events" )
    ( "" "defs.sl" "@events" )
    ( "" "defs.sl;-O0" "@events dce.eliminate" )
    ( "examples" "game_of_life.sl;-O0" "dce.eliminate compile.begin compile.end" )
    ( "" "defs.sl;--events-filter;compile.*, definition.selection.*" "*" )
    ( "tests/general" "flags_pragma.sl" "import.begin import.end" )
    ( "tests/general" "define_directive.sl" "import.begin import.end" )
    ( "tests/general" "import_empty_target.sl" "import.begin import.end" )
    ( "tests/ct" "ct_number_to_text.sl" "macro.expansion" )
    ( "tests/ct" "ct_store_values.sl" "@ct" )
    ( "tests/general" "foreach_test.sl" "@ct" )
    ( "tests/ct" "ct_halloc.sl" "@ct" )
    ( "tests/ct" "flags_ct_run_main.sl" "@ct" )
    ( "tests/macros" "unquote_empty.sl" "@ct" )
    ( "tests/ct" "source_retrieval.sl" "@ct" )
    ( "tests/ct" "compile_error_recovery_parse.sl" "@recovery" )
    ( "tests/ct" "compile_error_retry_limit.sl" "@recovery" )
    ( "tests/ct" "compile_error_handler_fails_at_eof.sl" "@recovery" )
    ( "tests/general" "compile_error_handler_bad_source.sl" "@recovery" )
    ( "tests/ct" "meta_more_test.sl" "compile.diagnostic" )
    ( "tests/ct" "meta_more_test.sl;-O0" "*" )
    ( "tests/general" "const_address_unknown.sl;-O0" "*" )
    ( "tests/general" "import_empty_target.sl;-O0" "*" )
    ( "tests/general/import_helpers" "eval_file_prog.sl;-O0" "*" )
    ( "tests/general" "fn_typecheck_fail.sl;-O0" "*" )
    ( "tests/ct" "ct_set_body_parse_error.sl;-O0" "*" )
    ( "tests/ct" "compile_error_recovery_in_block.sl;-O0" "*" )
    ( "tests/ct" "ct_handler_immediate.sl;-O0" "*" )
    ( "tests/ct" "ct_handler_leftover_once.sl;-O0" "*" )
    ( "tests/macros" "macro_variadic_args.sl;-O0" "*" )
    ( "tests/macros" "quotation_unquote_unclosed.sl;-O0" "*" )
    ( "extra_tests" "fn_dsl_test.sl;-O0" "*" )
    ( "tests/ct" "ct_asm_invalid_instruction.sl;-O0" "*" )
    need-l2s
    with d dn a an nm nmn in
        "defs.sl" defs-source write-scratch 2drop
        dn @ if d @ dn @ root-path else scratch end nm @ nmn @ event-names
        with w wn e en in
            w @ wn @ a @ an @ e @ en @ 0 event-rows
            dup 0 assert>
            a @ an @ w @ wn @ a @ an @ e @ en @ 1 event-rows vs
        end
    end
end

@timeout 300000
test-each "--events-stream: its options' errors" ( "--events-filter;x" ) ( "--events-stream;@/e.jsonl;--no-events" )
    ( "--events-stream;@/e.jsonl;--no-events-json" ) ( "--events-stream;@/missing/e.jsonl" )
    need-l2s
    with a an in
        "defs.sl" defs-source write-scratch 2drop
        a @ an @ "@" scratch replace
        with x xn in
            scratch ref-in "--no-cache defs.sl" args x @ xn @ semi-args run
            "exit " rc int>s str_cat "\n" str_cat err 58 str_cut drop 2drop str_cat
            x @ xn @
            scratch s1-own-in "defs.sl" args x @ xn @ semi-args run
            "exit " rc int>s str_cat "\n" str_cat err 58 str_cut drop 2drop str_cat vs
        end
    end
end

# The suite's programs l2c rejects: l2s's report is the one their
# .compile.expected file holds (with the places l2c's error recovery goes
# on from), but for those l2s does not take (in two shards).
@timeout 900000
test-each "compile error suite" ( 0 ) ( 1 )
    need-l2s
    with shard in
        "tests" ".meta.json" files-under
        with metas in
            metas @ strlist_len upto
                dup 2 % shard @ == if
                    metas @ swap strlist_get
                    with m mn in
                        m @ mn @ ".meta.json" strip_suffix drop
                        with b bn in
                            m @ mn @ read-json
                            with info in
                                info @ "expect_compile_error" json_get truthy?
                                b @ bn @ ".compile.expected" str_cat exists? and
                                b @ bn @ path_base "ctvm_leak_check_fail" streq not and if
                                    b @ bn @ path_dir s1-own-in b @ bn @ path_base ".sl" str_cat cmd_arg
                                    info @ "compile_args" json_get add-json-args "--no-artifact" cmd_arg
                                    120000 cmd_timeout run
                                    b @ bn @ rel code 0 != int>s "nonzero exit: " 2swap str_cat "nonzero exit: 1" same
                                    err b @ bn @ path_dir "/" str_cat "" replace root "/" str_cat "" replace
                                    "^(\\[ctvm\\]   .*?)0x[0-9a-f]+" REGEX_MULTILINE "\\g<1>0x<addr>" re-replace trim
                                    b @ bn @ rel 2swap b @ bn @ ".compile.expected" str_cat read-at trim same
                                end
                            end
                        end
                    end
                else drop end
            end
        end
    end
end

#fake-nasm [*, dir, dir_len, log | log_len] -> [*]
# Writes DIR/nasm, a script that logs its arguments to LOG and runs nasm.
word fake-nasm
    with d dn l ln in
        "nasm" which drop
        with nz nzn in
            d @ dn @ "nasm" path_join
            "#!/bin/sh\necho \"$*\" >> " l @ ln @ str_cat "\nexec " str_cat nz @ nzn @ str_cat " \"$@\"\n" str_cat
            write-at
        end
        d @ dn @ "nasm" path_join 493 chmod drop
    end
end

#with-path [*, cmd, dir | dir_len] -> [* | cmd]
# The command with DIR first in its PATH.
word with-path
    with d dn in
        "PATH" d @ dn @ ":" str_cat "PATH" getenv drop str_cat cmd_env
    end
end

# l2s assembles the :asm words compile-time code runs with its own
# assembler first, as l2c does (keystone and nasm after it): the same
# values as l2c's, the labels of l2c's runtime at their places in
# compile-time memory, and no nasm run (nor a helper built).
@timeout 300000
test "compile-time :asm through the own assembler"
    need-l2s
    "ks.sl" "import stdlib.sl
:asm twice {
    mov rax, [r12]   ; the top
    add rax, rax
    mov qword [r12], rax
} ;
:asm keep {
    lea rax, [rel list_capture_stack]
    mov qword [rax + 8000], 7
    mov rbx, [rel list_capture_stack + 8000]
    mov [r12], rbx
} ;
word k 21 twice 5 keep + end
word show k int>string ct-diagnostic-note end
compile-time show
word main 0 end
" write-scratch 2drop
    "fakebin" scratch-path "nasm.log" scratch-path fake-nasm
    scratch ref-in "--no-cache ks.sl --no-artifact" args run
    err "note[ct-note-raised]: 49" assert-contains
    rep-err
    "ks.sl"
    scratch s1-own-in "ks.sl --no-artifact" args "fakebin" scratch-path with-path
    "XDG_CACHE_HOME" "ks-cache" scratch-path cmd_env run
    rep-err vs
    "nasm.log" scratch-path exists? assert-false
end

# l2s's library (selfhost/libl2s.sl, built by tools/build_libl2s.sh with
# --library-dce: what its entries reach, not l2s's command line), built by
# stage 1 into the scratch directory: stdlib/eval.sl's words in a program
# l2s links it into (the results on the caller's stack, the program's
# words and the eval's called both ways, definitions kept, an error
# returned, an eval in eval'd code, evals from two threads), eval'd code
# optimized (folded, words copied inline, across evals) with the results
# of the code as written, and libl2's C API (contexts, the sandbox,
# threads) in libl2s.so.
@timeout 2400000
test "eval library"
    need-l2s
    "libl2s" scratch-path
    with lib libn in
        root "bash" cmd-in "tools/build_libl2s.sh" root-path cmd_arg "L2S" s1 cmd_env "L2S_OUT" lib @ libn @ cmd_env
        1800000 cmd_timeout run ran-ok
        # (the stdlib's exit under the library's own is no news)
        err "[note]" assert-not-contains
        # (built with --library-dce: the words its entries reach; l2_cli's
        # are l2s's main and the driver)
        scratch "nm" cmd-in lib @ libn @ "libl2s.so" path_join cmd_arg run ran-ok out nm-words
        with names in
            names @ "w_cevalc" strlist_has? assert-true
            names @ "w_libjit" strlist_has? assert-true
            names @ "w_libcli" strlist_has? assert-true
            names @ "w_main" strlist_has? assert-true
        end
        # (--l2-only: libl2s-l2.a, the library for L2 programs without the
        # C API, the same for them; without l2_cli, fewer words than l2s's,
        # main not among them; a library's size is no measure, its dynamic
        # symbol table holding every word's name)
        root "bash" cmd-in "tools/build_libl2s.sh" root-path cmd_arg "--l2-only" cmd_arg "L2S" s1 cmd_env
        "L2S_OUT" lib @ libn @ cmd_env 1800000 cmd_timeout run ran-ok
        scratch "nm" cmd-in "--defined-only" cmd_arg lib @ libn @ "libl2s-l2.a" path_join cmd_arg run ran-ok
        out nm-words
        scratch "nm" cmd-in s1 cmd_arg run ran-ok out nm-words
        with names words in
            names @ "w_cevalc" strlist_has? assert-true
            names @ "w_main" strlist_has? assert-false
            names @ strlist_len words @ strlist_len 9 * 10 / assert<
        end
        scratch "nm" cmd-in "--defined-only" cmd_arg lib @ libn @ "libl2s-l2.a" path_join cmd_arg run ran-ok
        out line-list strlist_new
        with sl defined in
            sl @ strlist_len upto
                sl @ swap strlist_get split_ws
                with f in
                    f @ strlist_len if f @ dup strlist_len 1 - strlist_get defined @ -rot strlist_push defined swap ! end
                    f @ strlist_free
                end
            end
            defined @ "l2s_eval" strlist_has? assert-true
            "eval_env l2_eval l2_compile l2_ctx_eval l2_source_catalog_lookup" 32 split_char
            with cs in cs @ strlist_len upto cs @ swap strlist_get defined @ -rot strlist_has? assert-false end end
        end
        "evlib.sl" evlib-source write-scratch 2drop
        # (the program's words given by its text again, or by its word
        # table: the stdlib's names in the table are the session's own
        # words, no redefinition; nor is the top-level word of a text after
        # a failed one)
        "libl2s.a --source-embed" "libl2s.a --word-table" "libl2s-l2.a --source-embed" "libl2s-l2.a --word-table"
        4 for
            32 str_cut drop
            with lb lbn o on in
                scratch s1-in "-I" cmd_arg "stdlib" root-path cmd_arg "evlib.sl" cmd_arg o @ on @ cmd_arg
                "-o evlib" args "L2S_LIB" lib @ libn @ lb @ lbn @ path_join cmd_env run ran-ok
                root "evlib" scratch-path cmd-in 120000 cmd_timeout run
                lb @ lbn @ " " str_cat o @ on @ str_cat
                with l ln in
                    l @ ln @ "exit " rc int>s str_cat "\n" str_cat out split_ws " " join str_cat
                    "exit 0\n1 3 15 42 1 12 15 0 1 0 7 1 43 1 320 180 done" same
                    err "unknown word 'nosuchword'" assert-contains
                    err "<eval>:1:3" assert-contains
                    l @ ln @ err labelled "[warn]" assert-not-contains
                    l @ ln @ err labelled "[note]" assert-not-contains
                end
            end
        end
        # (eval'd code goes through l2s's optimizer: its words folded and
        # copied into the code after them, an earlier eval's too, and the
        # results those of the code as written)
        "evopt.sl" evopt-source write-scratch 2drop
        scratch s1-in "-I" cmd_arg "stdlib" root-path cmd_arg "evopt.sl --source-embed -o evopt" args
        "L2S_LIB" lib @ libn @ "libl2s.a" path_join cmd_env run ran-ok
        root "evopt" scratch-path cmd-in "L2S_EVAL_ASM" "1" cmd_env 120000 cmd_timeout run
        "exit " rc int>s str_cat "\n" str_cat out split_ws " " join str_cat
        "exit 0\n82 3 36 3628800 1000 20 42 10 0 5 7" assert-str=
        # (l2c's code of the word: the folded constant stored in place)
        err "f" eval-word split_ws " " join "mov qword [r12], 3 ret" assert-str=
        err "__l2s_top_1" eval-word "w_sq2" assert-not-contains
        err "__l2s_top_3" eval-word "w_sq2" assert-not-contains
        scratch "cc" cmd-in "-o" cmd_arg "ctx_threads" scratch-path cmd_arg "tools/c_api/ctx_threads.c" root-path cmd_arg
        "-I" "libs" root-path str_cat cmd_arg lib @ libn @ "libl2s.so" path_join cmd_arg
        "-Wl,-rpath," lib @ libn @ str_cat cmd_arg "-ldl -lpthread" args run ran-ok
        root "ctx_threads" scratch-path cmd-in 300000 cmd_timeout run
        rep-out
        "exit 0\n--- stdout\na: 42\nb: 3\nsandbox syscall: 1\nhi\nsandbox puts: 0 7\nsandbox asm: 1\nthread 0: 100\nthread 1: 200\nthread 2: 300\nthread 3: 400\n"
        assert-str=
        err "[eval-sandboxed] 'syscall' is not allowed" assert-contains
    end
end

#nm-words [*, addr | len] -> [* | sl]
# The w_ names nm lists (the last field of each line), sorted, each once.
# (each line's fields freed: a list is a page of its own, and l2s's
# symbols are tens of thousands of lines)
word nm-words
    line-list strlist_new
    with sl keep in
        sl @ strlist_len upto
            sl @ swap strlist_get split_ws
            with f in
                f @ strlist_len if
                    f @ dup strlist_len 1 - strlist_get 2dup "w_" starts_with? if keep @ -rot strlist_push keep swap ! else 2drop end
                end
                f @ strlist_free
            end
        end
        sl @ strlist_free
        keep @ sorted-unique
        keep @ strlist_free
    end
end

#eval-word [*, text, text_len, name | name_len] -> [*, addr | len]
# The code L2S_EVAL_ASM showed for w_NAME: up to the next w_ label or
# section ("" when it is not there).
word eval-word
    with t tn w wn in
        "\nw_" w @ wn @ str_cat ":\n" str_cat
        with h hn in
            t @ tn @ h @ hn @ index_of
            dup 0 < if drop "" ret end
            t @ tn @ rot hn @ + drop-front
            2dup "\nw_" index_of dup 0 >= if nip else drop end
            2dup "\nsection" index_of dup 0 >= if nip else drop end
        end
    end
end

#evlib-source [*] -> [*, addr | len]
# A program using stdlib/eval.sl's words, from two threads too.
word evlib-source
    "import stdlib.sl
import eval.sl
import threads.sl

# (preserve: in the word table though main does not call it, as
# l2c keeps only the words main reaches)
preserve word twice 2 * end

# n -- sum: twenty evals, each of the thread's own text
word worker
    0 swap
    with sum n in
        20 for
            n @ \"dup *\" eval drop sum sum @ rot + !
        end
        sum @
    end
end

word main
    # what the text leaves is on the caller's stack, the flag on top
    \"1 2 +\" eval puti cr puti cr
    # the text works on the caller's values
    10 \"5 +\" eval drop puti cr
    # eval'd code calls the program's own words (--source-embed)
    \"21 twice\" eval drop puti cr
    # a word one eval defines stays for the next, and the program calls it
    \"word triple 3 * end\" eval puti cr
    \"4 triple\" eval drop puti cr
    \"triple\" compile-word 5 swap call puti cr
    # an error: 0 alone, the stack as it was, the program goes on
    depth \"1 nosuchword\" eval puti cr depth 1 - == puti cr
    eval-ok? puti cr
    \"7\" eval drop puti cr eval-ok? puti cr
    # an eval inside eval'd code
    \"import eval.sl \\\"6 7 *\\\" eval drop 1 +\" eval drop puti cr
    # a file
    \"/dev/null\" eval-file puti cr
    # two threads, their evals one at a time
    &worker 3 1048576 1048576 1048576 thread_spawn_sized
    &worker 4 1048576 1048576 1048576 thread_spawn_sized
    thread_join puti cr thread_join puti cr
    \"done\" puts cr
    0
end
"
end

#evopt-source [*] -> [*, addr | len]
# Evals whose code the optimizer folds and copies inline, across evals.
word evopt-source
    "import stdlib.sl
import eval.sl

word main
    \"word sq2 dup * end 9 sq2 1 +\" eval drop puti cr
    \"word f 1 2 + swap drop end 5 f\" eval drop puti cr
    \"6 sq2\" eval drop puti cr
    \"word fact dup 1 > if dup 1 - fact * end end 10 fact\" eval drop puti cr
    \"word cnt 0 swap for 1 + end end 1000 cnt\" eval drop puti cr
    \"word m match [1] => 10 [2] => 20 [_] => 30 end end 2 m\" eval drop puti cr
    \"word w with a b in a @ b @ - end end 50 8 w\" eval drop puti cr
    \"word sq2 1 + end 9 sq2\" eval drop puti cr
    \"word bad nosuch end\" eval puti cr
    \"word bad 5 end bad\" eval drop puti cr
    \"word g 7 end g\" eval drop puti cr
    0
end
"
end

# --script, --ct-run-main and --leak-check as l2c's: the program's argv[0]
# l2c's name for it, main not run again when a compile-time directive ran
# it, the program linked with its libraries (a C library given with -l),
# and l2c's [info] lines.  "@" is the scratch directory (with libadd.so
# and c.sl).
@timeout 300000
test-each "compile-time run modes" ( "" "extra_tests/args.sl --script --ct-argv foo" )
    ( "" "extra_tests/args.sl --ct-run-main --ct-argv foo -o @/args" ) ( "" "extra_tests/ct_test.sl --script" )
    ( "" "extra_tests/ct_test.sl --ct-run-main --no-artifact" ) ( "" "extra_tests/ct_test.sl --leak-check" )
    ( "@" "c.sl --script -l @/libadd.so" )
    need-l2s
    with d dn a an in
        "add.c" "long add3(long a, long b, long c) { return a + b + c; }\n" write-scratch 2drop
        scratch "cc -shared -fPIC add.c -o libadd.so" shell
        "c.sl" "import stdlib.sl\nextern long add3(long a, long b, long c)\nword main 1 2 3 add3 puti cr 0 end\n"
        write-scratch 2drop
        dn @ if scratch else root end a @ an @ "@" scratch replace
        with w wn x xn in
            w @ wn @ ref-in "--no-cache" cmd_arg x @ xn @ args run rep-out
            x @ xn @
            w @ wn @ s1-own-in x @ xn @ args run rep-out vs
        end
    end
end

# The helper calling C functions at compile time is built once and kept
# in l2s's cache directory ($XDG_CACHE_HOME/l2s): a second compile runs no
# nasm (nor the first, without keystone: see the test after this).
@timeout 300000
test "the compile-time helper's cache"
    need-l2s
    "c.sl" "import stdlib.sl\nextern long labs(long x)\nword show -7 labs int>string ct-diagnostic-note end\ncompile-time show\nword main 0 end\n"
    write-scratch 2drop
    "bin" scratch-path "nasm.log" scratch-path fake-nasm
    2 for
        scratch s1-own-in "c.sl --no-artifact" args "bin" scratch-path with-path
        "XDG_CACHE_HOME" "cache" scratch-path cmd_env run
        err "note[ct-note-raised]: 7" assert-contains
    end
    # (the helper's build is its elf64 assembly; each call's code is
    # assembled on its own)
    0
    "nasm.log" scratch-path exists? if
        drop
        "nasm.log" read-scratch line-list
        with sl in 0 sl @ strlist_len upto sl @ swap strlist_get "elf64" contains? + end end
    end
    1 assert<=
    "cache/l2s" scratch-path listdir
    with dl in
        0 dl @ 0 >= if dl @ dl_len upto dl @ swap dl_name "helper-" starts_with? + end end 1 assert=
    end
end

# Without keystone the helper is written by l2s itself: an executable
# needing libc.so.6 and libm.so.6, its code l2s's own assembler's; no
# nasm, ld or cc on the PATH.  The tree (L2_ROOT) is a copy of the stdlib,
# without tools/vendor's keystone.
@timeout 300000
test "the compile-time helper without nasm, ld or keystone"
    need-l2s
    scratch "mkdir -p tree bin && cp -r '" root "stdlib" path_join str_cat
    "' tree/ && for t in sh cp mv rm; do ln -s \"$(command -v $t)\" bin/$t; done" str_cat shell
    "c.sl" "import stdlib.sl\nimport float.sl\nextern long labs(long x)\nextern double sqrt(double x)\nword show -7 labs puti cr 6.25 sqrt f>str puts end\ncompile-time show\nword main 0 end\n"
    write-scratch 2drop
    2 for
        scratch s1-in "c.sl --no-artifact" args "L2_ROOT" "tree" scratch-path cmd_env
        "PATH" "bin" scratch-path cmd_env "XDG_CACHE_HOME" "cache" scratch-path cmd_env run ran-ok
        out "7\n2.500000\n" assert-starts-with
    end
    "cache/l2s" scratch-path listdir
    with dl in
        0 dl @ 0 >= if dl @ dl_len upto dl @ swap dl_name "helper-" starts_with? + end end 1 assert=
        # (an executable, ET_EXEC, needing libm)
        0 0
        with na nn in
            dl @ dl_len upto
                dl @ swap dl_name 2dup "helper-" starts_with? if nn swap ! na swap ! else 2drop end
            end
            "cache/l2s" scratch-path na @ nn @ path_join file_read drop
            with ha hn in
                ha @ 16 + c@ 2 assert=
                ha @ hn @ "libm.so.6" contains? assert-true
            end
        end
    end
end

@timeout 300000
test "stdin"
    need-l2s
    s1 ":asm nop { } ;\nword main nop 3 end\n" 1 compile-text ran-ok
    out "stdin" link
    with p pn in root p @ pn @ cmd-in run end
    code 3 assert=
end

# Programs l2c rejects: l2s's report is l2c's (the same words, codes,
# places, notes and helps).  A row's flag puts an import of the stdlib
# (by its absolute path) before the text.
@timeout 300000
test-each "errors"
    ( 1 "word main frob end\n" )
    ( 1 "word main 1 if 2\n" )
    ( 1 "word main break end\n" )
    ( 1 "word main 18446744073709551616 end\n" )
    ( 1 "word main 'ab' end\n" )
    ( 1 "word main 007 end\n" )
    ( 1 "word main \"a\\q\" end\n" )
    ( 1 "word main '\\q' end\n" )
    ( 0 "word f 1 end\ncompile-only\nword main f end\n" )
    ( 0 "word f 1 end\ncompile-only\nword main &f end\n" )
    ( 0 "word f frob end\nimmediate\nword main f end\n" )
    ( 0 "word f drop end\nimmediate\nf\n" )
    ( 0 "word p ct-control-pop drop end\nimmediate compile-only\nword main 1 if p end end\n" )
    ( 0 "word r list-new \"q\" list-append \"*\" list-append \"z\" list-append list-new ct-rewrite-add-grammar drop end\ncompile-time r\nword main q `x` z end\n" )
    ( 0 "word f 1 end\nimmediate\nword main &f drop end\n" )
    ( 0 "macro m match [ x ] => end ;\nword main m y end\n" )
    ( 0 "word f \"a\" 1 string-append end\nimmediate\nf\n" )
    ( 0 "word f end\n" )
    ( 0 "word main with 1x in end end\n" )
    ( 0 "word main 1 with x in x\n" )
    ( 0 "word main 1 [ 2\n" )
    ( 0 "word w 1 end\nword s \"p\" ct-lang-create drop \"p\" \"w\" ct-lang-register-word drop end\ncompile-time s\nword main w end\n" )
    ( 0 "word main \"abc\n" )
    ( 0 "word main 1 do end\n" )
    ( 0 "end\n" )
    ( 0 ":asm f { nop\n" )
    ( 0 "inline word f f end\n" )
    ( 0 "inline word f f end\nword main f end\n" )
    ( 0 "inline word f f end\nword g f end\nword main g end\n" )
    ( 0 "word main k end\nconst k 1\n" )
    ( 0 "const k k\nword main k end\n" )
    ( 0 "const k 1\nword main &k end\n" )
    ( 0 "const a-b 1\n" )
    ( 0 "const k\n" )
    ( 0 "macro m `nosuchword` emit ;\nword main m 0 end\n" )
    ( 0 "macro m ( ) `1 nosuchword` emit ;\nword main\n   m 0 end\n" )
    need-l2s
    with f t tn in
        f @ if "import " "stdlib/stdlib.sl" root-path str_cat "\n" str_cat t @ tn @ str_cat else t @ tn @ end
        "err.sl" 2swap write-scratch
        with p pn in
            s1 p @ pn @ 1 compile-file rep-err
            scratch ref-in "--no-cache -o" args "err" scratch-path cmd_arg "err.sl" cmd_arg 60000 cmd_timeout run
            code 1 assert=
            "exit 1\n--- stderr\n" err str_cat assert-str=
        end
    end
end

@timeout 300000
test "errors: an import found nowhere"
    need-l2s
    "err.sl" "import nothere.sl\n" write-scratch
    with p pn in
        s1 p @ pn @ 1 compile-file
        code 1 assert=
        err
        "error[import-unresolved]: cannot import 'nothere.sl' from " p @ pn @ str_cat "\ntried:\n  - " str_cat
        scratch str_cat "/nothere.sl\n  - " str_cat scratch str_cat "/stdlib/nothere.sl\n" str_cat
        assert-starts-with
    end
end

@timeout 300000
test "errors: a body read again under rules added since"
    need-l2s
    s1 "word r list-new \"five\" list-append list-new \"6\" list-append ct-rewrite-add-grammar drop end\ncompile-time r\nword g five end\ncompile-time r\ncompile-time g\nword main end\n"
    1 compile-text
    rep-err "exit 0\n--- stderr\n" assert-str=
end

# An l2s built with -D L2S_FULL_EVAL: compile-time code calls l2s's own
# words as l2s.NAME and compiles text into the program with l2s-eval (at
# the top level at once, in a definition after it); runtime code cannot
# name them, nor can any code in the l2s built without the define.
@timeout 600000
test "L2S_FULL_EVAL: l2s.NAME and l2s-eval"
    need-l2s
    root s1-in "selfhost/l2s.sl -O3 -D L2S_FULL_EVAL -o" args "l2s-full" scratch-path cmd_arg run ran-ok
    "l2s-full" scratch-path
    with fa fn in
        "p.sl" "import stdlib.sl\nword answer 42 end\nword probe\n    \"answer\" l2s.find-name 0 != puti cr\n    \"nosuch\" l2s.find-name puti cr\n    \"word sq dup * end\\nword hi 5 puti cr end compile-time hi\\n\" l2s-eval\nend\ncompile-time probe\nword gen \"word late 100 + end\" l2s-eval end immediate\nword main 7 sq puti cr gen 1 late puti cr 0 end\n"
        write-scratch 2drop
        fa @ fn @ cmd_new "p.sl" scratch-path cmd_arg "-o" cmd_arg "p" scratch-path cmd_arg run ran-ok
        out "1\n0\n5\n" assert-starts-with
        "p" scratch-path cmd_new run ran-ok
        out "49\n101\n" assert-str=
        # (an error in the text: the compile's, at its line)
        "e.sl" "import stdlib.sl\nword t \"word ok 1 end\\nword bad nosuch end\\n\" l2s-eval end\ncompile-time t\nword main bad 0 end\n"
        write-scratch 2drop
        fa @ fn @ cmd_new "e.sl" scratch-path cmd_arg run
        code 0 assert!=
        err "unknown word 'nosuch'" assert-contains
        err "<l2s-eval>:2:10" assert-contains
        # (runtime code)
        "r.sl" "import stdlib.sl\nword main \"x\" l2s.find-name drop 0 end\n" write-scratch 2drop
        fa @ fn @ cmd_new "r.sl" scratch-path cmd_arg run
        code 0 assert!=
        err "unknown word 'l2s.find-name'" assert-contains
    end
    # (the l2s built without the define)
    root s1-in "p.sl" scratch-path cmd_arg run
    code 0 assert!=
    err "unknown word 'l2s.find-name' during compile-time execution" assert-contains
end

end-suite
