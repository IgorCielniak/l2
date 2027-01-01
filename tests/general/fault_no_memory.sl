# signal_handle_fault gives a negative errno when there is no memory for
# its stacks (setrlimit(RLIMIT_AS): nothing more can be mapped).
import stdlib.sl
import lang/gvars.sl
import core/linux.sl
import process.sl
import fault.sl

sized_global limit 16

[* | sig:any] -> [*]
word on-fault drop 3 exit end
callback void on-fault(int sig)

word main
    limit 65536 !  limit 8 + 65536 !
    9 limit syscall.setrlimit puti cr
    SIGSEGV on-fault.cb signal_handle_fault as int puti cr
    0
end
