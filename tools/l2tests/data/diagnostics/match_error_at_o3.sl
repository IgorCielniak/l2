# flags: -O3
import stdlib.sl
word f match [zz] => 1 [_] => 0 end end
word main 2 f drop 0 end
