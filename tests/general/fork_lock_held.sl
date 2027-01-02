# fork while this very thread holds the heap's lock, as in the handler of a signal that came in the
# middle of an hfree: it waits for the lock a while, not forever.
import stdlib.sl
import process.sl
import threads.sl
import hma.sl

[* | arg:any] -> [* | n:int]
word nothing drop 0 end

word main
    # (the heap takes its lock once threads run)
    &nothing 0 thread_spawn ignore dup thread_join drop thread_free
    _hma_hold let held in
        fork ignore let pid in
            pid 0 == if 7 syscall.exit_group drop end
            held _hma_release
            pid 0 waitpid ignore nip exit_code puti " from the child" puts
        end
    end
    # (the lock is free again, here and in a child)
    64 halloc hfree
    fork ignore let pid in
        pid 0 == if 64 halloc hfree 8 exit_process end
        pid 0 waitpid ignore nip exit_code puti " from the next" puts
    end
    0
end
