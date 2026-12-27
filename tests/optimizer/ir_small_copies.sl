import stdlib.sl

# memmove and memcpy of a known length, which -O3 makes of loads and stores:
# every length to 34 (no bytes for 0 and less) from a literal and from
# memory, the regions apart, the same, and over each other both ways, where
# all of it is read before any of it is written.

#fill [* | p] -> [*]
word fill let p in 80 for p r@ 1 - + r@ 7 * 33 + 127 band u8! end end end

#sum [* | p] -> [* | h]
# All 80 bytes, in their order.
word sum let p in 7 80 for 31 * p r@ 1 - + u8@ + 1000000007 % end end end

#mixed [*, p | h] -> [* | h']
word mixed swap sum + 31 * 1000000007 % end

#lengths-0 [*, p | h:int] -> [* | h']
# p's bytes copied by each length, up, down, onto themselves and apart.
word lengths-0
    let p h in
        p fill p 3 + p 5 + 0 memmove p h mixed h!
        p fill p 5 + p 3 + 0 memmove p h mixed h!
        p fill p 1 + p 0 memmove p h mixed h!
        p fill p p 1 + 0 memmove p h mixed h!
        p fill p 9 + p 9 + 0 memmove p h mixed h!
        p fill p 40 + p 0 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 0 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 1 memmove p h mixed h!
        p fill p 5 + p 3 + 1 memmove p h mixed h!
        p fill p 1 + p 1 memmove p h mixed h!
        p fill p p 1 + 1 memmove p h mixed h!
        p fill p 9 + p 9 + 1 memmove p h mixed h!
        p fill p 40 + p 1 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 1 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 2 memmove p h mixed h!
        p fill p 5 + p 3 + 2 memmove p h mixed h!
        p fill p 1 + p 2 memmove p h mixed h!
        p fill p p 1 + 2 memmove p h mixed h!
        p fill p 9 + p 9 + 2 memmove p h mixed h!
        p fill p 40 + p 2 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 2 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 3 memmove p h mixed h!
        p fill p 5 + p 3 + 3 memmove p h mixed h!
        p fill p 1 + p 3 memmove p h mixed h!
        p fill p p 1 + 3 memmove p h mixed h!
        p fill p 9 + p 9 + 3 memmove p h mixed h!
        p fill p 40 + p 3 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 3 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 4 memmove p h mixed h!
        p fill p 5 + p 3 + 4 memmove p h mixed h!
        p fill p 1 + p 4 memmove p h mixed h!
        p fill p p 1 + 4 memmove p h mixed h!
        p fill p 9 + p 9 + 4 memmove p h mixed h!
        p fill p 40 + p 4 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 4 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 5 memmove p h mixed h!
        p fill p 5 + p 3 + 5 memmove p h mixed h!
        p fill p 1 + p 5 memmove p h mixed h!
        p fill p p 1 + 5 memmove p h mixed h!
        p fill p 9 + p 9 + 5 memmove p h mixed h!
        p fill p 40 + p 5 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 5 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 6 memmove p h mixed h!
        p fill p 5 + p 3 + 6 memmove p h mixed h!
        p fill p 1 + p 6 memmove p h mixed h!
        p fill p p 1 + 6 memmove p h mixed h!
        p fill p 9 + p 9 + 6 memmove p h mixed h!
        p fill p 40 + p 6 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 6 memmove p h mixed h!
        h puti 32 putc
        h cr
    end
end

#lengths-1 [*, p | h:int] -> [* | h']
# p's bytes copied by each length, up, down, onto themselves and apart.
word lengths-1
    let p h in
        p fill p 3 + p 5 + 7 memmove p h mixed h!
        p fill p 5 + p 3 + 7 memmove p h mixed h!
        p fill p 1 + p 7 memmove p h mixed h!
        p fill p p 1 + 7 memmove p h mixed h!
        p fill p 9 + p 9 + 7 memmove p h mixed h!
        p fill p 40 + p 7 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 7 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 8 memmove p h mixed h!
        p fill p 5 + p 3 + 8 memmove p h mixed h!
        p fill p 1 + p 8 memmove p h mixed h!
        p fill p p 1 + 8 memmove p h mixed h!
        p fill p 9 + p 9 + 8 memmove p h mixed h!
        p fill p 40 + p 8 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 8 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 9 memmove p h mixed h!
        p fill p 5 + p 3 + 9 memmove p h mixed h!
        p fill p 1 + p 9 memmove p h mixed h!
        p fill p p 1 + 9 memmove p h mixed h!
        p fill p 9 + p 9 + 9 memmove p h mixed h!
        p fill p 40 + p 9 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 9 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 10 memmove p h mixed h!
        p fill p 5 + p 3 + 10 memmove p h mixed h!
        p fill p 1 + p 10 memmove p h mixed h!
        p fill p p 1 + 10 memmove p h mixed h!
        p fill p 9 + p 9 + 10 memmove p h mixed h!
        p fill p 40 + p 10 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 10 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 11 memmove p h mixed h!
        p fill p 5 + p 3 + 11 memmove p h mixed h!
        p fill p 1 + p 11 memmove p h mixed h!
        p fill p p 1 + 11 memmove p h mixed h!
        p fill p 9 + p 9 + 11 memmove p h mixed h!
        p fill p 40 + p 11 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 11 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 12 memmove p h mixed h!
        p fill p 5 + p 3 + 12 memmove p h mixed h!
        p fill p 1 + p 12 memmove p h mixed h!
        p fill p p 1 + 12 memmove p h mixed h!
        p fill p 9 + p 9 + 12 memmove p h mixed h!
        p fill p 40 + p 12 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 12 memmove p h mixed h!
        h puti 32 putc
        h cr
    end
end

#lengths-2 [*, p | h:int] -> [* | h']
# p's bytes copied by each length, up, down, onto themselves and apart.
word lengths-2
    let p h in
        p fill p 3 + p 5 + 13 memmove p h mixed h!
        p fill p 5 + p 3 + 13 memmove p h mixed h!
        p fill p 1 + p 13 memmove p h mixed h!
        p fill p p 1 + 13 memmove p h mixed h!
        p fill p 9 + p 9 + 13 memmove p h mixed h!
        p fill p 40 + p 13 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 13 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 14 memmove p h mixed h!
        p fill p 5 + p 3 + 14 memmove p h mixed h!
        p fill p 1 + p 14 memmove p h mixed h!
        p fill p p 1 + 14 memmove p h mixed h!
        p fill p 9 + p 9 + 14 memmove p h mixed h!
        p fill p 40 + p 14 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 14 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 15 memmove p h mixed h!
        p fill p 5 + p 3 + 15 memmove p h mixed h!
        p fill p 1 + p 15 memmove p h mixed h!
        p fill p p 1 + 15 memmove p h mixed h!
        p fill p 9 + p 9 + 15 memmove p h mixed h!
        p fill p 40 + p 15 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 15 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 16 memmove p h mixed h!
        p fill p 5 + p 3 + 16 memmove p h mixed h!
        p fill p 1 + p 16 memmove p h mixed h!
        p fill p p 1 + 16 memmove p h mixed h!
        p fill p 9 + p 9 + 16 memmove p h mixed h!
        p fill p 40 + p 16 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 16 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 17 memmove p h mixed h!
        p fill p 5 + p 3 + 17 memmove p h mixed h!
        p fill p 1 + p 17 memmove p h mixed h!
        p fill p p 1 + 17 memmove p h mixed h!
        p fill p 9 + p 9 + 17 memmove p h mixed h!
        p fill p 40 + p 17 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 17 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 18 memmove p h mixed h!
        p fill p 5 + p 3 + 18 memmove p h mixed h!
        p fill p 1 + p 18 memmove p h mixed h!
        p fill p p 1 + 18 memmove p h mixed h!
        p fill p 9 + p 9 + 18 memmove p h mixed h!
        p fill p 40 + p 18 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 18 memmove p h mixed h!
        h puti 32 putc
        h cr
    end
end

#lengths-3 [*, p | h:int] -> [* | h']
# p's bytes copied by each length, up, down, onto themselves and apart.
word lengths-3
    let p h in
        p fill p 3 + p 5 + 19 memmove p h mixed h!
        p fill p 5 + p 3 + 19 memmove p h mixed h!
        p fill p 1 + p 19 memmove p h mixed h!
        p fill p p 1 + 19 memmove p h mixed h!
        p fill p 9 + p 9 + 19 memmove p h mixed h!
        p fill p 40 + p 19 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 19 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 20 memmove p h mixed h!
        p fill p 5 + p 3 + 20 memmove p h mixed h!
        p fill p 1 + p 20 memmove p h mixed h!
        p fill p p 1 + 20 memmove p h mixed h!
        p fill p 9 + p 9 + 20 memmove p h mixed h!
        p fill p 40 + p 20 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 20 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 23 memmove p h mixed h!
        p fill p 5 + p 3 + 23 memmove p h mixed h!
        p fill p 1 + p 23 memmove p h mixed h!
        p fill p p 1 + 23 memmove p h mixed h!
        p fill p 9 + p 9 + 23 memmove p h mixed h!
        p fill p 40 + p 23 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 23 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 24 memmove p h mixed h!
        p fill p 5 + p 3 + 24 memmove p h mixed h!
        p fill p 1 + p 24 memmove p h mixed h!
        p fill p p 1 + 24 memmove p h mixed h!
        p fill p 9 + p 9 + 24 memmove p h mixed h!
        p fill p 40 + p 24 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 24 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 25 memmove p h mixed h!
        p fill p 5 + p 3 + 25 memmove p h mixed h!
        p fill p 1 + p 25 memmove p h mixed h!
        p fill p p 1 + 25 memmove p h mixed h!
        p fill p 9 + p 9 + 25 memmove p h mixed h!
        p fill p 40 + p 25 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 25 memmove p h mixed h!
        h puti 32 putc
        h cr
    end
end

#lengths-4 [*, p | h:int] -> [* | h']
# p's bytes copied by each length, up, down, onto themselves and apart.
word lengths-4
    let p h in
        p fill p 3 + p 5 + 31 memmove p h mixed h!
        p fill p 5 + p 3 + 31 memmove p h mixed h!
        p fill p 1 + p 31 memmove p h mixed h!
        p fill p p 1 + 31 memmove p h mixed h!
        p fill p 9 + p 9 + 31 memmove p h mixed h!
        p fill p 40 + p 31 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 31 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 32 memmove p h mixed h!
        p fill p 5 + p 3 + 32 memmove p h mixed h!
        p fill p 1 + p 32 memmove p h mixed h!
        p fill p p 1 + 32 memmove p h mixed h!
        p fill p 9 + p 9 + 32 memmove p h mixed h!
        p fill p 40 + p 32 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 32 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 33 memmove p h mixed h!
        p fill p 5 + p 3 + 33 memmove p h mixed h!
        p fill p 1 + p 33 memmove p h mixed h!
        p fill p p 1 + 33 memmove p h mixed h!
        p fill p 9 + p 9 + 33 memmove p h mixed h!
        p fill p 40 + p 33 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 33 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + 34 memmove p h mixed h!
        p fill p 5 + p 3 + 34 memmove p h mixed h!
        p fill p 1 + p 34 memmove p h mixed h!
        p fill p p 1 + 34 memmove p h mixed h!
        p fill p 9 + p 9 + 34 memmove p h mixed h!
        p fill p 40 + p 34 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop 34 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + -1 memmove p h mixed h!
        p fill p 5 + p 3 + -1 memmove p h mixed h!
        p fill p 1 + p -1 memmove p h mixed h!
        p fill p p 1 + -1 memmove p h mixed h!
        p fill p 9 + p 9 + -1 memmove p h mixed h!
        p fill p 40 + p -1 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop -1 memmove p h mixed h!
        h puti 32 putc
        p fill p 3 + p 5 + -8 memmove p h mixed h!
        p fill p 5 + p 3 + -8 memmove p h mixed h!
        p fill p 1 + p -8 memmove p h mixed h!
        p fill p p 1 + -8 memmove p h mixed h!
        p fill p 9 + p 9 + -8 memmove p h mixed h!
        p fill p 40 + p -8 memcpy h bxor h! p 40 + == if h 1 + h! end p h mixed h!
        p fill p 2 + "The quick brown fox jumps over the lazy dog" drop -8 memmove p h mixed h!
        h puti 32 putc
        h cr
    end
end

struct Pair
    field a int
    field b int
end
struct Trio
    field a int
    field b int
    field c int
end

#swapped [* | p] -> [* | r]
# Structs copied, and their fields read back and changed around the copies.
word swapped
    let p:Trio in
        1 p.a! 2 p.b! 3 p.c!
        p Trio.size + p Trio.size memmove
        10 p.a!
        p Trio.size +
        let q:Trio in
            q.a@ 100 * q.b@ 10 * + q.c@ +
            q Pair.size + q Pair.size memmove
            q.c@ 1000 * +
            p q Pair.size memcpy 2drop
            p.a@ 10000 * + p.b@ 100000 * +
        end
    end
end

#parts [* | p] -> [* | n]
# A cell's bytes changed by a copy between two loads of it.
word parts
    let p in
        p 0x1111111111111111 !
        p @ 255 band
        p 3 + "ab" memmove
        p @ 24 shr 0xffff band +
        p 7 + "c" memmove
        p @ 56 shr +
        p "\n\t!" memmove
        p @ 0xffffff band +
    end
end

word main
    80 alloc
    let p in
        p 0 lengths-0 p swap lengths-1 p swap lengths-2 p swap lengths-3 p swap lengths-4 drop
        p swapped puti cr
        p parts puti cr
        p 80 free
    end
    0
end
