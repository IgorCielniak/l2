import stdlib.sl
import strbuf.sl
import process.sl
import signalfd.sl

# process.sl's command options: environment changes, a working directory,
# stdin text, a time limit, no signal blocked for it, and cmd_tied.

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

word show_out rot rot 2dup write_buf str_free puti cr end
word main
  "sh" cmd_new "-c" cmd_arg "echo $FOO-$HOME-$BAR; pwd; cat" cmd_arg
  "FOO" "foo1" cmd_env "FOO" "foo2" cmd_env "HOME" cmd_unset_env "BAR" "b" cmd_env
  "/tmp" cmd_cwd "input text" cmd_stdin
  dup cmd_output show_out
  dup cmd_run puti cr
  cmd_free
  "sleep" cmd_new "5" cmd_arg 200 cmd_timeout
  dup cmd_run puti space dup cmd_output show_out
  dup cmd_capture puti space str_free str_free cr
  cmd_free
  "true" cmd_new "/no/such/dir" cmd_cwd dup cmd_run puti cr cmd_free
  "sh" cmd_new "-c" cmd_arg "exit 3" cmd_arg 5000 cmd_timeout dup cmd_run puti cr cmd_free
  # a signal the program has blocked ends a command all the same
  SIGTERM sig_block 0 < if "sig_block failed" puts end
  "sh" cmd_new "-c" cmd_arg "kill -TERM $$; echo still here" cmd_arg dup cmd_run puti cr cmd_free
  SIGTERM sig_unblock ignore
  # cmd_tied: the sleep a child started is killed as the child ends (its
  # end of the pipe closes, long before the sleep would)
  open_pipe ignore
  let r w in
    fork if "no fork" die end dup 0 == if
      drop r close ignore
      "sleep" cmd_new "30" cmd_arg cmd_tied -1 w -1 cmd_spawn_fds either 0 < 1 band exit
    end
    wait_code puti space w close ignore
    8 alloc monotonic_ns
    let buf t0 in
      r buf 1 read either puti space monotonic_ns t0 - 10000000000 < puti cr
      buf 8 free
    end
    r close ignore
  end
  0
end
