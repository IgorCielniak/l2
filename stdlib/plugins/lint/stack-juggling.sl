# stack-juggling - a lint: three or more of rot -rot swap over pick in a row
#
#   l2s -W stack-juggling app.sl
#
# Code that moves the cells that much reads better with names: `let a b in`.

import ../../core/core.sl

[* | defs:any] -> [*]
word run
    let defs in
        defs list-length for i in
            defs i list-get let h in
                h ct-def-name "_law_" string-contains? if continue end
                # (none in a word without three: most)
                h "rot|-rot|swap|over|pick rot|-rot|swap|over|pick rot|-rot|swap|over|pick" ct-def-find-ops
                list-length if h ct-def-ops check end
            end
        end
    end
end
compile-only

[* | ops:any] -> [*]
word check
    "" nil 0 let ops told first n in
        ops list-length for i in
            ops i list-get let op in
                op moves? if
                    n 0 == if op first! "" told! end
                    told n if " " string-append end op "data" map-get drop string-append told!
                    1 n+!
                else
                    first told n tell 0 n!
                end
            end
        end
        first told n tell
    end
end
compile-only

# One of the words, written there (not a macro's).
[* | op:any] -> [* | bool]
word moves?
    let op in
        op "op" map-get drop "word" string-equal? not if 0 ret end
        op "data" map-get drop let name in
            "rot -rot swap over pick" " " string-split name list-find nip not if 0 ret end
            op ct-source-token name string-equal?
        end
    end
end
compile-only

[*, op:any, words:any | n:int] -> [*]
word tell
    let op words n in
        n 3 < if ret end
        "stack-juggling" "`" words string-append "` moves the cells about: name them with `let`" string-append op ct-lint-warn
    end
end
compile-only

[*] -> [*]
word plugin-init "stack-juggling" "run" ct-lint-define end
compile-only
