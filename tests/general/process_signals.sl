import stdlib.sl
import gvars.sl
import process.sl

# Signal handlers written in L2 (callback words installed with
# signal_handle), ignoring and restoring signals, a child ended by a
# signal it does not handle, and invalid requests.

global hits
global last

#on_signal [* | sig] -> [*]
word on_signal
    last swap !
    hits @ 1 + hits swap !
end
callback void on_signal(int sig)

word main
    SIGUSR1 on_signal.cb signal_handle puti cr
    SIGUSR2 on_signal.cb signal_handle puti cr
    SIGUSR1 raise puti cr
    hits @ puti 32 putc last @ puti cr
    SIGUSR2 raise drop
    hits @ puti 32 putc last @ puti cr

    # ignored: nothing happens
    SIGUSR1 signal_ignore puti cr
    SIGUSR1 raise drop
    hits @ puti cr

    # the default action ends the process: try it in a child
    SIGUSR1 signal_default puti cr
    fork dup 0 == if drop SIGUSR1 raise drop 0 exit end
    wait_code puti cr

    # a handler is kept across fork
    fork dup 0 == if drop SIGUSR2 raise drop hits @ exit end
    wait_code puti cr

    99 signal_ignore puti cr
    SIGKILL signal_ignore puti cr
    getpid 0 kill puti cr
    0
end
