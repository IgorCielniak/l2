import stdlib.sl

# io.sl's commented-out arguments on the program's real command line (see
# the meta file): active_argc and active_arg pass over "-/..." and "--/..."
# before a "--"; arg_commented? and arg_comments_out? on their own.

word main
    argc puti " " write_buf active_argc puti cr
    1 while dup active_argc < do dup active_arg write_buf "|" write_buf 1 + end drop cr
    active_argc active_arg nip puti -1 active_arg nip puti cr
    "--/help" arg_commented? puti "-/v" arg_commented? puti "--help" arg_commented? puti
    "-" arg_commented? puti "/x" arg_commented? puti "--" arg_commented? puti cr
    "--/jobs" "--jobs" arg_comments_out? puti "--/jobs=4" "--jobs" arg_comments_out? puti
    "-/j" "-j" arg_comments_out? puti "-/j" "--j" arg_comments_out? puti
    "--/j" "-j" arg_comments_out? puti "--/jobsx" "--jobs" arg_comments_out? puti cr
    0
end
