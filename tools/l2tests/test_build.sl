# stdlib/build.sl, the build API: compilations run by the compiler under
# test (or a stand-in script) in child processes, their results as records
# (the status, the artifact, the diagnostics from --diagnostics-format
# json, the times from --time-report-format json), compilation-run-all's
# runs at once printed in the order the compilations were added, and
# failures reported.  Each test works in its scratch directory; most call
# the API in the test's own process.
#
#   tools/l2tests/run.sh tools/l2tests/test_build.sl

import ./tools_support.sl
import core/linux.sl
# (not the repository's own build.sl)
import stdlib/build.sl
import stdlib/meta/watch.sl

# A compilation of the file, in the scratch directory, by the compiler
# under test.
[*, file:ptr | file_len:int] -> [* | c:ptr]
word comp-in
    let a n in
        compilation-new compiler-path compilation-compiler scratch compilation-cwd
        a n compilation-add-file
    end
end

# Writes fakec, a stand-in compiler that writes, for the output (-o) NAME,
# a warning record "from NAME" and a plain line on stderr, the artifact
# line on stdout, and a time report of 2.5 ms; slow waits until fast has
# started (it fails after 5 s), bad exits with 1.
[*] -> [*]
word fake-compiler
    "fakec" "#!/bin/sh
out=; rep=
while [ $# -gt 0 ]; do
    case \"$1\" in -o) out=$2; shift;; --time-report) rep=$2; shift;; esac
    shift
done
[ -n \"$rep\" ] && echo '{\"total_ms\": 2.5, \"phases\": {}}' > \"$rep\"
case \"$out\" in
slow) i=0
    while [ ! -e fast.started ] && [ $i -lt 100 ]; do sleep 0.05; i=$((i+1)); done
    [ -e fast.started ] || { echo 'fast never started' >&2; exit 3; } ;;
fast) touch fast.started ;;
esac
echo \"{\\\"severity\\\":\\\"warning\\\",\\\"code\\\":\\\"w-$out\\\",\\\"message\\\":\\\"from $out\\\",\\\"path\\\":\\\"$out.sl\\\",\\\"line\\\":2,\\\"column\\\":5,\\\"length\\\":3,\\\"notes\\\":[\\\"n1\\\"],\\\"helps\\\":[\\\"h1\\\",\\\"h2\\\"],\\\"fixes\\\":[]}\" >&2
echo \"plain $out\" >&2
echo \"[info] built $out\"
[ \"$out\" = bad ] && exit 1
exit 0
" write-scratch 493 chmod ignore
end

# The record's fields, a line (a new string): SEVERITY CODE PATH:LINE:COL
# LENGTH notes helps MESSAGE.
[* | d:ptr] -> [*, addr:ptr | len:int]
word diag-line
    let d in
        128 strbuf_new
        d diagnostic-severity strbuf_append " " strbuf_append
        d diagnostic-code strbuf_append " " strbuf_append
        d diagnostic-path path_base strbuf_append ":" strbuf_append
        d diagnostic-line strbuf_append_int ":" strbuf_append
        d diagnostic-column strbuf_append_int " " strbuf_append
        d diagnostic-length strbuf_append_int " " strbuf_append
        d diagnostic-notes strlist_len strbuf_append_int " " strbuf_append
        d diagnostic-helps strlist_len strbuf_append_int " " strbuf_append
        d diagnostic-message strbuf_append 10 strbuf_append_char
        strbuf_detach
    end
end

# diag-line of each of the compilation's records (a new string).
[* | c:ptr] -> [*, addr:ptr | len:int]
word diag-lines
    let c in
        "" c compilation-diagnostic-count for i in c i compilation-diagnostic diag-line str_cat end
    end
end

test "diagnostics as records, the artifact and the times"
    "w.sl" "import stdlib.sl\nword main 7 puti cr 0 end\nword unused dup drop end\n" write-scratch 2drop
    "w.sl" comp-in "w" compilation-output "-W all --no-cache" compilation-flags
    let c in
        c compilation-run 0 assert=
        c compilation-ok? assert-true
        c compilation-artifact-path "w" scratch-path assert-str=
        c compilation-warnings 3 assert=
        c compilation-errors 0 assert=
        c diag-lines
        "warning warning-effect-missing w.sl:3:1 4 0 0 'unused' has no effect above it\nwarning warning-unused w.sl:3:1 4 0 0 'unused' is never used\nwarning warning-idiom w.sl:3:13 3 0 0 `dup drop` does nothing\n"
        assert-str=
        c 0 compilation-diagnostic diagnostic-path "w.sl" scratch-path assert-str=
        c compilation-log "" assert-str=
        c compilation-compile-us 0 assert>
        c compilation-ms 0 assert>=
        c compilation-time-report json_parse
        let j in
            j "total_ms" json_get json_type JSON_NUMBER assert=
            j "phases" json_get json_type JSON_OBJECT assert=
            j json_free
        end
        "w" exe-out "7\n" assert-str=
        # (run again: the results are the new run's)
        c compilation-run 0 assert=
        c compilation-diagnostic-count 3 assert=
        c compilation-free
    end
end

test "a failed compilation and its records"
    "bad.sl" "import stdlib.sl\nword main 1 puti\nword foo dup end\n" write-scratch 2drop
    "bad.sl" comp-in "bad" compilation-output
    let c in
        c compilation-run 1 assert=
        c compilation-ok? assert-false
        c compilation-errors 1 assert=
        c compilation-artifact-path "" assert-str=
        c 0 compilation-diagnostic
        let d in
            d diagnostic-error? assert-true
            d diagnostic-code "parser-nested-definition" assert-str=
            d diagnostic-line 3 assert=
            d diagnostic-column 1 assert=
            d diagnostic-notes 0 strlist_get "while parsing definition 'main'" assert-str=
            d diagnostic-text "error[parser-nested-definition]: " assert-starts-with
            d diagnostic-text "\n  --> " "bad.sl" scratch-path str_cat ":3:1\n  = note: while parsing definition 'main'\n" str_cat assert-ends-with
        end
        c compilation-free
    end
    # (nothing to compile; a compiler that is not there)
    compilation-new
    let c in
        c compilation-run 2 assert=
        c compilation-log "no source file\n" assert-str=
        c compilation-free
    end
    "bad.sl" comp-in "/nonexistent/l2s" compilation-compiler
    let c in
        c compilation-run 127 assert=
        c compilation-free
    end
end

# How many descriptors the test has open.
[*] -> [* | n:int]
word open-files "/proc/self/fd" listdir ignore dup dl_len swap dl_free end

test "files and source text compiled together"
    "lib.sl" "word helper 42 end\n" write-scratch 2drop
    "m.sl" "import stdlib.sl\nword main helper puti cr extra puti cr 0 end\n" write-scratch 2drop
    open-files
    "m.sl" comp-in "lib.sl" compilation-add-file
    "word extra 5 end\n" compilation-add-source
    "two" compilation-output 2 compilation-opt "-D X" compilation-flags
    let n c in
        # (run again: the text is still there)
        2 for
            c compilation-run 0 assert=
            "two" exe-out "42\n5\n" assert-str=
            open-files n assert=
        end
        c compilation-free
    end
end

test "source texts alone: named in messages, each its own"
    compilation-new compiler-path compilation-compiler scratch compilation-cwd "import stdlib.sl\nword main other 0 end\n" compilation-add-source
    let c in
        c compilation-name "source text" assert-str=
        c compilation-run 1 assert=
        c 0 compilation-diagnostic diagnostic-message "unknown word 'other'" assert-contains
        "word other 7 puti cr end\n" let a n in c a n compilation-add-source drop end
        c "both" compilation-output compilation-run 0 assert=
        "both" exe-out "7\n" assert-str=
        c compilation-free
    end
end

# Writes and builds ord, which runs fakec on slow, fast, bad and nothing
# (no file) at once (-j 4 on its command line) and prints the number that
# failed and each one's status, artifact and record.
[*] -> [*]
word order-prog
    "ord.sl" "import stdlib.sl
import build.sl
[*, list:ptr, name:ptr | name_len:int] -> [* | list:ptr]
word one
    let list a n in
        compilation-new \"./fakec\" compilation-compiler a n compilation-output
        \"x.sl\" compilation-add-file list swap da_push
    end
end
word main
    8 da_new \"slow\" one \"fast\" one \"bad\" one compilation-new da_push
    let list in
        list build-jobs compilation-run-all \"failed \" write_buf puti cr
        list da_len for i in
            list i da_get
            let c in
                c compilation-status puti 32 putc c compilation-artifact-path path_base write_buf 32 putc
                c compilation-compile-us puti 32 putc
                c compilation-diagnostic-count if c 0 compilation-diagnostic diagnostic-message write_buf end cr
                c compilation-free
            end
        end
        list da_free
    end
    0
end
" write-scratch 2drop
    "x.sl" "" write-scratch 2drop
    "ord.sl --no-cache -o ord" comp ok
end

test "compilation-run-all: at once, printed in order"
    fake-compiler
    order-prog
    "ord" prog "-j" cmd_arg "4" cmd_arg run
    code 0 assert=
    out "failed 2\n0 slow 2500 from slow\n0 fast 2500 from fast\n1 bad 2500 from bad\n2  0 \n" assert-str=
    err
    "warning[w-slow]: from slow\n  --> slow.sl:2:5\n  = note: n1\n  = help: h1\n  = help: h2\nplain slow\n"
    "warning[w-fast]: from fast\n  --> fast.sl:2:5\n  = note: n1\n  = help: h1\n  = help: h2\nplain fast\n" str_cat
    "warning[w-bad]: from bad\n  --> bad.sl:2:5\n  = note: n1\n  = help: h1\n  = help: h2\nplain bad\nbuild: bad failed (status 1)\n" str_cat
    "no source file\nbuild: compilation failed (status 2)\n" str_cat
    assert-str=
end

test "compilation-run-all: one at a time, the same output"
    fake-compiler
    order-prog
    # (fast first, so slow finds it started)
    "fast.started" "" write-scratch 2drop
    "ord" prog "-j1" cmd_arg run
    code 0 assert=
    out "failed 2\n0 slow 2500 from slow\n0 fast 2500 from fast\n1 bad 2500 from bad\n2  0 \n" assert-str=
    err "from slow" index_of err "from fast" index_of assert<
end

# Writes and builds jobs, which runs waitc on the outputs its arguments
# name (those with no -; the last from source text), as many at once as
# its -j N says, and prints the number that failed.
[*] -> [*]
word jobs-prog
    "jobs.sl" "import stdlib.sl
import build.sl
word main
    8 da_new
    let list in
        argc 1 - for i in
            i 1 + arg
            let a n in
                a u8@ '-' == if else
                    compilation-new \"./waitc\" compilation-compiler a n compilation-output
                    \"word x 1 end\" compilation-add-source
                    0 compilation-opt list swap da_push list!
                end
            end
        end
        list build-jobs compilation-run-all \"failed \" write_buf puti cr
        list da_len for i in list i da_get compilation-free end
    end
    0
end
" write-scratch 2drop
    "jobs.sl --no-cache -o jobs" comp ok
end

# Writes waitc, a stand-in compiler: the shell text run with the output's
# name (-o) in $out and the source file's in $src.
[*, body:ptr | body_len:int] -> [*]
word wait-compiler
    "#!/bin/sh
out=; src=
while [ $# -gt 0 ]; do
    case \"$1\" in -o) out=$2; shift;; --time-report*|--diagnostics-format) shift;; -*) ;; *) src=$1;; esac
    shift
done
" 2swap str_cat "\n" str_cat
    let a n in "waitc" a n write-scratch 493 chmod ignore end
end

# From waitc's log (a + when one starts, a - when it ends): the most that
# ran at once.
[*] -> [* | n:int]
word most-at-once
    0 0 "log" read-scratch
    let now most a n in
        n for i in
            a i + u8@ dup '+' == if 1 now+! end '-' == if -1 now+! end
            now most max most!
        end
        most
    end
end

test "compilation-run-all: as many at once as the memory has room for"
    "printf + >> log; sleep 0.2; printf - >> log" wait-compiler
    jobs-prog
    # (256 MB counted for each: two in 600 MB, one when there is no room;
    # -j N is taken as it is)
    "L2_BUILD_MEMORY" "600" "" 2 build-cpus min
    "L2_BUILD_MEMORY" "1" "" 1
    "L2_BUILD_MEMORY" "1" "-j3" 3
    3 for
        let k kn v vn j jn want in
            "log" "" write-scratch 2drop
            "jobs" prog j jn args "a b c d e" args k kn v vn cmd_env run
            code 0 assert=
            out "failed 0\n" assert-str=
            most-at-once want assert=
        end
    end
end

# The command's directory for temporary files: tmp in the scratch directory.
[* | cmd:ptr] -> [* | cmd:ptr]
word tmp-env "TMPDIR" "tmp" mkdir-scratch cmd_env end

# Nothing is left there.
[*] -> [*]
word tmp-empty "tmp" scratch-path listdir ignore dup dl_len 0 assert= dl_free end

# The process whose id the scratch file holds has ended (or is a zombie, or on its
# way from there to nothing: X).
[*, file:ptr | file_len:int] -> [* | bool]
word gone?
    read-scratch trim
    let a n in
        "/proc/" a n str_cat "/stat" str_cat file_read
        let s sn err in
            err if 1 ret end
            s sn ") Z" contains? s sn ") X" contains? or
        end
    end
end

# Waits until the scratch files (names split at spaces) are there and not
# empty, 10 s at most.
[*, files:ptr | files_len:int] -> [* | ok:bool]
word wait-for
    split_ws
    let sl in
        1000 for
            1 sl strlist_len for i in sl i strlist_get scratch-path file_size ignore 0 > and end
            if 1 ret end
            10 sleep_ms
        end
        0
    end
end

# Each file's process ends (10 s at most), else the test fails.
[*, files:ptr | files_len:int] -> [*]
word wait-gone
    split_ws
    let sl in
        sl strlist_len for i in
            1000 for sl i strlist_get gone? if break end 10 sleep_ms end
            sl i strlist_get gone? not if
                # (with its line of /proc: the state, the parent)
                "/proc/" sl i strlist_get read-scratch trim str_cat "/stat" str_cat file_read if 2drop "" end
                let s sn in "still running: " sl i strlist_get str_cat ": " str_cat s sn str_cat fail-test end
            end
        end
    end
end

test-each "compilation-run-all: a signal ends all it started" ( SIGINT ) ( SIGTERM ) ( SIGHUP )
    # (only the script gets the signal; each compiler has a child of its own)
    "echo $src > $out.src; sleep 60 & echo $! > $out.child; echo $$ > $out.pid; wait" wait-compiler
    jobs-prog
    let sig in
        # (a run started with & ignores SIGINT, and its children with it)
        sig signal_default 0 assert=
        "jobs" prog "-j2 a b c" args tmp-env cmd_spawn 0 assert=
        let pid in
            "a.pid b.pid" wait-for assert-true
            pid sig kill 0 assert=
            pid 0 waitpid ignore nip
            let st in
                st wifsignaled assert-true
                st wtermsig sig assert=
            end
        end
    end
    "a.pid a.child b.pid b.child" wait-gone
    "c.pid" scratch-path exists? assert-false
    tmp-empty
end

test "compilation-run-all: a second signal kills what the first did not end"
    "trap '' INT; echo $$ > $out.pid; while :; do sleep 0.05; done" wait-compiler
    jobs-prog
    SIGINT signal_default 0 assert=
    "jobs" prog "-j2 a b" args tmp-env cmd_spawn 0 assert=
    let pid in
        "a.pid b.pid" wait-for assert-true
        pid SIGINT kill 0 assert=
        200 sleep_ms
        "a.pid" gone? assert-false
        pid SIGINT kill 0 assert=
        pid 0 waitpid ignore nip wtermsig SIGINT assert=
    end
    "a.pid b.pid" wait-gone
    tmp-empty
end

test "the compilers end with a script that is killed"
    "echo $$ > $out.pid; while :; do sleep 0.05; done" wait-compiler
    jobs-prog
    "jobs" prog "-j2 a b" args tmp-env cmd_spawn 0 assert=
    let pid in
        "a.pid b.pid" wait-for assert-true
        pid SIGKILL kill 0 assert=
        pid 0 waitpid ignore 2drop
    end
    "a.pid b.pid" wait-gone
    tmp-empty
end

test-each "a script that ends in the middle leaves no file" ( "exit" ) ( "run" ) ( "exec" )
    # (it never comes to compilation-free: 3 exit after a run; killed by a
    # signal in compilation-run; in compilation-exec)
    let how:str in
        "echo $$ > $out.pid; [ $out = quick ] || while :; do sleep 0.05; done" wait-compiler
        "way.sl" "import stdlib.sl
import build.sl
word main
    compilation-new \"./waitc\" compilation-compiler
    \"word x 1 end\" compilation-add-source \"word y 2 end\" compilation-add-source
    1 arg \"exit\" streq if \"quick\" compilation-output compilation-run drop 3 exit end
    \"slow\" compilation-output
    1 arg \"exec\" streq if compilation-exec else compilation-run end
end
" write-scratch 2drop
        "way.sl --no-cache -o way" comp ok
        "way" prog how cmd_arg tmp-env
        how "exit" streq if
            run code 3 assert=
        else
            SIGTERM signal_default 0 assert=
            cmd_spawn 0 assert= let pid in
                "slow.pid" wait-for assert-true
                pid SIGTERM kill 0 assert=
                pid 0 waitpid ignore nip wtermsig SIGTERM assert=
            end
            "slow.pid" wait-gone
        end
        tmp-empty
    end
end

# The words of the text (split at spaces), a string list of copies.
[*, text:ptr | text_len:int] -> [* | sl:List(str)]
word sl-of
    split_ws
    let sl in
        strlist_new
        sl strlist_len for i in sl i strlist_get str_copy strlist_push end
        sl strlist_free
    end
end

# The scratch paths of the names (split at spaces), a string list.
[*, names:ptr | names_len:int] -> [* | sl:List(str)]
word paths
    split_ws
    let sl in
        strlist_new
        sl strlist_len for i in sl i strlist_get scratch-path strlist_push end
        sl strlist_free
    end
end

# The list's paths from the scratch directory, a line each (a new string);
# the list is freed.
[* | sl:List(str)] -> [*, addr:ptr | len:int]
word rel-lines
    let sl in
        "" sl strlist_len for i in
            sl i strlist_get scratch path_relative str_cat "\n" str_cat
        end
        sl build-list-free
    end
end

test "build-glob"
    "g/src/sub/deep" mkdir-scratch 2drop
    "g/src/.hid" mkdir-scratch 2drop
    "g/src/a.sl" "" write-scratch 2drop
    "g/src/b.sl" "" write-scratch 2drop
    "g/src/c.txt" "" write-scratch 2drop
    "g/src/.d.sl" "" write-scratch 2drop
    "g/src/sub/e.sl" "" write-scratch 2drop
    "g/src/sub/deep/f.sl" "" write-scratch 2drop
    "g/src/.hid/h.sl" "" write-scratch 2drop
    "g/src/*.sl" scratch-path build-glob rel-lines "g/src/a.sl\ng/src/b.sl\n" assert-str=
    "g/src/[ab].sl" scratch-path build-glob rel-lines "g/src/a.sl\ng/src/b.sl\n" assert-str=
    "g/src/.*.sl" scratch-path build-glob rel-lines "g/src/.d.sl\n" assert-str=
    "g/**/*.sl" scratch-path build-glob rel-lines
    "g/src/a.sl\ng/src/b.sl\ng/src/sub/deep/f.sl\ng/src/sub/e.sl\n" assert-str=
    "g/*/sub/?.sl" scratch-path build-glob rel-lines "g/src/sub/e.sl\n" assert-str=
    "g/src/c.txt" scratch-path build-glob rel-lines "g/src/c.txt\n" assert-str=
    "g/src/none.txt" scratch-path build-glob rel-lines "" assert-str=
    "g/nothere/*.sl" scratch-path build-glob rel-lines "" assert-str=
end

test "rebuild when older"
    "in1" "a" write-scratch 2drop
    "in2" "b" write-scratch 2drop
    "out1" "x" write-scratch 2drop
    "out2" "y" write-scratch 2drop
    "in1" scratch-path 1000 set-mtime
    "in2" scratch-path 2000 set-mtime
    "out1" scratch-path 3000 set-mtime
    "out2" scratch-path 3000 set-mtime
    "out1 out2" paths "in1 in2" paths build-stale? assert-false
    # (an output older than an input, then one missing, an input missing)
    "out2" scratch-path 1500 set-mtime
    "out1 out2" paths "in1 in2" paths build-stale? assert-true
    "out1" scratch-path "in1 in2" paths build-older? assert-false
    "out2" scratch-path "in1" paths build-older? assert-false
    "out2" scratch-path "in1 in2" paths build-older? assert-true
    "out1 out3" paths "in1" paths build-stale? assert-true
    "out1" paths "in1 in3" paths build-stale? assert-true
    "" paths "in1" paths build-stale? assert-true
    "out1" paths "" paths build-stale? assert-false
    "in1 in2" paths build-newest 2000 1000000000 * assert=
    "in3" scratch-path build-mtime -1 assert=
end

test "build-copy, build-run and build-sh"
    "c" mkdir-scratch 2drop
    "c/f.txt" "data" write-scratch 2drop
    "c/f.txt" scratch-path "c/new/deeper/g.txt" scratch-path build-copy 0 assert=
    "c/new/deeper/g.txt" read-scratch "data" assert-str=
    "c/f.txt" scratch-path "c/new" scratch-path build-copy 0 assert=
    "c/new/f.txt" read-scratch "data" assert-str=
    "c/none" scratch-path "c/x" scratch-path build-copy -2 assert=
    "true" sl-of build-run 0 assert=
    strlist_new "sh" strlist_push "-c" strlist_push "exit 3" strlist_push build-run 3 assert=
    strlist_new "/nonexistent/prog" strlist_push build-run 127 assert=
    "exit 5" build-sh 5 assert=
end

# Writes and builds tgt, a target table: all (no code of its own) on app
# and check; app (app.out from gen.out) on gen (gen.out from in.txt);
# check (no outputs); after on fail (status 4); loop1 and loop2 on each
# other; missing on a target that is not there.
[*] -> [*]
word targets-prog
    "tgt.sl" "import stdlib.sl
import build.sl
[*] -> [* | code:any]
word gen \"gen ran\" puts \"in.txt\" \"gen.out\" build-copy as int end
[*] -> [* | code:any]
word app \"app ran\" puts \"cat gen.out > app.out\" build-sh end
word main
    targets-new
    \"all\" 0 target-add \"app\" target-dep \"check\" target-dep
    \"app\" q( app ) target-add \"gen\" target-dep \"gen.out\" target-input \"app.out\" target-output
    \"gen\" q( gen ) target-add \"in.txt\" target-input \"gen.out\" target-output
    \"check\" q( \"check ran\" puts 0 ) target-add
    \"fail\" q( 4 ) target-add
    \"after\" q( \"after ran\" puts 0 ) target-add \"fail\" target-dep
    \"loop1\" 0 target-add \"loop2\" target-dep
    \"loop2\" 0 target-add \"loop1\" target-dep
    \"missing\" 0 target-add \"nosuch\" target-dep
    targets-main
end
" write-scratch 2drop
    "tgt.sl --no-cache -o tgt" comp ok
end

# Runs tgt in the scratch directory with the arguments.
[*, args:ptr | args_len:int] -> [*]
word tgt let a n in "./tgt" prog a n args run end end

test "compilation-expect: a known message is no result"
    fake-compiler
    compilation-new "./fakec" compilation-compiler scratch compilation-cwd
    "x.sl" compilation-add-file "x" compilation-output
    "from x" compilation-expect "another" compilation-expect
    let c in
        c compilation-run 0 assert=
        c compilation-diagnostic-count 0 assert= c compilation-warnings 0 assert=
        c compilation-log "plain x\n" assert-str=
        c compilation-free
    end
    # (an error stays)
    "bad.sl" "import stdlib.sl\nword main nosuchword 0 end\n" write-scratch 2drop
    "bad.sl" comp-in
    let c in
        c compilation-run ignore
        c 0 compilation-diagnostic diagnostic-message str_copy
        let ma mn in c ma mn compilation-expect drop end
        c compilation-run 0 assert>
        c compilation-errors 0 assert>
        c compilation-free
    end
end

test "a target table"
    targets-prog
    "in.txt" "one" write-scratch 2drop
    "" tgt
    code 0 assert=
    out "[build] gen\ngen ran\n[build] app\napp ran\n[build] check\ncheck ran\n" assert-str=
    "app.out" read-scratch "one" assert-str=
    # (again: what has outputs is up to date)
    "" tgt
    out "[build] check\ncheck ran\n" assert-str=
    # (an input newer: it and what depends on it run)
    "in.txt" "two" write-scratch 2drop
    "in.txt" scratch-path 5000 set-mtime
    "gen.out" scratch-path 4000 set-mtime
    "app.out" scratch-path 6000 set-mtime
    "app" tgt
    out "[build] gen\ngen ran\n[build] app\napp ran\n" assert-str=
    "app.out" read-scratch "two" assert-str=
    # (only app's output older)
    "app.out" scratch-path 1000 set-mtime
    "app" tgt
    out "[build] app\napp ran\n" assert-str=
    # (-f: whatever is up to date)
    "app" tgt
    out "[build] app is up to date\n" assert-str=
    "-f app" tgt
    out "[build] gen\ngen ran\n[build] app\napp ran\n" assert-str=
    "check gen -j 3" tgt
    out "[build] check\ncheck ran\n[build] gen is up to date\n" assert-str=
    "--list" tgt
    out "all\napp\ngen\ncheck\nfail\nafter\nloop1\nloop2\nmissing\n" assert-str=
    "after check" tgt
    code 4 assert=
    out "[build] fail\n" assert-str=
    err "build: target fail failed (status 4)\n" assert-str=
    "loop1" tgt
    code 2 assert= err "build: target loop1 depends on itself\n" assert-str=
    "missing" tgt
    code 2 assert= err "build: target missing depends on 'nosuch', which is no target\n" assert-str=
    "nope" tgt
    code 2 assert= err "build: no target 'nope'\n" assert-str=
end

# Writes and builds ctgt, whose targets are compilations: one and two, a
# group progs of both, three (on the copy of one that the command cp
# makes), bad (does not compile); opt prints an option and the arguments
# after --.
[*] -> [*]
word ctgt-prog
    "ctgt.sl" "import stdlib.sl
import build.sl
[*, name:ptr | name_len:int] -> [* | c:any]
word c
    let a n in compilation-new a n \".sl\" str_cat compilation-add-file \"bin/\" a n str_cat compilation-output end
end
[*] -> [* | code:any]
word opt
    \"MODE\" build-option puti \" \" write_buf puts
    build-arguments dup \"|\" join puts strlist_free
    0
end
word main
    \"MODE\" build-option drop 2drop
    targets-new
    \"all\" 0 target-add \"progs\" target-dep \"three\" target-dep
    \"progs\" 0 target-add \"one\" target-dep \"two\" target-dep
    \"one\" \"one\" c target-compile
    \"two\" \"two\" c target-compile \"dep.txt\" target-input
    \"cp\" q( \"bin/one\" \"bin/one2\" build-copy ) target-add \"one\" target-dep \"bin/one2\" target-output
    \"three\" \"three\" c target-compile \"cp\" target-dep
    \"bad\" \"bad\" c target-compile
    \"opt\" q( opt ) target-add
    targets-main
end
" write-scratch 2drop
    "one.sl" "import stdlib.sl\nword main 1 puti cr 0 end\n" write-scratch 2drop
    "two.sl" "import stdlib.sl\nword main 2 puti cr 0 end\n" write-scratch 2drop
    "three.sl" "import stdlib.sl\nword main 3 puti cr 0 end\n" write-scratch 2drop
    "bad.sl" "import stdlib.sl\nword main nosuchword 0 end\n" write-scratch 2drop
    "dep.txt" "x" write-scratch 2drop
    "ctgt.sl --no-cache -o ctgt" comp ok
end

# Runs ctgt in the scratch directory with the arguments.
[*, args:ptr | args_len:int] -> [*]
word ctgt let a n in "./ctgt" prog a n args "L2S" compiler-path path_abs cmd_env run end end

test "targets made by compilations"
    ctgt-prog
    "" ctgt
    code 0 assert= err "" assert-str=
    out "[build] one\n[build] two\n[build] cp\n[build] three\n" assert-str=
    "bin/one" exe-out "1\n" assert-str= "bin/three" exe-out "3\n" assert-str=
    "" ctgt
    out "[build] all is up to date\n" assert-str=
    "progs two" ctgt
    out "[build] progs is up to date\n[build] two is up to date\n" assert-str=
    # (an input of one of the group)
    "dep.txt" scratch-path realtime drop 10 + set-mtime
    "progs" ctgt
    out "[build] two\n" assert-str=
    "dep.txt" scratch-path 1000 set-mtime
    # (compiled again to the same program: up to date all the same)
    "two.sl" "import stdlib.sl\n\nword main 2 puti cr 0 end\n" write-scratch 2drop
    "progs" ctgt
    out "[build] two\n" assert-str=
    "progs" ctgt
    out "[build] progs is up to date\n" assert-str=
    # (what a dependency made is newer, though it did not run now)
    "bin/three" scratch-path 2000 set-mtime
    "" ctgt
    out "[build] three\n" assert-str=
    "-f three" ctgt
    out "[build] one\n[build] cp\n[build] three\n" assert-str=
    # (one that does not compile stops the run)
    "bad opt" ctgt
    code 0 assert> out "[build] bad\n" assert-str= err "nosuchword" assert-contains
    # (NAME=VALUE and the arguments after --)
    "opt MODE=a=b -- -j 7 x MODE=c" ctgt
    code 0 assert= out "[build] opt\n1 a=b\n-j|7|x|MODE=c\n" assert-str=
    "opt" ctgt
    out "[build] opt\n0 \n\n" assert-str=
    "opt MODES=1" ctgt
    code 2 assert= out "" assert-str= err "build: no option 'MODES=1'\n" assert-str=
end

# Runs the l2 entry point in DIR (in the scratch directory) with the
# arguments, its cache in the scratch directory and l2s its compiler.
[*, dir:ptr, dir_len:int, args:ptr | args_len:int] -> [*]
word l2-in
    let d dn a an in
        "l2" root-path cmd_new a an args
        d dn scratch-path cmd_cwd
        "XDG_CACHE_HOME" ".cache" scratch-path cmd_env "L2_COMPILER" "l2s" cmd_env
        run
    end
end

# Runs l2s in DIR (in the scratch directory) with the arguments, its cache
# in the scratch directory and an L2S of another compiler set.
[*, dir:ptr, dir_len:int, args:ptr | args_len:int] -> [*]
word build-in-dir
    let d dn a an in
        d dn scratch-path l2s-in a an args
        "XDG_CACHE_HOME" ".cache" scratch-path cmd_env "L2S" "other" cmd_env
        run
    end
end

test "l2s --build runs a build script"
    "proj/sub" mkdir-scratch 2drop
    "empty" mkdir-scratch 2drop
    "proj/build.sl" "import stdlib.sl\nimport build.sl\nimport ./steps.sl\nword main\n    argc 1 - for i in i 1 + arg puts end\n    getcwd path_base puts \"L2S\" getenv drop puts\n    step argc 1 - +\nend\n"
    write-scratch 2drop
    "proj/steps.sl" "word step 10 end\n" write-scratch 2drop
    compiler-path path_abs "\n" str_cat
    let c cn in
        "." "--build proj -- one --two" build-in-dir
        code 12 assert=
        out "one\n--two\nproj\n" c cn str_cat assert-str= err "" assert-str=
        # (again, from the cache; then a file it imports changed)
        "." "--build proj/build.sl" build-in-dir
        code 10 assert= out "proj\n" c cn str_cat assert-str=
        "proj/steps.sl" "word step 20 end\n" write-scratch 2drop
        "proj" "--build -- x" build-in-dir
        code 21 assert= out "x\nproj\n" c cn str_cat assert-str=
        "proj/sub" "--build .." build-in-dir
        code 20 assert= out "proj\n" c cn str_cat assert-str=
        # (options before --, and another place for the program)
        "." "--build proj -O0 --temp-dir there -- y" build-in-dir
        code 21 assert= out "y\nproj\n" c cn str_cat assert-str=
        "there/build-script" scratch-path is_file? 1 assert=
    end
    # (nothing written next to the script, nor where it was run)
    "proj/build" scratch-path exists? 0 assert=
    "build" scratch-path exists? 0 assert=
end

test "arguments commented out leave the environment"
    "proj" mkdir-scratch 2drop
    "proj/build.sl" "word main 4 end\n" write-scratch 2drop
    # (the cache is where XDG_CACHE_HOME says)
    "." "--/strip --/force --build proj --/temp-dir x" build-in-dir
    code 4 assert= err "" assert-str=
    ".cache/l2s" scratch-path is_dir? assert-true
    "build" scratch-path exists? 0 assert=
end

test "l2s --build's errors"
    "empty" mkdir-scratch 2drop
    "." "--build empty" build-in-dir
    code 1 assert= err "[error] --build: empty has no build.sl\n" assert-str=
    "empty" "--build" build-in-dir
    code 1 assert= err "[error] --build: no build.sl in this directory (l2s --build DIR or l2s --build FILE)\n" assert-str=
    "." "--build nofile.sl" build-in-dir
    code 1 assert= err "failed to read nofile.sl" assert-contains
    "build.sl" "import stdlib.sl\nword main nosuchword 0 end\n" write-scratch 2drop
    "." "--build" build-in-dir
    code 1 assert= err "nosuchword" assert-contains
    "." "--build -o x" build-in-dir
    code 2 assert=
    err "[error] --build cannot be used with -o: --build builds the script into the cache and runs it\n" assert-str=
    "." "--build --script" build-in-dir
    code 2 assert= err "--build cannot be used with --script" assert-contains
end

test "l2 build runs a build script"
    "selfhost/l2s" root-path "the l2 entry point's compiler" require
    "proj/sub" mkdir-scratch 2drop
    "empty" mkdir-scratch 2drop
    "proj/build.sl" "import stdlib.sl\nimport build.sl\nword main\n    argc 1 - for i in i 1 + arg puts end\n    getcwd path_base puts \"L2S\" getenv drop path_base puts\n    argc 1 - 10 +\nend\n"
    write-scratch 2drop
    "." "build proj -- one two" l2-in
    code 12 assert=
    out "one\ntwo\nproj\nl2s\n" assert-str=
    "." "build proj/build.sl" l2-in
    code 10 assert= out "proj\nl2s\n" assert-str=
    "proj" "build -- x" l2-in
    code 11 assert= out "x\nproj\nl2s\n" assert-str=
    # (run from below: the script runs in its own directory)
    "proj/sub" "build .. -- y" l2-in
    code 11 assert= out "y\nproj\nl2s\n" assert-str=
    "." "build empty" l2-in
    code 1 assert= err "l2 build: empty has no build.sl" assert-contains
    # (a file of another name is compiled as before)
    "p.sl" "import stdlib.sl\nword main 3 puti cr 0 end\n" write-scratch 2drop
    "." "build p.sl -o p" l2-in
    code 0 assert= "p" exe-out "3\n" assert-str=
    # (a script that does not compile)
    "proj/build.sl" "import stdlib.sl\nword main nosuchword 0 end\n" write-scratch 2drop
    "." "build proj" l2-in
    code 1 assert= err "nosuchword" assert-contains
end

test "a build script that takes its time, compiled or from the cache"
    "proj" mkdir-scratch 2drop
    "proj/build.sl" "import stdlib.sl\nword main 0 400000000 for i in i bxor end drop\n    64 alloc let b in 2 b syscall.getitimer drop b 8 + @ b 24 + @ + end puti cr 0 end\n" write-scratch 2drop
    2 for i in
        "." "--build proj" build-in-dir
        code 0 assert= out "0\n" assert-str=
    end
end

test "a build script below a directory with one"
    # (import build.sl in build.sl: the library's, not the working directory's)
    "proj" mkdir-scratch 2drop
    "build.sl" "import stdlib.sl\nword main \"the outer one\" puts 9 end\n" write-scratch 2drop
    "proj/build.sl" "import stdlib.sl\nimport build.sl\nword main targets-new \"inner\" q( 0 ) target-add targets-main end\n" write-scratch 2drop
    "." "--build proj" build-in-dir
    code 0 assert= err "" assert-str= out "[build] inner\n" assert-str=
end

test "examples/build_demo"
    "selfhost/l2s" root-path "the l2 entry point's compiler" require
    "cp -r '" "examples/build_demo" root-path str_cat "' demo" str_cat sh-ok
    "." "build demo -- test -j 2" l2-in
    code 0 assert=
    out "^\\[build\\] all\nbuilt hello in \\d+ ms\nbuilt count in \\d+ ms\nbuilt libshapes.a in \\d+ ms\n\\[build\\] test\ntests passed\n$" assert-match
    "demo/build/libshapes.a" scratch-path is_file? assert-true
    "." "build demo" l2-in
    code 0 assert= out "[build] all is up to date\n" assert-str=
    "demo/src/greet.sl" scratch-path realtime drop 10 + set-mtime
    "." "build demo -- -j1" l2-in
    code 0 assert= out "[build] all\n" assert-starts-with
    "." "build demo -- --list" l2-in
    out "all\ntest\nclean\n" assert-str=
    "." "build demo -- clean" l2-in
    code 0 assert= "demo/build" scratch-path exists? assert-false
end

# Runs l2s in w (in the scratch directory) with the arguments, some text
# its stdin, its cache in the scratch directory.
[*, args:ptr | args_len:int] -> [*]
word meta-in
    let a an in
        "w" scratch-path l2s-in a an args
        "XDG_CACHE_HOME" ".cache" scratch-path cmd_env "L2S" compiler-path path_abs cmd_env
        "a line\n" cmd_stdin
        run
    end
end

# No core files from the programs this test starts (crash.sl's would be
# another file of w, with another name and text each time).
[*] -> [*]
word no-cores
    16 alloc
    let lim in
        4 lim syscall.getrlimit 0 assert=               # RLIMIT_CORE
        lim 0 !
        4 lim syscall.setrlimit 0 assert=
        lim 16 free
    end
end

# w, new, with the programs the command lines name.
[*] -> [*]
word fresh-w
    no-cores
    "rm -rf '" "w" scratch-path str_cat "'" str_cat sh-ok
    "w" mkdir-scratch 2drop
    "w/a.sl" "import stdlib.sl\nimport fs.sl\nword main argc puti cr argc 1 > if 1 arg puts end 0 fd_read_all ignore write_buf\nifdef BIG\n7\nelsedef\n3\nendif\nend\n"
    write-scratch 2drop
    "w/bad.sl" "import stdlib.sl\nword main nosuchword 0 end\n" write-scratch 2drop
    "w/warn.sl" "import stdlib.sl\nword main 1 while 1 do end 0 end\n" write-scratch 2drop
    "w/lib.sl" "[*] -> [* | n:int]\nword three 3 end\nexport three\n" write-scratch 2drop
    "w/crash.sl" "import stdlib.sl\nword main 0 @ end\n" write-scratch 2drop
end

# What is in w but the build cache, with checksums (of what an output was linked from, without
# the line of when it was made).
[*] -> [*, addr:ptr | len:int]
word w-files
    "cd '" "w" scratch-path str_cat "' && find . -name .l2cache -prune -o -type f -print | sort | while read -r f; do " str_cat
    "case $f in *.link_src) sed '/^is=/d' \"$f\";; *) cat \"$f\";; esac | sha256sum | sed \"s|-\\$|$f|\"; done" str_cat
    "sh" cmd_new "-c" cmd_arg -rot cmd_arg run
    code 0 assert= out str_copy
end

test-each "the default metaprogram is the plain command line"
    ( "a.sl" ) ( "a.sl -o app" ) ( "-O0 a.sl -o app" ) ( "a.sl -O3 -o app" ) ( "a.sl --run" )
    ( "a.sl --run -- one two" ) ( "a.sl --run -- --metaprogram x" ) ( "a.sl -DBIG --run" )
    ( "a.sl -D BIG --script" ) ( "a.sl --emit-asm -o -" ) ( "a.sl --emit-asm" ) ( "a.sl --check" )
    ( "a.sl --no-artifact" ) ( "a.sl --debug -o app" ) ( "a.sl --strip -o app" ) ( "a.sl --linker ld -o app" )
    ( "lib.sl --artifact shared" ) ( "lib.sl --artifact static -o out/libx.a" ) ( "lib.sl --artifact obj" )
    ( "bad.sl" ) ( "bad.sl --diagnostics-format json" ) ( "warn.sl -W all" ) ( "warn.sl -W all --Werror" )
    ( "crash.sl --run" ) ( "a.sl --run --/strip" ) ( "a.sl bad.sl" ) ( "a.sl --nosuch" ) ( "a.sl -o" )
    ( "a.sl --repl --run" ) ( "nofile.sl" ) ( "--version" ) ( "--check" ) ( "a.sl -p nosuch" ) ( "" ) ( "--repl" )
    ( "a.sl -p test --run" ) ( "a.sl --emit-model m.json" ) ( "--explain undefined-word" )
    let a an in
        fresh-w a an meta-in
        code out str_copy err str_copy w-files
        let c oa on ea en fa fn in
            fresh-w
            "--metaprogram default " a an str_cat meta-in
            code c assert= out oa on assert-str= err ea en assert-str=
            w-files fa fn assert-str=
        end
    end
end

test "the default metaprogram in a project with a build script"
    fresh-w
    "w/build.sl" "import stdlib.sl\nword main 9 end\n" write-scratch 2drop
    "--metaprogram default a.sl -o app" meta-in
    code 0 assert= err "" assert-str= out "[info] built app\n" assert-str=
end

test "a metaprogram decides what is compiled"
    fresh-w
    "w/tools/both.sl" "import stdlib.sl\nimport meta/default.sl as default\n
word main
    \"L2S\" getenv drop puts getcwd path_base puts
    default.default-args
    let sl in
        sl strlist_len for i in sl i strlist_get puts end
        sl \"-o\" strlist_push \"with spaces\" strlist_push default.default-main
        10 +
    end
end\n" "w/tools" mkdir-scratch 2drop write-scratch 2drop
    compiler-path path_abs "\nw\n" str_cat
    let ha hn in
        "a.sl --metaprogram tools/both.sl -O2" meta-in
        code 10 assert= out ha hn "--no-effects\na.sl\n-O2\n[info] built with spaces\n" str_cat assert-str= err "" assert-str=
        "w/with spaces" scratch-path is_file? assert-true
        "--metaprogram=tools/both.sl bad.sl" meta-in
        code 11 assert= err "nosuchword" assert-contains
        # (another metaprogram among the arguments: it is the compiler's)
        "--metaprogram default --metaprogram tools/both.sl a.sl" meta-in
        code 10 assert= out ha hn "--no-effects\na.sl\n[info] built with spaces\n" str_cat assert-str=
    end
    # (a comment, and one after --)
    "a.sl --/metaprogram nosuch --run -- --metaprogram nosuch" meta-in
    code 3 assert= out "--metaprogram" assert-contains
end

test "--metaprogram's errors"
    fresh-w
    "--metaprogram defalt a.sl" meta-in
    code 1 assert= err "[error] --metaprogram: 'defalt' not found; did you mean 'default'?\ntried:\n" assert-starts-with
    "a.sl --metaprogram" meta-in
    code 2 assert= err "[error] argument --metaprogram: expected one argument\n" assert-str=
    # (--help is the metaprogram's; with no file there it is about the option)
    compiler-path cmd_new "--metaprogram default --help" args run
    code 0 assert= out 2dup "\nWhat is built:\n" index_of let a an i in
        an i - 0 max a i + swap str_copy let b bn in
            compiler-path cmd_new "--help" args run
            out b bn assert-ends-with
        end
    end
    compiler-path cmd_new "--help --metaprogram" args run
    code 0 assert= out "--metaprogram FILE\n" assert-starts-with
    "--metaprogram bad.sl a.sl" meta-in
    code 1 assert= err "nosuchword" assert-contains
end

# meta-in without the option the tests give every compile (--help with an
# option is about that one).
[*, args:ptr | args_len:int] -> [*]
word meta-bare
    let a an in
        compiler-path path_abs cmd_new "w" scratch-path cmd_cwd a an args
        "XDG_CACHE_HOME" ".cache" scratch-path cmd_env run
    end
end

# A metaprogram's own options: in --help, taken out before the compiler runs.
[*] -> [*]
word own-options
    fresh-w
    "w/ours.sl" "import stdlib.sl\nimport meta/options.sl\nimport meta/default.sl as default\n
word main
    \"Our project\" options_heading
    \"--server\" option_new \"the build for the servers\" option_short
        \"--server\nAs they want it: %c app.sl --server\" option_long \"--debug\" \"it is for what is done\" option_excludes
    \"--name -N\" option_new OPT_VALUE \"NAME\" option_value \"what it is called\" option_short
    \"--color\" option_new OPT_VALUE \"C\" option_value \"red green\" option_values
        \"--server\" \"--color needs --server\" option_needs
    \"--no-gs\" option_remove
    default.default-args let args in
        args \"--server\" default.default-take if args \"-O3\" default.default-add \"-DBIG\" default.default-add args! end
        args \"--name\" default.default-take-value if puts else 2drop end
        args strlist_len for i in args i strlist_get puts end
        args default.default-main
    end
end\n" write-scratch 2drop
end

test-each "a metaprogram's own options"
    ( "a.sl --server --no-artifact" "--no-effects\na.sl\n--no-artifact\n-O3\n-DBIG\n[info] skipped" )
    ( "a.sl -D a -D b -D c -D d --server --check -- --server" "--no-effects\na.sl\n-D\na\n-D\nb\n-D\nc\n-D\nd\n--check\n-O3\n-DBIG\n--\n--server\n" )
    ( "a.sl --name x --check" "x\n--no-effects\na.sl\n--check\n" ) ( "a.sl --name=x -N y -Nz --check" "z\n--no-effects\na.sl\n--check\n" )
    ( "-D --server --check a.sl" "--no-effects\n-D\n--server\n--check\na.sl\n" )
    let a an want wn in
        own-options
        "--metaprogram ours.sl " a an str_cat meta-in
        code 0 assert= out want wn assert-starts-with
    end
end

test "--help of a metaprogram with options of its own"
    own-options
    "--metaprogram ours.sl --help" meta-bare
    code 0 assert= out "\nOur project:\n  --server            the build for the servers\n  --name, -N NAME     what it is called\n  --color C\n\nWhat is built:\n  -o OUTPUT " assert-contains
    out "--no-gs" contains? 0 assert=
    out "  --no-dce " contains? 0 assert=
    "--metaprogram ours.sl --help-all" meta-bare
    code 0 assert= out "  --no-dce " assert-contains out "  --server  " assert-contains out "--no-gs" contains? 0 assert=
    "--metaprogram ours.sl --server --help" meta-bare
    code 0 assert= out "--server\n--help\n--server\nAs they want it: l2s app.sl --server\n" assert-str=
    "--metaprogram ours.sl a.sl --no-gs" meta-in
    code 2 assert= err "[error] unknown option: --no-gs (l2s --help-all lists them)\n" assert-str=
    "--metaprogram ours.sl a.sl --name" meta-in
    code 2 assert= err "[error] argument --name: expected one argument\n" assert-str=
    "--metaprogram ours.sl a.sl --server --debug" meta-in
    code 2 assert= err "[error] --server cannot be used with --debug: it is for what is done\n" assert-str=
    "--metaprogram ours.sl a.sl --color red" meta-in
    code 2 assert= err "[error] --color needs --server\n" assert-str=
    "--metaprogram ours.sl --help --name" meta-bare
    code 0 assert= out "--name, -N NAME     what it is called" assert-contains
    "--metaprogram ours.sl --completion bash" meta-bare
    code 0 assert= out "--color) COMPREPLY=($(compgen -W \"red green\" -- \"$cur\")); return ;;" assert-contains
end

test "watch_snapshot and watch_changed"
    fresh-w
    "w/ws/build" "w/ws/.h" "w/ws/in" 3 for scratch-path mkdir_p ignore end
    "w/ws/build/no.sl" "" "w/ws/.h/no.sl" "" "w/ws/no.txt" "" "w/ws/in/b.sl" "" "w/ws/a.sl" ""
    5 for write-scratch 2drop end
    "w/ws" scratch-path let d:str in
        d "/a.sl" str_cat let src:str in
            src strlist_new "" watch_snapshot let s1:str in
                # (the source is there once)
                s1 '\n' count_byte 2 assert= s1 "/in/b.sl " assert-contains s1 "/no." contains? assert-false
                "w/ws/s.txt" "" write-scratch strlist_new "" watch_snapshot '\n' count_byte 3 assert=
                s1 s1 watch_changed "" assert-str=
                "w/ws/in/c.sl" "" write-scratch 2drop
                src strlist_new "" watch_snapshot let s2:str in
                    s1 s2 watch_changed "/in/c.sl" assert-ends-with
                    s2 s1 watch_changed "/in/c.sl" assert-ends-with
                end
            end
        end
    end
end

test "a compilation through a metaprogram"
    fresh-w
    "w/meta.sl" "import stdlib.sl\nimport meta/default.sl as default\n
word main default.default-args \"-W\" strlist_push \"all\" strlist_push default.default-main end\n" write-scratch 2drop
    "w/warn.sl" "import stdlib.sl\nword main 5 0 while dup 9 < do 1 + end drop 5 drop 0 ret 4 end\n" write-scratch 2drop
    # (several at once share the metaprogram's program)
    8 da_new
    6 for i in
        "w/warn.sl" comp-in "w/out" i int>str str_cat compilation-output
        "w/meta.sl" compilation-metaprogram da_push
    end
    let jobs in
        jobs 6 compilation-run-all 0 assert=
        jobs da_len for i in
            jobs i da_get
            let c in
                c compilation-status 0 assert=
                c compilation-warnings 0 > assert-true
                c compilation-artifact-path is_file? assert-true
                c compilation-free
            end
        end
    end
end

test "compilation-exec writes to the program's terminal"
    fresh-w
    "w/exec.sl" "import stdlib.sl\nimport build.sl\n
word main
    compilation-new \"a.sl\" compilation-add-file \"my app\" compilation-output
    \"--run\" compilation-argument \"--\" compilation-argument \"x y\" compilation-argument
    let c in
        c compilation-exec puti cr
        c compilation-log puts c compilation-diagnostic-count puti cr
        c compilation-free
    end
    compilation-new \"no such dir/l2s\" compilation-compiler compilation-exec puti cr
    0
end\n" write-scratch 2drop
    "exec.sl --run" meta-in
    code 0 assert= out "[info] built a.out\n[info] built my app\n2\nx y\na line\n3\n\n0\n127\n" assert-str=
end
