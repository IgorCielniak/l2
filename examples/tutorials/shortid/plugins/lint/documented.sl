# documented - a lint: every word of the program has an effect comment.
#
#   l2s -W documented shortid.sl
#
# (l2s finds it as plugins/lint/documented.sl in the working directory.)

import core.sl

#check [* | defs] -> [*]
# A warning at each word without an effect; main needs none, and what a macro
# made has no line of its own.
word check
  let defs in
    defs list-length for i in
      defs i list-get
      let h in
        h ct-def-name "main" string-equal? if continue end
        h ct-def-made-by nil? not if continue end
        h ct-def-effect swap drop nil? if
          "documented" "'" h ct-def-name string-append "' has no effect comment" string-append h ct-lint-warn
        end
      end
    end
  end
end compile-only

word plugin-init "documented" "check" ct-lint-define end compile-only
