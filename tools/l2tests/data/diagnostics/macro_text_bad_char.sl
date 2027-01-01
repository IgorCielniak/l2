# A character literal of two characters, in a macro's text: at its place
# there.
import stdlib.sl
macro m (a) `$a puti cr '\\q' putc` emit ;
word main
  m 1
  0
end
