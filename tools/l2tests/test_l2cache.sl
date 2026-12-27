# What L2 keeps in the user's folder (libs/l2cache.sl): the one limit for all of
# it, who is left alone, and what killed programs left behind
# (libs/l2leftovers.sl, `l2 clean`, `l2 live`).  All in folders of its own.
#
#   selfhost/l2s tools/l2tests/test_l2cache.sl -o build/l2tests/test_l2cache
#   build/l2tests/test_l2cache

import ./tools_support.sl
import ../../libs/l2cache.sl
import fmt.sl
import net.sl
import process.sl
import time.sl

global __cache_l2           # the l2 this test built (a path), or 0

#l2-cmd [* | args:str] -> [* | cmd:ptr]
# l2 with a home folder, a runtime folder and one for temporary files in the
# scratch directory, where it runs; at most 1 MB is kept.
word l2-cmd
    let args:str in
        "mkdir -p home/.cache tmp && mkdir -p -m 700 rt" sh-ok
        __cache_l2 "l2" _sup_tool dup strlen cmd_new args split_ws let l in l strlist_len for i in l i strlist_get cmd_arg end end
        "L2_ROOT" "" root-path cmd_env "L2_COMPILER" compiler-path cmd_env
        scratch-env
    end
end

#scratch-env [* | cmd:ptr] -> [* | cmd:ptr]
word scratch-env
    "HOME" "home" scratch-path cmd_env "XDG_CACHE_HOME" cmd_unset_env "TMPDIR" "tmp" scratch-path cmd_env
    # (short enough for a socket)
    "XDG_RUNTIME_DIR" "/proc/self/cwd/rt" cmd_env "L2_CACHE_MAX_MB" "1" cmd_env "L2_CACHE_DIR" cmd_unset_env
    scratch cmd_cwd 60000 cmd_timeout
end

#l2 [* | args:str] -> [*]
word l2 l2-cmd run ok end

#entry [*, path:str | hours:int] -> [*]
# An entry of 200000 bytes that was used so many hours ago.
word entry
    let p:str hours in
        p hours "D='home/.cache/%s'; mkdir -p $D/build && head -c 200000 /dev/zero > $D/prog && touch -d '%d hours ago' $D/prog $D/build $D" sprintf sh-ok
    end
end

#kept [*] -> [*, names:str]
# What is in the folders of the entries.
word kept "cd home/.cache && ls -d l2/run/* l2/find/* l2/mux/* l2s/* 2> /dev/null; true" sh-ok out end

#there? [* | path:str] -> [* | flag:flag]
word there? "home/.cache" 2swap path_join scratch-path exists? end

#due [*] -> [*]
# The last cleaning was long ago.
word due "touch -d '2 hours ago' home/.cache/l2/cleaned" sh-ok end

#hello [*] -> [*]
word hello "h.sl" "import stdlib.sl\nword main \"hi\" puts 0 end\n" write-scratch 2drop end

#gone-pid [*] -> [* | pid:Pid]
# The id of a process that has ended.
word gone-pid
    fork let pid in
        pid 0 == if 0 syscall.exit drop end
        pid wait_code ignore pid
    end
end

test "one limit for all: what was not used for the longest time goes"
    hello
    "l2/run/00000000000000aa" 2 entry "l2/run/00000000000000bb" 90 entry
    "l2/find/00000000000000cc" 3 entry "l2/find/00000000000000dd" 80 entry
    "l2/mux/00000000000000ab" 3 entry "l2/mux/00000000000000ac" 85 entry
    "l2s/build-00000000000000ee" 4 entry "l2s/build-00000000000000ff" 70 entry
    "run h.sl" l2
    out "hi\n" assert-str=
    # (1.6 MB: to four fifths of 1 MB, and the new program is small)
    "l2/run/00000000000000aa" there? assert-true "l2/find/00000000000000cc" there? assert-true
    "l2s/build-00000000000000ee" there? assert-true
    "l2/run/00000000000000bb" there? assert-false "l2/find/00000000000000dd" there? assert-false
    "l2/mux/00000000000000ab" there? assert-true "l2/mux/00000000000000ac" there? assert-false
    "l2/cleaned" there? assert-true
    # once an hour
    "l2/run/00000000000000bb" 90 entry "l2/find/00000000000000dd" 80 entry
    "run h.sl" l2
    "l2/run/00000000000000bb" there? assert-true
    due "run h.sl" l2
    out "hi\n" assert-str=
    "l2/run/00000000000000bb" there? assert-false "l2/run/00000000000000aa" there? assert-true
end

test "no limit, and a value that is no number"
    hello
    12 for i in i "l2/run/00000000000000%02d" sprintf 50 entry end
    "run h.sl" l2-cmd "L2_CACHE_MAX_MB" "0" cmd_env run ok
    "l2/run/0000000000000011" there? assert-true "l2/cleaned" there? assert-false
    "run h.sl" l2-cmd "L2_CACHE_MAX_MB" "lots" cmd_env run ok
    "l2/run/0000000000000011" there? assert-true "l2/cleaned" there? assert-true
end

test "a name that L2 never gave stays, what is not needed goes"
    hello
    "l2/run/my-notes" 900 entry "l2/run/0123" 900 entry "l2s/build-mine" 900 entry "l2/bisect/0123456789abcdef" 900 entry
    "l2/run/00000000000000aa.gone" 5 entry "l2s/build-00000000000000bb.gone" 5 entry
    "cd home/.cache/l2 && for f in peephole-v1-0123456789ab.pack x86-code-v1-0123456789ab.pack peephole-v1-mine.pack notes.pack ../l2s/helper-00000000000000aa.12; do echo x > $f; touch -d '2 days ago' $f; done" sh-ok
    # (a link is followed nowhere)
    "mkdir away && echo x > away/x && touch -d '99 days ago' away/x && ln -s ../../../../away home/.cache/l2/run/00000000000000cc && ln -s ../../../../../away home/.cache/l2/run/0123/link" sh-ok
    "run h.sl" l2
    "l2/run/my-notes" there? assert-true "l2/run/0123" there? assert-true "l2s/build-mine" there? assert-true
    "l2/bisect/0123456789abcdef" there? assert-true
    "l2/peephole-v1-mine.pack" there? assert-true "l2/notes.pack" there? assert-true
    "l2/peephole-v1-0123456789ab.pack" there? assert-false "l2/x86-code-v1-0123456789ab.pack" there? assert-false
    "l2/run/00000000000000aa.gone" there? assert-false "l2s/build-00000000000000bb.gone" there? assert-false
    "l2s/helper-00000000000000aa.12" there? assert-false
    "away/x" scratch-path exists? assert-true
end

test "what somebody uses stays: held, run from, used just now"
    hello
    8 for i in i "l2/run/000000000000000%d" sprintf 50 i + entry end
    "home/.cache/l2/run/0000000000000007" scratch-path let held:str in
        held cache_use let fd in
            fd 0 >= assert-true
            # (as if it was long ago: the lock counts)
            "touch -d '90 hours ago' home/.cache/l2/run/0000000000000007" sh-ok
            "w.sl" "import stdlib.sl\nimport time.sl\nword main 600000 sleep_ms 0 end\n" write-scratch 2drop
            "w.sl --no-cache -o home/.cache/l2/run/0000000000000006/prog" comp ok
            "touch -d '89 hours ago' home/.cache/l2/run/0000000000000006/prog" sh-ok
            "home/.cache/l2/run/0000000000000006/prog" scratch-path cmd_new cmd_tied cmd_spawn let pid in
                pid 0 assert>
                # (it runs from there once exec is done)
                200 for pid "/proc/%d/exe" sprintf realpath drop "/prog" ends_with? if break end 10 sleep_ms end
                "touch home/.cache/l2/run/0000000000000005" sh-ok
                "run h.sl" l2
                "l2/run/0000000000000007" there? assert-true
                "l2/run/0000000000000006" there? assert-true
                "l2/run/0000000000000005" there? assert-true
                "l2/run/0000000000000004" there? assert-false
                # nor does l2 clean --cache take the first two
                "clean --cache" l2
                out "; 2 are in use" assert-contains
                "l2/run/0000000000000007" there? assert-true "l2/run/0000000000000006" there? assert-true
                "l2/run/0000000000000005" there? assert-false
                # (a child of this test)
                pid SIGKILL kill ignore pid wait_code ignore
            end
            fd syscall.close drop
        end
        "clean --cache" l2
        held exists? assert-false
        out "in use" assert-not-contains
    end
end

test "several at once"
    6 for i in i "p%d.sl" sprintf i "import stdlib.sl\nword main \"p%d\" puts 0 end\n" sprintf write-scratch 2drop end
    "clean --cache" l2
    5 for
        20 for i in i "l2/run/00000000000000%02d" sprintf 50 entry end
        "rm -f home/.cache/l2/cleaned" sh-ok
        "sh" cmd_new "-c" cmd_arg "for i in 0 1 2 3 4 5; do \"$0\" run p$i.sl > o$i 2>&1 & done; wait; cat o0 o1 o2 o3 o4 o5" cmd_arg
        __cache_l2 "l2" _sup_tool dup strlen cmd_arg "L2_ROOT" "" root-path cmd_env "L2_COMPILER" compiler-path cmd_env scratch-env run ok
        out "p0\np1\np2\np3\np4\np5\n" assert-str=
        # (one of them cleaned)
        kept lines strlist_len 12 assert<
        kept "gone" assert-not-contains
    end
end

test "a build script's folder is held and cleaned too"
    "l2s/build-00000000000000ff" 70 entry "l2/run/00000000000000aa" 60 entry
    6 for i in i "l2/run/000000000000000%d" sprintf 5 entry end
    "mkdir -p proj tmp && mkdir -p -m 700 rt" sh-ok
    "proj/build.sl" "import stdlib.sl\nword main \"built\" puts 0 end\n" write-scratch 2drop
    2 for
        compiler-path cmd_new "--build" cmd_arg "proj" cmd_arg scratch-env run ok
        out "built\n" assert-contains
    end
    "l2s/build-00000000000000ff" there? assert-false
    kept "l2s/build-" assert-contains
end

test "what calls C functions at compile time is one of them"
    "mkdir -p tmp home/.cache/l2/run && mkdir -p -m 700 rt" sh-ok
    3 for
        compiler-path cmd_new "tests/ct/ct_extern_libm.sl" root-path cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "c" cmd_arg scratch-env run ok
        "ls home/.cache/l2s | grep -c '^helper-[0-9a-f]*$'" sh-ok out "1\n" assert-str=
        # (long not used: the next compile makes it again)
        "touch -d '9 days ago' home/.cache/l2s/helper-*" sh-ok
        6 for i in i "l2/run/000000000000000%d" sprintf 5 entry end
        "rm -f home/.cache/l2/cleaned" sh-ok
        hello "run h.sl" l2
        "ls home/.cache/l2s | grep -c '^helper-'; true" sh-ok out "0\n" assert-str=
    end
end

test "the sockets of --live programs that were killed, l2 live removes"
    "mkdir -p -m 700 rt" sh-ok
    scratch chdir 0 assert=
    gone-pid let pid in
        # one whose process is gone, one whose id is another's now, one that starts, one that lives
        pid "rt/l2-live-%d" sprintf 1 unix_listen as Fd close ignore
        getppid "rt/l2-live-%d" sprintf 1 unix_listen as Fd close ignore
        1 "rt/l2-live-%d" sprintf 1 unix_listen as Fd close ignore
        getpid "rt/l2-live-%d" sprintf 4 unix_listen let fd in
            "touch -d '1 hour ago' rt/* && echo x > rt/l2-live-mine && echo x > rt/l2-live-999999999" sh-ok
            "touch rt/l2-live-1" sh-ok
            "live" l2
            out getpid "%d " sprintf assert-contains
            pid "rt/l2-live-%d" sprintf exists? assert-false
            getppid "rt/l2-live-%d" sprintf exists? assert-false
            "rt/l2-live-1" exists? assert-true
            getpid "rt/l2-live-%d" sprintf exists? assert-true
            "rt/l2-live-mine" exists? assert-true
            # (no socket)
            "rt/l2-live-999999999" exists? assert-true
            fd as Fd close ignore
        end
    end
end

test "l2 clean --leftovers"
    "mkdir -p tmp home/.cache/l2 && mkdir -p -m 700 rt" sh-ok
    scratch chdir 0 assert=
    gone-pid let pid in
        pid "rt/l2-live-%d" sprintf 1 unix_listen as Fd close ignore
        getpid pid pid pid "cd tmp && mkdir lev-run-%d l2-bench-%d-0123456789ab l2fuzz0123456789ab l2fuzz-mine lev-run-%d && echo 12345 > lev-run-%d/x && touch -d '3 hours ago' l2fuzz* && echo x > ../home/.cache/l2/x86-code-v1-0123456789ab.pack" sprintf sh-ok
        # (/tmp is looked through too, and may have others: only listed there)
        "clean --leftovers -n" l2
        out "/tmp/lev-run-" assert-contains out "/tmp/l2-bench-" assert-contains out "/tmp/l2fuzz0123456789ab\n" assert-contains
        out "/rt/l2-live-" assert-contains out ".pack\n" assert-contains out "l2fuzz-mine" assert-not-contains
        out getpid "lev-run-%d" sprintf assert-not-contains
        pid "rt/l2-live-%d" sprintf exists? assert-true
        "tmp/l2fuzz0123456789ab" exists? assert-true
    end
end

test "l2 clean: what it does not know"
    "clean --cache --leftover" l2-cmd run
    code 2 assert= err "unknown option --leftover" assert-contains
    "clean --cache now" l2-cmd run
    code 2 assert= err "usage: l2 clean" assert-contains
end

test "scratch_dir removes the folders of its earlier runs that were killed"
    "s.sl" "" root-path "import stdlib.sl\nimport %s/libs/l2leftovers.sl\nword main \"mine-\" scratch_dir if 2drop 1 else puts 0 end end\n" sprintf write-scratch 2drop
    "s.sl --no-cache -o s" comp ok
    gone-pid let pid in
        getpid pid "mkdir -p tmp/mine-%d-0123456789ab/x tmp/mine-%d-0123456789ab tmp/mine-7 tmp/mine-too" sprintf sh-ok
        "s" prog scratch-env run ok
        out trim is_dir? assert-true
        pid "tmp/mine-%d-0123456789ab" sprintf scratch-path exists? assert-false
        getpid "tmp/mine-%d-0123456789ab" sprintf scratch-path exists? assert-true
        "tmp/mine-7" scratch-path exists? assert-true "tmp/mine-too" scratch-path exists? assert-true
    end
end
