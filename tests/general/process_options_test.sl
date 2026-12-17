import stdlib.sl
import strbuf.sl
import process.sl

# process.sl's command options: environment changes, a working directory,
# stdin text and a time limit.

word sp 32 putc end
word show_out rot rot 2dup write_buf str_free puti cr end
word main
  "sh" cmd_new "-c" cmd_arg "echo $FOO-$HOME-$BAR; pwd; cat" cmd_arg
  "FOO" "foo1" cmd_env "FOO" "foo2" cmd_env "HOME" cmd_unset_env "BAR" "b" cmd_env
  "/tmp" cmd_cwd "input text" cmd_stdin
  dup cmd_output show_out
  dup cmd_run puti cr
  cmd_free
  "sleep" cmd_new "5" cmd_arg 200 cmd_timeout
  dup cmd_run puti sp dup cmd_output show_out
  dup cmd_capture puti sp str_free str_free cr
  cmd_free
  "true" cmd_new "/no/such/dir" cmd_cwd dup cmd_run puti cr cmd_free
  "sh" cmd_new "-c" cmd_arg "exit 3" cmd_arg 5000 cmd_timeout dup cmd_run puti cr cmd_free
  0
end
