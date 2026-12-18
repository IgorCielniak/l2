import stdlib.sl
import arr.sl

# A ret in a foreach body (tokens the foreach word injects) is reported at
# its own line by the stack-effect check: it leaves two values where the
# word's end leaves one.  The loop needs nothing dropped before the ret.
word find3
  [ 1 2 3 4 ]
  dup foreach
    3 == if arr_free 3 9 ret end
  end
  arr_free -1
end

word main find3 puti cr 0 end
