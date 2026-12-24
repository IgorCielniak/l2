# mem.sl's words no other test calls: memdump (cells in decimal, one per
# line; it leaves the address after them) and memdump_bytes (the same for
# bytes); stack_bounds and stack_soft_limit_bytes (the data stack's range
# and its size; the stack pointer inside it); native_stack_pointer,
# native_stack_soft_limit_bytes, native_stack_bounds_estimate and
# is_native_stack_addr? (relations that hold whatever RLIMIT_STACK is,
# unlimited included: the estimate ends at the stack pointer and starts
# the soft limit below it, or at 0).  No address is printed.
import stdlib.sl
import mem.sl

word dumps
    24 alloc
    with a in
        a @ 7 ! a @ 8 + -1 ! a @ 16 + 1234567890123 !
        a @ 3 memdump a @ 24 + == puti cr
        a @ 0 memdump a @ == puti cr
        "AZ\n" drop 3 memdump_bytes drop
        a @ 2 memdump_bytes a @ 2 + == puti cr
        a @ 24 free
    end
end

word data_stack
    stack_bounds
    with low high in
        low @ high @ < puti 32 putc
        high @ low @ - stack_soft_limit_bytes == puti 32 putc
        get_stack_top dup low @ >= swap high @ <= and puti 32 putc
        get_stack_top is_stack_addr? puti cr
    end
end

word native_stack
    native_stack_soft_limit_bytes
    native_stack_bounds_estimate
    native_stack_pointer
    with limit low high sp in
        # a limit, or none (-1, RLIM_INFINITY)
        limit @ 0 > limit @ -1 == or puti 32 putc
        # the estimate ends at the stack pointer of the call (a few bytes
        # from ours)
        high @ sp @ - abs 64 < puti 32 putc
        limit @ -1 == if low @ 0 == else high @ low @ - limit @ == end puti 32 putc
        # the stack pointer, the frames of the callers and the argument and
        # environment strings count, with a limit or without
        native_stack_pointer is_native_stack_addr? puti 32 putc
        sp @ 1024 + is_native_stack_addr? puti 32 putc
        0 argv@ is_native_stack_addr? puti 32 putc
        envp @ is_native_stack_addr? puti 32 putc
        # an address on the heap never does
        16 alloc dup is_native_stack_addr? puti 16 free
        cr
    end
end

word main dumps data_stack native_stack 0 end
