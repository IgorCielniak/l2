# tools_support - what the suites of the compiler's command-line tools
# share (test_build_cache.sl, test_cli_tools.sl, test_ct_tools.sl, ...),
# over support.sl: the compiler under test and other programs run in the
# test's scratch directory, a run that must have succeeded, the build
# cache's "cache hit" line, and file times and links set as the tests need.
#
#   import ./tools_support.sl
#
#   test "builds"
#       "p.sl" "import stdlib.sl\nword main 7 puti cr 0 end\n" write-scratch 2drop
#       "p.sl --no-cache -o p" comp ok
#       "p" exe-out "7\n" assert-str=
#   end

import ./support.sl

#comp-cmd [*, args | args_len] -> [* | cmd]
# The compiler under test run in the scratch directory with the arguments
# (split at spaces), not yet run: give it more (cmd_arg, cmd_env) first.
word comp-cmd
    let a an in scratch l2s-in a an args end
end

#comp [*, args | args_len] -> [*]
# Runs the compiler under test in the scratch directory with the
# arguments (split at spaces): code, out and err give what it did.
word comp comp-cmd run end

#prog [*, path | path_len] -> [* | cmd]
# The program at PATH (relative to the scratch directory unless absolute),
# run in the scratch directory, with NO_COLOR=1.
word prog
    2dup "/" starts_with? not if scratch-path end
    cmd_new scratch cmd_cwd "NO_COLOR" "1" cmd_env
end

#sh [*, script | script_len] -> [*]
# Runs the shell command (sh -c) in the scratch directory: code, out and
# err give what it did.
word sh
    let s sn in
        "sh" cmd_new "-c" cmd_arg s sn cmd_arg scratch cmd_cwd run
    end
end

#sh-ok [*, script | script_len] -> [*]
# sh, which must succeed (the test fails with its report otherwise).
word sh-ok
    2dup sh
    code 0 != if "`" 2swap str_cat "` failed:\n" str_cat report str_cat fail-test else 2drop end
end

#ok [*] -> [*]
# The last run exited with status 0; else the test fails, showing the
# run's report (its status, stdout and stderr).
word ok
    code 0 != if "the command failed:\n" report str_cat fail-test end
end

#exe-out [*, path | path_len] -> [*, addr | len]
# Runs the program at PATH (prog): its stdout.
word exe-out prog run out end

#hit? [*] -> [* | flag]
# Whether the last run's output says it used the build cache ("cache hit
# for").
word hit? out+err "cache hit for" contains? end

#v1-hit? [*] -> [* | flag]
# Whether the last run's stdout has -v 1's "[v1] cache hit" line.
word v1-hit? out "[v1] cache hit" contains? end

#set-mtime [*, path, path_len | seconds] -> [*]
# Sets the file's access and modification times to SECONDS since 1970
# (touch -d @SECONDS).
word set-mtime
    let p pn s in
        "touch -d @" s int>s str_cat " '" str_cat p pn str_cat "'" str_cat sh-ok
    end
end

#symlink [*, target, target_len, link | link_len] -> [*]
# Makes LINK (in the scratch directory unless absolute) a symbolic link
# to TARGET, replacing what LINK was (ln -sfn).
word symlink
    let t tn l ln in
        "ln -sfn '" t tn str_cat "' '" str_cat l ln str_cat "'" str_cat sh-ok
    end
end

#mkdir-scratch [*, name | name_len] -> [*, addr | len]
# Makes the directory NAME (and its parents) in the scratch directory:
# its absolute path.
word mkdir-scratch
    scratch-path 2dup mkdir_p 0 < if "cannot make a scratch directory" fail-test end
end

#strlist-show [* | sl] -> [*, addr | len]
# The list's strings, a line each (a new string).
word strlist-show
    let sl in
        64 strbuf_new sl strlist_len for i in sl i strlist_get strbuf_append '\n' strbuf_append_char end strbuf_detach
    end
end

#+flag [*, addr, len | flag] -> [*, addr | len]
# The string with "1" or "0" after it for the flag (a new string), to
# compare a run of results at once ("0011").
word +flag if "1" else "0" end str_cat end
