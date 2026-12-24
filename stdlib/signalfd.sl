# signalfd - signals read from a descriptor
#
#   SIGINT signalfd_new                  # fd: SIGINT is blocked, and read here
#   dup POLLIN -1 wait_fd drop           # (poll.sl) wait for one
#   dup signalfd_read                    # 2 (SIGINT)
#   close drop  SIGINT sig_unblock drop
#
# A blocked signal is not delivered: it waits, and a signalfd made for it
# becomes readable.  sig_block and sig_unblock change the calling
# thread's mask (block a signal before starting threads, so none of them
# takes it).  The signal numbers are in process.sl (SIGINT, SIGTERM, ...).
# Errors are negative errnos.

import stdlib.sl
import linux.sl

const SFD_NONBLOCK 2048
const SFD_CLOEXEC 524288
const SIG_BLOCK 0
const SIG_UNBLOCK 1
const SIG_SETMASK 2

#__sig_mask [*, how:int | sig:int] -> [* | res:int]
word __sig_mask
    1 swap 1 - shl
    with how m in how @ m 0 8 syscall.rt_sigprocmask end
end

#sig_block [* | sig:int] -> [* | res:int]
# Blocks the signal (it waits instead of being delivered): 0 or a negative
# errno.
word sig_block SIG_BLOCK swap __sig_mask end
must-use

#sig_unblock [* | sig:int] -> [* | res:int]
# Unblocks the signal: one that waits is delivered now.
word sig_unblock SIG_UNBLOCK swap __sig_mask end

#sig_blocked? [* | sig:int] -> [* | flag:flag]
# 1 when the calling thread blocks the signal.
word sig_blocked?
    0 with sig m in
        SIG_BLOCK 0 m 8 syscall.rt_sigprocmask drop
        m @ sig @ 1 - shr 1 band
    end
end

#signalfd_new [* | sig:int] -> [* | fd:Fd]
# Blocks the signal and gives a descriptor (nonblocking, close-on-exec)
# that is readable while one waits, or a negative errno.
word signalfd_new
    dup sig_block dup 0 < if nip as Fd ret end drop
    1 swap 1 - shl
    with m in -1 m 8 SFD_NONBLOCK SFD_CLOEXEC bor syscall.signalfd4 end
end
must-use

#signalfd_read [* | fd:Fd] -> [* | sig:int]
# The next waiting signal, read (and so no longer waiting): its number, 0
# when none waits, or a negative errno.
word signalfd_read
    tls TLS_SIGINFO2 +
    let fd buf in
        fd buf 128 syscall.read
        dup -11 == if drop 0 ret end
        ?ret
        drop buf u32@
    end
end
