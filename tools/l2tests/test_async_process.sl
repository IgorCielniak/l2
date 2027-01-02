# async_process.sl: programs that run beside the tasks of async.sl.
#
#   tools/l2tests/run.sh tools/l2tests/test_async_process.sl

import test.sl
import stdlib.sl
import errno.sl
import except.sl
import hma.sl
import str.sl
import strbuf.sl
import process.sl
import taskgroup.sl
import async.sl
import time.sl
import lang/quot.sl
import async_process.sl

[* | text:str] -> [* | cmd:ptr]
word sh let text:str in "sh" cmd_new "-c" cmd_arg text cmd_arg end end

test "what it prints, and its exit code"
    task-group
        "echo one; echo two >&2; exit 3" sh 1000 async_output let out:str code in out "one\n" assert-str= code 3 assert= out str_free end
        "kill -9 $$" sh 1000 async_output let out:str code in out "" assert-str= code 137 assert= out str_free end
        "no such program" cmd_new 1000 async_output let out:str code in out "" assert-str= code 127 assert= out str_free end
        # (more than it may)
        "yes" sh 1000 async_output let out:str code in code E2BIG neg assert= out str_free end
    end
end

test "two at once take as long as one"
    monotonic_ns let began in
        task-group
            4 for q( "sleep 0.3" sh 10 async_output ignore str_free ) task_start end
        end
        monotonic_ns began - 1000000 / 800 assert<
    end
end

test "both ways at once"
    # (more than the pipes hold: it answers while it still reads)
    "0123456789abcdef" 20000 str_repeat let text:str in
        0 let sum in
            task-group
                "cat" sh process_start let p:Process in
                    task-group
                        q( p text | p text process_write drop p process_no_more ) task_start
                        5000 halloc let buf in
                            begin p buf 5000 process_read let n in n 0 == if break end n sum+! end again
                            buf hfree
                        end
                    end
                    p process_wait 0 assert=
                    p process_end
                end
            end
            sum text.len assert=
        end
        text str_free
    end
end

test "line by line"
    task-group
        "echo a; echo; printf 'long%070000d\\n' 7; printf end" sh process_start let p:Process in
            p process_no_more
            p process_line assert-true "a" assert-str=
            p process_line assert-true "" assert-str=
            p process_line assert-true let s:str in s.len 70004 assert= end
            p process_line assert-true "end" assert-str=
            p process_line 0 assert= "" assert-str=
            p process_line 0 assert= 2drop
            p process_end
        end
    end
end

test "one that is left is ended"
    monotonic_ns let began in
        task-group
            "exec sleep 20" sh process_start process_end
        end
        # a task that is cancelled takes its program with it
        try
            200 task-group-ms
                "exec sleep 20" sh 10 async_output ignore str_free
            end 0
        catch err_code end ETIMEDOUT neg assert=
        monotonic_ns began - 1000000 / 3000 assert<
    end
end

test "one that reads no more takes nothing, and ends nobody"
    task-group
        "exec 0<&-; echo closed; exec sleep 20" sh process_start let p:Process in
            p process_line assert-true "closed" assert-str=
            2 for p "hello" process_write 0 assert= end
            p process_end
        end
        # (in the middle of a text)
        "0123456789abcdef" 20000 str_repeat let text:str in
            "head -c 100000 | wc -c" sh process_start let p:Process in
                p text process_write 0 assert=
                p process_line assert-true trim "100000" assert-str=
                p process_end
            end
            text str_free
        end
    end
end

test "one that does not end when asked is killed"
    monotonic_ns let began in
        task-group
            "trap '' TERM; echo on; while :; do sleep 0.1; done" sh process_start let p:Process in
                p process_line assert-true "on" assert-str=
                p process_end
            end
        end
        monotonic_ns began - 1000000 / 8000 assert<
    end
end
