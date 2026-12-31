import stdlib.sl

# A loop that never runs, in a loop after a branch that changes what is read
# after it: the passes meet blocks nothing leads to, one another's only way in.

[* | a:int] -> [* | n:int]
word spin
    5 let a l in
        0 3 band begin dup 0 > not if break end 1 - again drop
        a l +
    end
end

[*, a:int, b:int | c:int] -> [*, x:int | y:int]
word turn
    1 1 1 let a b c k l m in
        c m bxor if
            1 k 63 band shr if else a b l c! l! m! end
        end
        l if 3 for b spin l! end end
        c if -1 else a end l +
        a
    end
end

word main
    3 for i in 3 for j in 3 for k in i j k turn puti 32 putc puti cr end end end
    0
end
