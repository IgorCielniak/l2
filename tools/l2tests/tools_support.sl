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

# The compiler under test run in the scratch directory with the arguments
# (split at spaces), not yet run: give it more (cmd_arg, cmd_env) first.
[*, args:ptr | args_len:int] -> [* | cmd:ptr]
word comp-cmd
    let a an in scratch l2s-in a an args end
end

# Runs the compiler under test in the scratch directory with the
# arguments (split at spaces): code, out and err give what it did.
[*, args:ptr | args_len:int] -> [*]
word comp comp-cmd run end

# The program at PATH (relative to the scratch directory unless absolute),
# run in the scratch directory, with NO_COLOR=1.
[*, path:ptr | path_len:int] -> [* | cmd:ptr]
word prog
    2dup "/" starts_with? not if scratch-path end
    cmd_new scratch cmd_cwd "NO_COLOR" "1" cmd_env
end

# Runs the shell command (sh -c) in the scratch directory: code, out and
# err give what it did.
[*, script:ptr | script_len:int] -> [*]
word sh
    let s sn in
        "sh" cmd_new "-c" cmd_arg s sn cmd_arg scratch cmd_cwd run
    end
end

# sh, which must succeed (the test fails with its report otherwise).
[*, script:ptr | script_len:int] -> [*]
word sh-ok
    2dup sh
    code 0 != if "`" 2swap str_cat "` failed:\n" str_cat report str_cat fail-test else 2drop end
end

# The last run exited with status 0; else the test fails, showing the
# run's report (its status, stdout and stderr).
[*] -> [*]
word ok
    code 0 != if "the command failed:\n" report str_cat fail-test end
end

# Runs the program at PATH (prog): its stdout.
[*, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word exe-out prog run out end

# Whether the last run's output says it used the build cache ("cache hit
# for").
[*] -> [* | bool]
word hit? out+err "cache hit for" contains? end

# Whether the last run's stdout has -v 1's "[v1] cache hit" line.
[*] -> [* | bool]
word v1-hit? out "[v1] cache hit" contains? end

# Sets the file's access and modification times to SECONDS since 1970
# (touch -d @SECONDS).
[*, path:ptr, path_len:int | seconds:int] -> [*]
word set-mtime
    let p pn s in
        "touch -d @" s int>s str_cat " '" str_cat p pn str_cat "'" str_cat sh-ok
    end
end

# Makes LINK (in the scratch directory unless absolute) a symbolic link
# to TARGET, replacing what LINK was (ln -sfn).
[*, target:ptr, target_len:int, link:ptr | link_len:int] -> [*]
word symlink
    let t tn l ln in
        "ln -sfn '" t tn str_cat "' '" str_cat l ln str_cat "'" str_cat sh-ok
    end
end

# Makes the directory NAME (and its parents) in the scratch directory:
# its absolute path.
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word mkdir-scratch
    scratch-path 2dup mkdir_p 0 < if "cannot make a scratch directory" fail-test end
end

# The list's strings, a line each (a new string).
[* | sl:List(str)] -> [*, addr:ptr | len:int]
word strlist-show
    let sl in
        64 strbuf_new sl strlist_len for i in sl i strlist_get strbuf_append '\n' strbuf_append_char end strbuf_detach
    end
end

# The string with "1" or "0" after it for the flag (a new string), to
# compare a run of results at once ("0011").
[*, addr:ptr, len:int | bool] -> [*, addr:ptr | len:int]
word +flag if "1" else "0" end str_cat end
