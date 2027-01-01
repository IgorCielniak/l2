# An escape no string takes, in a macro's text: at its place there.
import stdlib.sl
macro m1 (a) `"\$a=" puts $a puti cr` emit ;
word main
  m1 1
  0
end
