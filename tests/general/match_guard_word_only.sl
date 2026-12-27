import stdlib.sl

# A word named only inside a match guard (called, or its address taken)
# is compiled into the program: the words reached from main include the
# guards' words.

[* | n:int] -> [* | f:bool]
word big? 50 > end noinline

[* | n:int] -> [* | f:bool]
word tiny? 3 < end noinline

[* | n:int] -> [* | s:int]
word kind
    match
        [*] when big? => 2
        [*] when &tiny? call => 1
        [_] => 0
    end
end

word main
    99 kind puti cr 1 kind puti cr 10 kind puti cr
    0
end
