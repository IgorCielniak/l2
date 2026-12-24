# hello - greets each name on its command line, or the world

import stdlib.sl
import greet.sl

word main
    argc 2 < if "world" greet 0 ret end
    argc 1 - for i in i 1 + arg greet end
    0
end
