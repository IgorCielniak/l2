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
import build.sl

#comp-in [*, file | file_len] -> [* | c]
# A compilation of the file, in the scratch directory, by the compiler
# under test.
word comp-in
    let a n in
        compilation-new compiler-path compilation-compiler scratch compilation-cwd
        a n compilation-add-file
    end
end

#fake-compiler [*] -> [*]
# Writes fakec, a stand-in compiler that writes, for the output (-o) NAME,
# a warning record "from NAME" and a plain line on stderr, the artifact
# line on stdout, and a time report of 2.5 ms; slow waits until fast has
# started (it fails after 5 s), bad exits with 1.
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

#diag-line [* | d] -> [*, addr | len]
# The record's fields, a line (a new string): SEVERITY CODE PATH:LINE:COL
# LENGTH notes helps MESSAGE.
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

#diag-lines [* | c] -> [*, addr | len]
# diag-line of each of the compilation's records (a new string).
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
        c compilation-warnings 2 assert=
        c compilation-errors 0 assert=
        c diag-lines
        "warning warning-idiom w.sl:3:13 3 0 0 `dup drop` does nothing\nwarning warning-unused w.sl:3:1 4 0 0 'unused' is never used\n"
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
        c compilation-diagnostic-count 2 assert=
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

test "files and source text compiled together"
    "lib.sl" "word helper 42 end\n" write-scratch 2drop
    "m.sl" "import stdlib.sl\nword main helper puti cr extra puti cr 0 end\n" write-scratch 2drop
    "m.sl" comp-in "lib.sl" compilation-add-file
    "word extra 5 end\n" compilation-add-source
    "two" compilation-output 2 compilation-opt "-D X" compilation-flags
    let c in
        c Compilation.temps@ 0 strlist_get str_copy
        let ta tn in
            ta tn exists? assert-true
            c compilation-run 0 assert=
            "two" exe-out "42\n5\n" assert-str=
            c compilation-free
            ta tn exists? assert-false
        end
    end
end

#order-prog [*] -> [*]
# Writes and builds ord, which runs fakec on slow, fast, bad and nothing
# (no file) at once (-j 4 on its command line) and prints the number that
# failed and each one's status, artifact and record.
word order-prog
    "ord.sl" "import stdlib.sl
import build.sl
#one [*, list, name | name_len] -> [* | list]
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
