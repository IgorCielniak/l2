import stdlib.sl

# An `if` at the top of a `with` block opened after an `else`, and an `if`
# after an `else` in it: blocks of their own, each with its own `end`.

#pick3 [*, x | flag] -> [* | y]
word pick3
    if drop 100 else 5 with w in dup 1 == if drop w @ else dup 2 == if drop 20 else 30 + end end end end
end

#flat [*, x | flag] -> [* | y]
word flat
    if drop 100 else 5 with w in dup 1 == if drop w @ else drop 40 end end end
end

word main
    1 0 pick3 puti 32 putc 2 0 pick3 puti 32 putc 3 0 pick3 puti 32 putc 9 1 pick3 puti cr
    1 0 flat puti 32 putc 2 0 flat puti 32 putc 1 1 flat puti cr
    0
end
