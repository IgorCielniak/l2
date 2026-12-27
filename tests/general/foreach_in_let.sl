import stdlib.sl
import arr.sl

# foreach inside a `let` block, and a `let` in it: their `end` is theirs, so
# the block's locals are there in them and after them; break leaves the
# loop only.
word main
  [ 1 2 3 4 ] 7 0 let xs n s in
    xs foreach s + s! end
    s puti cr
    xs foreach let x in
      x 3 == if break end
      x n * puti cr
    end end
    n puti cr
    xs arr_free
  end
  0
end
