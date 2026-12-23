import stdlib.sl
import gvars.sl

global counter
word bump 5 counter+! "compile-time output" puts end
compile-time bump
word show counter @ puti cr end
