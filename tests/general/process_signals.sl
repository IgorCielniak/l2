import stdlib.sl
import lang/gvars.sl
import process.sl

# Signal handlers written in L2 (callback words installed with
# signal_handle), ignoring and restoring signals, a child ended by a
# signal it does not handle, and invalid requests.

global hits
global last

[* | sig:any] -> [*]
word on_signal
    last!
    1 hits+!
end
callback void on_signal(int sig)

word main
    SIGUSR1 on_signal.cb signal_handle as int puti cr
    SIGUSR2 on_signal.cb signal_handle as int puti cr
    SIGUSR1 raise as int puti cr
    hits @ puti 32 putc last @ puti cr
    SIGUSR2 raise ignore
    hits @ puti 32 putc last @ puti cr

    # ignored: nothing happens
    SIGUSR1 signal_ignore as int puti cr
    SIGUSR1 raise ignore
    hits @ puti cr

    # the default action ends the process: try it in a child
    SIGUSR1 signal_default as int puti cr
    fork if "no fork" die end dup 0 == if drop SIGUSR1 raise ignore 0 exit end
    wait_code puti cr

    # a handler is kept across fork
    fork if "no fork" die end dup 0 == if drop SIGUSR2 raise ignore hits @ exit end
    wait_code puti cr

    99 signal_ignore as int puti cr
    SIGKILL signal_ignore as int puti cr
    getpid 0 kill as int puti cr
    0
end
