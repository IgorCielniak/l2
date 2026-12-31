# self-recursion - a lint: a word that calls itself before any branch or
# return, so it never returns
#
#   l2s -W self-recursion app.sl

import ../../core/core.sl
import ../../lang/short_circuit.sl

[* | defs:any] -> [*]
word run
    let defs in
        defs list-length for i in
            defs i list-get let h in
                h h ct-def-name ct-def-find-ops list-length 0 > if h check end
            end
        end
    end
end
compile-only

# Its calls of itself up to the first branch.
[* | h:any] -> [*]
word check
    dup ct-def-name swap ct-def-ops
    let name ops in
        ops list-length for i in
            ops i list-get let op in
                "branch_zero jump for_begin match_select ret" " " string-split op "op" map-get drop list-find nip if ret end
                op "op" map-get drop "word" string-equal? and-if op "data" map-get drop name string-equal? end if
                    "self-recursion"
                    "'" name string-append "' calls itself before any branch or return: it never returns" string-append
                    op ct-lint-warn
                end
            end
        end
    end
end
compile-only

[*] -> [*]
word plugin-init "self-recursion" "run" ct-lint-define end
compile-only
