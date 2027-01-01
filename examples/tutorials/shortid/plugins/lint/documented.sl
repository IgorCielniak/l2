# documented - a lint: a comment above every word of the program says what it does.
#
#   l2s -W documented shortid.sl
#
# (l2s finds it as plugins/lint/documented.sl in the working directory.)

import core/core.sl

# A warning at each word without a comment; main needs none, and what a macro
# made has no line of its own.
[* | defs:any] -> [*]
word check
  let defs in
    defs list-length for i in
      defs i list-get let h in
        h ct-def-name "main" string-equal? if continue end
        h ct-def-made-by nil? not if continue end
        h ct-def-name ct-def-doc nil? if
          "documented" "no comment says what '" h ct-def-name string-append "' does" string-append h ct-lint-warn
        end
      end
    end
  end
end compile-only

[*] -> [*]
word plugin-init "documented" "check" ct-lint-define end compile-only
