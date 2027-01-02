# A child of fork uses the heap while threads of its parent do: it has only the
# thread that called fork, and no lock of the others is left to it.
import stdlib.sl
import process.sl
import threads.sl
import atomic.sl
import hma.sl

global finished

# (allocations of many sizes, until main is done)
[* | k:int] -> [*]
word busy
    let k in
        while finished atomic_load 0 == do
            k 7 * 13 + 1000 % k!
            k 8 + halloc let p in p k ! p @ k != if "another thread's block" puts end p hfree end
        end
    end
end

# In the child: a hundred blocks; its exit code.
[*] -> [* | code:int]
word used
    0 let bad in
        100 for i in i 16 * 8 + halloc let p in p i ! p @ i != if 1 bad! end p hfree end end
        bad if 1 else 7 end
    end
end

word main
    finished 0 atomic_store
    3 for i in &busy i thread_spawn ignore end
    0 let good in
        60 for
            fork ignore let pid in
                pid 0 == if used syscall.exit_group drop end
                # (a child that waits for a lock forever is ended)
                -1 let status in
                    5000 for
                        pid WNOHANG waitpid ignore let got s in got if s status! break end end
                        1000000 sleep_ns
                    end
                    status 0 < if pid SIGKILL kill ignore pid 0 waitpid ignore 2drop "a child waits for a lock" puts 1 exit_process end
                    status exit_code 7 == if 1 good+! end
                end
            end
        end
        finished 1 atomic_store
        3 for dup thread_join drop thread_free end
        good puti " of 60" puts
    end
    0
end
