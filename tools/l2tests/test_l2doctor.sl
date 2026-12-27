# `l2 doctor` (tools/l2doctor.sl) on installations made here, each with
# something wrong: a part gone, an older one before it in PATH, a variable with
# a bad value, a damaged cache, what tools left behind.  Their compiler is a
# script.  Then the program on this repository, with its real compiler.
#
#   selfhost/l2s tools/l2tests/test_l2doctor.sl -o build/l2tests/test_l2doctor
#   build/l2tests/test_l2doctor

import ./tools_support.sl
import fmt.sl
import json.sl
import net.sl
import process.sl
import pty.sl

global __doctor_tool        # the program this test built (a path), or 0
global g_json               # what the last run said

const PARTS "stdlib/stdlib.sl libs/proc.sl l2 build/libl2s.a build/libl2s.so build/libl2s-live.a tools/l2fmt tools/l2cov tools/l2prof tools/l2fuzz tools/l2lsp tools/l2docs tools/lev tools/l2db tools/l2merge tools/l2extract tools/l2rewrite tools/l2learn tools/l2bisect tools/l2reduce tools/l2upgrade tools/l2migrate tools/l2top tools/l2dbview tools/l2mux tools/l2find"

#doctor-exe [*] -> [* | path:str]
word doctor-exe __doctor_tool "l2doctor" _sup_tool dup strlen end

#make-tree [*, prefix:str | commit:str] -> [*]
# An installation in the scratch directory: every part a script, l2s one that says
# its version and "works".
word make-tree
    let pre:str commit:str in
        "D='" pre str_cat "'; mkdir -p $D/bin $D/share/l2/stdlib $D/share/l2/libs $D/share/l2/build $D/share/l2/tools home/.cache run tmp work && chmod 700 run && cd $D/share/l2
printf '#!/bin/sh\\ncase \"$1\" in --version) echo \"l2 %s (l2s)\";; *) echo works;; esac\\n' " str_cat commit str_cat " > l2s
for f in " str_cat PARTS str_cat "; do echo '#!/bin/sh' > $f; done
chmod 755 l2 l2s tools/*
cp '" str_cat doctor-exe str_cat "' tools/l2doctor
echo " str_cat commit str_cat " > COMMIT
printf 'by build.sh\\nprefix %s\\nshare %s/share/l2\\ncommit " str_cat commit str_cat "0123456789\\nfiles bin/l2 bin/l2s\\n' \"$(cd ../.. && pwd)\" \"$(cd ../.. && pwd)\" > INSTALL
ln -sf ../share/l2/l2 ../../bin/l2; ln -sf ../share/l2/l2s ../../bin/l2s" str_cat sh-ok
    end
end

#no-l2-env [* | cmd:ptr] -> [* | cmd:ptr]
# None of L2's variables that are set here (a test run sets some).
word no-l2-env
    envp let at in
        while at @ do
            at @ dup strlen '=' str_cut drop let name:str value:str in
                name "L2" starts_with? name "LEV_" starts_with? or if name cmd_unset_env end
            end
            at 8 + at!
        end
    end
end

#doctor-cmd [*, prefix:str | args:str] -> [* | cmd:ptr]
# The program of that installation, with nothing of this machine but /tmp.
word doctor-cmd
    let pre:str args:str in
        pre "share/l2/tools/l2doctor" path_join scratch-path cmd_new args split_ws let l in l strlist_len for i in l i strlist_get cmd_arg end end
        "work" scratch-path cmd_cwd
        "HOME" "home" scratch-path cmd_env "TMPDIR" "tmp" scratch-path cmd_env "XDG_RUNTIME_DIR" "run" scratch-path cmd_env
        "XDG_CACHE_HOME" cmd_unset_env "NO_COLOR" cmd_unset_env no-l2-env
        "PATH" pre "bin" path_join scratch-path ":/usr/bin:/bin" str_cat cmd_env
        60000 cmd_timeout
    end
end

#seen [* | cmd:ptr] -> [*]
# Its answer (--json) read.
word seen
    run
    out json_parse dup g_json! 0 != if else out fail-test end
    code g_json @ "wrong" json_get json_int 0 != assert=
end

#doctor [*] -> [*]
word doctor "pre" "--json" doctor-cmd seen end

#says? [*, state:str | part:str] -> [* | flag:flag]
# Whether a check has the state and, as `NAME: TEXT -> FIX`, the part.
word says?
    let state:str part:str in
        g_json @ "checks" json_get let checks in
            checks json_len for i in
                checks i json_at let c in
                    c "name" json_get json_str ": " str_cat c "text" json_get json_str str_cat
                    c "fix" json_get dup if json_str " -> " 2swap str_cat str_cat else drop end let line:str in
                        c "state" json_get json_str state streq line part contains? and if 1 ret end
                    end
                end
            end
        end
        0
    end
end

#says [*, state:str | part:str] -> [*]
word says
    let state:str part:str in
        state part says? not if "no check is `" state str_cat "` with `" str_cat part str_cat "`:\n" str_cat out str_cat fail-test end
    end
end

#says-not [*, state:str | part:str] -> [*]
word says-not says? if out fail-test end end

test "an installation that is well"
    "pre" "abc123" make-tree
    doctor
    code 0 assert=
    g_json @ "l2" json_get json_str "l2 abc123 (l2s)" assert-str=
    g_json @ "kind" json_get json_str "installation" assert-str=
    "ok" "L2: " "pre/share/l2, installed by build.sh" str_cat drop drop "installed by build.sh" says
    "ok" "parts: the stdlib, the libraries and the tools are there" says
    "ok" "l2 in PATH: " says
    "ok" "a program with -O3: compiled, linked and run" says
    "ok" "L2's variables: none is set" says
    "ok" "caches: nothing is kept yet in ~/.cache" says
    # (the home folder is nowhere)
    out "home" scratch-path assert-not-contains
    "pre" "" doctor-cmd run
    code 0 assert=
    out "l2 doctor: l2 abc123 (l2s)\n\nInstallation\n  ok    L2" starts_with? assert-true
    out "\nnothing is wrong, " assert-contains
end

test "parts that are missing, and two versions mixed"
    "pre" "abc123" make-tree
    "cd pre/share/l2 && rm tools/l2fmt build/libl2s.a ../../bin/l2 && echo def456 > COMMIT && touch -d '2 days ago' build/libl2s.so" sh-ok
    doctor
    code 1 assert=
    "wrong" "parts: missing: build/libl2s.a, tools/l2fmt, " says
    "wrong" "pre/bin/l2 -> l2 upgrade --force" says
    "wrong" "two versions are mixed: COMMIT says def456, INSTALL says abc1230123456789" says
    "wrong" "libl2s.so did not come with this l2s" says
    "ok" "l2s in PATH" says
    "note" "l2 in PATH: none: a shell does not find it -> export PATH=" says
end

test "a compiler that does not work"
    "pre" "abc123" make-tree
    "printf '#!/bin/sh\\necho \"error: it broke in $HOME/x\" >&2; exit 1\\n' > pre/share/l2/l2s" sh-ok
    doctor
    "wrong" "compiler: " says
    "wrong" "does not start: error: it broke in ~/x" says
    "wrong" "a program: it does not work: error: it broke in ~/x" says
    "note" "a program with a C function: it does not work" says
    "chmod 644 pre/share/l2/l2s" sh-ok
    doctor
    "wrong" "cannot be run -> chmod +x " says
end

test "an older one that PATH finds first"
    "pre" "abc123" make-tree "old" "000aaa" make-tree
    "touch -h -d '9 days ago' old/share/l2/l2s && touch -d '9 days ago' old/share/l2/l2s && mkdir more && echo x > more/l2c && chmod 755 more/l2c && ln -s nowhere more/l2" sh-ok
    "pre" "--json" doctor-cmd "PATH" "old/bin" scratch-path ":" str_cat "pre/bin" scratch-path str_cat ":" str_cat "more" scratch-path str_cat ":/usr/bin:/bin" str_cat cmd_env seen
    "wrong" "l2s in PATH: " says
    "wrong" "old/bin/l2s is found first, of " says
    "wrong" "old/share/l2 (000aaa), and hides " says
    "wrong" ", this one (the hidden one is newer) -> put " says
    "wrong" "in PATH, or remove it with ./build.sh uninstall PREFIX=" says
    "wrong" "more/l2 leads nowhere -> rm " says
    "note" "l2c in PATH: " says
end

test "variables: what they change, and values that cannot be"
    "pre" "abc123" make-tree
    "pre" "--json" doctor-cmd "L2_BACKEND" "nsam" cmd_env "L2_ROOT" "nowhere" cmd_env "L2_CACHE_MAX_MB" "20" cmd_env "L2_LINKR" "ld" cmd_env
    "L2S_LIB" "home/lib.a" scratch-path cmd_env "L2_COMMAND" "run" cmd_env seen
    code 1 assert=
    "wrong" "L2_BACKEND: nsam: which assembler the compiler uses; it can be native, nasm -> unset L2_BACKEND" says
    "wrong" "L2_ROOT: nowhere: the standard library is read from there; there is no stdlib/stdlib.sl" says
    "note" "L2_CACHE_MAX_MB: 20: the size limit of a build cache in MB" says
    "note" "L2_LINKR: nothing in L2 reads it (did you mean L2_LINKER?)" says
    "wrong" "L2S_LIB: ~/lib.a: " says
    "note" "L2_COMMAND" says-not
    "pre" "--json" doctor-cmd "HOME" cmd_unset_env "XDG_RUNTIME_DIR" cmd_unset_env "TMPDIR" "no dir" scratch-path cmd_env seen
    "wrong" "HOME: it is not set" says
    "note" "XDG_RUNTIME_DIR: it is not set, so --live" says
    "wrong" "no dir is not there -> mkdir -p '" says
end

# The variables that the sources read, but for those of the system.
const READS "getenv oa-getenv env-value rp-env-flag"

#reads [*, path:str | known:str] -> [*]
# Each variable the file reads that begins as L2's do is known.
word reads
    let path:str known:str in
        path file_read assert-true split_ws let w in
            w strlist_len 1 - for i in
                w i strlist_get let name:str in
                    name "\"L2" starts_with? name "\"LEV_" starts_with? or READS split_ws w i 1 + strlist_get strlist_contains? and if
                        name.ptr 1 + name.len 2 - let n:str in
                            known n contains? not if n " is read in " str_cat path str_cat ", and tools/l2doctor.sl does not know it" str_cat fail-test end
                        end
                    end
                end
            end
        end
    end
end

test "the doctor knows each variable that is read, and each tool"
    "tools/l2doctor.sl" root-path file_read assert-true let known:str in
        "selfhost tools libs stdlib" split_ws let dirs in
            dirs strlist_len for d in
                dirs d strlist_get root-path let dir:str in
                    dir listdir let dl in
                        dl dl_len for i in
                            dl i dl_name let n:str in n ".sl" ends_with? if dir n path_join known reads end end
                        end
                    end
                end
            end
        end
        "build.sl" root-path file_read assert-true lines let l in
            l strlist_len for i in
                l i strlist_get let line:str in
                    line "const INSTALLED_TOOLS " starts_with? if known "const TOOLS " line.ptr 22 + line.len 22 - str_cat contains? assert-true end
                end
            end
        end
    end
end

test "caches: damaged, foreign and old files"
    "pre" "abc123" make-tree
    "mkdir -p shared/l2s home/.cache/l2/run/x home/.cache/l2s && cd shared/l2s && printf 'l2s-build-cache 3\\nkey x\\n' > 1x1.manifest && echo ret > 2x2.asm && echo junk > 3x3.manifest && echo hi > 'my notes' && cd ../.. && echo hi > home/.cache/l2/old.pack && find shared -type f -exec touch -d '1 hour ago' {} +" sh-ok
    # (one that is as the compiler writes it)
    "p.sl" "word main 0 end\n" write-scratch 2drop
    compiler-path "L2_CACHE_DIR=$PWD/shared '%s' p.sl -o p --temp-dir t" sprintf sh-ok
    "find shared -name '*.asm' -exec touch -d '1 hour ago' {} +" sh-ok
    "pre" "--json" doctor-cmd "L2_CACHE_DIR" "shared" scratch-path cmd_env seen
    code 1 assert=
    "ok" "/shared/l2s, 6 files, " says
    "wrong" "L2_CACHE_DIR: 2 files are damaged -> rm -r " says
    "wrong" "/2x2.asm" says "wrong" "/3x3.manifest" says "wrong" "1x1" says-not
    "note" "L2_CACHE_DIR: 1 file is not of the cache -> rm -r '" says
    "note" "l2: 1 file that L2 did not make, " says
    "note" "-> rm -r ~/.cache/l2/old.pack" says
    "ok" "l2/run: ~/.cache/l2/run, " says
    "ok" "limit: 0 bytes in 0 entries of at most 512 MB (L2_CACHE_MAX_MB)" says
    # (it only looked)
    "test -e shared/l2s/2x2.asm && test -e home/.cache/l2/old.pack && test -z \"$(ls tmp)\"" sh-ok
end

test "what tools left behind"
    "pre" "abc123" make-tree
    # (a process that has ended, one that goes on: this one)
    "sh -c 'echo $$ > pid'" sh-ok
    getpid "cd tmp && P=$(cat ../pid) && mkdir l2fuzz0123456789ab lev-run-$P l2fuzz-mine lev-run-%d && echo 12345 > lev-run-$P/x && touch -d '3 hours ago' l2fuzz0123456789ab l2fuzz-mine" sprintf sh-ok
    # (relative: a socket's path has at most 107 bytes)
    "run" scratch-path chdir 0 assert=
    "../pid" file_read assert-true trim "l2-live-" 2swap str_cat 1 unix_listen as Fd close ignore
    getpid "l2-live-%d" sprintf 1 unix_listen let mine in
        scratch chdir 0 assert=
        doctor
        code 0 assert=
        # (/tmp is looked through too, and may have others)
        "note" " left by l2 fuzz, " says
        "note" " old -> l2 clean --leftovers" says
        "note" " left by lev, " says
        # (not this process's)
        "note" "l2-live-#: 1 socket of --live programs that were killed -> l2 clean --leftovers" says
        "test -d tmp/l2fuzz0123456789ab" sh-ok
        mine as Fd close ignore
    end
end

test "a server of l2 mux that was killed: its socket"
    "pre" "abc123" make-tree
    # (relative: a socket's path has at most 107 bytes)
    "work" scratch-path chdir 0 assert=
    syscall.geteuid "../mux/l2mux-%d" sprintf let d:str in
        d mkdir_p 0 assert=
        d "gone" path_join 1 unix_listen as Fd close ignore
        d "there" path_join 1 unix_listen let fd in
            "pre" "--json" doctor-cmd "L2MUX_TMPDIR" "../mux" cmd_env seen
            "ok" "l2 mux: 1 server runs" says
            "note" "l2 mux: 1 socket of a server that was killed -> l2 clean --leftovers" says
            "note" "/there" says-not
            fd as Fd close ignore
        end
    end
end

test "this repository"
    doctor-exe cmd_new "--json" cmd_arg "--root" cmd_arg "" root-path cmd_arg scratch cmd_cwd
    "HOME" scratch cmd_env "XDG_CACHE_HOME" cmd_unset_env "L2_CACHE_DIR" cmd_unset_env 60000 cmd_timeout seen
    g_json @ "l2" json_get dup if json_str "l2 " starts_with? assert-true else drop out fail-test end
end

test "its options"
    doctor-exe cmd_new "--help" cmd_arg run ok
    out "--json" assert-contains out "It only looks" assert-contains
    doctor-exe cmd_new "--jsn" cmd_arg run code 2 assert= err "jsn" assert-contains
    doctor-exe cmd_new "--root" cmd_arg scratch cmd_arg run code 2 assert= err "is no installation of L2" assert-contains
end
