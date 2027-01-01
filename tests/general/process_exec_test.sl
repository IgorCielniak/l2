import stdlib.sl
import process.sl

# cmd_spawn_fds: a command's stdout and stderr to a pipe, its stdin the
# program's.  cmd_exec: a program that is not found gives -2 and the
# program goes on; one that is replaces it, in the command's directory and
# environment.

word spawn_to_pipe
  open_pipe ignore
  let rfd wfd in
    "sh" cmd_new "-c" cmd_arg "echo out; echo err >&2; exit 5" cmd_arg
    dup -1 wfd wfd cmd_spawn_fds ignore
    swap cmd_free
    wfd close ignore
    rfd fd_read_all ignore 2dup write_buf str_free
    rfd close ignore
    wait_code puti cr
  end
end

word main
  spawn_to_pipe
  "no-such-program-l2" cmd_new cmd_exec as int puti cr
  "sh" cmd_new "-c" cmd_arg "echo $FOO; pwd; exit 4" cmd_arg "FOO" "foo" cmd_env "/tmp" cmd_cwd
  cmd_exec
  "not replaced " puts as int puti cr
  1
end
