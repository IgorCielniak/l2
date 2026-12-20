# debug_support - what test_debug_frame.sl and test_debug_info.sl share:
# their programs, the compilers that make the frame table and the DWARF
# information (build/l2c, selfhost/l2s and the compiler under test), gdb run
# in batch mode, the words of an executable by address (nm), gdb's
# backtrace read as words, and regular expression searches giving a group
# of every match.
#
#   import ./debug_support.sl

import ./support.sl
import regex.sl

# (a division by zero four calls deep in a recursion, d3 with locals)
const DEEP "import stdlib.sl
word leaf 0 0 / end noinline
word d3 with a b in a @ b @ + leaf a @ * end end noinline
word d2 dup 1 + d3 1 + end noinline
word d1 dup d2 2 * end noinline
word rec dup 0 == if drop 5 d1 else 1 - rec 1 + end end noinline
word main 3 rec puti cr 0 end
"
# (rec 0 jumps to d1, a tail call, in every build of both compilers)
const DEEP_WORDS "leaf d3 d2 d1 rec rec rec main _start"

# (-O3 keeps a, b in rbx and r14 across the calls: their values in d2's
# frame are d1's, pushed by d2)
const REGS "import stdlib.sl
word leaf 0 0 / end noinline
word d3 with a b in a @ b @ + leaf a @ * b @ - end end noinline
word d2 dup 100 + swap 1000 + d3 1 + end noinline
word d1 dup d2 2 * over * end noinline
word main 5 d1 puti cr 0 end
"

# (strlen of 0: the fault is in libc, called with rsp aligned)
const CCALL "import stdlib.sl
extern long strlen(char* s)
word measure dup 1 + 3 >r strlen r> + end noinline
word outer with x in x @ measure x @ + end end noinline
word main 0 outer puti cr 0 end
"

# (a word that returns, for finish; and one that waits on stdin)
const CALLS "import stdlib.sl
word inner dup 1 + end noinline
word outer 2 inner * end noinline
word block getc drop 7 end noinline
word mid dup block + end noinline
word main outer drop 3 mid puti cr 0 end
"

#require-binutils [*] -> [*]
# Skips the test unless nm and readelf are installed.
word require-binutils
    "nm" have? "readelf" have? and not if "binutils are not installed" skip-test end
end

#require-gdb [*] -> [*]
# Skips the test unless gdb is installed.
word require-gdb "gdb" have? not if "gdb is not installed" skip-test end end

#__dbg_add [*, sl, path | path_len] -> [* | sl]
# Adds the path to the list when the file exists and the list does not
# hold it yet.
word __dbg_add
    with sl p pn in
        sl @
        p @ pn @ exists? sl @ p @ pn @ strlist_has? not and if p @ pn @ strlist_push end
    end
end

#debug-compilers [*] -> [* | sl]
# The compilers that make the table, as absolute paths: build/l2c,
# selfhost/l2s and the compiler under test, those that are built, each
# once.  The test is skipped when there is none.
word debug-compilers
    strlist_new
    "build/l2c" root-path __dbg_add "selfhost/l2s" root-path __dbg_add l2c-path __dbg_add
    dup strlist_len 0 == if "no compiler built" skip-test end
end

#both-compilers [*] -> [*, l2c, l2c_len, l2s | l2s_len]
# build/l2c and selfhost/l2s (absolute); the test is skipped unless both
# are built.
word both-compilers
    "build/l2c" root-path exists? "selfhost/l2s" root-path exists? and not if
        "needs build/l2c and selfhost/l2s" skip-test
    end
    "build/l2c" root-path "selfhost/l2s" root-path
end

#build-in [*, compiler, compiler_len, src, src_len, out, out_len, flags | flags_len] -> [*]
# Runs the compiler on SRC with the flags (split at spaces) and -o OUT, in
# SRC's directory (300 seconds at most); the test fails with the
# compiler's stderr when it does.
word build-in
    with c cn s sn o on f fn in
        c @ cn @ cmd_new s @ sn @ path_dir cmd_cwd s @ sn @ cmd_arg f @ fn @ args
        "-o" cmd_arg o @ on @ cmd_arg 300000 cmd_timeout run
        code 0 != if
            c @ cn @ path_base " " str_cat f @ fn @ str_cat ": " str_cat err str_cat fail-test
        end
    end
end

#tool [*, prog, prog_len, args, args_len, file | file_len] -> [*, addr | len]
# The stdout of PROG run with the arguments (split at spaces) and the
# file (none when it is ""); err gives its stderr.
word tool
    with p pn a an f fn in
        p @ pn @ cmd_new a @ an @ args fn @ if f @ fn @ cmd_arg end run out
    end
end

#gdb-out [*, exe, exe_len, commands | commands_len] -> [*, addr | len]
# What gdb -batch prints running the commands (a line each) on the
# program, in its directory (a --profile build writes l2prof.out there),
# without debuginfod, paging, and with backtraces past main.
word gdb-out
    with e en c cn in
        "gdb" cmd_new "-batch -nx" args
        "set debuginfod enabled off\nset pagination off\nset backtrace past-main on\n" c @ cn @ str_cat lines
        with sl in
            sl @ strlist_len upto
                sl @ swap strlist_get
                dup if rot "-ex" cmd_arg -rot cmd_arg else 2drop end
            end
        end
        e @ en @ cmd_arg e @ en @ path_dir cmd_cwd 300000 cmd_timeout run out
    end
end

#find-groups [*, text, text_len, pattern, pattern_len, flags | group] -> [* | sl]
# The text of the group in every match of the pattern, left to right, as
# Python's re.findall gives a pattern's one group (group 0: the whole
# match).
word find-groups
    with t tn p pn fl g in
        p @ pn @ fl @ regex_compile
        dup 0 == if drop "bad pattern: " p @ pn @ str_cat fail-test 0 end
        strlist_new 0
        with re sl at in
            while at @ tn @ <= re @ t @ tn @ at @ regex_search_from and do
                re @ g @ regex_group
                with s e in
                    s @ 0 < if sl @ "" strlist_push else sl @ t @ s @ + e @ s @ - strlist_push end
                    sl swap !
                end
                re @ 0 regex_group
                with s e in
                    e @ s @ == if e @ 1 + else e @ end at swap !
                end
            end
            re @ regex_free
            sl @
        end
    end
end

#show [* | sl] -> [*, addr | len]
# The list's strings joined by spaces (a new string).
word show " " join end

#__dbg_esc [*, addr, len | at] -> [* | byte]
# The byte _XX (two lowercase hexadecimal digits) at index at writes, or
# -1 when there is none there.
word __dbg_esc
    with a n at in
        at @ 3 + n @ > if -1 ret end
        a @ at @ + c@ 95 != if -1 ret end
        a @ at @ + 1 + 2 parse_hex not if drop -1 ret end
        a @ at @ + 1 + c@ is_upper? a @ at @ + 2 + c@ is_upper? or if drop -1 end
    end
end

#word-name [*, symbol | symbol_len] -> [*, addr | len]
# The source name of a word label, as libs/l2prof.sl's __lp_word_name gives
# it: w_NAME with the bytes of NAME other than ASCII letters, digits and _
# written _XX (a whole UTF-8 character's bytes, or one ASCII byte), wr_NAME
# (a register body) the same; any other symbol is itself.
word word-name
    2dup "wr_" starts_with? if 3 - swap 3 + swap else
        2dup "w_" starts_with? if 2 - swap 2 + swap else ret end end
    0 64 strbuf_new
    with a n at sb in
        while at @ n @ < do
            a @ n @ at @ __dbg_esc
            with b in
                b @ 0 >= b @ 128 < and b @ is_alnum? not and b @ 95 != and if
                    sb @ b @ strbuf_append_char drop at at @ 3 + !
                else b @ 194 >= if
                    b @ 224 < if 2 else b @ 240 < if 3 else 4 end end
                    8 alloc dup b @ c! 1 at @ 3 +
                    with need seq got follow in
                        while got @ need @ < do
                            a @ n @ follow @ __dbg_esc
                            dup 128 < over 192 >= or if drop break end
                            seq @ got @ + swap c!
                            got got @ 1 + ! follow follow @ 3 + !
                        end
                        got @ need @ == seq @ got @ utf8_valid? and if
                            sb @ seq @ got @ strbuf_append drop at follow @ !
                        else
                            sb @ a @ at @ + c@ strbuf_append_char drop at at @ 1 + !
                        end
                    end
                else
                    sb @ a @ at @ + c@ strbuf_append_char drop at at @ 1 + !
                end end
            end
        end
        sb @ strbuf_detach
    end
end

#words-of [*, exe | exe_len] -> [* | words]
# The words of an executable by address: its w_, wr_ and _start code
# symbols (nm -n), a pair of cells: a dyn_arr of the addresses, in order,
# and a string list of the words' names.
word words-of
    with e en in "nm" "-n" e @ en @ tool end lines
    16 alloc dup 64 da_new ! dup 8 + strlist_new !
    with sl w in
        sl @ strlist_len upto
            sl @ swap strlist_get split_ws
            with parts in
                parts @ strlist_len 3 == if
                    parts @ 1 strlist_get
                    with k kn in
                        kn @ 1 == k @ c@ 116 == k @ c@ 84 == or and
                    end
                    parts @ 2 strlist_get
                    with s sn in
                        s @ sn @ "w_" starts_with? s @ sn @ "wr_" starts_with? or s @ sn @ "_start" streq or
                    end
                    and if
                        w @ dup @ parts @ 0 strlist_get parse_hex drop da_push !
                        w @ 8 + dup @ parts @ 2 strlist_get word-name strlist_push !
                    end
                end
            end
        end
        w @
    end
end

#word-at [*, words | address] -> [*, addr | len]
# The word whose code holds the address: the last one starting at or
# below it ("?" below the first).
word word-at
    with w x in
        -1
        w @ @ da_len upto
            w @ @ over da_get x @ u<= if nip else drop end
        end
        dup 0 < if drop "?" else w @ 8 + @ swap strlist_get end
    end
end

#backtrace [*, text, text_len | words] -> [* | sl]
# The words of gdb's bt (a caller's frame by its return address less 1);
# "?" outside the program (libc), and the frames of the first backtrace
# only.
word backtrace
    with t tn w in
        t @ tn @ lines
        "^#(\\d+)\\s+(0x[0-9a-f]+)? ?(?:in )?(\\S+)" 0 regex_compile
        strlist_new
        with sl re res in
            sl @ strlist_len upto
                sl @ swap strlist_get
                with a n in
                    re @ a @ n @ regex_search if
                        re @ 1 regex_group over - swap a @ + swap
                        with fa fn in
                            fa @ fn @ "0" streq res @ strlist_len 0 > and if break end
                            re @ 2 regex_group
                            with s e in
                                s @ 0 < if -1 else a @ s @ + e @ s @ - parse_int drop end
                            end
                            with x in
                                x @ 0 < x @ 0x7f0000000000 u>= or if
                                    res @ "?" strlist_push res swap !
                                else
                                    fa @ fn @ "0" streq if x @ else x @ 1 - end
                                    w @ swap word-at res @ -rot strlist_push res swap !
                                end
                            end
                        end
                    end
                end
            end
            re @ regex_free
            res @
        end
    end
end
