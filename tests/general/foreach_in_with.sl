import stdlib.sl
import arr.sl

# foreach and foreachwith inside a `with` block: their `end` is theirs, so
# the block's locals are there in them and after them; break leaves the
# loop only.
word main
  [ 1 2 3 4 ] 7 0 with xs n s in
    xs @ foreach s @ + s swap ! end
    s @ puti cr
    xs @ foreachwith x
      x @ 3 == if break end
      x @ n @ * puti cr
    end
    n @ puti cr
    xs @ arr_free
  end
  0
end
