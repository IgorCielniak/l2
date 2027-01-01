# stamp - gives the program a word `version` with the text the build says.
#
#   l2s -p stamp=1.2 shortid.sl
#
# `version` leaves the text (`[*] -> [* | s:str]`).

import core/core.sl

# Runs when the compiler loads the file.
[*] -> [*]
word plugin-init
  ct-plugin-arg dup nil? if drop "unknown" end
  let text in
    "[*] -> [* | s:str]\nword version \"" text string-append "\" end" string-append
    ct-def-register-source drop
  end
end compile-only
