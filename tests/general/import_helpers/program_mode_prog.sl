import stdlib.sl
import gvars.sl

global counter
word bump counter counter @ 5 + ! "compile-time output" puts end
compile-time bump
word show counter @ puti cr end
