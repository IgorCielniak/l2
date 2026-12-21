# A flags directive's options with a space, not quoted (a quoted one, or one
# word, is fine).
flags "-D FOO"
flags -O2
flags -D BAR
import stdlib.sl
word main 0 end
