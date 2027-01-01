import stdlib.sl
word w "hi" puts end
compile-only
word main compile-time w 0 end
