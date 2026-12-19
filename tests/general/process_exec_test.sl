import stdlib.sl
import process.sl

# cmd_exec: a program that is not found gives -2 and the program goes on;
# one that is replaces it, in the command's directory and environment.

word main
  "no-such-program-l2" cmd_new cmd_exec puti cr
  "sh" cmd_new "-c" cmd_arg "echo $FOO; pwd; exit 4" cmd_arg "FOO" "foo" cmd_env "/tmp" cmd_cwd
  cmd_exec
  "not replaced " puts puti cr
  1
end
