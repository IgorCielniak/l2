# The full L2 test matrix (./build.sh matrix): every suite, a table of them.
#
#   build/l2matrix [--target l2s] [-j N] [--only TEXT]... [--timeout S]
#                  [--changed] [--no-cache] [--list] [-v]
#
# The build of l2s and libl2 (tools/build_l2_lib.sh --update: nothing when
# they are newer than their sources, as after ./build.sh) and
# the build of tools/l2test.sl (the corpus runner, into
# build/l2tests/l2test, by l2s) run first, one after the other; then the
# suites run --jobs at a time (each corpus suite in a build directory of
# its own, build/matrix/NAME, removed when it passes; each suite's output
# in build/matrix/logs/NAME.log while it runs, kept when it does not
# pass).
#
# The corpus (tests/, examples/, the l2 examples of README.md and docs/,
# extra_tests/) runs through tools/l2test.sl in each mode, and each L2
# suite of tools/l2tests (the files git tracks) runs through
# tools/l2tests/run.sh, all against l2s (selfhost/l2s and its library;
# the L2 suites).  A test whose build is missing fails
# (L2_REQUIRE_TARGET=1) instead of passing by being skipped.  --target
# takes l2s only.  The exit status is 0 when
# every suite passes, else 1.
#
# The suites' nasm is tools/l2tests/nasm_cache.sl (build/l2tests/nasm-cache,
# first in their PATH): the real one, or the object it gave for the same
# input before, from l2-nasm-cache/ in git's common directory (see there
# what an entry is found by).  --no-cache leaves the PATH alone.
#
# --changed leaves out some slow suites (tier-paths: lev, the seed, the
# nasm backend's corpus runs) when no file they depend on differs from the
# commit they last passed at, and says so for each; the default runs every
# suite, and so must the run before a push.  A suite of theirs that passes,
# in any run, records the commit, in l2-green/ of git's common directory
# (the worktrees share it), when the files it depends on are the commit's,
# before and after it ran, selfhost/l2s is not older than its sources and
# no L2_ variable changes what is tested; one that fails removes its
# record.  Of test_own_asm it leaves out only the largest objects (on which
# nasm spends most of the suite's time), when neither the own assembler (its
# part of selfhost/l2s.sl) nor the encoder's tables changed.
# test_modifiers_builtin compares fewer programs under it (L2_CHANGED).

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
global m_commit    # a tiered suite's commit to record when it passes (a string), else 0

global m_env       # an L2_ variable that changes what is tested (a string), or 0
global m_nasm      # the PATH with the nasm cache first (a string), or 0
global m_nasm_n
global m_store     # where the nasm cache keeps its objects (a string)
global m_store_n
global m_corpus    # 1 when the run has the corpus's jobs (--changed leaves one out
                   # only when it passed): L2_CORPUS_JOBS tells test_selfhost,
                   # which runs the corpus with its stage 1, that it need not
                   # when that is selfhost/l2s byte for byte
global m_changed   # --changed
global m_skipped   # how many suites --changed left out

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
    let na nn cmd pre in
        m_names @ na nn strlist_push m_names!
        m_cmds @ cmd da_push m_cmds!
        m_pre @ pre da_push m_pre!
    end
end

#corpus [*, pre, pre_len, flags, flags_len, post | post_len] -> [* | cmd]
# A run of the corpus through l2test: PRE's words (an env and its
# settings, or ""), l2test with its jobs and compiler options, FLAGS as one
# --flags (l2test splits them at spaces; "": none), then POST's words,
# options of l2test's own (the build directory is added when it is run).
word corpus
    let pa pn fa fn qa qn in
        strlist_new pa pn push-words
        L2TEST strlist_push "-j" strlist_push m_case_jobs @ int>str str_copy strlist_push
        m_copts @ m_copts_n @ push-words
        fn if "--flags=" fa fn str_cat strlist_push end
        qa qn push-words
    end
end

#suite-of [*, name, name_len, pre, pre_len, flags, flags_len, post | post_len] -> [*]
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
    let cmd oa on ea en code in
        ea en str_free cmd cmd_free
        code 0 == if
            oa on lines
            dup strlist_len 0 > if ret end
            strlist_free
        end
        oa on str_free
        strlist_new
        m_root @ m_root_n @ "tools/l2tests" path_join listdir
        dup 0 < if drop ret end
        with sl dl in
            dl @ dl_len upto
                dl @ swap dl_name
                let na nn in
                    na nn "test_" starts_with? na nn ".sl" ends_with? and if
                        "tools/l2tests" na nn path_join sl @ -rot strlist_push sl swap !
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
    let pa pn tests in
        tests strlist_len upto
            tests swap strlist_get
            let ta tn in
                "L2: " ta tn str_cat
                strlist_new pa pn push-words "bash" strlist_push "tools/l2tests/run.sh" strlist_push
                ta tn strlist_push
                0 add-suite
            end
        end
    end
end

#l2s-suites [*] -> [*]
# The matrix against l2s: the corpus through selfhost/l2s in each mode
# (l2test built by l2s) and the L2 suites.
word l2s-suites
    "--compiler selfhost/l2s --libl2 l2s" m_copts_n! m_copts!
    "env L2_REQUIRE_TARGET=1 L2C=" m_root @ m_root_n @ "selfhost/l2s" path_join str_cat
    let ea en in
        # (l2s from the seed when there is none, and its library)
        "Build runtime library" "bash tools/build_l2_lib.sh --update" strlist_new -rot push-words 1 add-suite
        "Build l2test" strlist_new ea en push-words
        "bash tools/l2tests/run.sh --build-only tools/l2test.sl" push-words 1 add-suite
        m_nasm @ if
            "Build the nasm cache" strlist_new ea en push-words
            "bash tools/l2tests/run.sh --build-only tools/l2tests/nasm_cache.sl" push-words 1 add-suite
        end
        "l2s runtime suite" "" "" "" suite-of
        "l2s -O0 runtime suite" "" "-O0" "" suite-of
        "l2s -O2 runtime suite" "" "-O2" "" suite-of
        "l2s -O3 runtime suite" "" "-O3" "" suite-of
        "l2s compile-time main" "" "" "--ct-run-main" suite-of
        "l2s script mode" "" "" "--script" suite-of
        "l2s leak-check mode" "" "" "--leak-check" suite-of
        "l2s -O3 leak-check mode" "" "-O3" "--leak-check" suite-of
        # (--check-overflow in these, to have the corpus under it without runs
        # of its own)
        "l2s memory check" "" "--check-memory --check-overflow" "" suite-of
        "l2s full memory check" "" "--check-memory=full" "" suite-of
        "l2s thread check" "" "--check-threads" "" suite-of
        "l2s return-stack check" "env L2_CHECK_RSTACK=1" "--check-overflow" "" suite-of
        "l2s -O3 return-stack check" "env L2_CHECK_RSTACK=1" "-O3 --check-overflow" "" suite-of
        # (the own assembler is l2s's default too: nasm and ld when asked for)
        "l2s nasm backend" "env L2_BACKEND=nasm" "" "" suite-of
        "l2s -O3 nasm backend" "env L2_BACKEND=nasm" "-O3" "" suite-of
        ea en l2-suites
    end
end

#slug [*, name | name_len] -> [*, addr | len]
# The name as a directory name: lower case, each run of other bytes than
# letters and digits one _, none at the ends (a new string).
word slug
    let na nn in
        nn strbuf_new 1
        with sb gap in
            nn upto
                na + u8@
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
    let sa sn in "build/matrix/" sa sn str_cat sa sn str_free end
end

#log-path [* | i] -> [*, addr | len]
# Where suite i's output goes, build/matrix/logs/SLUG.log (a new string).
word log-path
    m_names @ swap strlist_get slug
    let sa sn in
        "build/matrix/logs/" sa sn str_cat
        2dup ".log" str_cat 2swap str_free
        sa sn str_free
    end
end

#corpus? [* | cmd] -> [* | flag]
# 1 for a run of the corpus (its command runs l2test).
word corpus? L2TEST strlist_contains? end

#add-build-dirs [*] -> [*]
# Each corpus suite's command with --build-dir and its directory.
word add-build-dirs
    m_cmds @ da_len upto
        let i in
            m_cmds @ i da_get
            dup corpus? if
                "--build-dir" strlist_push i build-dir strlist_push
                m_cmds @ i rot da_set_at
            else
                drop
            end
        end
    end
end

#only [* | texts] -> [*]
# Leaves the builds and the suites whose name has one of the texts.
word only
    let texts in
        texts strlist_len 0 == if ret end
        m_names @ m_cmds @ m_pre @
        strlist_new m_names! 16 da_new m_cmds! 16 da_new m_pre!
        let names cmds pres in
            names strlist_len upto
                let i in
                    names i strlist_get
                    let na nn in
                        pres i da_get 0
                        texts strlist_len upto
                            texts swap strlist_get na nn 2swap contains? or
                        end
                        or if na nn cmds i da_get pres i da_get add-suite end
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Running them
# ---------------------------------------------------------------------------

# The part of test_own_asm --changed may leave out, named as a suite is.
const LARGE_OBJECTS "test_own_asm's largest objects"
const OWN_ASM_SUITE "L2: tools/l2tests/test_own_asm.sl"
const NO_LARGE "L2_OWN_ASM_LARGE=0"

#tier-name [* | i] -> [*, addr | len]
# What suite i's pass is recorded as: its name, but test_own_asm's largest
# objects for that suite ("" when it runs without them).
word tier-name
    let i in
        m_names @ i strlist_get
        2dup OWN_ASM_SUITE streq if
            2drop m_cmds @ i da_get NO_LARGE strlist_contains? if "" else LARGE_OBJECTS end
        end
    end
end

#tier-paths [*, name | name_len] -> [*, paths | paths_len]
# What a suite --changed may leave out depends on: git pathspecs, split at
# spaces; "" for a suite that always runs.  (Which files each reads was
# checked by their access times; the seed's executable is not what lev or
# the corpus depend on, as l2s's fixed point is the same from any seed:
# test_seed's own check.)
word tier-paths
    let na nn in
        na nn "L2: tools/l2tests/test_lev.sl" streq if
            "selfhost/*.sl stdlib libs l2 tools/lev.sl tools/lev_debug.sl tools/lev_ctdebug.sl tools/lev_prof.sl tools/lev_live.sl tools/lev_extract.sl tools/lev_comment.sl tools/lev_space.sl tools/lev_fix.sl tools/lev_repeat.sl tools/lev_rewrite.sl tools/lev_learn.sl tools/lev_hex.sl tools/lev_helpfind.sl tools/l2db.sl tools/l2db_ct.sl tools/l2db_record.sl tools/l2db_rthreads.sl build.sh build.sl tools/build_libl2s.sh tools/l2tests/run.sh tools/l2tests/support.sl tools/l2tests/tools_support.sl tools/l2tests/test_lev.sl tools/l2tests/lev_fake_lsp.sl"
            ret
        end
        na nn "L2: tools/l2tests/test_seed.sl" streq if
            "selfhost/*.sl selfhost/seed stdlib libs/l2cache.sl build.sh build.sl tools/bootstrap_l2s.sh tools/l2tests/run.sh tools/l2tests/support.sl tools/l2tests/test_seed.sl"
            ret
        end
        na nn "nasm backend" ends_with? if
            "selfhost/*.sl stdlib libs tests extra_tests examples docs README.md tools/l2test.sl tools/l2tests/nasm_cache.sl build.sh build.sl tools/build_libl2s.sh tools/l2tests/run.sh"
            ret
        end
        # (and the own assembler's part of selfhost/l2s.sl: differs)
        na nn LARGE_OBJECTS streq if
            "selfhost/l2s_ssa_c.sl tools/l2tests/test_own_asm.sl tools/l2tests/asm_support.sl tools/l2tests/support.sl tools/l2tests/nasm_cache.sl selfhost/l2s.sl#own-assembler"
            ret
        end
        ""
    end
end

#git [*, args, args_len, paths | paths_len] -> [*, out, out_len | ok]
# git's output for the arguments, then "--" and the paths (each split at
# spaces; no "--" without paths), run in the repository.
word git
    let a an p pn in
        "git" cmd_new
        a an split_ws let sl in sl strlist_len upto sl swap strlist_get cmd_arg end end
        pn if
            "--" cmd_arg
            p pn split_ws let sl in sl strlist_len upto sl swap strlist_get cmd_arg end end
        end
        m_root @ m_root_n @ cmd_cwd
        dup cmd_capture
        let cmd oa on ea en code in
            ea en str_free cmd cmd_free
            oa on code 0 ==
        end
    end
end

#differs-files [*, commit, commit_len, paths | paths_len] -> [*, file | file_len]
# differs, for paths that are files.
word differs-files
    let c cn p pn in
        "diff --name-only --no-renames " c cn str_cat p pn git not if 2drop "?" ret end
        dup 0 == if
            2drop "ls-files --others --exclude-standard" p pn git not if 2drop "?" ret end
        end
        2dup "\n" index_of dup 0 >= if nip else drop end
    end
end

#own-assembler [*, addr | len] -> [*, addr | len]
# The own assembler's part of l2s.sl's text (a part of the text), "" when
# the headings around it are not there.
word own-assembler
    let a n in
        a n "\n# ---- The own assembler and ELF writer" index_of
        let from in
            from 0 < if "" ret end
            a from + n from - 2dup "\n# ---- The frame table" index_of
            dup 0 < if drop 2drop "" else nip end
        end
    end
end

#assembler-same? [*, commit | commit_len] -> [* | flag]
# Whether the own assembler is as in the commit.
word assembler-same?
    "show " 2swap str_cat ":selfhost/l2s.sl" str_cat "" git not if 2drop 0 ret end own-assembler
    m_root @ m_root_n @ "selfhost/l2s.sl" path_join file_read not if 2drop 2drop 0 ret end own-assembler
    dup 0 == if 2drop 2drop 0 else streq end
end

#differs [*, commit, commit_len, paths | paths_len] -> [*, file | file_len]
# The first file of the paths that is not as in the commit (changed,
# removed, or there and not tracked); "" when all are.  "?" when git
# cannot tell.  A last path l2s.sl#own-assembler is that part of the file.
word differs
    2dup " selfhost/l2s.sl#own-assembler" strip_suffix if
        let c cn p pn q qn in
            c cn q qn differs-files
            dup 0 == if
                c cn assembler-same? not if 2drop "the own assembler (in selfhost/l2s.sl)" end
            end
            ret
        end
    end
    2drop differs-files
end

#record-path [*, name | name_len] -> [*, addr | len]
# The file with the commit the suite last passed at ("" outside a git
# checkout).
word record-path
    slug
    let sa sn in
        "rev-parse --path-format=absolute --git-common-dir" "" git not if 2drop "" ret end
        rtrim "l2-green" path_join sa sn path_join
    end
end

#l2s-current? [*] -> [* | flag]
# Whether selfhost/l2s is not older than the sources it is built from.
word l2s-current?
    "find" cmd_new "selfhost" cmd_arg "stdlib" cmd_arg "-maxdepth" cmd_arg "1" cmd_arg "-name" cmd_arg "*.sl" cmd_arg
    "-newer" cmd_arg "selfhost/l2s" cmd_arg m_root @ m_root_n @ cmd_cwd
    dup cmd_capture
    let cmd oa on ea en code in
        cmd cmd_free code 0 == on 0 == and
    end
end

#find-env [*] -> [*]
# Finds an L2_ variable that changes what the suites test (m_env).
word find-env
    envp
    with e in
        while e @ @ do
            e @ @ dup strlen
            2dup "L2_" starts_with?
            2 pick 2 pick "L2_TEST_REBUILT=" starts_with? not and
            2 pick 2 pick "L2_REQUIRE_TARGET=" starts_with? not and
            2 pick 2 pick "L2_CACHE_DIR=" starts_with? not and
            2 pick 2 pick "L2_NASM_CACHE_" starts_with? not and
            # (this program's own, for the suites it starts: start)
            2 pick 2 pick "L2_CORPUS_JOBS=" starts_with? not and
            2 pick 2 pick "L2_CHANGED=" starts_with? not and
            if str_copy drop m_env! else 2drop end
            e e @ 8 + !
        end
    end
end

#note-commit [* | i] -> [*]
# Before suite i runs: the commit its files are at (m_commit), when that
# is what will be tested; 0 when its passing says nothing of a commit.
word note-commit
    let i in
        m_commit @ i 0 da_set_at
        i tier-name tier-paths
        let p pn in
            pn 0 == m_env @ or if ret end
            "rev-parse --verify --quiet HEAD" "" git not if 2drop ret end
            rtrim
            let c cn in
                c cn p pn differs nip 0 == if
                    l2s-current? if m_commit @ c cn str_copy drop i swap da_set_at end
                end
            end
        end
    end
end

#record [* | i] -> [*]
# After suite i ran: the commit it passed at recorded, or its record
# removed when it did not pass.
word record
    let i in
        i tier-name tier-paths
        let p pn in
            pn 0 == if ret end
            i tier-name record-path
            let r rn in
                rn 0 == if ret end
                i pass? not if m_env @ not if r rn unlink drop end ret end
                m_commit @ i da_get
                let c in
                    c 0 == if ret end
                    c dup strlen p pn differs nip if ret end
                    r rn path_dir mkdir_p drop
                    r rn "." str_cat getpid as int int>str str_cat
                    let t tn in
                        t tn c dup strlen file_write 0 < if ret end
                        t tn r rn rename drop
                    end
                end
            end
        end
    end
end

#skip-reason [*, name | name_len] -> [*, why, why_len | skip]
# For --changed: whether the suite need not run, and why it is left out or
# why it runs ("" for one that always does).
word skip-reason
    let na nn in
        na nn tier-paths
        let p pn in
            pn 0 == if "" 0 ret end
            m_env @ if m_env @ dup strlen " is set" str_cat 0 ret end
            na nn record-path file_read not if 2drop "no commit is recorded that it passed at" 0 ret end
            rtrim
            let c cn in
                "cat-file -e " c cn str_cat "^{commit}" str_cat "" git nip nip not if
                    "the commit it last passed at, " c cn str_cat ", is gone" str_cat 0 ret
                end
                c cn p pn differs
                dup if
                    " differs from " str_cat c cn 12 min str_cat ", where it last passed" str_cat 0
                else
                    2drop "it passed at " c cn 12 min str_cat " and nothing it depends on differs from that ("
                    str_cat p pn str_cat ")" str_cat 1
                end
            end
        end
    end
end

#say-reason [*, name, name_len, why, why_len | skip] -> [* | skip]
# --changed's line for the suite, when there is a reason to give.
word say-reason
    let na nn w wn skip in
        wn if
            skip if "[SKIP ] " else "[RUNS ] " end write_buf na nn write_buf ": " write_buf w wn puts
        end
        skip
    end
end

#only-changed [*] -> [*]
# --changed: takes out the suites that need not run, printing a line for
# each, and one for each that could be left out but runs; test_own_asm
# loses only its largest objects.
word only-changed
    m_names @ m_cmds @ m_pre @
    strlist_new m_names! 16 da_new m_cmds! 16 da_new m_pre!
    let names cmds pres in
        names strlist_len upto
            let i in
                names i strlist_get
                let na nn in
                    na nn OWN_ASM_SUITE streq if
                        LARGE_OBJECTS 2dup skip-reason say-reason if
                            na nn strlist_new "env" strlist_push NO_LARGE strlist_push
                            cmds i da_get strlist_extend 0 add-suite
                        else
                            na nn cmds i da_get 0 add-suite
                        end
                    elif na nn 2dup skip-reason say-reason if
                        m_skipped m_skipped @ 1 + !
                    else
                        na nn cmds i da_get pres i da_get add-suite
                    end
                end
            end
        end
    end
end

#use-nasm-cache [*] -> [*]
# Puts the nasm cache first in the suites' PATH (m_nasm), its store in
# git's common directory (build/ outside a git checkout).
word use-nasm-cache
    "nasm" which nip nip not if ret end
    m_root @ m_root_n @ realpath ignore
    let ra rn in
        ra rn "build/l2tests/nasm-cache" path_join
        let d dn in
            d dn mkdir_p drop
            # (a link to the program once it is built; -EEXIST when it is there)
            "../nasm_cache" drop d dn "nasm" path_join drop syscall.symlink drop
            d dn ":" str_cat "PATH" getenv not if 2drop "/usr/bin:/bin" end str_cat m_nasm_n! m_nasm!
        end
        "rev-parse --path-format=absolute --git-common-dir" "" git
        if rtrim else 2drop ra rn "build" path_join end
        "l2-nasm-cache" path_join m_store_n! m_store!
    end
end

#status [* | i] -> [*, addr | len]
# PASS, FAIL, TIMEOUT (it ran past the time limit) or ERROR (it could not
# start).
word status
    let i in
        m_late @ i da_get if "TIMEOUT" ret end
        m_err @ i da_get if "ERROR" ret end
        m_code @ i da_get 0 == if "PASS" else "FAIL" end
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
    let i in
        64 strbuf_new
        m_late @ i da_get if
            "timed out after " strbuf_append m_timeout @ strbuf_append_int "s" strbuf_append
        else
            m_err @ i da_get if m_err @ i da_get strerror strbuf_append end
        end
        strbuf_detach
    end
end

#print-output [*, addr | len] -> [*]
# Output as it is, with a newline after it when it has none.
word print-output
    dup 0 == if 2drop ret end
    2dup write_buf
    + 1 - u8@ 10 != if cr end
end

#finished [* | i] -> [*]
# Suite i has ended: its time, its output, and the report of it.
word finished
    let i in
        m_state @ i 2 da_set_at
        m_ns @ monotonic_ns m_start @ i da_get - i swap da_set_at
        i log-path
        let la ln in
            # (one that did not start has none: an old one may be there)
            m_err @ i da_get if 0 0 0 else la ln file_read end
            if
                m_out @ rot i swap da_set_at m_out_n @ i rot da_set_at
            else
                2drop m_out @ "" str_copy drop i swap da_set_at m_out_n @ i 0 da_set_at
            end
            128 strbuf_new "[" strbuf_append i status strbuf_append 6 32 strbuf_pad_to
            "] " strbuf_append m_names @ i strlist_get strbuf_append " (" strbuf_append
            m_ns @ i da_get secs "s)\n" strbuf_append
            dup strbuf_str write_buf strbuf_free
            m_out @ i da_get m_out_n @ i da_get
            let oa on in
                m_verbose @ if oa on print-output end
                i pass? not on 0 > and if
                    oa on rtrim
                    dup 6000 > if
                        "[earlier output truncated]\n" write_buf
                        dup 6000 - rot + swap drop 6000
                    end
                    print-output
                end
            end
            i error-text dup if 2dup puts end str_free
            i record
            i pass? if
                i build-dir 2dup rm_tree ignore str_free
                la ln unlink drop
            end
            la ln str_free
        end
    end
end

#corpus-jobs? [*] -> [* | flag]
# The run has the default corpus and the nasm backend's.
word corpus-jobs?
    0
    m_names @ strlist_len upto
        m_names @ swap strlist_get
        2dup "l2s runtime suite" streq -rot "l2s nasm backend" streq or +
    end
    2 ==
end

#start [* | i] -> [*]
# Starts suite i, its output going to its log.
word start
    let i in
        "[RUN ] " m_names @ i strlist_get str_cat 2dup puts str_free
        m_state @ i 1 da_set_at
        i note-commit
        m_start @ monotonic_ns i swap da_set_at
        "build/matrix/logs" mkdir_p drop
        i log-path
        let la ln in
            la ln O_WRONLY O_CREAT bor O_TRUNC bor O_CLOEXEC bor 420 open_file
            # (no log, no run: what it says would be lost, or in between the others' lines)
            dup 0 < if
                "cannot write " write_buf la ln write_buf ": " write_buf dup strerror puts
                m_err @ i rot da_set_at la ln str_free i finished ret
            end
            la ln str_free
        end
        m_cmds @ i da_get
        let fd sl in
            sl 0 strlist_get cmd_new
            sl strlist_len upto
                dup 0 == if
                    drop
                else
                    sl swap strlist_get cmd_arg
                end
            end
            m_root @ m_root_n @ cmd_cwd "L2_REQUIRE_TARGET" "1" cmd_env
            m_corpus @ if "L2_CORPUS_JOBS" "1" cmd_env else "L2_CORPUS_JOBS" cmd_unset_env end
            m_changed @ if "L2_CHANGED" "1" cmd_env else "L2_CHANGED" cmd_unset_env end
            m_nasm @ m_pre @ i da_get not and if
                "PATH" m_nasm @ m_nasm_n @ cmd_env
                "L2_NASM_CACHE_DIR" m_store @ m_store_n @ cmd_env
            end
            dup -1 fd fd cmd_spawn_fds
            swap cmd_free
            fd close ignore
            dup 0 < if
                m_err @ i rot da_set_at i finished
            else
                m_pid @ i rot da_set_at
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
    let pid st in
        pid 0 <= if 0 ret end
        m_pid @ da_len upto
            let i in
                m_pid @ i da_get pid == m_state @ i da_get 1 == and if
                    m_code @ st exit_code i swap da_set_at
                    i finished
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
    let now in
        m_state @ da_len upto
            let i in
                m_state @ i da_get 1 == m_late @ i da_get not and if
                    now m_start @ i da_get - m_timeout @ 1000000000 * > if
                        m_late @ i 1 da_set_at
                        m_pid @ i da_get SIGKILL kill ignore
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
    let jobs in
        m_names @ strlist_len upto
            let i in
                m_pre @ i da_get if
                    i start
                    while m_state @ i da_get 2 != do wait-some end
                end
            end
        end
        0
        with next in
            while
                while next @ m_names @ strlist_len < if m_pre @ next @ da_get else 0 end do next next @ 1 + ! end
                next @ m_names @ strlist_len < running 0 > or
            do
                next @ m_names @ strlist_len < running jobs < and if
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
    let ls in
        ls strlist_len
        while dup 0 > do
            1 - ls over strlist_get trim count-line
            if rot drop ls strlist_free ret end
            2drop
        end
        drop
        ls strlist_len
        while dup 0 > do
            1 - ls over strlist_get trim
            2dup "[info]" starts_with? if rot drop 72 min str_copy ls strlist_free ret end
            2drop
        end
        drop
        ls strlist_len
        while dup 0 > do
            1 - ls over strlist_get trim
            dup 0 > if rot drop 72 min str_copy ls strlist_free ret end
            2drop
        end
        drop
        ls strlist_free "" str_copy
    end
end

#digits [*, addr | len] -> [* | n]
# How many decimal digits the text starts with.
word digits
    let a n in
        0
        while dup n < if a over + u8@ is_digit? else 0 end do 1 + end
    end
end

#numbers [*, addr | len] -> [* | da]
# The numbers in the text, in order.
word numbers
    16 da_new
    let a n nums in
        0
        while dup n < do
            a over + n 2 pick - digits
            dup 0 > if
                over a + over parse_int drop
                nums swap da_push nums! +
            else
                drop 1 +
            end
        end
        drop nums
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
    let a n nums in
        64 strbuf_new "Total: " strbuf_append
        nums da_len 5 == if
            nums 0 da_get strbuf_append_int ", passed: " strbuf_append nums 1 da_get strbuf_append_int
            ", updated: " strbuf_append nums 2 da_get strbuf_append_int
            ", skipped: " strbuf_append nums 3 da_get strbuf_append_int
            ", failed: " strbuf_append nums 4 da_get strbuf_append_int
        end
        nums da_len 3 == if
            nums 0 da_get strbuf_append_int ", passed: " strbuf_append nums 1 da_get strbuf_append_int
            ", failed: " strbuf_append nums 2 da_get strbuf_append_int
        end
        dup strbuf_str a n streq nums da_len 3 >= and
        swap strbuf_free
        if
            64 strbuf_new nums 1 da_get strbuf_append_int "/" strbuf_append nums 0 da_get strbuf_append_int
            " passed, " strbuf_append nums nums da_len 1 - da_get strbuf_append_int " failed" strbuf_append
            strbuf_detach 1
        else
            0 0 0
        end
        nums da_free
    end
end

#passed-line [*, addr | len] -> [*, detail, detail_len | flag]
# stdlib/test.sl's "N passed, M failed, K skipped in 1.25s" (", ... (seed
# S)" after the time when shuffled) as what comes before " in ".
word passed-line
    2dup " in " index_of
    let a n at in
        at 0 < if 0 0 0 ret end
        a at ", " split
        let parts in
            1
            parts strlist_len upto
                parts over strlist_get rot part-ok? and
            end
            parts strlist_free
        end
        a at + 4 + n at - 4 - time-tail? and
        if
            a at str_copy 1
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
    let a n wa wn in
        a n digits
        let d in
            d 0 > d n < and if
                a d + u8@ 32 == a d + 1 + n d - 1 - wa wn streq and
            else
                0
            end
        end
    end
end

#lower-word-count? [*, addr | len] -> [* | flag]
# 1 for "N word", the word of lower case letters.
word lower-word-count?
    let a n in
        a n digits
        let d in
            d 0 > d 1 + n < and not if 0 ret end
            a d + u8@ 32 != if 0 ret end
            1
            n d - 1 - upto
                a d + 1 + + u8@ dup 97 >= swap 122 <= and and
            end
        end
    end
end

#time-tail? [*, addr | len] -> [* | flag]
# 1 for what may follow " in ": a word without spaces, and " (seed N)"
# after it or nothing.
word time-tail?
    let a n in
        a n " " index_of
        let sp in
            sp 0 < if n 0 > ret end
            sp 0 == if 0 ret end
            a sp + n sp - " (seed " starts_with? not if 0 ret end
            a sp + 7 + n sp - 7 -
            let ra rn in
                ra rn digits
                let d in
                    d 0 > d 1 + rn == and ra d + u8@ 41 == and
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
    let a n w in
        n w > if
            a w 3 - str_copy 2dup "..." str_cat 2swap str_free
        else
            a n str_copy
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
    let sb w in sb strbuf_data w write_buf cr sb strbuf_free end
end

#print-table [*] -> [*]
# Each suite's status, time and detail, and how many passed.
word print-table
    term-width
    let tw in
        tw 48 - 24 max 40 min
        let nw in
            tw nw - 22 - 16 max
            let dw in
                cr
                256 strbuf_new "SUITE" strbuf_append nw 32 strbuf_pad_to "  STATUS   " strbuf_append
                " SECONDS  DETAIL" strbuf_append tw print-line
                tw strbuf_new tw 45 strbuf_pad_to tw print-line
                0
                m_names @ strlist_len upto
                    let i in
                        i pass? if 1 + end
                        i error-text
                        dup 0 == if
                            str_free m_out @ i da_get m_out_n @ i da_get detail-of
                            2dup flatten 2swap str_free
                        end
                        2dup dw cut 2swap str_free
                        m_names @ i strlist_get nw cut
                        let da dn na nn in
                            256 strbuf_new na nn strbuf_append nw 32 strbuf_pad_to "  " strbuf_append
                            i status strbuf_append nw 9 + 32 strbuf_pad_to "  " strbuf_append
                            64 strbuf_new m_ns @ i da_get secs
                            let ts in
                                dup strbuf_len 8 + ts strbuf_len - 32 strbuf_pad_to ts strbuf_str strbuf_append
                                ts strbuf_free
                            end
                            "  " strbuf_append da dn strbuf_append tw print-line
                            da dn str_free na nn str_free
                        end
                    end
                end
                "\nOverall: " write_buf puti "/" write_buf m_names @ strlist_len puti " suites passed" write_buf
                m_skipped @ if ", " write_buf m_skipped @ puti " left out (--changed)" write_buf end cr
            end
        end
    end
end

#list-all [*] -> [*]
# --list: each suite and its command, quoted for the shell.
word list-all
    m_names @ strlist_len upto
        let i in
            256 strbuf_new m_names @ i strlist_get strbuf_append ":" strbuf_append
            m_cmds @ i da_get
            let sl in
                sl strlist_len upto
                    swap 32 strbuf_append_char swap sl swap strlist_get strbuf_append_shell_quoted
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
    m_root_n! m_root!
end

#new-results [*] -> [*]
# Each suite's state and results, empty.
word new-results
    m_names @ strlist_len
    let n in
        n da_new m_state! n da_new m_pid! n da_new m_start!
        n da_new m_ns! n da_new m_code! n da_new m_err!
        n da_new m_commit! n da_new m_late! n da_new m_out! n da_new m_out_n!
        n upto
            drop
            m_state @ 0 da_push drop m_pid @ 0 da_push drop m_start @ 0 da_push drop
            m_ns @ 0 da_push drop m_code @ 0 da_push drop m_err @ 0 da_push drop
            m_commit @ 0 da_push drop m_late @ 0 da_push drop m_out @ 0 da_push drop m_out_n @ 0 da_push drop
        end
    end
end

#int-option [*, ap, name, name_len | default] -> [* | n]
# An option's whole number (its part before a point), or the default; 2
# exit for one that is none.
word int-option
    let ap na nn d in
        ap na nn ap_get not if 2drop d ret end
        2dup "." index_of
        dup 0 >= if nip else drop end
        parse_int not if
            drop "matrix: --" na nn str_cat " takes a number" str_cat eputs 2 exit
        end
    end
end

word main
    set-root
    cpu_count
    let cpus in
        "matrix" "Runs all L2 test modes and the L2 test suites." ap_new
        "timeout" 0 "maximum seconds allowed for each suite (default: 1800)" ap_option
        "list" 0 "list planned commands without running them" ap_flag
        "target" 0 "the compiler the matrix checks: l2s (the only one)" ap_option
        "only" 0 "run only the suites whose name contains TEXT (repeatable; the builds still run)" ap_option
        "changed" 0 "leave out the slow suites (lev, the seed, the nasm backend) no file of which changed since they passed" ap_flag
        "no-cache" 0 "run nasm each time, not the object it gave for the same input before" ap_flag
        "verbose" 'v' "print captured output for every suite" ap_flag
        "jobs" 'j' "suites run at once (default: half the CPUs)" ap_option
        dup ap_parse
        dup AP_HELP == if drop ap_free 0 ret end
        AP_OK != if ap_free 2 ret end
        let ap in
            m_timeout ap "timeout" 1800 int-option !
            ap "jobs" cpus 2 / 1 max int-option 1 max
            let jobs in
                m_case_jobs cpus jobs / 1 max !
                m_verbose ap "verbose" ap_flag? !
                ap "target" "l2s" ap_get_or "l2s" streq not if
                    "matrix: --target is l2s, the only one" eputs 2 ret
                end
                strlist_new m_names! 16 da_new m_cmds! 16 da_new m_pre!
                ap "no-cache" ap_flag? not if use-nasm-cache end
                l2s-suites
                ap "only" ap_get_all only
                corpus-jobs? m_corpus!
                find-env
                ap "changed" ap_flag? m_changed!
                m_changed @ if only-changed end
                add-build-dirs
                ap "list" ap_flag? if list-all 0 ret end
                new-results
                jobs run-all
                print-table
                0 m_names @ strlist_len upto pass? not or end
            end
        end
    end
end
