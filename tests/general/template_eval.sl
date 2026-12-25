# template.sl and containers.sl in texts run while the program runs: a make
# and a template stay for the texts after it, the same make again is accepted.

import stdlib.sl
import eval.sl

#ev [*, a:ptr | n:int] -> [*]
# Runs the text and prints whether it ended without an error.
word ev eval puti cr end

word main
    "import containers.sl
make Ints Vec(int)
4 Ints.new 5 Ints.push 6 Ints.push dup Ints.last puti cr Ints.free" ev
    "make Ints Vec(int)
template Sq(T)
    #Sq.of [* | x:T] -> [* | y:T]
    word Sq.of dup * end
end" ev
    "make SI Sq(int) 7 SI.of puti cr" ev
    0
end
