# The full L2 test matrix (./build.sh matrix): every suite, a table of them.
#
#   build/l2matrix [--target l2s] [-j N] [--only TEXT]... [--timeout S]
#                  [--changed] [--no-cache] [--list] [-v]
#
# The build of l2s and libl2 (tools/scripts/build_l2_lib.sh --update: nothing when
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
# --changed runs what a change can make fail (tools/matrix/affected.sl: which file uses which).
# Each suite that passes, in any run, records the commit, in l2-green/ of git's common
# directory (the worktrees share it), when the files are the commit's, before and after it
# ran, selfhost/l2s is not older than its sources and no L2_ variable changes what is
# tested; one that fails removes its record.  Then, by what differs from that commit:
#   * the compiler, or what all tests go through: every suite runs, whole;
#   * the corpus runner (tools/l2test.sl): the corpus runs whole in the four modes that it
#     has code of its own for;
#   * else a suite of tools/l2tests runs when it uses a changed file, the corpus runs the
#     cases that do (l2test --affected), and the nasm backend's runs are left out.
# It can miss a way in which a test uses a file, so the default, every suite, has to run
# now and then too: --changed says when all passed last.
#
# Of test_own_asm --changed leaves out only the largest objects (on which nasm spends most
# of the suite's time), when neither the own assembler (its part of selfhost/l2s.sl) nor
# the encoder's tables changed.  test_modifiers_builtin compares fewer programs under it
# (L2_CHANGED).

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
import lang/short_circuit.sl
import lang/is.sl
import affected.sl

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
global m_names:List(str)       # their names
global m_cmds:List(List(str))  # their commands
global m_pre:List(int)         # 1 for a build that runs first, alone
global m_state:List(int)       # 0 waiting, 1 running, 2 done
global m_pid:List(Pid)
global m_start:List(int)       # monotonic_ns when it started
global m_ns:List(int)          # how long it ran
global m_code:List(int)        # its exit code
global m_err:List(Err)         # why it could not start, else 0
global m_late:List(int)        # 1 when it ran past the time limit and was killed
global m_out:List(ptr)         # its output (a string), and its length
global m_out_n:List(int)
global m_commit:List(ptr)      # a tiered suite's commit to record when it passes (a string), else 0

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
global m_whole     # 1 for a run of every suite
global m_since     # the commit affected_from was asked for last (a string), or 0
global m_since_n
global m_skipped   # how many suites --changed left out

# ---------------------------------------------------------------------------
#  The suites
# ---------------------------------------------------------------------------

# The words of the text (split at spaces) added to the list.
[*, sl:List(str), addr:ptr | len:int] -> [* | sl:List(str)]
word push-words
    split_ws
    let sl words in
        words strlist_len for j in
            j sl words rot strlist_get strlist_push sl!
        end
        sl
    end
end

# A suite: its name, its command, and whether it is a build run first.
[*, name:ptr, name_len:int, cmd:ptr | pre:int] -> [*]
word add-suite
    let na nn cmd pre in
        m_names@ na nn strlist_push m_names!
        m_cmds@ cmd da_push m_cmds!
        m_pre@ pre da_push m_pre!
    end
end

# A run of the corpus through l2test: PRE's words (an env and its
# settings, or ""), l2test with its jobs and compiler options, FLAGS as one
# --flags (l2test splits them at spaces; "": none), then POST's words,
# options of l2test's own (the build directory is added when it is run).
[*, pre:ptr, pre_len:int, flags:ptr, flags_len:int, post:ptr | post_len:int] -> [* | cmd:ptr]
word corpus
    let pa pn fa fn qa qn in
        strlist_new pa pn push-words
        L2TEST strlist_push "-j" strlist_push m_case_jobs @ int>str str_copy strlist_push
        m_copts @ m_copts_n @ push-words
        fn if "--flags=" fa fn str_cat strlist_push end
        qa qn push-words
    end
end

# A corpus suite (see corpus).
[*, name:ptr, name_len:int, pre:ptr, pre_len:int, flags:ptr, flags_len:int, post:ptr | post_len:int] -> [*]
word suite-of
    corpus 0 add-suite
end

# The L2 suites, tools/l2tests/test_*.sl, that git tracks (or has
# staged), sorted; every one there outside a git checkout.
[*] -> [* | sl:List(str)]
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
        m_root @ m_root_n @ "tools/l2tests" path_join listdir ignore
        let sl dl in
            dl dl_len for j in
                j dl swap dl_name
                let na nn in
                    na nn "test_" starts_with? na nn ".sl" ends_with? and if
                        "tools/l2tests" na nn path_join sl -rot strlist_push sl!
                    end
                end
            end
            sl strlist_sort
        end
    end
end

# Each L2 suite, run by tools/l2tests/run.sh after PRE's words.
[*, pre:ptr | pre_len:int] -> [*]
word l2-suites
    l2-tests
    let pa pn tests in
        tests strlist_len for j in
            j tests swap strlist_get
            let ta tn in
                "L2: " ta tn str_cat
                strlist_new pa pn push-words "bash" strlist_push "tools/l2tests/run.sh" strlist_push
                ta tn strlist_push
                0 add-suite
            end
        end
    end
end

# The matrix against l2s: the corpus through selfhost/l2s in each mode
# (l2test built by l2s) and the L2 suites.
[*] -> [*]
word l2s-suites
    "--compiler selfhost/l2s --libl2 l2s" m_copts_n! m_copts!
    "env L2_REQUIRE_TARGET=1 L2C=" m_root @ m_root_n @ "selfhost/l2s" path_join str_cat
    let ea en in
        # (l2s from the seed when there is none, and its library)
        "Build runtime library" "bash tools/scripts/build_l2_lib.sh --update" strlist_new -rot push-words 1 add-suite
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

# The name as a directory name: lower case, each run of other bytes than
# letters and digits one _, none at the ends (a new string).
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word slug
    let na nn in
        nn strbuf_new 1
        let sb gap in
            nn for j in
                j na + u8@
                dup is_alnum? if
                    gap sb strbuf_len 0 > and if sb 95 strbuf_append_char drop end
                    0 gap!
                    dup is? [65..90] if 32 + end
                    sb swap strbuf_append_char drop
                else
                    drop 1 gap!
                end
            end
            sb strbuf_detach
        end
    end
end

# Suite i's build directory, build/matrix/SLUG (a new string).
[* | i:int] -> [*, addr:ptr | len:int]
word build-dir
    m_names@ swap strlist_get slug
    let sa sn in "build/matrix/" sa sn str_cat sa sn str_free end
end

# Where suite i's output goes, build/matrix/logs/SLUG.log (a new string).
[* | i:int] -> [*, addr:ptr | len:int]
word log-path
    m_names@ swap strlist_get slug
    let sa sn in
        "build/matrix/logs/" sa sn str_cat
        2dup ".log" str_cat 2swap str_free
        sa sn str_free
    end
end

# 1 for a run of the corpus (its command runs l2test).
[* | cmd:ptr] -> [* | bool]
word corpus? L2TEST strlist_contains? end

# Each corpus suite's command with --build-dir and its directory.
[*] -> [*]
word add-build-dirs
    m_cmds@ da_len for i in
        m_cmds@ i da_get
        dup corpus? if
            "--build-dir" strlist_push i build-dir strlist_push
            m_cmds@ i rot da_set_at
        else
            drop
        end
    end
end

# Leaves the builds and the suites whose name has one of the texts.
[* | texts:ptr] -> [*]
word only
    let texts in
        texts strlist_len 0 == if ret end
        m_names@ m_cmds@ m_pre@
        strlist_new m_names! 16 da_new m_cmds! 16 da_new m_pre!
        let names cmds pres in
            names strlist_len for i in
                names i strlist_get
                let na nn in
                    pres i da_get 0
                    texts strlist_len for j in
                        j texts swap strlist_get na nn 2swap contains? or
                    end
                    or if na nn cmds i da_get pres i da_get add-suite end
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

# The files whose state a suite's record stands for: git pathspecs, split at spaces; "" for
# a build, which always runs.
[* | name:str] -> [* | paths:str]
word tier-paths
    let name:str in
        name "Build " starts_with? name "" streq or if "" ret end
        # (l2s_x86.sl has the encoder by tables, l2s_asm.sl the assembler)
        name LARGE_OBJECTS streq if
            "selfhost/l2s_x86.sl selfhost/l2s_x86_table.sl tools/l2tests/test_own_asm.sl tools/l2tests/asm_support.sl tools/l2tests/support.sl tools/l2tests/nasm_cache.sl selfhost/l2s_asm.sl"
            ret
        end
        "selfhost/*.sl stdlib libs tests extra_tests examples docs README.md tools build.sh build.sl"
    end
end

# git's output for the arguments, then "--" and the paths (each split at
# spaces; no "--" without paths), run in the repository.
[*, args:ptr, args_len:int, paths:ptr | paths_len:int] -> [*, out:ptr, out_len:int | ok:bool]
word git
    let a an p pn in
        "git" cmd_new
        a an split_ws let sl in sl strlist_len for j in j sl swap strlist_get cmd_arg end end
        pn if
            "--" cmd_arg
            p pn split_ws let sl in sl strlist_len for j in j sl swap strlist_get cmd_arg end end
        end
        m_root @ m_root_n @ cmd_cwd
        dup cmd_capture
        let cmd oa on ea en code in
            ea en str_free cmd cmd_free
            oa on code 0 ==
        end
    end
end

# The first file of the paths that is not as in the commit (changed,
# removed, or there and not tracked); "" when all are.  "?" when git
# cannot tell.
[*, commit:ptr, commit_len:int, paths:ptr | paths_len:int] -> [*, file:ptr | file_len:int]
word differs
    let c cn p pn in
        "diff --name-only --no-renames " c cn str_cat p pn git not if 2drop "?" ret end
        dup 0 == if
            2drop "ls-files --others --exclude-standard" p pn git not if 2drop "?" ret end
        end
        2dup "\n" index_of dup 0 >= if nip else drop end
    end
end

# The file with the commit the suite last passed at ("" outside a git
# checkout).
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word record-path
    slug
    let sa sn in
        "rev-parse --path-format=absolute --git-common-dir" "" git not if 2drop "" ret end
        rtrim "l2-green" path_join sa sn path_join
    end
end

# Whether selfhost/l2s is not older than the sources it is built from (build.sl's for it).
[*] -> [* | bool]
word l2s-current?
    "find" cmd_new "selfhost" cmd_arg "stdlib" cmd_arg "stdlib/core" cmd_arg "stdlib/lang" cmd_arg "-maxdepth" cmd_arg "1" cmd_arg "-name" cmd_arg "*.sl" cmd_arg
    "-newer" cmd_arg "selfhost/l2s" cmd_arg m_root @ m_root_n @ cmd_cwd
    dup cmd_capture
    let cmd oa on ea en code in
        cmd cmd_free code 0 == on 0 == and
    end
end

# Finds an L2_ variable that changes what the suites test (m_env).
[*] -> [*]
word find-env
    envp
    let e in
        while e @ do
            e @ dup strlen
            2dup "L2_" starts_with?
            2 pick 2 pick "L2_TEST_REBUILT=" starts_with? not and
            2 pick 2 pick "L2_REQUIRE_TARGET=" starts_with? not and
            2 pick 2 pick "L2_CACHE_DIR=" starts_with? not and
            2 pick 2 pick "L2_NASM_CACHE_" starts_with? not and
            # (this program's own, for the suites it starts: start)
            2 pick 2 pick "L2_CORPUS_JOBS=" starts_with? not and
            2 pick 2 pick "L2_CHANGED=" starts_with? not and
            if str_copy drop m_env! else 2drop end
            8 e+!
        end
    end
end

# Before suite i runs: the commit its files are at (m_commit), when that
# is what will be tested; 0 when its passing says nothing of a commit.
[* | i:int] -> [*]
word note-commit
    let i in
        m_commit@ i 0 da_set_at
        m_names@ i strlist_get tier-paths
        let p pn in
            pn 0 == m_env @ or if ret end
            "rev-parse --verify --quiet HEAD" "" git not if 2drop ret end
            rtrim
            let c cn in
                c cn p pn differs nip 0 == if
                    l2s-current? if m_commit@ c cn str_copy drop i swap da_set_at end
                end
            end
        end
    end
end

# After suite i ran: the commit it passed at recorded under the name, or that record
# removed when it did not pass.
[*, i:int | name:str] -> [*]
word record-as
    let i name:str in
        name tier-paths
        let p pn in
            pn 0 == if ret end
            name record-path
            let r rn in
                rn 0 == if ret end
                i pass? not if m_env @ not if r rn unlink ignore end ret end
                m_commit@ i da_get
                let c in
                    c 0 == if ret end
                    c dup strlen p pn differs nip if ret end
                    r rn path_dir mkdir_p ignore
                    r rn "." str_cat getpid as int int>str str_cat
                    let t tn in
                        t tn c dup strlen file_write dup if else drop t tn r rn rename end if t tn unlink ignore end
                    end
                end
            end
        end
    end
end

[* | i:int] -> [*]
word record
    let i in
        i m_names@ i strlist_get record-as
        # (with test_own_asm its largest objects, when it had them)
        m_names@ i strlist_get OWN_ASM_SUITE streq and-if m_cmds@ i da_get NO_LARGE strlist_contains? not end if i LARGE_OBJECTS record-as end
    end
end

# What a change since the commit can make fail is known from here on (affected?).
[* | commit:str] -> [*]
word ask-affected
    let commit:str in
        m_since @ if m_since @ m_since_n @ commit streq if ret end else m_root @ m_root_n @ affected_read end
        commit affected_since affected_from
        commit str_copy m_since_n! m_since!
    end
end

# The affected files in a file, for l2test.
[*] -> [* | path:str]
word affected-list
    "build/matrix" mkdir_p ignore
    "build/matrix/affected-" m_since @ m_since_n @ 12 min str_cat let path:str in
        4096 strbuf_new affected_files let sb files in
            files strlist_len for i in
                files i strlist_get let f:str in f affected? if sb f strbuf_append '\n' strbuf_append_char drop end end
            end
            path sb strbuf_str file_write if "cannot write " ewrite_buf path eputs 1 exit end
            sb strbuf_free
        end
        path
    end
end

# (what skip-reason says: 0 it runs, 1 only its cases that are affected, 2 it need not run)

# For --changed: whether the suite need not run, and why it is left out or
# why it runs ("" for one that always does).
[*, name:str | cmd:ptr] -> [*, why:str | skip:int]
word skip-reason
    let name:str cmd in
        name tier-paths let paths:str in
            paths.len 0 == if "" 0 ret end
            m_env @ if m_env @ dup strlen " is set" str_cat 0 ret end
            name record-path file_read if 2drop "no commit is recorded that it passed at" 0 ret end
            rtrim let c:str in
                "cat-file -e " c str_cat "^{commit}" str_cat "" git nip nip not if
                    "the commit it last passed at, " c str_cat ", is gone" str_cat 0 ret
                end
                c.ptr c.len 12 min let at:str in
                    name LARGE_OBJECTS streq if
                        c paths differs dup if " differs from " str_cat at str_cat ", where it last passed" str_cat 0 ret end 2drop
                        "it passed at " at str_cat " and nothing it uses differs from that" str_cat 2 ret
                    end
                    c ask-affected
                    affected_all? if "the compiler, or what all tests go through, differs from " at str_cat ", where it last passed" str_cat 0 ret end
                    name "nasm backend" ends_with? if "it passed at " at str_cat ", and the compiler is the same" str_cat 2 ret end
                    # (the corpus runner has code of its own for these modes)
                    "tools/l2test.sl" affected? and-if name is? ["l2s runtime suite" | "l2s compile-time main" | "l2s script mode" | "l2s leak-check mode"] end if
                        "the corpus runner has changed since " at str_cat 0 ret
                    end
                    cmd corpus? if "only what uses a file changed since " at str_cat 1 ret end
                    name "L2: " starts_with? and-if name.ptr 4 + name.len 4 - affected? not end if
                        "it passed at " at str_cat " and nothing it uses differs from that" str_cat 2 ret
                    end
                    "it uses a file changed since " at str_cat 0
                end
            end
        end
    end
end

# --changed's line for the suite, when there is a reason to give (with -v also for each
# that is left out).
[*, name:str, why:str | skip:int] -> [* | skip:int]
word say-reason
    let name:str why:str skip in
        why.len skip 2 != m_verbose @ or and if
            skip 2 == if "[SKIP ] " else "[RUNS ] " end write_buf name write_buf ": " write_buf why puts
        end
        skip
    end
end

# --changed: takes out the suites that need not run; test_own_asm loses only its largest
# objects, and the corpus what does not use a changed file.
[*] -> [*]
word only-changed
    m_names@ m_cmds@ m_pre@
    strlist_new m_names! 16 da_new m_cmds! 16 da_new m_pre!
    let names cmds pres in
        names strlist_len for i in
            names i strlist_get cmds i da_get pres i da_get let name:str cmd pre in
                name 2dup cmd skip-reason say-reason let skip in
                    skip 2 == if
                        1 m_skipped+!
                    elif name OWN_ASM_SUITE streq and-if LARGE_OBJECTS 2dup cmd skip-reason say-reason 2 == end if
                        name strlist_new "env" strlist_push NO_LARGE strlist_push cmd strlist_extend 0 add-suite
                    elif skip 1 == if
                        name cmd "--affected" strlist_push affected-list strlist_push 0 add-suite
                    else name cmd pre add-suite end
                end
            end
        end
        m_skipped @ if m_skipped @ puti " suites need not run" write_buf m_verbose @ not if " (-v names them)" write_buf end cr end
        "every suite" record-path let whole:str in
            whole file_mtime let at err in
                err if "Every suite has not passed in one run yet: ./build.sh matrix\n" write_buf
                else
                    "Every suite passed in one run " write_buf realtime_ns 1000000000 / at - 3600 / puti " hours ago, at " write_buf
                    whole file_read if 2drop "?" end rtrim 12 min puts
                end
            end
        end
    end
end

# After a run of every suite: the commit they all passed at.
[*] -> [*]
word record-whole
    m_whole @ m_env @ not and not if ret end
    0 let commit:ptr in
        m_names@ strlist_len for i in
            i pass? not if ret end
            m_pre@ i da_get not if m_commit@ i da_get dup 0 == if drop ret end as ptr commit! end
        end
        commit if "every suite" record-path commit dup strlen file_write_atomic ignore end
    end
end

# Puts the nasm cache first in the suites' PATH (m_nasm), its store in
# git's common directory (build/ outside a git checkout).
[*] -> [*]
word use-nasm-cache
    "nasm" which nip nip not if ret end
    m_root @ m_root_n @ realpath ignore
    let ra rn in
        ra rn "build/l2tests/nasm-cache" path_join
        let d dn in
            d dn mkdir_p ignore
            # (a link to the program once it is built; -EEXIST when it is there)
            "../nasm_cache" drop d dn "nasm" path_join drop syscall.symlink drop
            d dn ":" str_cat "PATH" getenv not if 2drop "/usr/bin:/bin" end str_cat m_nasm_n! m_nasm!
        end
        "rev-parse --path-format=absolute --git-common-dir" "" git
        if rtrim else 2drop ra rn "build" path_join end
        "l2-nasm-cache" path_join m_store_n! m_store!
    end
end

# PASS, FAIL, TIMEOUT (it ran past the time limit) or ERROR (it could not
# start).
[* | i:int] -> [*, addr:ptr | len:int]
word status
    let i in
        m_late@ i da_get if "TIMEOUT" ret end
        m_err@ i da_get if "ERROR" ret end
        m_code@ i da_get 0 == if "PASS" else "FAIL" end
    end
end

[* | i:int] -> [* | bool]
word pass? status "PASS" streq end

# The nanoseconds appended as seconds with two decimals.
[*, sb:ptr | ns:int] -> [* | sb:ptr]
word secs 5000000 + 10000000 / 2 strbuf_append_fixed end

# Why suite i did not run to its end ("" when it did), a new string.
[* | i:int] -> [*, addr:ptr | len:int]
word error-text
    let i in
        64 strbuf_new
        m_late@ i da_get if
            "timed out after " strbuf_append m_timeout @ strbuf_append_int "s" strbuf_append
        else
            m_err@ i da_get if m_err@ i da_get strerror strbuf_append end
        end
        strbuf_detach
    end
end

# Output as it is, with a newline after it when it has none.
[*, addr:ptr | len:int] -> [*]
word print-output
    dup 0 == if 2drop ret end
    2dup write_buf
    + 1 - u8@ 10 != if cr end
end

# Suite i has ended: its time, its output, and the report of it.
[* | i:int] -> [*]
word finished
    let i in
        m_state@ i 2 da_set_at
        m_ns@ monotonic_ns m_start@ i da_get - i swap da_set_at
        i log-path
        let la ln in
            # (one that did not start has none: an old one may be there)
            m_err@ i da_get if 0 0 0 else la ln file_read 0 == end
            if
                m_out@ rot i swap da_set_at m_out_n@ i rot da_set_at
            else
                2drop m_out@ "" str_copy drop i swap da_set_at m_out_n@ i 0 da_set_at
            end
            128 strbuf_new "[" strbuf_append i status strbuf_append 6 32 strbuf_pad_to
            "] " strbuf_append m_names@ i strlist_get strbuf_append " (" strbuf_append
            m_ns@ i da_get secs "s)\n" strbuf_append
            dup strbuf_str write_buf strbuf_free
            m_out@ i da_get m_out_n@ i da_get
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
                la ln unlink ignore
            end
            la ln str_free
        end
    end
end

# The run has the default corpus and the nasm backend's.
[*] -> [* | bool]
word corpus-jobs?
    0
    m_names@ strlist_len for j in
        j m_names@ swap strlist_get
        2dup "l2s runtime suite" streq -rot "l2s nasm backend" streq or +
    end
    2 ==
end

# Starts suite i, its output going to its log.
[* | i:int] -> [*]
word start
    let i in
        "[RUN ] " m_names@ i strlist_get str_cat 2dup puts str_free
        m_state@ i 1 da_set_at
        i note-commit
        m_start@ monotonic_ns i swap da_set_at
        "build/matrix/logs" mkdir_p ignore
        i log-path
        let la ln in
            la ln O_WRONLY O_CREAT bor O_TRUNC bor O_CLOEXEC bor 420 open_file
            # (no log, no run: what it says would be lost, or in between the others' lines)
            dup if nip
                "cannot write " write_buf la ln write_buf ": " write_buf dup strerror puts
                m_err@ i rot da_set_at la ln str_free i finished ret
            end
            drop
            la ln str_free
        end
        m_cmds@ i da_get
        let fd sl in
            sl 0 strlist_get cmd_new
            sl strlist_len for j in
                j dup 0 == if
                    drop
                else
                    sl swap strlist_get cmd_arg
                end
            end
            m_root @ m_root_n @ cmd_cwd "L2_REQUIRE_TARGET" "1" cmd_env
            m_corpus @ if "L2_CORPUS_JOBS" "1" cmd_env else "L2_CORPUS_JOBS" cmd_unset_env end
            m_changed @ if "L2_CHANGED" "1" cmd_env else "L2_CHANGED" cmd_unset_env end
            m_nasm @ m_pre@ i da_get not and if
                "PATH" m_nasm @ m_nasm_n @ cmd_env
                "L2_NASM_CACHE_DIR" m_store @ m_store_n @ cmd_env
            end
            dup -1 fd fd cmd_spawn_fds
            rot cmd_free
            fd close ignore
            dup if
                m_err@ i rot da_set_at drop i finished
            else
                drop m_pid@ i rot da_set_at
            end
        end
    end
end

# The suites running now.
[*] -> [* | n:int]
word running
    0 m_state@ da_len for j in j m_state@ swap da_get 1 == if 1 + end end
end

# A suite that ended finished (1), or 0 when none had.
[*] -> [* | bool]
word reap
    -1 WNOHANG waitpid ignore
    let pid st in
        pid 0 <= if 0 ret end
        m_pid@ da_len for i in
            m_pid@ i da_get pid == m_state@ i da_get 1 == and if
                m_code@ st exit_code i swap da_set_at
                i finished
            end
        end
        1
    end
end

# Kills the suites that ran past the time limit.
[*] -> [*]
word check-time
    monotonic_ns
    let now in
        m_state@ da_len for i in
            m_state@ i da_get 1 == m_late@ i da_get not and if
                now m_start@ i da_get - m_timeout @ 1000000000 * > if
                    m_late@ i 1 da_set_at
                    m_pid@ i da_get SIGKILL kill ignore
                end
            end
        end
    end
end

# Waits until a suite ends (or a while passes), killing those past the
# time limit.
[*] -> [*]
word wait-some
    reap if ret end
    check-time 20 sleep_ms
end

# The builds one after the other, then the others JOBS at a time.
[* | jobs:int] -> [*]
word run-all
    let jobs in
        m_names@ strlist_len for i in
            m_pre@ i da_get if
                i start
                while m_state@ i da_get 2 != do wait-some end
            end
        end
        0
        let next in
            while
                while next m_names@ strlist_len < and-if m_pre@ next da_get end do 1 next+! end
                next m_names@ strlist_len < running 0 > or
            do
                next m_names@ strlist_len < running jobs < and if
                    next start 1 next+!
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

# What a suite's output says of it: a test count from its last line that
# gives one (l2test's "Total: ..." and stdlib/test.sl's "N passed, ...
# in Ss"), else its last [info] line, else its last line (a part of the
# output, a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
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

# How many decimal digits the text starts with.
[*, addr:ptr | len:int] -> [* | n:int]
word digits
    let a n in
        0
        while dup n < and-if a over + u8@ is_digit? end do 1 + end
    end
end

# The numbers in the text, in order.
[*, addr:ptr | len:int] -> [* | da:ptr]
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

# A test count from one line, when it is one (a new string).
[*, addr:ptr | len:int] -> [*, detail:ptr|0, detail_len:int | bool]
word count-line
    2dup "Total: " starts_with? if total-line ret end
    2dup digits 0 > if passed-line ret end
    2drop 0 0 0
end

# l2test's "Total: A, passed: B, updated: U, skipped: S, failed: C" (or
# without the updated and skipped) as "B/A passed, C failed".
[*, addr:ptr | len:int] -> [*, detail:ptr, detail_len:int | bool]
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

# stdlib/test.sl's "N passed, M failed, K skipped in 1.25s" (", ... (seed
# S)" after the time when shuffled) as what comes before " in ".
[*, addr:ptr | len:int] -> [*, detail:ptr|0, detail_len:int | bool]
word passed-line
    2dup " in " index_of
    let a n at in
        at 0 < if 0 0 0 ret end
        a at ", " split
        let parts in
            1
            parts strlist_len for j in
                j parts over strlist_get rot part-ok? and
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

# 1 for part K of the counts: "N passed" first, "N word" after it.
[*, addr:ptr, len:int | k:int] -> [* | bool]
word part-ok?
    0 == if
        "passed" word-count?
    else
        lower-word-count?
    end
end

# 1 for "N WORD".
[*, addr:ptr, len:int, word:ptr | word_len:int] -> [* | bool]
word word-count?
    let a n wa wn in
        a n digits
        let d in
            d 0 > d n < and and-if
                a d + u8@ 32 == a d + 1 + n d - 1 - wa wn streq and
            end
        end
    end
end

# 1 for "N word", the word of lower case letters.
[*, addr:ptr | len:int] -> [* | bool]
word lower-word-count?
    let a n in
        a n digits
        let d in
            d 0 > d 1 + n < and not if 0 ret end
            a d + u8@ 32 != if 0 ret end
            1
            n d - 1 - for j in
                j a d + 1 + + u8@ is? [97..122] and
            end
        end
    end
end

# 1 for what may follow " in ": a word without spaces, and " (seed N)"
# after it or nothing.
[*, addr:ptr | len:int] -> [* | bool]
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

# The terminal's width: $COLUMNS, else stdout's, else 80 (at least 80).
[*] -> [* | cols:int]
word term-width
    "COLUMNS" getenv if
        parse_int if dup 0 > if 80 max ret end end drop
    else
        2drop
    end
    1 term_size nip dup 0 == if drop 80 end 80 max
end

# At most WIDTH bytes of the text, its end ... when it is longer (a new
# string).
[*, addr:ptr, len:int | width:int] -> [*, addr:ptr | len:int]
word cut
    let a n w in
        n w > if
            a w 3 - str_copy 2dup "..." str_cat 2swap str_free
        else
            a n str_copy
        end
    end
end

# The text with each newline a space (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word flatten "\n" " " replace end

# The line built, at most WIDTH bytes of it, and the buffer freed.
[*, sb:ptr | width:int] -> [*]
word print-line
    over strbuf_len min
    let sb w in sb strbuf_data w write_buf cr sb strbuf_free end
end

# Each suite's status, time and detail, and how many passed.
[*] -> [*]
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
                m_names@ strlist_len for i in
                    i pass? if 1 + end
                    i error-text
                    dup 0 == if
                        str_free m_out@ i da_get m_out_n@ i da_get detail-of
                        2dup flatten 2swap str_free
                    end
                    2dup dw cut 2swap str_free
                    m_names@ i strlist_get nw cut
                    let da dn na nn in
                        256 strbuf_new na nn strbuf_append nw 32 strbuf_pad_to "  " strbuf_append
                        i status strbuf_append nw 9 + 32 strbuf_pad_to "  " strbuf_append
                        64 strbuf_new m_ns@ i da_get secs
                        let ts in
                            dup strbuf_len 8 + ts strbuf_len - 32 strbuf_pad_to ts strbuf_str strbuf_append
                            ts strbuf_free
                        end
                        "  " strbuf_append da dn strbuf_append tw print-line
                        da dn str_free na nn str_free
                    end
                end
                "\nOverall: " write_buf puti "/" write_buf m_names@ strlist_len puti " suites passed" write_buf
                m_skipped @ if ", " write_buf m_skipped @ puti " left out (--changed)" write_buf end cr
            end
        end
    end
end

# --list: each suite and its command, quoted for the shell.
[*] -> [*]
word list-all
    m_names@ strlist_len for i in
        256 strbuf_new m_names@ i strlist_get strbuf_append ":" strbuf_append
        m_cmds@ i da_get
        let sl in
            sl strlist_len for j in
                j swap 32 strbuf_append_char swap sl swap strlist_get strbuf_append_shell_quoted
            end
        end
        dup strbuf_str puts strbuf_free
    end
end

# ---------------------------------------------------------------------------
#  main
# ---------------------------------------------------------------------------

# The repository: the directory above tools/, of the executable's source
# (build/l2matrix: the directory above build/).
[*] -> [*]
word set-root
    "/proc/self/exe" realpath
    if
        2drop "."
    else
        path_dir path_dir
    end
    m_root_n! m_root!
end

# Each suite's state and results, empty.
[*] -> [*]
word new-results
    m_names@ strlist_len
    let n in
        n da_new m_state! n da_new m_pid! n da_new m_start!
        n da_new m_ns! n da_new m_code! n da_new m_err!
        n da_new m_commit! n da_new m_late! n da_new m_out! n da_new m_out_n!
        n for
            m_state@ 0 da_push drop m_pid@ 0 da_push drop m_start@ 0 da_push drop
            m_ns@ 0 da_push drop m_code@ 0 da_push drop m_err@ 0 da_push drop
            m_commit@ 0 da_push drop m_late@ 0 da_push drop m_out@ 0 da_push drop m_out_n@ 0 da_push drop
        end
    end
end

# An option's whole number (its part before a point), or the default; 2
# exit for one that is none.
[*, ap:ptr, name:ptr, name_len:int | default:int] -> [* | n:int]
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
        "changed" 0 "run only what a change since the last pass can make fail (the nasm backend only when the compiler changed)" ap_flag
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
                ap "only" ap_get_all strlist_len 0 == m_changed @ not and m_whole!
                jobs run-all
                print-table
                record-whole
                0 m_names@ strlist_len for j in j pass? not or end
            end
        end
    end
end
