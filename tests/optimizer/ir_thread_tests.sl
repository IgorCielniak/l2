import stdlib.sl

# A comparison handed to a block that only tests it is tested where it is made in the
# SSA form (-O3): each way goes where it went, and what both ways hand on is right.

[* | c:int] -> [* | bool]
word letter? let c in c 97 >= if c 122 <= else c 65 >= if c 90 <= else c 95 == end end end end

[* | c:int] -> [* | n:int]
word one-of letter? if 1 else 2 end end noinline

# the tested flag is read again behind the test: it stays a number
[* | c:int] -> [* | n:int]
word twice letter? dup if 10 + else 20 + end end noinline

# more is handed on than the flag, another each way
[*, a:int | b:int] -> [* | n:int]
word handed
    let a b in
        a 0 > if a b + a b < else a b - a b == end
        if 100 * else 1000 * end
    end
end noinline

# back to a loop's start with the flag
[* | n:int] -> [* | r:int]
word round
    let n in
        0 1 let s go in
            while go do
                s n + s!
                n 1 - n!
                n 3 > if n 5 != else n 0 > end go!
            end
            s
        end
    end
end noinline

word main
    "azAZ_09 @[`{" let a n in
        n for i in a i + u8@ one-of puti end cr
        n for i in a i + u8@ twice puti 32 putc end cr
    end
    1 2 handed puti cr 2 1 handed puti cr 0 0 handed puti cr -1 2 handed puti cr
    10 round puti cr 3 round puti cr 1 round puti cr
    0
end
