# exit-code - a lint: an exit code the kernel cuts to its low 8 bits
#
#   l2s -W exit-code app.sl
#
# A number under 0 or over 255 given to `exit`, or left by main.

import ../../core/core.sl

# Each a list of operations, the number first.
[* | matches:any] -> [*]
word check
    let ms in
        ms list-length for i in
            ms i list-get 0 list-get dup "data" map-get drop
            let op n in
                n 0 < n 255 > or if
                    "exit-code"
                    "exit code " n int>string string-append " is truncated to " string-append
                    n 255 band int>string string-append " by the kernel" string-append
                    op ct-lint-warn
                end
            end
        end
    end
end
compile-only

[* | defs:any] -> [*]
word run
    let defs in
        defs list-length for i in
            defs i list-get let h in
                h "%int exit" ct-def-find-ops check
                h ct-def-name "main" string-equal? if h "%int %end" ct-def-find-ops check end
            end
        end
    end
end
compile-only

[*] -> [*]
word plugin-init "exit-code" "run" ct-lint-define end
compile-only
