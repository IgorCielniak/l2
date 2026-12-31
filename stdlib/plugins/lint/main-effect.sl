# main-effect - a lint: main documented to leave no value, or several
#
#   l2s -W main-effect app.sl

import ../../core/core.sl

[* | defs:any] -> [*]
word run
    let defs in
        defs list-length for i in
            defs i list-get let h in
                h ct-def-name "main" string-equal? if h check end
            end
        end
    end
end
compile-only

[* | h:any] -> [*]
word check
    let h in
        h ct-def-effect nip let out in
            out nil? if ret end
            out 1 != if
                "main-effect"
                "'main' is documented to leave " out int>string string-append
                " item(s): the exit code is its top cell, 0 when it leaves nothing" string-append
                h ct-lint-warn
            end
        end
    end
end
compile-only

[*] -> [*]
word plugin-init "main-effect" "run" ct-lint-define end
compile-only
