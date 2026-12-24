# count - counts from 1 to N (its argument, 3 without one), then greets

import stdlib.sl
import str.sl
import greet.sl

word main
    1 arg parse_int not if drop 3 end
    for i in i 1 + puti cr end
    "counter" greet
    0
end
