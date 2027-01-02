# signalfd - signals read from a descriptor
#
#   SIGINT signalfd_new ignore           # fd: SIGINT is blocked, and read here
#   dup POLLIN -1 wait_fd ignore drop    # (poll.sl) wait for one
#   dup signalfd_read ignore             # 2 (SIGINT)
#   close ignore  SIGINT sig_unblock ignore
#
# A blocked signal is not delivered: it waits, and a signalfd made for it
# becomes readable.  sig_block and sig_unblock change the calling
# thread's mask (block a signal before starting threads, so none of them
# takes it).  The signal numbers are in process.sl (SIGINT, SIGTERM, ...).

import stdlib.sl
import core/linux.sl

const SFD_NONBLOCK 2048
const SFD_CLOEXEC 524288
const SIG_BLOCK 0
const SIG_UNBLOCK 1
const SIG_SETMASK 2

[*, how:int | sig:int] -> [* | err:Err]
word __sig_mask
    1 swap 1 - shl
    let how m in how &m 0 8 syscall.rt_sigprocmask end
end

# Blocks the signal (it waits instead of being delivered).
[* | sig:int] -> [* | err:Err]
word sig_block SIG_BLOCK swap __sig_mask end

# Unblocks the signal: one that waits is delivered now.
[* | sig:int] -> [* | err:Err]
word sig_unblock SIG_UNBLOCK swap __sig_mask end

# 1 when the calling thread blocks the signal.
[* | sig:int] -> [* | bool]
word sig_blocked?
    0 let sig m in
        SIG_BLOCK 0 &m 8 syscall.rt_sigprocmask drop
        m sig 1 - shr 1 band
    end
end

# Blocks the signal and gives a descriptor (nonblocking, close-on-exec)
# that is readable while one waits.
[* | sig:int] -> [*, fd:Fd | err:Err]
word signalfd_new
    dup sig_blocked? over sig_block ?ret
    1 2 pick 1 - shl
    let sig before m in
        -1 &m 8 SFD_NONBLOCK SFD_CLOEXEC bor syscall.signalfd4 checked
        # (a signal that nobody reads is not kept back)
        dup before not and if sig sig_unblock drop end
    end
end

# The next waiting signal, read (and so no longer waiting): its number, 0
# when none waits.
[* | fd:Fd] -> [*, sig:int | err:Err]
word signalfd_read
    tls TLS_SIGINFO2 +
    let fd buf in
        fd buf 128 syscall.read
        dup -11 == if drop 0 0 ret end
        checked ?ret
        drop buf u32@ 0
    end
end
