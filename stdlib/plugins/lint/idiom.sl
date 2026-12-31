# idiom - a lint: code that does nothing, or always the same
#
#   l2s -W idiom app.sl
#
# `if` and `while` on a constant, `dup drop`, `swap swap`, and a `for` with
# nothing in it.

import ../../core/core.sl

[* | defs:any] -> [*]
word run
    let defs in
        defs list-length for i in
            defs i list-get let h in
                # (a law's side, law.sl: it is there to be replaced)
                h ct-def-name "_law_" string-contains? if continue end
                h "%int %branch_zero" ct-def-find-ops constant
                h "dup drop" ct-def-find-ops useless
                h "swap swap" ct-def-find-ops useless
                h "%for_begin %for_end" ct-def-find-ops empty
            end
        end
    end
end
compile-only

# The warning at the first operation of each.
[*, text:any | matches:any] -> [*]
word warn
    let text ms in
        ms list-length for i in "idiom" text ms i list-get 0 list-get ct-lint-warn end
    end
end
compile-only

[* | matches:any] -> [*]
word constant
    let ms in
        ms list-length for i in
            ms i list-get let m in
                m 0 list-get "data" map-get drop 0 == if
                    "the condition is always false: what it guards never runs"
                else
                    "the condition is always true (a loop that ends only by `break` is `begin ... again`)"
                end
                list-new m list-append warn
            end
        end
    end
end
compile-only

[* | matches:any] -> [*]
word useless
    let ms in
        ms list-length 0 == if ret end
        ms 0 list-get let m in
            "`" m 0 list-get "data" map-get drop string-append " " string-append
            m 1 list-get "data" map-get drop string-append "` does nothing" string-append
        end
        ms warn
    end
end
compile-only

[* | matches:any] -> [*]
word empty "empty `for` body" swap warn end
compile-only

[*] -> [*]
word plugin-init "idiom" "run" ct-lint-define end
compile-only
