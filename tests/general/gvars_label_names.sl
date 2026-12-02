import stdlib.sl
import gvars.sl

# Globals named with characters an assembler label cannot hold: a hyphen
# and other punctuation, a leading digit, and non-ASCII letters, for both
# `global` and `sized_global`, next to plain names.

global counter
global line-no
global done?
global a.b
global 2nd
global café
global π→x
sized_global buf-1 32
sized_global tmp.buf 16
sized_global 3d 24

#bump [*] -> [*]
word bump line-no @ 1 + line-no swap ! end

word main
  bump bump bump
  line-no @ puti cr
  5 counter swap !
  counter @ puti cr
  1 done? swap !
  done? @ puti cr
  7 a.b swap !
  a.b @ puti cr
  8 2nd swap !
  2nd @ puti cr
  9 café swap !
  café @ puti cr
  10 π→x swap !
  π→x @ puti cr
  buf-1 24 + 11 !
  buf-1 24 + @ puti cr
  buf-1 @ puti cr
  tmp.buf 8 + 12 !
  tmp.buf 8 + @ puti cr
  3d 16 + 13 !
  3d 16 + @ puti cr
  line-no @ counter @ + puti cr
  0
end
