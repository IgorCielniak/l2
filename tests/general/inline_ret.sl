# A ret in an inline word leaves that word only, as when it is called: its
# with and let frames and its loops' counters are dropped, its defers and
# arena-scopes run, the caller's stay as they are and the caller goes on.
import stdlib.sl
import arr.sl
import arena.sl
import except.sl

[* | n:int] -> [* | r:int]
inline word cap
    dup 3 > if drop 7 ret end
    1 +
end

# Out of a loop in a let in a let, with a defer in each.
[* | a:int] -> [* | r:int]
inline word deep
    let a in
        defer "A" write_buf end
        0 let b in
            defer "B" write_buf end
            a 10 * b!
            4 for i in
                0 2 range j in
                    defer "j" write_buf end
                    i 2 == if b i + j + ret end
                end
            end
        end
        a 0 > if -1 ret end
        0
    end
end

[*] -> [* | n:int]
inline word count
    0 while dup 9 < do dup 4 == if ret end 1 + end
end

[* | int] -> [* | r:any]
inline word kinds
    match
        [0] => 100
        [1] => count ret
        [2] => 1 2 -5 as Err ?ret 2drop 6
        [5] => 41 0 as Err ?ret
        [3 | 4] => begin 1 if 34 ret end again
        [_] => 3 ret
    end
    1 +
end

# Two inline words deep, a ret in each.
[* | n:int] -> [* | r:int]
inline word twice
    dup 0 == if drop 1000 ret end
    cap cap dup 7 == if ret end
    100 +
end

[* | n:int] -> [* | r:bool]
inline word closed
    let n in
        arena-scope
            n 1 == if arena_current 0 != ret end
        end
        arena_current 0 !=
    end
end

# An error handed on leaves it too, with zeros under the error and its defers run.
[* | n:int] -> [*, r:int, s:int | err:Err]
inline word failing
    let n in
        defer "D" write_buf end
        3 for i in
            i n == if 7 8 9 i 1 + neg as Err ?ret 2drop drop end
            i 1 + n == if n fail-ret end
        end
        n n 1 + 0
    end
end

# Its caller goes on; one that hands the error on itself leaves too.
[* | n:int] -> [* | r:int]
word caller let n in 70 n failing if 2drop else + + end end end
[* | n:int] -> [*, r:int | err:Err]
word passing failing ?ret + 0 end

# The ret of a quotation in it is the quotation's.
[* | n:int] -> [* | r:int]
inline word quoted
    let n in n q( let x in x 2 > if 50 ret end 60 end ) qcall end
    dup 50 == if 1 + ret end
end

[* | int] -> [*]
word frames
    let x in
        5 x let y z in
            defer "u" write_buf cr end
            2 for i in
                9 >r
                x i + cap puti "," write_buf
                x i + deep puti "," write_buf
                r> 9 != if "lost" write_buf end
            end
            y puti z puti x puti
        end
    end
end

# (small: copied into its callers in turn)
word small cap end

# In a defer, a try and a condition.
[* | n:int] -> [*]
word cleanup
    let n in
        defer n cap puti cr end
        try n cap 7 == if 1 throw end "no throw " write_buf catch drop "threw " write_buf end
        n cap 7 == n kinds 3 == or if "yes " write_buf end
        n small n small + puti " " write_buf
    end
end

word main
    1 frames 3 frames
    7 for i in i kinds puti " " write_buf end cr
    0 twice puti " " write_buf 1 twice puti " " write_buf 3 twice puti cr
    0 closed puti 1 closed puti arena_current as int puti cr
    5 for i in i 1 - caller puti " " write_buf end cr
    5 for i in i 1 - passing as int puti "," write_buf puti " " write_buf end cr
    1 quoted puti " " write_buf 4 quoted puti cr
    2 cleanup 8 cleanup
    # called, it does the same
    9 &cap call puti " " write_buf 1 &deep call puti " " write_buf 1 &kinds call puti cr
    9 cap puti " " write_buf 1 deep puti " " write_buf 1 kinds puti cr
    0
end
