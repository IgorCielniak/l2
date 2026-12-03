import stdlib.sl

# Words with no effect comment whose effect is read from their code's
# returns under -O3, the cells the calls before a return took or left
# counted (r12 moved by them): one printing its argument (a call taking
# it), one leaving a cell a call pushed, one doing both on two ways; they
# get register bodies and their callers pass them registers.

#pair [* | x] -> [*, x | y]
word pair dup 1 + end noinline

word show puti 32 putc end noinline

word leave 5 pair drop end noinline

word both dup 0 > if pair puti else 9 + end end noinline

word show4 show show show show end noinline

word main
    7 show 8 show cr
    leave puti cr
    3 both puti cr
    -3 both puti cr
    1 2 3 4 show4 cr
    0
end
