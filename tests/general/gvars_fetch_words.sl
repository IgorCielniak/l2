import stdlib.sl
import lang/gvars.sl
import import_helpers/gvars_fetch_lib.sl
import import_helpers/gvars_fetch_as.sl as lib
import import_helpers/gvars_fetch_only.sl only step steps

# A global's NAME@: what NAME @ gives, for `global` and `sized_global` (its
# first 8 bytes), before and after the global, in a word, as an address and at
# compile time; and its NAME-!, made when it is used too.  A word NAME@ of the program's own is the one called, wherever
# it stands, and a global imported as something, with `only` or private has it
# as its other words.
word early counter@ end
global counter
global café
sized_global buf 24
global mine
word mine@ mine @ 1000 + end
word theirs@ -7 end
global theirs
word theirs-! drop 70 theirs! end

word ct-check 3 counter! 4 counter+! counter@ 7 == static-assert 9 counter-! counter@ -2 == static-assert end compile-only
compile-time ct-check

word sum 0 begin dup counter@ < if 1 + else break end again café@ + end

word main
  5 counter! early puti cr
  2 café! sum puti cr
  9 buf! buf 8 + 1 ! buf@ puti cr
  &counter@ call puti cr
  1 mine! mine@ puti cr
  1 theirs! theirs@ puti cr
  1 theirs-! theirs @ puti cr
  3 lib.hits-! lib.hits@ puti 32 putc 2 steps-! steps@ puti cr
  hidden-set hidden-get puti cr open@ puti cr
  lib.bump lib.bump lib.hits@ puti cr
  step step step steps@ puti cr
  0
end
