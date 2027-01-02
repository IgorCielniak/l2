# l2bisect - finds the commit that broke a program or made it slower
# (`l2 bisect`).  The usage text below has the options.
#
# It works in a git worktree of its own in ~/.cache/l2/bisect (or
# $XDG_CACHE_HOME), with git's bisect there: the user's files, index and
# branches are not touched, and the worktree goes at the end, also after
# Ctrl-C.  One a killed run left goes at the next run.
#
# Each step builds the commit (what a step before built is kept where it
# is, so a build does only what changed) and asks one question of it:
#
#   - the command's exit status (0: good, 125: cannot tell, else bad), or
#   - with --time and --bench, whether it is slower than GOOD by more than
#     half of what BAD is.  Runs of the two are interleaved, the CPU time of
#     each pair compared, and pairs are added until the median's error is a
#     third of what is to be told apart.  Where the kernel lets a program
#     count its instructions they are used instead when they show the
#     difference too: they hardly vary.
#
# With --bench a program that is the same byte for byte as one measured
# before needs no run.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import process.sl
import poll.sl
import time.sl
import lang/short_circuit.sl
import lang/is.sl

[*] -> [*, addr:ptr | len:int]
word usage
    "usage: l2 bisect [OPTIONS] GOOD [BAD] -- COMMAND [ARGS]
       l2 bisect --time [OPTIONS] GOOD [BAD] -- COMMAND [ARGS]
       l2 bisect --bench FILE.sl [OPTIONS] GOOD [BAD]
       l2 bisect --test PATTERN [OPTIONS] GOOD [BAD]

Finds the commit between GOOD and BAD (HEAD when it is left out) that broke
something or made it slower, in a git worktree of its own: your files and
your index are not touched.

  COMMAND            run in each commit's tree, after its build: exit status 0
                     is good, 125 cannot be told (the commit is skipped), any
                     other is bad.  One argument with spaces is a shell's line
  --time             COMMAND's speed decides: slower than at GOOD is bad
  --bench FILE.sl    the speed of FILE as it is now, built at each commit
                     (in the L2 repository, by that commit's compiler)
  --flags FLAGS      --bench's compiler options (--flags=-O3)
  --test PATTERN     the L2 repository's own tests: of the corpus those whose
                     name has PATTERN, or a suite: test_NAME[:PATTERN]

  --threshold PCT    how much slower BAD must be for a search (default 3)
  --pairs N          at most N pairs of runs a step (default 40)
  --build COMMAND    builds a commit (a shell's line).  Without it: ./build.sh
                     in the L2 repository, l2 build where there is a project.sl
                     or a build.sl, else nothing
  --no-build         no build
  --first-parent     only the commits of the branch itself, not of what was
                     merged into it
  -v, --verbose      show what the builds and commands print

A commit that does not build is skipped.  Exit status: 0 when the commit was
found, 1 when not, 2 for a wrong use."
end

# What decides.
const BY_STATUS 0
const BY_TIME 1
const BY_BENCH 2

# What a step found.
const V_GOOD 0
const V_BAD 1
const V_SKIP 2

global g_by
global g_threshold              # in millionths
global g_pairs
global g_verbose
global g_first_parent
global g_no_build
global g_build                  # --build's line (a string)
global g_buildn
global g_bench                  # --bench's file, an absolute path
global g_benchn
global g_flags:List(str)        # --flags' words
global g_test
global g_testn
global g_cmd:List(str)          # COMMAND

global g_repo                   # the user's repository
global g_repon
global g_prefix                 # the directory in it the user is in ("", or DIR/)
global g_prefixn
global g_l2s                    # is it the L2 repository itself
global g_dir                    # the run's own directory: tree/, good/, log, the programs
global g_dirn
global g_trees                  # 1 once there is something to take away
global g_stop                   # 1 after Ctrl-C
global g_good                   # the commits, whole names
global g_goodn
global g_bad
global g_badn
global g_seen                   # 3 cells each: a commit (a string), how much slower it is
global g_perf:Fd                # the descriptor that counts instructions, or -1
global g_by_instr               # 1: they decide
global g_limit                  # slower than this (in millionths) is bad
global g_same                   # --bench: 1 when the program is GOOD's own, 2 when BAD's

# ---------------------------------------------------------------------------
#  The end of a run
# ---------------------------------------------------------------------------

# A path in the run's directory (a new string).
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word dir-path g_dir @ g_dirn @ 2swap path_join end

# The worktrees and the directory taken away.
[*] -> [*]
word cleanup
    g_trees @ not if ret end
    0 g_trees!
    g_dir @ g_dirn @ drop-dir
end

# A run's directory, its worktrees out of git's list of them first (only
# those: a prune would also drop one of the user's whose disk is not there).
[*, dir:ptr | dir_len:int] -> [*]
word drop-dir
    let d dn in
        "tree good" split_ws
        let l in
            l strlist_len for i in
                d dn l i strlist_get path_join
                let t tn in
                    t tn is_dir? if
                        "git" cmd_new "-C" cmd_arg g_repo @ g_repon @ cmd_arg "worktree" cmd_arg "remove" cmd_arg "--force" cmd_arg t tn cmd_arg git-env
                        dup cmd_capture ignore str_free str_free cmd_free
                    end
                    t tn str_free
                end
            end
            l strlist_free
        end
        d dn rm_tree ignore
    end
end

[* | code:int] -> [*]
word leave cleanup exit end

# The message, and exit status 1.
[*, addr:ptr | len:int] -> [*]
word fail "l2 bisect: " 2swap str_cat eputs 1 leave end

# A wrong use: the message, and exit status 2.
[*, addr:ptr | len:int] -> [*]
word wrong "l2 bisect: " 2swap str_cat " (l2 bisect --help)" str_cat eputs 2 leave end

[*] -> [*]
word check-stop g_stop @ if "\nl2 bisect: interrupted" eputs 130 leave end end

[* | sig:any] -> [*]
word on-stop drop 1 g_stop! end
callback void on-stop(int sig)

# ---------------------------------------------------------------------------
#  Commands
# ---------------------------------------------------------------------------

# The command knows no repository but the one it is told, and speaks English.
[* | cmd:ptr] -> [* | cmd:ptr]
word git-env
    "GIT_DIR" cmd_unset_env "GIT_WORK_TREE" cmd_unset_env "GIT_INDEX_FILE" cmd_unset_env "GIT_PREFIX" cmd_unset_env
    "LC_ALL" "C" cmd_env
end

# git in the directory, with the arguments (split at spaces): what it
# prints, trimmed, and its exit code.  No hook of the repository runs.
[*, dir:ptr, dir_len:int, args:ptr | args_len:int] -> [*, out:ptr, out_len:int | code:int]
word git-in
    split_ws
    let d dn sl in
        "git" cmd_new "-C" cmd_arg d dn cmd_arg "-c" cmd_arg "core.hooksPath=/dev/null" cmd_arg
        "-c" cmd_arg "advice.detachedHead=false" cmd_arg git-env
        sl strlist_len for i in sl i strlist_get cmd_arg end
        sl strlist_free
        dup cmd_capture
        let cmd oa on ea en code in
            cmd cmd_free
            check-stop
            code if oa on "\n" str_cat ea en str_cat else oa on end trim code
        end
    end
end

# git's answer in the user's repository; a failure ends the run.
[*, args:ptr | args_len:int] -> [*, out:ptr | out_len:int]
word git-out
    2dup g_repo @ g_repon @ 2swap git-in
    let aa an oa on code in
        code if "git " aa an str_cat ": " str_cat oa on str_cat fail end
        oa on
    end
end

[*] -> [*, addr:ptr | len:int]
word log-path "log" dir-path end

# Whether the program has ended (it can still be waited for).
[* | pid:Pid] -> [* | bool]
word __ended?
    let pid in
        128 alloc let info in
            info 128 memzero
            # (P_PID; WEXITED, WNOHANG and WNOWAIT: a pid in info when it has)
            1 pid info 0x1000005 0 syscall.waitid 0 != info 12 + i32@ 0 != or
            info 128 free
        end
    end
end

# Waits for the program (until Ctrl-C, which ends it and all it started):
# the CPU time it and its children took, and its exit code.
[* | pid:Pid] -> [*, us:any | code:int]
word wait4
    let pid in
        pid pidfd_open
        let fd err in
            begin
                # (no descriptor for it: looked at again and again)
                err if pid __ended? if break end 20 sleep_ms
                elif fd POLLIN 200 wait_fd ignore 0 > if break end
                g_stop @ if pid SIGTERM kill_tree ignore 200 sleep_ms pid SIGKILL kill_tree ignore break end
            again
            err not if fd close ignore end
        end
        160 alloc
        let ru in
            ru 160 memzero
            -4 while -4 == do pid ru 144 + 0 ru syscall.wait4 end
            ru @ ru 16 + @ + 1000000 * ru 8 + @ + ru 24 + @ +
            ru 144 + u32@ exit_code
            ru 160 free
        end
    end
    check-stop
end

# The command run (and freed), what it prints in the log, or shown with
# --verbose: its CPU time and exit code.
[* | cmd:ptr] -> [*, us:any | code:int]
word run-logged
    let cmd in
        cmd "" cmd_stdin cmd_group git-env drop
        g_verbose @ if -1 as Fd else log-path O_WRONLY O_CREAT bor O_TRUNC bor 0o644 open_file if drop -1 as Fd end end
        let log in
            cmd -1 log log cmd_spawn_fds cmd cmd_free
            log 0 >= if log close ignore end
            if drop 0 127 ret end
            wait4
        end
    end
end

[*, line:ptr | line_len:int] -> [* | cmd:ptr]
word shell-cmd let a n in "/bin/sh" cmd_new "-c" cmd_arg a n cmd_arg end end

# What the log says about a failure: its first line with an error, else its
# last line.
[*] -> [*, addr:ptr | len:int]
word log-why
    g_verbose @ if "" ret end
    log-path file_read if 2drop "" ret end
    lines
    let ls in
        0
        let last in
            ls strlist_len for i in
                ls i strlist_get trim
                let a n in
                    n if i last! end
                    a n "error" index_of 0 >= a n "0 error" index_of 0 < and if a n 160 min ret end
                end
            end
            ls strlist_len if ls last strlist_get trim 160 min else "" end
        end
    end
end

# ---------------------------------------------------------------------------
#  A commit's tree, and its build
# ---------------------------------------------------------------------------

[*, tree:ptr, tree_len:int, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word in-tree path_join end

# The directory of the tree the user is in, in the repository.
[*, tree:ptr | tree_len:int] -> [*, addr:ptr | len:int]
word work-dir
    let t tn in t tn g_prefix @ g_prefixn @ path_join 2dup is_dir? not if 2drop t tn end end
end

# The l2 this tool belongs to: beside it in build/, or above an install's
# tools/.
[*] -> [*, addr:ptr | len:int]
word l2-exe
    "/proc/self/exe" realpath ignore path_dir
    let d dn in
        d dn "l2" path_join 2dup is_file? if ret end 2drop
        d dn path_dir "l2" path_join 2dup is_file? if ret end 2drop
        "l2"
    end
end

# The compiler for --bench: the commit's own in the L2 repository, else
# this installation's.
[*, tree:ptr | tree_len:int] -> [*, addr:ptr | len:int]
word l2s-exe
    let t tn in
        g_l2s @ if t tn "selfhost/l2s" path_join ret end
        "/proc/self/exe" realpath ignore path_dir
        let d dn in
            d dn path_dir "selfhost/l2s" path_join 2dup is_file? if ret end 2drop
            d dn path_dir "l2s" path_join 2dup is_file? if ret end 2drop
            "l2s"
        end
    end
end

# The compiler of the tree, for --bench: one stage from its seed, which
# makes the same programs as the fixed point and takes a third of the time;
# when that fails, ./build.sh's.
[*, tree:ptr | tree_len:int] -> [* | code:int]
word bench-build-l2s
    let t tn in
        t tn "selfhost/seed/l2s" path_join is_file? if
            "selfhost/seed/l2s" cmd_new "selfhost/l2s.sl" cmd_arg "-O3" cmd_arg "--no-cache" cmd_arg "-W" cmd_arg "no-kinds" cmd_arg
            "-o" cmd_arg "selfhost/l2s" cmd_arg t tn cmd_cwd run-logged nip 0 == if 0 ret end
        end
        "./build.sh" cmd_new "l2s" cmd_arg t tn cmd_cwd run-logged nip
    end
end

[*, tree:ptr | tree_len:int] -> [* | ok:bool]
word build-tree
    let t tn in
        g_no_build @ if 1 ret end
        g_buildn @ if g_build @ g_buildn @ shell-cmd t tn work-dir cmd_cwd run-logged nip 0 == ret end
        g_l2s @ if
            g_by @ BY_BENCH == if t tn bench-build-l2s 0 == ret end
            "./build.sh" cmd_new g_testn @ if "l2s" cmd_arg "libs" cmd_arg end t tn cmd_cwd run-logged nip 0 == ret
        end
        # (--bench builds the file itself)
        g_by @ BY_BENCH == if 1 ret end
        t tn work-dir
        let w wn in
            w wn "project.sl" path_join is_file? w wn "build.sl" path_join is_file? or not if 1 ret end
            l2-exe cmd_new "build" cmd_arg w wn cmd_cwd run-logged nip 0 ==
        end
    end
end

# The user's file (a path in the repository) as it is now, put in the tree.
[*, tree:ptr, tree_len:int, path:ptr | path_len:int] -> [*]
word copy-over
    let t tn p pn in
        t tn p pn path_join
        let a n in
            a n path_dir mkdir_p ignore
            g_repo @ g_repon @ p pn path_join a n copy_file if "cannot copy " p pn str_cat fail end
        end
    end
end

# An absolute path's in the user's repository, and whether it is in it.
[*, path:ptr | path_len:int] -> [*, rel:ptr, rel_len:int | bool]
word in-repo
    let a n in
        g_repo @ g_repon @ "/" str_cat
        let r rn in
            a n r rn starts_with? if a rn + n rn - 1 else a n 0 end
        end
    end
end

# The tests PATTERN names as they are now: a new test finds what broke
# before it was written.
[*, tree:ptr | tree_len:int] -> [*]
word copy-tests
    let t tn in
        g_test @ g_testn @ "test_" starts_with? if
            "tools/l2tests/" suite-name str_cat ".sl" str_cat
            let p pn in g_repo @ g_repon @ p pn is_file_in? if t tn p pn copy-over end end
            ret
        end
        "ls-files --cached --others --exclude-standard tests" git-out lines
        let ls in
            ls strlist_len for i in
                ls i strlist_get
                let p pn in p pn g_test @ g_testn @ contains? if g_repo @ g_repon @ p pn is_file_in? if t tn p pn copy-over end end end
            end
        end
    end
end

# --test test_NAME:PATTERN's test_NAME.
[*] -> [*, addr:ptr | len:int]
word suite-name g_test @ g_testn @ 2dup 58 index_of_byte dup 0 < if drop else nip end end

[*, tree:ptr | tree_len:int] -> [* | cmd:ptr]
word test-cmd
    let t tn in
        "bash" cmd_new "tools/l2tests/run.sh" cmd_arg t tn cmd_cwd
        g_test @ g_testn @ "test_" starts_with? if
            suite-name
            let s sn in
                "tools/l2tests/" s sn str_cat ".sl" str_cat cmd_arg
                sn g_testn @ < if "--" cmd_arg "*" g_test @ sn + 1 + g_testn @ sn - 1 - str_cat "*" str_cat cmd_arg end
            end
            ret
        end
        "tools/l2test.sl" cmd_arg "--" cmd_arg "--compiler" cmd_arg "selfhost/l2s" cmd_arg g_test @ g_testn @ cmd_arg
    end
end

# COMMAND, to be run in the tree.
[*, tree:ptr | tree_len:int] -> [* | cmd:ptr]
word user-cmd
    let t tn in
        g_testn @ if t tn test-cmd ret end
        g_cmd@ strlist_len 1 == and-if g_cmd@ 0 strlist_get " " contains? end if
            g_cmd@ 0 strlist_get shell-cmd
        else
            # (a path in the tree: found from the directory it runs in)
            g_cmd@ 0 strlist_get cmd_new
            g_cmd@ strlist_len 1 - for i in g_cmd@ i 1 + strlist_get cmd_arg end
        end
        t tn work-dir cmd_cwd
    end
end

# ---------------------------------------------------------------------------
#  Speed
# ---------------------------------------------------------------------------

# Counts the instructions of this program and of those it starts from now
# on (outside the kernel): a descriptor to read the count from.
# It is refused where that is not allowed (kernel.perf_event_paranoid) or the
# machine has no counter.
[*] -> [*, fd:Fd | err:Err]
word perf-open
    128 alloc
    let at in
        at 128 memzero
        # (PERF_TYPE_HARDWARE, the size, PERF_COUNT_HW_INSTRUCTIONS; the bits
        # inherit, exclude_kernel, exclude_hv)
        at 4 + 128 u32! at 8 + 1 ! at 40 + 2 32 bor 64 bor !
        at 0 -1 -1 8 syscall.perf_event_open checked
        at 128 free
    end
end

[*] -> [* | n:int]
word instructions
    g_perf@ 0 < if 0 ret end
    8 alloc let b in g_perf@ b 8 syscall.read drop b @ b 8 free end
end

# A side's command, built once: GOOD's and the step's.
global g_sides                  # 2 cells each: the program (a path)
global g_reps                   # how many runs make one measurement

[* | side:int] -> [* | cmd:ptr]
word side-cmd
    let s in
        s if "tree" else "good" end dir-path
        let t tn in
            g_by @ BY_BENCH == if
                s if "step" else "good.exe" end dir-path cmd_new "tree" dir-path work-dir cmd_cwd
            else t tn user-cmd end
        end
    end
end

# The side's command run g_reps times.
[* | side:int] -> [*, us:any | instructions:any]
word measure
    let s in
        0 instructions
        let us n0 in
            g_reps @ for
                s side-cmd run-logged
                let t code in
                    code if
                        s if "the command fails (exit status " else "the command fails at GOOD (exit status " end
                        code int>str str_cat let start:str in
                            start ")" str_cat let what:str in what fail-step what str_free end
                            start str_free
                        end
                    end
                    t us+!
                end
                g_failed @ if break end
            end
            us instructions n0 -
        end
    end
end

global g_failed                 # why the step cannot be told (a string; 0: it can)
global g_failedn

[*, addr:ptr | len:int] -> [*]
word fail-step str_copy g_failedn! g_failed! end

# How much more now is than before, in millionths.
[*, now:int | before:int] -> [* | d:int]
word ppm let a b in b 0 <= if 0 else a b - 1000000 * b / end end end

# (the array is sorted by it)
[* | da:ptr] -> [* | any]
word median
    let d in
        d da_data d da_len sort
        d da_len 2 /
        let h in d da_len 1 band if d h da_get else d h da_get d h 1 - da_get + 2 / end end
    end
end

# The error of the median m of the numbers: from the median of their
# distances to it, which a run that something else disturbed does not move.
# (1.4826 * 1.2533 of it, by the square root of how many)
[*, da:ptr | m:int] -> [* | e:int]
word spread
    let d m in
        d da_len da_new
        let e in
            d da_len for i in e d i da_get m - abs da_push e! end
            e median 1858 * d da_len 1000000 * isqrt /
            e da_free
        end
    end
end

# How much slower the step is than GOOD, in millionths, and that number's
# error: pairs of runs until the error is a third of its distance to limit
# (with whole: a sixth of the number itself), at most g_pairs.
[*, limit:int | whole:int] -> [*, d:any | e:int]
word compare
    let limit whole in
        16 da_new 16 da_new
        0 0 0
        let us ins n rm re in
            begin
                # (one first, then the other)
                n 1 band if 1 measure 0 measure 2swap else 0 measure 1 measure end
                g_failed @ if 2drop 2drop break end
                let t0 i0 t1 i1 in
                    us t1 t0 ppm da_push us!
                    ins i1 i0 ppm da_push ins!
                    # (runs too short to be timed: more of them count as one)
                    n 0 == t0 30000 < and g_reps @ 1 == and if
                        60000 t0 1 max / 1 + 60 min g_reps!
                        us da_clear drop ins da_clear drop -1 n!
                    end
                end
                1 n+!
                g_by_instr @ if ins else us end
                let d in
                    d da_len 0 > if
                        d median
                        let m in
                            d m spread
                            let e in
                                n g_pairs @ >= n g_by_instr @ if 2 else 5 end >= m limit - abs whole if 6 else 3 end e * > and or if
                                    us median g_us! ins median g_ins! us g_us @ spread g_use!
                                    m rm! e re! break
                                end
                            end
                        end
                    end
                end
            again
            us da_free ins da_free
            rm re
        end
    end
end

global g_us                     # compare's: the CPU time's difference and its error, the
global g_use                    # instructions'
global g_ins

# +4.1 %
[* | ppm:int] -> [*, addr:ptr | len:int]
word percent
    let p in
        16 strbuf_new
        p 0 >= if "+" strbuf_append end
        p dup 0 < if 500 - else 500 + end 1000 /
        1 strbuf_append_fixed " %" strbuf_append strbuf_detach
    end
end

# 0.4 %, at least 0.1
[* | ppm:int] -> [*, addr:ptr | len:int]
word percent-error 500 + 1000 / 1 max 16 strbuf_new swap 1 strbuf_append_fixed " %" strbuf_append strbuf_detach end

# +4.1 % +- 0.4 %, of what is measured.
[*, d:int | e:int] -> [*, addr:ptr | len:int]
word numbers
    let d e in
        d percent " +- " str_cat e percent-error str_cat
        g_by_instr @ if " instructions" else " time" end str_cat
    end
end

# --bench's file built at the tree's commit, as NAME in the run's directory.
[*, tree:ptr, tree_len:int, name:ptr | name_len:int] -> [* | ok:bool]
word bench-exe
    let t tn na nn in
        g_bench @ g_benchn @ in-repo
        let p pn inside in
            inside if t tn p pn copy-over t tn p pn path_join pn! p! end
            t tn l2s-exe cmd_new p pn cmd_arg "--no-cache" cmd_arg "-o" cmd_arg na nn dir-path cmd_arg
            g_flags@ strlist_len for i in g_flags@ i strlist_get cmd_arg end
            t tn cmd_cwd run-logged nip 0 ==
        end
    end
end

[*, a:ptr, a_len:int, b:ptr | b_len:int] -> [* | bool]
word same-files?
    let a an b bn in
        a an file_size ignore b bn file_size ignore != if 0 ret end
        a an file_read ignore b bn file_read ignore
        let x xn y yn in x xn y yn streq x xn str_free y yn str_free end
    end
end

# ---------------------------------------------------------------------------
#  A step
# ---------------------------------------------------------------------------

[*, addr:ptr | len:int] -> [*]
word say puts end

[*, addr:ptr, len:int | width:int] -> [*, addr:ptr | len:int]
word cell-text let a n w in a n w 32 pad_right end end

# A commit's first 10 digits and its subject.
[*, commit:ptr | commit_len:int] -> [*, addr:ptr | len:int]
word subject
    let c cn in
        c cn 10 min "  " str_cat "log -1 --format=%s " c cn str_cat git-out
        # (cut at a character's start)
        let a n in
            n 72 > if 72 n! while a n + u8@ 192 band 128 == do -1 n+! end end
            a n str_cat
        end
    end
end

# The tree's commit built, the program or the tests that are run with it too.
[*, name:ptr | name_len:int] -> [* | ok:bool]
word tree-ready
    dir-path
    let t tn in
        g_testn @ if t tn copy-tests end
        t tn build-tree not if 0 ret end
        1
    end
end

# The tree at the commit: what the last step changed in it or put there is
# gone, what git ignores (what was built) stays.
[*, name:ptr, name_len:int, commit:ptr | commit_len:int] -> [*]
word checkout
    let na nn c cn in
        na nn dir-path
        let t tn in
            t tn "checkout -f -q --detach" git-in nip nip if "git checkout failed" fail end
            t tn "clean -fdq -e deps" git-in drop 2drop
            t tn "checkout -f -q --detach " c cn str_cat git-in
            let oa on code in code if "git checkout: " oa on str_cat fail end end
        end
    end
end

[*, commit:ptr, commit_len:int | d:any] -> [*]
word remember let c cn d in g_seen @ c cn str_copy strlist_push as List(any) d da_push g_seen! end end

[*, commit:ptr | commit_len:int] -> [*, d:any | found:int]
word seen
    let c cn in
        g_seen @ da_len 3 / for i in
            g_seen @ i 3 * da_get g_seen @ i 3 * 1 + da_get c cn streq if g_seen @ i 3 * 2 + da_get 1 ret end
        end
        0 0
    end
end

# The tree's commit, built or not: what it is, and what to say of it.
[*, commit:ptr | commit_len:int] -> [*, verdict:int, text:ptr | text_len:int]
word judge
    0 g_failed!
    let c cn in
        "tree" tree-ready not if V_SKIP "does not build: " log-why str_cat ret end
        g_by @ BY_STATUS == if
            "tree" dir-path user-cmd run-logged nip
            let code in
                code 125 == if V_SKIP "cannot tell (exit status 125)" ret end
                code 0 == if V_GOOD "" else V_BAD "exit status " code int>str str_cat end ret
            end
        end
        g_by @ BY_BENCH == if
            "tree" dir-path "step" bench-exe not if V_SKIP "the benchmark does not build: " log-why str_cat ret end
            "step" dir-path "good.exe" dir-path same-files? if c cn 0 remember V_GOOD "the same program as at GOOD" ret end
            "bad.exe" dir-path is_file? if
                "step" dir-path "bad.exe" dir-path same-files? if c cn g_bad @ g_badn @ seen drop remember V_BAD "the same program as at BAD" ret end
            end
        end
        g_limit @ 0 compare
        let d e in
            g_failed @ if V_SKIP g_failed @ g_failedn @ ret end
            d g_limit @ - abs e 2 * < if V_SKIP "too close to tell: " d e numbers str_cat ret end
            c cn d remember
            d g_limit @ > if V_BAD else V_GOOD end d e numbers
        end
    end
end

[* | v:int] -> [*, addr:ptr | len:int]
word verdict-text match [V_GOOD] => "good" [V_BAD] => "bad" [_] => "skip" end end

[*, commit:ptr, commit_len:int, v:int, text:ptr | text_len:int] -> [*]
word step-line
    let c cn v ta tn in
        v verdict-text 6 cell-text c cn subject str_cat say
        tn if "      " ta tn str_cat say end
    end
end

# ---------------------------------------------------------------------------
#  The search
# ---------------------------------------------------------------------------

# The directories of runs that were killed (their names are the pids) taken
# away.
[*, base:ptr | base_len:int] -> [*]
word stale-dirs
    let b bn in
        b bn listdir ignore
        let dl in
            dl dl_len for i in
                dl i dl_name
                let a n in
                    a n parse_int if
                        "/proc" a n exists_in? not if b bn a n path_join let q:str in q drop-dir q str_free end end
                    end drop
                end
            end
            dl dl_free
        end
    end
end

# The run's directory and its worktrees.
[*] -> [*]
word make-trees
    "XDG_CACHE_HOME" getenv over 0 > and if "l2/bisect" path_join else 2drop "HOME" getenv ignore ".cache/l2/bisect" path_join end
    let b bn in
        b bn mkdir_p if "cannot make " b bn str_cat fail end
        b bn stale-dirs
        b bn getpid as int int>str path_join str_copy g_dirn! g_dir!
        g_dir @ g_dirn @ mkdir_p ignore
        1 g_trees!
        "tree" worktree-add
        g_by @ BY_TIME == if "good" worktree-add end
    end
end

[*, name:ptr | name_len:int] -> [*]
word worktree-add
    dir-path
    let t tn in
        "git" cmd_new "-C" cmd_arg g_repo @ g_repon @ cmd_arg "-c" cmd_arg "core.hooksPath=/dev/null" cmd_arg
        "worktree" cmd_arg "add" cmd_arg "--quiet" cmd_arg "--detach" cmd_arg t tn cmd_arg g_good @ g_goodn @ cmd_arg git-env
        run-logged nip if "git worktree add failed: " log-why str_cat fail end
        # (a project's dependencies need no second fetch)
        g_repo @ g_repon @ g_prefix @ g_prefixn @ path_join "deps" path_join
        let d dn in
            d dn is_dir? if
                "cp" cmd_new "-r" cmd_arg d dn cmd_arg t tn work-dir "deps" path_join 2dup is_dir? if 2drop cmd_free ret end cmd_arg
                run-logged 2drop
            end
        end
    end
end

# GOOD and BAD tried first: whether there is something to find, and for the
# speed how much.
[*] -> [*]
word ends
    g_by @ BY_TIME == if
        "good" tree-ready not if "GOOD does not build: " log-why str_cat fail end
    end
    "tree" tree-ready not if "GOOD does not build: " log-why str_cat fail end
    g_by @ BY_BENCH == if
        "tree" dir-path "good.exe" bench-exe not if "the benchmark does not build at GOOD: " log-why str_cat fail end
    end
    g_by @ BY_STATUS == if
        "tree" dir-path user-cmd run-logged nip
        let code in
            code 127 == if "the command is not found there (exit status 127): it runs in the commit's tree" fail end
            code if
                "GOOD is not good: the command's exit status there is " code int>str str_cat
                log-why let a n in n if " (" str_cat a n str_cat ")" str_cat end end fail
            end
        end
        V_GOOD
    else V_GOOD end
    let v in g_good @ g_goodn @ v "" step-line end
    g_good @ g_goodn @ 0 remember
    "tree" g_bad @ g_badn @ checkout
    "tree" tree-ready not if "BAD does not build: " log-why str_cat fail end
    g_by @ BY_STATUS == if
        "tree" dir-path user-cmd run-logged nip
        let code in
            code 0 == if "BAD is not bad: the command's exit status there is 0" fail end
            code is? [125 | 126 | 127] if "the command cannot be run at BAD: exit status " code int>str str_cat fail end
            g_bad @ g_badn @ V_BAD "exit status " code int>str str_cat step-line
        end
        ret
    end
    g_by @ BY_BENCH == if
        "tree" dir-path "step" bench-exe not if "the benchmark does not build at BAD: " log-why str_cat fail end
        "step" dir-path "good.exe" dir-path same-files? if "the benchmark is the same program at GOOD and at BAD, byte for byte: nothing here made it slower" fail end
        "step" dir-path "bad.exe" dir-path copy_file ignore "bad.exe" dir-path 0o755 chmod ignore
    end
    slower-by
end

# How much slower BAD is: too little is the end of the search.
[*] -> [*]
word slower-by
    perf-open if drop -1 as Fd end g_perf!
    0 1 compare
    let d e in
        g_failed @ if g_failed @ g_failedn @ fail end
        # (the instructions, when they show it too)
        g_perf@ 0 >= g_ins @ g_threshold @ >= and g_us @ 0 > and if 1 g_by_instr! g_ins @ d! 1000 e! end
        g_bad @ g_badn @ V_BAD d e numbers
        g_by_instr @ if ", " str_cat g_us @ percent str_cat " time" str_cat end
        d g_threshold @ < d e 3 * < or if
            let ta tn in
                g_bad @ g_badn @ subject "      " str_cat 2drop
                2drop drop
                "BAD is not slower than GOOD by enough to look for: " ta tn str_cat
                d g_threshold @ >= if " (the runs vary too much; --pairs N takes more)"
                else " (--threshold is " g_threshold @ percent 1 /string str_cat ")" str_cat end str_cat fail
            end
        end
        step-line
        g_bad @ g_badn @ d remember
        d 2 / g_limit!
        "      slower than GOOD by more than " g_limit @ percent str_cat " is bad" str_cat say
    end
end

# The text without its first n bytes.
[*, addr:ptr, len:int | n:int] -> [*, addr:ptr | len:int]
word /string let a n k in a k + n k - end end

# git bisect in the tree.
[*, args:ptr | args_len:int] -> [*, out:ptr | out_len:int]
word bisect
    "bisect " 2swap str_cat "tree" dir-path 2swap git-in drop
end

# git's bisect, asked until it names a commit; an empty name when only
# skipped ones are left.  How many were skipped.
[*] -> [*, commit:ptr, commit_len:int | skipped:any]
word search
    "start " g_first_parent @ if "--first-parent " str_cat end g_bad @ g_badn @ str_cat " " str_cat g_good @ g_goodn @ str_cat bisect
    0
    let oa on skipped in
        begin
            oa on " is the first bad commit" index_of
            let at in
                at 0 >= if
                    oa at oa at 10 last_index_of_byte 1 + /string str_copy skipped ret
                end
            end
            oa on "could be any of" contains? if oa on say "" skipped ret end
            "tree" dir-path let tree:str in tree "rev-parse HEAD" git-in drop tree str_free end
            let c cn in
                c cn judge
                let v ta tn in
                    c cn v ta tn step-line
                    v V_SKIP == if 1 skipped+! end
                    # (what a build or a test changed goes before git moves on)
                    "tree" "HEAD" checkout
                    v verdict-text bisect
                    let na nn in
                        na nn "Bisecting:" starts_with? na nn " is the first bad commit" contains? or na nn "could be any of" contains? or not if
                            "git bisect: " na nn str_cat fail
                        end
                        nn on! na oa!
                    end
                end
            end
        again
    end
end

# The commit found: its message, and for the speed what it did.
[*, commit:ptr, commit_len:int | skipped:int] -> [*]
word report
    let c cn skipped in
        "" say
        c cn 12 min " is the first bad commit" str_cat say
        "" say
        "log -1 --date=short --format=commit%x20%H%nDate:%x20%x20%x20%ad%n%n%w(0,4,4)%B " c cn str_cat git-out say
        "" say
        "diff-tree --no-commit-id --shortstat --root -m --first-parent " c cn str_cat git-out trim say
        g_by @ BY_STATUS != if
            "rev-parse --verify --quiet " c cn str_cat "^1" str_cat g_repo @ g_repon @ 2swap git-in drop
            let p pn in
                p pn seen not if drop p pn measure-parent end
                c cn seen drop g_bad @ g_badn @ seen drop
                let before after whole in
                    "slower than GOOD: before it " before percent str_cat ", with it " str_cat after percent str_cat ", at BAD " str_cat whole percent str_cat
                    g_by_instr @ if " (instructions)" else " (time)" end str_cat say
                    whole after before - - g_threshold @ > if
                        "it is not all of the difference: look at the rest with GOOD = " c cn 12 min str_cat say
                    end
                end
            end
        end
        skipped if skipped commits-text " skipped on the way" str_cat say end
    end
end

[* | n:int] -> [*, addr:ptr | len:int]
word commits-text dup int>str rot 1 == if " commit" else " commits" end str_cat end

# The commit before the one found was not measured (it was known to be good
# another way): measured now, 0 when it cannot be.
[*, commit:ptr | commit_len:int] -> [* | d:any]
word measure-parent
    let c cn in
        cn 0 == if 0 ret end
        "tree" c cn checkout
        c cn judge 2drop drop
        c cn seen drop
    end
end

# ---------------------------------------------------------------------------
#  The command line
# ---------------------------------------------------------------------------

# The argument after the option at i.
[* | i:int] -> [*, addr:ptr | len:int]
word value-of
    1 + let i in
        i argc >= if i 1 - arg " needs a value" str_cat wrong end
        i arg
    end
end

[*, addr:ptr | len:int] -> [* | n:int]
word number 2dup parse_int if nip nip else drop "a number, not " 2swap str_cat wrong 0 end end

# The command line read: the commits it names (a strlist).
[*] -> [* | revs:ptr]
word options
    3000 10 * g_threshold! 40 g_pairs! strlist_new g_flags! strlist_new g_cmd! 1 g_reps!
    1 strlist_new
    let i revs in
        while i argc < do
            i arg
            let a n in
                # (--name=value)
                a n "--" starts_with? if a n 61 index_of_byte else -1 end
                let eq in
                    eq 0 > if a eq 1 + + n eq 1 + - eq n! else 0 0 end
                    let va vn in
                        a n "--threshold --pairs --flags --build --bench --test" option-in? if
                            eq 0 < if i value-of vn! va! 1 i+! end
                        elif eq 0 >= if a n " takes no value" str_cat wrong end
                        a n "--" streq if
                            argc i - 1 - for k in g_cmd@ i 1 + k + arg strlist_push g_cmd! end
                            revs ret
                        elif a n is? ["--help" | "-h"] if usage puts 0 exit
                        elif a n "--time" streq if BY_TIME g_by!
                        elif a n "--no-build" streq if 1 g_no_build!
                        elif a n "--first-parent" streq if 1 g_first_parent!
                        elif a n is? ["--verbose" | "-v"] if 1 g_verbose!
                        elif a n "--threshold" streq if va vn tenths-of g_threshold!
                        elif a n "--pairs" streq if va vn number 3 max g_pairs!
                        elif a n "--flags" streq if va vn split_ws g_flags!
                        elif a n "--build" streq if vn g_buildn! va g_build!
                        elif a n "--test" streq if vn g_testn! va g_test!
                        elif a n "--bench" streq if
                            va vn is_file? not if "no file " va vn str_cat wrong end
                            va vn realpath ignore g_benchn! g_bench! BY_BENCH g_by!
                        elif a n "-" starts_with? if "unknown option " a n str_cat a n usage did_you_mean str_cat wrong
                        else revs a n strlist_push revs! end
                    end
                end
            end
            1 i+!
        end
        revs
    end
end

[*, name:ptr, name_len:int, names:ptr | names_len:int] -> [* | bool]
word option-in?
    split_ws
    let a n sl in sl strlist_len for i in sl i strlist_get a n streq if 1 ret end end 0 end
end

# A percentage (3, 2.5) in millionths.
[*, addr:ptr | len:int] -> [* | ppm:int]
word tenths-of
    let a n in
        a n 46 index_of_byte
        let k in
            k 0 < if a n number 10000 * ret end
            a k number 10000 * a k 1 + + n k - 1 - 1 min number 1000 * +
        end
    end
end

# The commit's whole name.
[*, rev:ptr | rev_len:int] -> [*, addr:ptr | len:int]
word commit-of
    let a n in
        g_repo @ g_repon @ "rev-parse --verify --quiet " a n str_cat "^{commit}" str_cat git-in
        if 2drop "no commit " a n str_cat wrong "" end
        str_copy
    end
end

[*] -> [*]
word set-repo
    getcwd "rev-parse --show-toplevel" git-in if "this is no git repository" wrong end
    str_copy g_repon! g_repo!
    getcwd "rev-parse --show-prefix" git-in drop str_copy g_prefixn! g_prefix!
    g_repo @ g_repon @ "selfhost/l2s.sl" path_join is_file? g_l2s!
end

word main
    "" g_buildn! g_build! "" g_testn! g_test! "" g_benchn! g_bench! "" g_prefixn! g_prefix! -1 g_perf!
    32 da_new g_seen!
    options
    let revs in
        "git" which nip nip not if "git is needed" fail end
        revs strlist_len 1 < revs strlist_len 2 > or if usage eputs 2 exit end
        g_cmd@ strlist_len 0 != g_benchn @ 0 != + g_testn @ 0 != + 1 != if "one of -- COMMAND, --bench FILE and --test PATTERN" wrong end
        set-repo
        g_testn @ g_l2s @ not and if "--test is for the L2 repository's own tests: -- l2 test" wrong end
        revs 0 strlist_get commit-of g_goodn! g_good!
        revs strlist_len 1 > if revs 1 strlist_get else "HEAD" end commit-of g_badn! g_bad!
    end
    "rev-list --count " g_first_parent @ if "--first-parent " str_cat end g_good @ g_goodn @ str_cat ".." str_cat g_bad @ g_badn @ str_cat git-out parse_int drop
    let n in
        n 0 == if "BAD has no commit that GOOD has not" wrong end
        n commits-text " to look at" str_cat
        0 let k in
            while 1 k shl n < do 1 k+! end
            k 1 > if ", about " str_cat k int>str str_cat " steps" str_cat end
        end
        say
    end
    SIGINT on-stop.cb signal_handle ignore SIGTERM on-stop.cb signal_handle ignore SIGHUP on-stop.cb signal_handle ignore
    make-trees
    ends
    search
    let c cn skipped in
        cn 0 == if "l2 bisect: the commits left could not be told: one of these is it" eputs 1 leave end
        c cn skipped report
    end
    cleanup
    0
end
