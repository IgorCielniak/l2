import stdlib/stdlib.sl
import stdlib/mem.sl
import stdlib/process.sl

# The exit code a shell reports for a wait4 status: the child's exit code,
# or 128 + the signal number when a signal ended it.
[* | status:int] -> [* | exit_code:int]
word sh-exit-code
    dup 128 %
    dup 0 != if
        nip 128 +
    else
        drop 256 /
    end
end

# Run `cmd` with /bin/sh -c in the caller's environment and wait for it.
# Returns the command's exit code (128 + the signal number when a signal
# ended it), or a negative errno when the fork fails.
[*, cmd_addr:ptr | cmd_len:int] -> [* | exit_code:int]
word sh run_shell end
