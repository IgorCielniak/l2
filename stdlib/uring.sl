# uring - Linux's io_uring: system calls put in a queue and carried out while
# the program goes on
#
#   256 uring_new                              # ring (or a negative errno)
#   dup uring_sqe                              # an empty entry of its queue
#   dup IORING_OP_READ fd buf len 0 uring_op!  # what the kernel is to do
#   7 uring_data!                              # what tells its completion apart
#   dup 1 -1 uring_wait drop                   # hand over, wait for one completion
#   dup uring_cqe                              # it (0: none is there)
#   dup uring_res puti cr                      # read's result
#   drop dup uring_seen                        # its place may be used again
#   uring_free
#
# This is the thin layer: the two queues and the system calls, as the kernel
# has them (io_uring_setup(2), io_uring_enter(2), io_uring_register(2)).  For
# tasks that read and write through a ring there is async_uring.sl.
#
# The kernel may refuse: it is older than 5.11, the administrator has turned
# io_uring off (/proc/sys/kernel/io_uring_disabled), or a container's seccomp
# filter forbids it.  uring_new then gives a negative errno (-ENOSYS, -EPERM):
# do the same with ordinary calls.  uring_supports? says whether the kernel
# that runs knows an operation.
#
# What an entry points at (a buffer, a path, a time) has to stay where it is
# until the completion has come, also after the operation was cancelled: the
# kernel may write to a buffer until then.
#
# Threads: one thread uses a ring, the one that made it.  fork: the child does
# not have the ring (uring_live? is 0 there, and no other word may be used but
# uring_free); what the parent had under way stays the parent's.
#
# Errors are negative errnos, also those of an operation (uring_res).

import stdlib.sl
import linux.sl
import errno.sl

# Operations (IORING_OP_), as the kernel's <linux/io_uring.h> numbers them.
const IORING_OP_NOP 0
const IORING_OP_FSYNC 3
const IORING_OP_POLL_ADD 6
const IORING_OP_POLL_REMOVE 7
const IORING_OP_TIMEOUT 11
const IORING_OP_TIMEOUT_REMOVE 12
const IORING_OP_ACCEPT 13
const IORING_OP_ASYNC_CANCEL 14
const IORING_OP_LINK_TIMEOUT 15
const IORING_OP_CONNECT 16
const IORING_OP_OPENAT 18
const IORING_OP_CLOSE 19
const IORING_OP_STATX 21
const IORING_OP_READ 22
const IORING_OP_WRITE 23
const IORING_OP_SEND 26
const IORING_OP_RECV 27
const IORING_OP_RENAMEAT 35
const IORING_OP_UNLINKAT 36
const IORING_OP_MKDIRAT 37

# Flags of an entry (uring_flags!).
const IOSQE_IO_DRAIN 2          # begins when all before it have ended
const IOSQE_IO_LINK 4           # the next entry begins when this one has succeeded
const IOSQE_ASYNC 16            # by a kernel thread, without a try at once
const IOSQE_BUFFER_SELECT 32
const IOSQE_CQE_SKIP_SUCCESS 64

# Flags of a completion (uring_cqe_flags).
const IORING_CQE_F_BUFFER 1     # the upper 16 bits are the buffer's number
const IORING_CQE_F_MORE 2       # the same entry gives more completions

const IORING_ACCEPT_MULTISHOT 1
const IORING_RECV_MULTISHOT 2
const IORING_ASYNC_CANCEL_ALL 1
const IORING_ASYNC_CANCEL_FD 2
const IORING_ASYNC_CANCEL_ANY 4
const IORING_FSYNC_DATASYNC 1

# What io_uring_setup can be asked for, the newest first: with
# SINGLE_ISSUER and DEFER_TASKRUN (6.1) the kernel does its part of the work
# in uring_wait alone and not whenever it interrupts the program.
const __UR_SUBMIT_ALL 0x80
const __UR_COOP 0x100
const __UR_SINGLE 0x1000
const __UR_DEFER 0x2000
# SINGLE_MMAP, NODROP, EXT_ARG: Linux 5.11
const __UR_NEEDED 0x103

const URING_SQE_SIZE 64
const URING_CQE_SIZE 16

# A ring.  It is in pages of its own that fork gives the child as zeros.
struct Uring
    field fd Fd                 # its descriptor
    field map ptr               # the two queues' memory
    field map_len int
    field sqes ptr              # the entries
    field sqes_len int
    field sq_head ptr           # what the kernel has taken so far
    field sq_tail ptr           # what it may take
    field sq_flags ptr
    field sq_mask int
    field sq_room int           # how many entries there are
    field tail int              # what was given out by uring_sqe
    field sent int              # what the kernel was told of
    field cq_head ptr
    field cq_tail ptr
    field cq_mask int
    field cqes ptr
    field setup_flags int       # what io_uring_setup was asked for
    field features int          # what it answered (IORING_FEAT_)
    field arg 24                # io_uring_enter's argument for a time limit
    field time 16               # the limit
    field known 32              # a bit for each operation the kernel knows
end

const __UR_PAGE 4096

#__ur_known [* | r:Uring] -> [*]
# Asks which operations the kernel knows.
word __ur_known
    let r:Uring in
        # (a struct io_uring_probe with 256 operations, 8 bytes each)
        2064 map_alloc let p in
            r.fd@ 8 p 256 syscall.io_uring_register 0 >= if
                p 1 + u8@ 256 min for i in
                    p 16 + i 8 * + 2 + u16@ 1 band if
                        r.known.addr i 8 / + dup u8@ 1 i 7 band shl bor u8!
                    end
                end
            end
            p 2064 map_free
        end
    end
end

#__ur_map [*, r:Uring | p:ptr] -> [* | res]
# The queues of a new ring mapped, by the offsets in p.
word __ur_map
    let r:Uring p in
        p 20 + u32@ r.features!
        r.features@ __UR_NEEDED band __UR_NEEDED != if ENOSYS neg ret end
        p 64 + u32@ p u32@ 4 * + p 100 + u32@ p 4 + u32@ URING_CQE_SIZE * + max r.map_len!
        # (shared, and its pages there at once)
        0 r.map_len@ 3 0x8001 r.fd@ 0 mmap dup 0 < if ret end
        r.map!
        p u32@ URING_SQE_SIZE * r.sqes_len!
        0 r.sqes_len@ 3 0x8001 r.fd@ 0x10000000 mmap dup 0 < if ret end
        r.sqes!
        # (a child of fork must not write in them)
        r.map@ r.map_len@ 10 syscall.madvise drop
        r.sqes@ r.sqes_len@ 10 syscall.madvise drop
        r.map@ let m in
            m p 40 + u32@ + r.sq_head!
            m p 44 + u32@ + r.sq_tail!
            m p 48 + u32@ + u32@ r.sq_mask!
            m p 56 + u32@ + r.sq_flags!
            p u32@ r.sq_room!
            # (entry i of the queue is entry i of the array, always)
            p u32@ for i in m p 64 + u32@ + i 4 * + i u32! end
            m p 80 + u32@ + r.cq_head!
            m p 84 + u32@ + r.cq_tail!
            m p 88 + u32@ + u32@ r.cq_mask!
            m p 100 + u32@ + r.cqes!
        end
        0
    end
end

#__ur_setup [*, r:Uring, p:ptr, entries:int | flags:int] -> [* | res]
# io_uring_setup with these flags.
word __ur_setup
    let r:Uring p entries flags in
        p 120 memzero
        # (CLAMP: at most as many as the kernel allows; a completion queue of 4
        # times the entries, as operations stay under way)
        p 8 + flags 0x18 bor u32!
        p 4 + entries 4 * u32!
        entries p syscall.io_uring_setup
        dup 0 >= if dup r.fd! flags r.setup_flags! end
    end
end

#uring_free [* | r:Uring] -> [*]
# Ends the ring: what is under way is cancelled, and waited for by the kernel
# (after it, no buffer is written to any more).  In a child of fork it frees
# the child's part.
word uring_free
    let r:Uring in
        r.map@ if r.map@ r.map_len@ munmap drop end
        r.sqes@ if r.sqes@ r.sqes_len@ munmap drop end
        r.fd@ if r.fd@ close ignore end
        r __UR_PAGE munmap drop
    end
end

#uring_new [* | entries:int] -> [* | own r:Uring] || [* | neg_errno:int]
# A ring with room for that many operations to hand over at once (rounded up
# to a power of 2; 4 times as many can be under way), or a negative errno where
# the kernel refuses it.
word uring_new
    0 __UR_PAGE 3 0x22 -1 0 mmap dup 0 < if nip ret end
    dup __UR_PAGE 18 syscall.madvise drop       # MADV_WIPEONFORK
    let entries r:Uring in
        120 map_alloc let p in
            r p entries __UR_SUBMIT_ALL __UR_COOP bor __UR_SINGLE bor __UR_DEFER bor __ur_setup
            dup EINVAL neg == if drop r p entries __UR_SUBMIT_ALL __UR_COOP bor __ur_setup end
            dup EINVAL neg == if drop r p entries 0 __ur_setup end
            dup 0 >= if drop r p __ur_map end
            p 120 map_free
        end
        dup 0 < if r uring_free ret end
        drop
        r __ur_known
        r
    end
end
must-use

#uring_live? [* | r:Uring] -> [* | flag:flag]
# 0 in a child of fork: the ring is its parent's.
word uring_live? let r:Uring in r.fd@ 0 != end end

#uring_supports? [*, r:Uring | op:int] -> [* | flag:flag]
# Whether the kernel knows the operation (IORING_OP_...).
word uring_supports?
    let r:Uring op in op 256 u< if r.known.addr op 8 / + u8@ op 7 band shr 1 band else 0 end end
end

# ── Handing over ─────────────────────────────────────────────

#uring_pending [* | r:Uring] -> [* | n:int]
# How many entries were filled in and not handed over yet.
word uring_pending let r:Uring in r.tail@ r.sent@ - end end

#__ur_enter [*, r:Uring, least:int, flags:int, arg:ptr | arg_len:int] -> [* | res:int]
# io_uring_enter, with all that was filled in.
word __ur_enter
    let r:Uring least flags arg arg_len in
        r.sq_tail@ r.tail@ u32!
        r.fd@ r uring_pending least flags arg arg_len syscall.io_uring_enter
        # (what it has taken is what its head says, with an error too)
        r.tail@ r.tail@ r.sq_head@ u32@ - 4294967295 band - r.sent!
    end
end

#uring_submit [* | r:Uring] -> [* | res:int]
# Hands the filled entries over without waiting: 0 or more, or a negative
# errno (-EBUSY: completions have to be taken first).
word uring_submit
    let r:Uring in r uring_pending if r 0 0 0 0 __ur_enter else 0 end end
end

#uring_sqe [* | r:Uring] -> [* | sqe:ptr]
# The next empty entry, all zeros: fill it with uring_op! and the words after
# it.  When all are filled, they are handed over first; 0 when the kernel takes
# none now (take completions, then ask again).
word uring_sqe
    let r:Uring in
        r uring_pending r.sq_room@ >= if
            r uring_submit drop
            r uring_pending r.sq_room@ >= if 0 ret end
        end
        r.tail@ let t in
            t 1 + r.tail!
            r.sqes@ t r.sq_mask@ band URING_SQE_SIZE * + dup URING_SQE_SIZE memzero
        end
    end
end

#uring_op! [*, sqe:ptr, op:int, fd:any, addr:any, len:int | offset:any] -> [*]
# Fills in an entry: the operation and its four arguments (what each is, says
# io_uring_enter(2) for the operation).
word uring_op!
    let e op fd addr len offset in
        e op u8!
        e 4 + fd u32!
        e 8 + offset !
        e 16 + addr !
        e 24 + len u32!
    end
end

#uring_data! [*, sqe:ptr | data] -> [*]
# The cell its completion brings back.
word uring_data! swap 32 + swap ! end

#uring_flags! [*, sqe:ptr | flags:int] -> [*]
# The entry's own flags (IOSQE_...).
word uring_flags! swap 1 + swap u8! end

#uring_op_flags! [*, sqe:ptr | flags:int] -> [*]
# The operation's flags: accept's, open's, recv's, poll's events, ...
word uring_op_flags! swap 28 + swap u32! end

#uring_ioprio! [*, sqe:ptr | flags:int] -> [*]
# IORING_ACCEPT_MULTISHOT, IORING_RECV_MULTISHOT.
word uring_ioprio! swap 2 + swap u16! end

# ── Completions ──────────────────────────────────────────────

#uring_cqe [* | r:Uring] -> [* | cqe:ptr]
# The oldest completion not seen yet, or 0.
word uring_cqe
    let r:Uring in
        r.cq_head@ u32@ let h in
            h r.cq_tail@ u32@ == if 0 ret end
            r.cqes@ h r.cq_mask@ band URING_CQE_SIZE * +
        end
    end
end

#uring_seen [* | r:Uring] -> [*]
# Done with the completion uring_cqe gave: read it before.
word uring_seen let r:Uring in r.cq_head@ dup u32@ 1 + u32! end end

#uring_data [* | cqe:ptr] -> [* | data]
# The cell of uring_data!.
word uring_data @ end

#uring_res [* | cqe:ptr] -> [* | res:int]
# The operation's result, as the system call's: a negative errno for an error.
word uring_res 8 + i32@ end

#uring_cqe_flags [* | cqe:ptr] -> [* | flags:int]
# IORING_CQE_F_MORE and the like.
word uring_cqe_flags 12 + u32@ end

#uring_ready [* | r:Uring] -> [* | n:int]
# How many completions wait to be taken.
word uring_ready let r:Uring in r.cq_tail@ u32@ r.cq_head@ u32@ - 4294967295 band end end

#uring_wait [*, r:Uring, least:int | timeout_ms:int] -> [* | res:int]
# Hands over what is filled in and waits until `least` completions are there,
# for timeout_ms at most (-1: no limit).  0 or more, or a negative errno:
# -ETIME when the time ran out, -EINTR for a signal, -EBUSY when completions
# have to be taken first.  With `least` 0 it brings those that are ready.
word uring_wait
    let r:Uring least ms in
        ms 0 < least 0 == or if r least 1 0 0 __ur_enter ret end
        r.time.addr ms 1000 / ! r.time.addr 8 + ms 1000 % 1000000 * !
        r.arg.addr 16 + r.time.addr !
        r least 9 r.arg.addr 24 __ur_enter
    end
end
