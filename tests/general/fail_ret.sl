# fail-ret: a word left with an error, whatever its place; without
# on_failure.sl too (tests/general/on_failure.sl has it with one).
import stdlib.sl
import errno.sl

#open_it [* | n:int] -> [*, x:int | res:int]
word open_it
    let n in
        n 0 == if 0 ENOENT fail-ret end
        n 1 == if 7 -5 fail-ret end
        n 2 == if 0 0 fail-ret end
        n 0
    end
end

# The word's other way out leaves its value: nothing after fail-ret is asked for.
#chosen [* | n:int] -> [* | res:int]
word chosen dup 5 < if 10 * else drop EPERM fail-ret end end

# In loops and frames: their cells are dropped.
#deep [* | n:int] -> [* | res:int]
word deep
    with n in
        defer "left" puts end
        3 for i in
            2 for k in
                i 10 * k + n @ == if ENOSPC fail-ret end
            end
        end
    end
    0
end

#passed [* | fd:Fd] -> [* | fd:Fd]
word passed dup 0 < if fail-ret end end

# At compile time.
#ct-half [* | n] -> [* | res]
word ct-half dup 2 % if drop EINVAL fail-ret end 2 / end
compile-only
word ct-check
    8 ct-half 4 == 7 ct-half -22 == and not if "fail-ret at compile time" ct-parser-error end
end
compile-only
compile-time ct-check

word main
    4 for i in i open_it puti " " write_buf puti cr end
    3 chosen puti cr 9 chosen puti cr
    11 deep puti cr 5 deep puti cr
    -9 as Fd passed as int puti cr 3 as Fd passed as int puti cr
    0
end
