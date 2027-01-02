import stdlib.sl

# An operation that is the same whatever one side is, known in the SSA form (-O3): x and 0,
# x * 0, x or -1, a flag or 1; a branch on x or 5 is one way.

[* | n:int] -> [* | n:int]
word seen dup puti 32 putc end noinline

[*, x:int | f:int] -> [*]
inline word with-flag let x f in x 0 > f or if "told" puts else "quiet" puts end end end

[* | x:int] -> [*]
word always 1 with-flag end noinline
[* | x:int] -> [*]
word sometimes 0 with-flag end noinline

[* | x:int] -> [* | r:int]
word mixed
    let x in
        x seen 0 band
        x seen 0 * +
        x seen -1 bor +
        x seen 3 == 1 or 10 * +
        x 5 bor if 100 else 200 end +
        x 1 bor if 1000 else 2000 end +
        # (these are not known)
        x 1 bor 100000 * +
        x 1 band if 10000 else 20000 end +
    end
end noinline

word main
    5 always -5 always 5 sometimes -5 sometimes
    3 mixed puti cr 0 mixed puti cr -4 mixed puti cr
    0
end
