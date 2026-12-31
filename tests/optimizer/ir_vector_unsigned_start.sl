import stdlib.sl
import lang/gvars.sl

# A loop over an array that counts from a constant through 0 with an unsigned
# test: it ends after one round when the first number tested is a large one, so
# it is not done some elements at a time by where it would be later.
sized_global mem 256

[*, a:ptr | n:int] -> [*]
word up
    -2 let a n i in
        begin
            a i 8 * + dup @ 5 + !
            1 i+!
            i n u< not if break end
        again
    end
end noinline

[*, a:ptr | n:int] -> [*]
word up4
    -5 let a n i in
        begin
            a i 4 * + dup u32@ 5 + u32!
            1 i+!
            i n u< not if break end
        again
    end
end noinline

[*, a:ptr | n:int] -> [*]
word down
    1 let a n i in
        begin
            a i 8 * + dup @ 5 + !
            -1 i+!
            i n u> not if break end
        again
    end
end noinline

# (the last rounds are asked of by the limit less the ones done at a time)
[*, a:ptr | n:int] -> [*]
word from-last
    -1 let a n i in
        begin
            a i 8 * + dup @ 5 + !
            1 i+!
            i n u<= not if break end
        again
    end
end noinline

[* | a:ptr] -> [*]
word from-last-to-3
    -1 let a i in
        begin
            a i 8 * + 5 !
            1 i+!
            i 3 u<= not if break end
        again
    end
end noinline

# (no number is above -1, the largest one)
[*, a:ptr | n:int] -> [*]
word down-to-last
    let a n in
        begin
            a n 8 * + dup @ 5 + !
            -1 n+!
            n -1 u> not if break end
        again
    end
end noinline

# The bytes changed, and the memory cleared.
[*] -> [*]
word show
    0 256 for i in mem i + u8@ 0 != + end puti 32 putc
    mem 256 0 memset_bytes
end

word main
    8 for n in
        mem 128 + n up show
        mem 128 + n up4 show
        mem 128 + n down show
        mem 128 + n 8 + down-to-last show
        mem 128 + n from-last show
        cr
    end
    mem 128 + from-last-to-3 show
    0
end
