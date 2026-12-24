import stdlib.sl
import except.sl

# -O3: a throw comes back to a try over cells `>r` moved with the cells as
# they were, whatever the try's body put on the return stack there.

#thrower [* | a] -> [* | r]
word thrower
    let a in
        a 1 + for i in i puti " " write_buf end
        a 5 + >r a puti cr r@ 0 > if r@ throw end
        r>
    end
end
noinline

word main
    4 1717 >r
    try 2 thrower puti cr catch puti cr end
    r> puti cr puti cr
    0
end
