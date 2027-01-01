import stdlib.sl
import process.sl
import threads.sl

# process_late and process_waits?: a process that works is told from one that
# waits, also when a thread or a child does it, on a machine as busy as it may
# be.

word spin begin again end
word nap drop 60000 sleep_ms 0 end

# A process that ends with its parent at the latest.
[* | q:Quot] -> [* | pid:any]
word child
    getpid let q parent in
        fork if "no fork" die end let pid in
            pid 0 == if
                1 SIGKILL 0 0 0 syscall.prctl drop       # PR_SET_PDEATHSIG
                getppid parent == if q qcall end 0 exit
            end
            pid
        end
    end
end

[* | pid:Pid] -> [*]
word end-child let pid in pid SIGKILL kill ignore pid wait_code ignore end end

# Prints why the process has had its time.
[*, name:ptr, len:int | pid:Pid] -> [*]
word look
    monotonic_ns let name:str pid start in
        begin
            pid 100 start process_late
            let why ms in
                why if name write_buf " " write_buf why puti cr break end
                ms sleep_ms
            end
        again
        pid end-child
    end
end

word main
    "works" q( spin ) child look
    "sleeps" q( 60000 sleep_ms ) child look
    "sleeps again and again" q( begin 20 sleep_ms again ) child look
    "a thread works" q( &spin 0 thread_spawn ignore drop 60000 sleep_ms ) child look
    "a thread sleeps" q( &nap 0 thread_spawn ignore drop 60000 sleep_ms ) child look
    "a child sleeps" q( q( 10000 sleep_ms ) child wait_code ignore ) child look
    "a child has ended" q( q( 0 drop ) child ignore 60000 sleep_ms ) child look
    # (a child that works: the process does not wait)
    q( q( spin ) child wait_code ignore ) child
    let pid in "a child works, waits: " write_buf pid process_waits? puti cr pid end-child end
    0
end
