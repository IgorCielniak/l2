# Builds shortid with the project's rules and its version.
#
#   l2 build                      # build/shortid, a development version
#   l2 build . -- VERSION=1.2     # its --version says 1.2
#   l2 build . -- check           # looks at the source only

import stdlib.sl
import str.sl
import fs.sl
import build.sl

# The compilation: every lint l2s has, the project's own, and no warning.
[*] -> [* | own c:ptr]
word shortid
  compilation-new
  "shortid.sl" compilation-add-file
  "-W all -W documented --Werror" compilation-flags
end

# "stamp=VERSION", from the command line.
[*] -> [* | own s:str]
word stamp
  "VERSION" build-option not if 2drop "development" end
  let version:str in "stamp=" version str_cat end
end

# Compiles without making a program, for the messages.
[*] -> [* | code:int]
word check
  shortid "--check" compilation-argument
  let c in c compilation-exec c compilation-free end
end

word main
  "build" mkdir_p ignore
  targets-new
  "all"
  shortid "build/shortid" compilation-output 2 compilation-opt stamp compilation-plugin
  target-compile
  "shortid.sl" target-input "plugins/stamp.sl" target-input target-force
  "check" q( check ) target-add
  targets-main
end
