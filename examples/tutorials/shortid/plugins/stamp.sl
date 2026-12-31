# stamp - gives the program a word `version` with the text the build says.
#
#   l2s -p stamp=1.2 shortid.sl
#
# `version` leaves the text (`[*] -> [*, ptr | int]`).

import core/core.sl

[*] -> [*]
word plugin-init
  ct-plugin-arg dup nil? if drop "unknown" end
  let text in
    "[*] -> [*, addr:ptr | len:int]\nword version \"" text string-append "\" end" string-append
    ct-definition-register-source drop
  end
end compile-only
