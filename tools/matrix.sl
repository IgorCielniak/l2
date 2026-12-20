# The full L2 test matrix (make matrix): every suite, a table of them.
#
#   build/l2matrix [--target l2c|l2s] [-j N] [--only TEXT]... [--timeout S]
#                  [--list] [-v]
#
# The build of l2c and libl2 (l2s's library by default, main.c's as
# libl2c; with --target l2s, l2s's library too) and the build of
# tools/l2test.sl (the corpus runner, into build/l2tests/l2test) run
# first, one after the other; then the suites run --jobs at a time (each
# corpus suite in a build directory of its own, build/matrix/NAME,
# removed when it passes; each suite's output in build/matrix/logs/NAME.log
# while it runs, kept when it does not pass).
#
# The corpus (tests/, examples/, the l2 examples of README.md and docs/,
# extra_tests/) runs through tools/l2test.sl in each mode, and each L2
# suite of tools/l2tests (the files git tracks) runs through
# tools/l2tests/run.sh.  --target l2s runs the matrix against l2s
# (selfhost/l2s and its library): the corpus in each mode (l2test built by
# l2s) and the L2 suites with L2_TARGET=l2s.  Either way a test whose
# build is missing fails (L2_REQUIRE_TARGET=1) instead of passing by being
# skipped.  The exit status is 0 when every suite passes, else 1.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import process.sl
import argparse.sl
import term.sl
import threads.sl
import time.sl

# The corpus runner, as "Build l2test" builds it.
const L2TEST "build/l2tests/l2test"

global m_root      # the repository (the directory above tools/), a string
global m_root_n
global m_l2s       # 1 for --target l2s
global m_timeout   # a suite's time limit, in seconds
global m_case_jobs # the cases a corpus suite runs at once
global m_copts     # the corpus runner's compiler options (a string)
global m_copts_n
global m_verbose

# The suites, by index:
global m_names     # their names (a string list)
global m_cmds      # their commands (a string list each)
global m_pre       # 1 for a build that runs first, alone
global m_state     # 0 waiting, 1 running, 2 done
global m_pid
global m_start     # monotonic_ns when it started
global m_ns        # how long it ran
global m_code      # its exit code
global m_err       # a negative errno when it could not start, else 0
global m_late      # 1 when it ran past the time limit and was killed
global m_out       # its output (a string), and its length
global m_out_n

# ---------------------------------------------------------------------------
#  The suites
# ---------------------------------------------------------------------------

#push-words [*, sl, addr | len] -> [* | sl]
# The words of the text (split at spaces) added to the list.
word push-words
    split_ws
    with sl words in
        words @ strlist_len upto
            sl @ words @ rot strlist_get strlist_push sl swap !
        end
        sl @
    end
end

#add-suite [*, name, name_len, cmd | pre] -> [*]
# A suite: its name, its command, and whether it is a build run first.
word add-suite
    with na nn cmd pre in
        m_names @ na @ nn @ strlist_push m_names swap !
        m_cmds @ cmd @ da_push m_cmds swap !
        m_pre @ pre @ da_push m_pre swap !
    end
end

#corpus [*, pre, pre_len, post | post_len] -> [* | cmd]
# A run of the corpus through l2test: PRE's words (an env and its
# settings, or ""), l2test with its jobs and compiler options, then POST's
# (the build directory is added when it is run).
word corpus
    with pa pn qa qn in
        strlist_new pa @ pn @ push-words
        L2TEST strlist_push "-j" strlist_push m_case_jobs @ int>str str_copy strlist_push
        m_copts @ m_copts_n @ push-words
        qa @ qn @ push-words
    end
end

#suite-of [*, name, name_len, pre, pre_len, post | post_len] -> [*]
# A corpus suite (see corpus).
word suite-of
    corpus 0 add-suite
end

#l2-tests [*] -> [* | sl]
# The L2 suites, tools/l2tests/test_*.sl, that git tracks (or has
# staged), sorted; every one there outside a git checkout.
word l2-tests
    "git" cmd_new "ls-files" cmd_arg "--cached" cmd_arg "--" cmd_arg "tools/l2tests/test_*.sl" cmd_arg
    m_root @ m_root_n @ cmd_cwd
    dup cmd_capture
    with cmd oa on ea en code in
        ea @ en @ str_free cmd @ cmd_free
        code @ 0 == if
            oa @ on @ lines
            dup strlist_len 0 > if ret end
            strlist_free
        end
        oa @ on @ str_free
        strlist_new
        m_root @ m_root_n @ "tools/l2tests" path_join listdir
        dup 0 < if drop ret end
        with sl dl in
            dl @ dl_len upto
                dl @ swap dl_name
                with na nn in
                    na @ nn @ "test_" starts_with? na @ nn @ ".sl" ends_with? and if
                        "tools/l2tests" na @ nn @ path_join sl @ -rot strlist_push sl swap !
                    end
                end
            end
            sl @ strlist_sort
        end
    end
end

#l2-suites [*, pre | pre_len] -> [*]
# Each L2 suite, run by tools/l2tests/run.sh after PRE's words.
word l2-suites
    l2-tests
    with pa pn tests in
        tests @ strlist_len upto
            tests @ swap strlist_get
            with ta tn in
                "L2: " ta @ tn @ str_cat
                strlist_new pa @ pn @ push-words "bash" strlist_push "tools/l2tests/run.sh" strlist_push
                ta @ tn @ strlist_push
                0 add-suite
            end
        end
    end
end

#l2c-suites [*] -> [*]
# The matrix against l2c.
word l2c-suites
    "--compiler build/l2c" m_copts_n swap ! m_copts swap !
    "Build runtime library" "bash tools/build_l2_lib.sh" strlist_new -rot push-words 1 add-suite
    "Build l2test" "bash tools/l2tests/run.sh --build-only tools/l2test.sl" strlist_new -rot push-words 1 add-suite
    # (the corpus through l2c, built by the step above, in each mode)
    "l2c runtime suite" "" "" suite-of
    "l2c compile-time main" "" "--ct-run-main" suite-of
    "l2c script mode" "" "--script" suite-of
    "l2c leak-check mode" "" "--leak-check" suite-of
    # (every word checks its return stack, statically and as it runs)
    "l2c return-stack check" "env L2_CHECK_RSTACK=1" "" suite-of
    # (the tests that use eval link l2s's library, libl2's; here main.c's)
    "l2c with main.c's libl2" "" "--libl2 l2c" suite-of
    # (the own assembler is l2c's default: nasm and ld when asked for)
    "l2c nasm backend" "env L2_BACKEND=nasm" "" suite-of
    # (keystone: the own assembler with keystone's encodings)
    "l2c keystone backend" "env L2_BACKEND=keystone" "" suite-of
    # (-O3: the words that call nothing through the SSA form)
    "l2c -O3 runtime suite" "" "--flags=-O3" suite-of
    "l2c -O3 nasm backend" "env L2_BACKEND=nasm" "--flags=-O3" suite-of
    "l2c -O3 leak-check mode" "" "--flags=-O3 --leak-check" suite-of
    "" l2-suites
end

#l2s-suites [*] -> [*]
# The matrix against l2s: the corpus through selfhost/l2s in each mode
# (l2test built by l2s) and the L2 suites with L2_TARGET=l2s.
word l2s-suites
    "--compiler selfhost/l2s --libl2 l2s" m_copts_n swap ! m_copts swap !
    "env L2_TARGET=l2s L2_REQUIRE_TARGET=1 L2C=" m_root @ m_root_n @ "selfhost/l2s" path_join str_cat
    with ea en in
        # (l2c and libl2 too: some tests compare l2s with them)
        "Build runtime library" "bash tools/build_l2_lib.sh" strlist_new -rot push-words 1 add-suite
        "Build l2s library" "bash tools/build_libl2s.sh" strlist_new -rot push-words 1 add-suite
        "Build l2test" strlist_new ea @ en @ push-words
        "bash tools/l2tests/run.sh --build-only tools/l2test.sl" push-words 1 add-suite
        "l2s runtime suite" "" "" suite-of
        "l2s -O0 runtime suite" "" "--flags=-O0" suite-of
        "l2s -O2 runtime suite" "" "--flags=-O2" suite-of
        "l2s -O3 runtime suite" "" "--flags=-O3" suite-of
        "l2s compile-time main" "" "--ct-run-main" suite-of
        "l2s script mode" "" "--script" suite-of
        "l2s leak-check mode" "" "--leak-check" suite-of
        "l2s -O3 leak-check mode" "" "--flags=-O3 --leak-check" suite-of
        "l2s return-stack check" "env L2_CHECK_RSTACK=1" "" suite-of
        # (the own assembler is l2s's default too: nasm and ld when asked for)
        "l2s nasm backend" "env L2_BACKEND=nasm" "" suite-of
        "l2s keystone backend" "env L2_BACKEND=keystone" "" suite-of
        "l2s -O3 nasm backend" "env L2_BACKEND=nasm" "--flags=-O3" suite-of
        "--compiler selfhost/l2s --libl2 l2c" m_copts_n swap ! m_copts swap !
        "l2s with l2c's libl2" "" "" suite-of
        ea @ en @ l2-suites
    end
end

#slug [*, name | name_len] -> [*, addr | len]
# The name as a directory name: lower case, each run of other bytes than
# letters and digits one _, none at the ends (a new string).
word slug
    with na nn in
        nn @ strbuf_new 1
        with sb gap in
            nn @ upto
                na @ + c@
                dup is_alnum? if
                    gap @ sb @ strbuf_len 0 > and if sb @ 95 strbuf_append_char drop end
                    gap 0 !
                    dup 65 >= over 90 <= and if 32 + end
                    sb @ swap strbuf_append_char drop
                else
                    drop gap 1 !
                end
            end
            sb @ strbuf_detach
        end
    end
end

#build-dir [* | i] -> [*, addr | len]
# Suite i's build directory, build/matrix/SLUG (a new string).
word build-dir
    m_names @ swap strlist_get slug
    with sa sn in "build/matrix/" sa @ sn @ str_cat sa @ sn @ str_free end
end

#log-path [* | i] -> [*, addr | len]
# Where suite i's output goes, build/matrix/logs/SLUG.log (a new string).
word log-path
    m_names @ swap strlist_get slug
    with sa sn in
        "build/matrix/logs/" sa @ sn @ str_cat
        2dup ".log" str_cat 2swap str_free
        sa @ sn @ str_free
    end
end

#corpus? [* | cmd] -> [* | flag]
# 1 for a run of the corpus (its command runs l2test).
word corpus? L2TEST strlist_has? end

#add-build-dirs [*] -> [*]
# Each corpus suite's command with --build-dir and its directory.
word add-build-dirs
    m_cmds @ da_len upto
        with i in
            m_cmds @ i @ da_get
            dup corpus? if
                "--build-dir" strlist_push i @ build-dir strlist_push
                m_cmds @ swap i @ da_set
            else
                drop
            end
        end
    end
end

#only [* | texts] -> [*]
# Leaves the builds and the suites whose name has one of the texts.
word only
    with texts in
        texts @ strlist_len 0 == if ret end
        m_names @ m_cmds @ m_pre @
        strlist_new m_names swap ! 16 da_new m_cmds swap ! 16 da_new m_pre swap !
        with names cmds pres in
            names @ strlist_len upto
                with i in
                    names @ i @ strlist_get
                    with na nn in
                        pres @ i @ da_get 0
                        texts @ strlist_len upto
                            texts @ swap strlist_get na @ nn @ 2swap contains? or
                        end
                        or if na @ nn @ cmds @ i @ da_get pres @ i @ da_get add-suite end
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Running them
# ---------------------------------------------------------------------------

#status [* | i] -> [*, addr | len]
# PASS, FAIL, TIMEOUT (it ran past the time limit) or ERROR (it could not
# start).
word status
    with i in
        m_late @ i @ da_get if "TIMEOUT" ret end
        m_err @ i @ da_get if "ERROR" ret end
        m_code @ i @ da_get 0 == if "PASS" else "FAIL" end
    end
end

#pass? [* | i] -> [* | flag]
word pass? status "PASS" streq end

#secs [*, sb | ns] -> [* | sb]
# The nanoseconds appended as seconds with two decimals.
word secs 5000000 + 10000000 / 2 strbuf_append_fixed end

#error-text [* | i] -> [*, addr | len]
# Why suite i did not run to its end ("" when it did), a new string.
word error-text
    with i in
        64 strbuf_new
        m_late @ i @ da_get if
            "timed out after " strbuf_append m_timeout @ strbuf_append_int "s" strbuf_append
        else
            m_err @ i @ da_get if m_err @ i @ da_get strerror strbuf_append end
        end
        strbuf_detach
    end
end

#print-output [*, addr | len] -> [*]
# Output as it is, with a newline after it when it has none.
word print-output
    dup 0 == if 2drop ret end
    2dup write_buf
    + 1 - c@ 10 != if cr end
end

#finished [* | i] -> [*]
# Suite i has ended: its time, its output, and the report of it.
word finished
    with i in
        m_state @ 2 i @ da_set
        m_ns @ monotonic_ns m_start @ i @ da_get - i @ da_set
        i @ log-path
        with la ln in
            la @ ln @ file_read
            if
                m_out @ rot i @ da_set m_out_n @ swap i @ da_set
            else
                2drop m_out @ "" str_copy drop i @ da_set m_out_n @ 0 i @ da_set
            end
            128 strbuf_new "[" strbuf_append i @ status strbuf_append 6 32 strbuf_pad_to
            "] " strbuf_append m_names @ i @ strlist_get strbuf_append " (" strbuf_append
            m_ns @ i @ da_get secs "s)\n" strbuf_append
            dup strbuf_str write_buf strbuf_free
            m_out @ i @ da_get m_out_n @ i @ da_get
            with oa on in
                m_verbose @ if oa @ on @ print-output end
                i @ pass? not on @ 0 > and if
                    oa @ on @ rtrim
                    dup 6000 > if
                        "[earlier output truncated]\n" write_buf
                        dup 6000 - rot + swap drop 6000
                    end
                    print-output
                end
            end
            i @ error-text dup if 2dup puts end str_free
            i @ pass? if
                i @ build-dir 2dup rm_tree drop str_free
                la @ ln @ unlink drop
            end
            la @ ln @ str_free
        end
    end
end

#start [* | i] -> [*]
# Starts suite i, its output going to its log.
word start
    with i in
        "[RUN ] " m_names @ i @ strlist_get str_cat 2dup puts str_free
        m_state @ 1 i @ da_set
        m_start @ monotonic_ns i @ da_set
        "build/matrix/logs" mkdir_p drop
        i @ log-path
        with la ln in
            la @ ln @ O_WRONLY O_CREAT bor O_TRUNC bor O_CLOEXEC bor 420 open_file
            la @ ln @ str_free
        end
        m_cmds @ i @ da_get
        with fd sl in
            sl @ 0 strlist_get cmd_new
            sl @ strlist_len upto
                dup 0 == if
                    drop
                else
                    sl @ swap strlist_get cmd_arg
                end
            end
            m_root @ m_root_n @ cmd_cwd "L2_REQUIRE_TARGET" "1" cmd_env
            dup -1 fd @ fd @ cmd_spawn_fds
            swap cmd_free
            fd @ 0 >= if fd @ close drop end
            dup 0 < if
                m_err @ swap i @ da_set i @ finished
            else
                m_pid @ swap i @ da_set
            end
        end
    end
end

#running [*] -> [* | n]
# The suites running now.
word running
    0 m_state @ da_len upto m_state @ swap da_get 1 == if 1 + end end
end

#reap [*] -> [* | flag]
# A suite that ended finished (1), or 0 when none had.
word reap
    -1 WNOHANG waitpid
    with pid st in
        pid @ 0 <= if 0 ret end
        m_pid @ da_len upto
            with i in
                m_pid @ i @ da_get pid @ == m_state @ i @ da_get 1 == and if
                    m_code @ st @ exit_code i @ da_set
                    i @ finished
                end
            end
        end
        1
    end
end

#check-time [*] -> [*]
# Kills the suites that ran past the time limit.
word check-time
    monotonic_ns
    with now in
        m_state @ da_len upto
            with i in
                m_state @ i @ da_get 1 == m_late @ i @ da_get not and if
                    now @ m_start @ i @ da_get - m_timeout @ 1000000000 * > if
                        m_late @ 1 i @ da_set
                        m_pid @ i @ da_get SIGKILL kill drop
                    end
                end
            end
        end
    end
end

#wait-some [*] -> [*]
# Waits until a suite ends (or a while passes), killing those past the
# time limit.
word wait-some
    reap if ret end
    check-time 20 sleep_ms
end

#run-all [* | jobs] -> [*]
# The builds one after the other, then the others JOBS at a time.
word run-all
    with jobs in
        m_names @ strlist_len upto
            with i in
                m_pre @ i @ da_get if
                    i @ start
                    while m_state @ i @ da_get 2 != do wait-some end
                end
            end
        end
        0
        with next in
            while
                while next @ m_names @ strlist_len < if m_pre @ next @ da_get else 0 end do next next @ 1 + ! end
                next @ m_names @ strlist_len < running 0 > or
            do
                next @ m_names @ strlist_len < running jobs @ < and if
                    next @ start next next @ 1 + !
                else
                    wait-some
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The table
# ---------------------------------------------------------------------------

#detail-of [*, addr | len] -> [*, addr | len]
# What a suite's output says of it: a test count from its last line that
# gives one (l2test's "Total: ..." and stdlib/test.sl's "N passed, ...
# in Ss"), else its last [info] line, else its last line (a part of the
# output, a new string).
word detail-of
    lines
    with ls in
        ls @ strlist_len
        while dup 0 > do
            1 - ls @ over strlist_get trim count-line
            if rot drop ls @ strlist_free ret end
            2drop
        end
        drop
        ls @ strlist_len
        while dup 0 > do
            1 - ls @ over strlist_get trim
            2dup "[info]" starts_with? if rot drop 72 min str_copy ls @ strlist_free ret end
            2drop
        end
        drop
        ls @ strlist_len
        while dup 0 > do
            1 - ls @ over strlist_get trim
            dup 0 > if rot drop 72 min str_copy ls @ strlist_free ret end
            2drop
        end
        drop
        ls @ strlist_free "" str_copy
    end
end

#digits [*, addr | len] -> [* | n]
# How many decimal digits the text starts with.
word digits
    with a n in
        0
        while dup n @ < if a @ over + c@ is_digit? else 0 end do 1 + end
    end
end

#numbers [*, addr | len] -> [* | da]
# The numbers in the text, in order.
word numbers
    16 da_new
    with a n nums in
        0
        while dup n @ < do
            a @ over + n @ 2 pick - digits
            dup 0 > if
                over a @ + over parse_int drop
                nums @ swap da_push drop +
            else
                drop 1 +
            end
        end
        drop nums @
    end
end

#count-line [*, addr | len] -> [*, detail, detail_len | flag]
# A test count from one line, when it is one (a new string).
word count-line
    2dup "Total: " starts_with? if total-line ret end
    2dup digits 0 > if passed-line ret end
    2drop 0 0 0
end

#total-line [*, addr | len] -> [*, detail, detail_len | flag]
# l2test's "Total: A, passed: B, updated: U, skipped: S, failed: C" (or
# without the updated and skipped) as "B/A passed, C failed".
word total-line
    2dup numbers
    with a n nums in
        64 strbuf_new "Total: " strbuf_append
        nums @ da_len 5 == if
            nums @ 0 da_get strbuf_append_int ", passed: " strbuf_append nums @ 1 da_get strbuf_append_int
            ", updated: " strbuf_append nums @ 2 da_get strbuf_append_int
            ", skipped: " strbuf_append nums @ 3 da_get strbuf_append_int
            ", failed: " strbuf_append nums @ 4 da_get strbuf_append_int
        end
        nums @ da_len 3 == if
            nums @ 0 da_get strbuf_append_int ", passed: " strbuf_append nums @ 1 da_get strbuf_append_int
            ", failed: " strbuf_append nums @ 2 da_get strbuf_append_int
        end
        dup strbuf_str a @ n @ streq nums @ da_len 3 >= and
        swap strbuf_free
        if
            64 strbuf_new nums @ 1 da_get strbuf_append_int "/" strbuf_append nums @ 0 da_get strbuf_append_int
            " passed, " strbuf_append nums @ nums @ da_len 1 - da_get strbuf_append_int " failed" strbuf_append
            strbuf_detach 1
        else
            0 0 0
        end
        nums @ da_free
    end
end

#passed-line [*, addr | len] -> [*, detail, detail_len | flag]
# stdlib/test.sl's "N passed, M failed, K skipped in 1.25s" (", ... (seed
# S)" after the time when shuffled) as what comes before " in ".
word passed-line
    2dup " in " index_of
    with a n at in
        at @ 0 < if 0 0 0 ret end
        a @ at @ ", " split
        with parts in
            1
            parts @ strlist_len upto
                parts @ over strlist_get rot part-ok? and
            end
            parts @ strlist_free
        end
        a @ at @ + 4 + n @ at @ - 4 - time-tail? and
        if
            a @ at @ str_copy 1
        else
            0 0 0
        end
    end
end

#part-ok? [*, addr, len | k] -> [* | flag]
# 1 for part K of the counts: "N passed" first, "N word" after it.
word part-ok?
    0 == if
        "passed" word-count?
    else
        lower-word-count?
    end
end

#word-count? [*, addr, len, word | word_len] -> [* | flag]
# 1 for "N WORD".
word word-count?
    with a n wa wn in
        a @ n @ digits
        with d in
            d @ 0 > d @ n @ < and if
                a @ d @ + c@ 32 == a @ d @ + 1 + n @ d @ - 1 - wa @ wn @ streq and
            else
                0
            end
        end
    end
end

#lower-word-count? [*, addr | len] -> [* | flag]
# 1 for "N word", the word of lower case letters.
word lower-word-count?
    with a n in
        a @ n @ digits
        with d in
            d @ 0 > d @ 1 + n @ < and not if 0 ret end
            a @ d @ + c@ 32 != if 0 ret end
            1
            n @ d @ - 1 - upto
                a @ d @ + 1 + + c@ dup 97 >= swap 122 <= and and
            end
        end
    end
end

#time-tail? [*, addr | len] -> [* | flag]
# 1 for what may follow " in ": a word without spaces, and " (seed N)"
# after it or nothing.
word time-tail?
    with a n in
        a @ n @ " " index_of
        with sp in
            sp @ 0 < if n @ 0 > ret end
            sp @ 0 == if 0 ret end
            a @ sp @ + n @ sp @ - " (seed " starts_with? not if 0 ret end
            a @ sp @ + 7 + n @ sp @ - 7 -
            with ra rn in
                ra @ rn @ digits
                with d in
                    d @ 0 > d @ 1 + rn @ == and ra @ d @ + c@ 41 == and
                end
            end
        end
    end
end

#term-width [*] -> [* | cols]
# The terminal's width: $COLUMNS, else stdout's, else 80 (at least 80).
word term-width
    "COLUMNS" getenv if
        parse_int if dup 0 > if 80 max ret end end drop
    else
        2drop
    end
    1 term_size nip dup 0 == if drop 80 end 80 max
end

#cut [*, addr, len | width] -> [*, addr | len]
# At most WIDTH bytes of the text, its end ... when it is longer (a new
# string).
word cut
    with a n w in
        n @ w @ > if
            a @ w @ 3 - str_copy 2dup "..." str_cat 2swap str_free
        else
            a @ n @ str_copy
        end
    end
end

#flatten [*, addr | len] -> [*, addr | len]
# The text with each newline a space (a new string).
word flatten "\n" " " replace end

#print-line [*, sb | width] -> [*]
# The line built, at most WIDTH bytes of it, and the buffer freed.
word print-line
    over strbuf_len min
    with sb w in sb @ strbuf_data w @ write_buf cr sb @ strbuf_free end
end

#print-table [*] -> [*]
# Each suite's status, time and detail, and how many passed.
word print-table
    term-width
    with tw in
        tw @ 48 - 24 max 40 min
        with nw in
            tw @ nw @ - 22 - 16 max
            with dw in
                cr
                256 strbuf_new "SUITE" strbuf_append nw @ 32 strbuf_pad_to "  STATUS   " strbuf_append
                " SECONDS  DETAIL" strbuf_append tw @ print-line
                tw @ strbuf_new tw @ 45 strbuf_pad_to tw @ print-line
                0
                m_names @ strlist_len upto
                    with i in
                        i @ pass? if 1 + end
                        i @ error-text
                        dup 0 == if
                            str_free m_out @ i @ da_get m_out_n @ i @ da_get detail-of
                            2dup flatten 2swap str_free
                        end
                        2dup dw @ cut 2swap str_free
                        m_names @ i @ strlist_get nw @ cut
                        with da dn na nn in
                            256 strbuf_new na @ nn @ strbuf_append nw @ 32 strbuf_pad_to "  " strbuf_append
                            i @ status strbuf_append nw @ 9 + 32 strbuf_pad_to "  " strbuf_append
                            64 strbuf_new m_ns @ i @ da_get secs
                            with ts in
                                dup strbuf_len 8 + ts @ strbuf_len - 32 strbuf_pad_to ts @ strbuf_str strbuf_append
                                ts @ strbuf_free
                            end
                            "  " strbuf_append da @ dn @ strbuf_append tw @ print-line
                            da @ dn @ str_free na @ nn @ str_free
                        end
                    end
                end
                "\nOverall: " write_buf puti "/" write_buf m_names @ strlist_len puti " suites passed" puts
            end
        end
    end
end

#list-all [*] -> [*]
# --list: each suite and its command, quoted for the shell.
word list-all
    m_names @ strlist_len upto
        with i in
            256 strbuf_new m_names @ i @ strlist_get strbuf_append ":" strbuf_append
            m_cmds @ i @ da_get
            with sl in
                sl @ strlist_len upto
                    swap 32 strbuf_append_char swap sl @ swap strlist_get strbuf_append_shell_quoted
                end
            end
            dup strbuf_str puts strbuf_free
        end
    end
end

# ---------------------------------------------------------------------------
#  main
# ---------------------------------------------------------------------------

#set-root [*] -> [*]
# The repository: the directory above tools/, of the executable's source
# (build/l2matrix: the directory above build/).
word set-root
    "/proc/self/exe" realpath
    if
        2drop "."
    else
        path_dir path_dir
    end
    m_root_n swap ! m_root swap !
end

#new-results [*] -> [*]
# Each suite's state and results, empty.
word new-results
    m_names @ strlist_len
    with n in
        n @ da_new m_state swap ! n @ da_new m_pid swap ! n @ da_new m_start swap !
        n @ da_new m_ns swap ! n @ da_new m_code swap ! n @ da_new m_err swap !
        n @ da_new m_late swap ! n @ da_new m_out swap ! n @ da_new m_out_n swap !
        n @ upto
            drop
            m_state @ 0 da_push drop m_pid @ 0 da_push drop m_start @ 0 da_push drop
            m_ns @ 0 da_push drop m_code @ 0 da_push drop m_err @ 0 da_push drop
            m_late @ 0 da_push drop m_out @ 0 da_push drop m_out_n @ 0 da_push drop
        end
    end
end

#int-option [*, ap, name, name_len | default] -> [* | n]
# An option's whole number (its part before a point), or the default; 2
# exit for one that is none.
word int-option
    with ap na nn d in
        ap @ na @ nn @ ap_get not if 2drop d @ ret end
        2dup "." index_of
        dup 0 >= if nip else drop end
        parse_int not if
            drop "matrix: --" na @ nn @ str_cat " takes a number" str_cat eputs 2 exit
        end
    end
end

word main
    set-root
    cpu_count
    with cpus in
        "matrix" "Runs all L2 test modes and the L2 test suites." ap_new
        "timeout" 0 "maximum seconds allowed for each suite (default: 1800)" ap_option
        "list" 0 "list planned commands without running them" ap_flag
        "target" 0 "the compiler the matrix checks: l2c (default) or l2s" ap_option
        "only" 0 "run only the suites whose name contains TEXT (repeatable; the builds still run)" ap_option
        "verbose" 'v' "print captured output for every suite" ap_flag
        "jobs" 'j' "suites run at once (default: half the CPUs)" ap_option
        dup ap_parse
        dup AP_HELP == if drop ap_free 0 ret end
        AP_OK != if ap_free 2 ret end
        with ap in
            m_timeout ap @ "timeout" 1800 int-option !
            ap @ "jobs" cpus @ 2 / 1 max int-option 1 max
            with jobs in
                m_case_jobs cpus @ jobs @ / 1 max !
                m_verbose ap @ "verbose" ap_flag? !
                ap @ "target" "l2c" ap_get_or
                2dup "l2s" streq m_l2s swap !
                2dup "l2s" streq not -rot "l2c" streq not and if
                    "matrix: --target is l2c or l2s" eputs 2 ret
                end
                strlist_new m_names swap ! 16 da_new m_cmds swap ! 16 da_new m_pre swap !
                m_l2s @ if l2s-suites else l2c-suites end
                ap @ "only" ap_get_all only
                add-build-dirs
                ap @ "list" ap_flag? if list-all 0 ret end
                new-results
                jobs @ run-all
                print-table
                0 m_names @ strlist_len upto pass? not or end
            end
        end
    end
end
