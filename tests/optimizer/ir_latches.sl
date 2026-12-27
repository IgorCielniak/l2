import stdlib.sl
import float.sl

# Loops whose last test is written at the end of each way through them at -O3:
# ways out with values to move, two loops in each other, tests of bits, of
# memory and of doubles, a call on one way, and a value of the test used after.

[*, a:ptr | n:int] -> [*, any, y:any | z:int]
word runs
    over + 0 1 2
    let p e x y z in
        while p e < do
            p u8@
            let c in
                c 'a' < if 1 x+! 1 p+!
                elif c 'n' < if y c + 1009 % y! 1 p+!
                elif c 'x' < if z y bxor z! 3 y+! 2 p+!
                else x y x! y! 3 p+! end
            end
        end
        x y z
    end
end

# Counts down by a test of bits, and the value of the last round is used.
[*, n:int | k:int] -> [* | r:any]
word down
    0 let n k s in
        begin
            n 3 % 0 == if -1 n+! 5 s+! elif n 5 % 1 == if -2 n+! s 7 bxor s! else -1 n+! n s+! end
            n k band 0 == if break end
        again
        n 1000 * s +
    end
end

[* | n:int] -> [* | s:any]
word nested
    0 0 0 let n i j s in
        while i n < do
            0 j!
            while j i <= do
                i j bxor 3 band dup 0 == if drop 1 s+! 1 j+!
                elif 1 == if j s+! 2 j+! else s 2 * 65535 band s! 1 j+! end
            end
            i 7 % 3 == if 2 i+! else 1 i+! end
        end
        s j +
    end
end

# The test reads what the ways through write.
[* | p:ptr] -> [* | s:any]
word in-memory
    0 let p s in
        begin
            p @ 1 band if p dup @ 3 * 1 + ! 1 s+! elif p @ 8 % 0 == if p dup @ 8 / ! 3 s+! else p dup @ 2 / ! 1 s+! end
            p @ 1 <= if break end
        again
        s
    end
end

# Doubles, one way with a call.
[*, float | y:float] -> [* | n:int]
word halves
    0 let x y n in
        while x y f> do
            n 3 band 3 == if x 0.75 f* x! n puti 32 putc elif n 1 band if x 0.5 f* x! else x 1.0 f- x! end
            1 n+!
        end
        n
    end
end

# A way out in the middle and one at the end.
[*, a:ptr, n:int | k:int] -> [* | at:any]
word first
    0 let a n k i in
        while i n < do
            a i 8 * + @ let v in
                v k == if i ret end
                v 0 < if 2 i+! elif v 10 > if 1 i+! 1 k+! else 1 i+! end
            end
        end
        k neg
    end
end

word main
    "Hello, World; the Quick brown fox jumps over the lazy dog. zyx wvu" runs puti 32 putc puti 32 putc puti cr
    "" runs puti 32 putc puti 32 putc puti cr
    100 7 down puti cr 64 3 down puti cr 1 1 down puti cr
    30 nested puti cr 1 nested puti cr 0 nested puti cr
    64 alloc
    let p in
        p 27 ! p in-memory puti cr p 1 ! p in-memory puti cr p 1024 ! p in-memory puti cr
        100.0 0.125 halves puti cr 0.0 1.0 halves puti cr
        8 for p r@ 1 - 8 * + r@ 5 * 17 - ! end
        p 8 3 first puti cr p 8 13 first puti cr p 8 99 first puti cr p 0 1 first puti cr
        p 64 free
    end
    0
end
