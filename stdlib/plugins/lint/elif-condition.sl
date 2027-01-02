# elif-condition - a lint: an `if` meant to stand in an elif's condition
#
#   l2s -W elif-condition app.sl
#
#   x 0 == if ...
#   elif n 0 > if a u8@ '#' == else 0 end if ...     # wrong
#   elif a n first-is-hash? if ...                  # right: a word has the test
#
# The first `if` after an `elif` is the elif's own, so `end` closes the whole
# chain and the last `if` takes a cell that only the elif and the else left: in
# the branches before them it takes one of the caller's.
#
# The other way round, an elif whose `if` stands at the end has its body as the
# condition, and none of its own:
#
#   elif one.len  one parse  if end                # wrong
#   elif one.len if  one parse  end                # right
#
# Told is a chain that ends on the line of its last elif, with an else there
# and an `if` right after it, when the chain began on another line.  One
# written in one line is a value (`x if 1 elif y if 2 else 0 end if ...`).
# And told is a chain that ends with an elif's `if end`.

import ../../core/core.sl
import ../../lang/tree.sl
import ../../lang/short_circuit.sl

[* | defs:any] -> [*]
word run
    let defs in
        defs list-length for i in
            defs i list-get ct-def-tree let tree in
                tree nil? not if
                    tree tree-lists let lists in
                        lists list-length for k in lists k list-get check end
                    end
                end
            end
        end
    end
end
compile-only

# A list of nodes: each if after a chain, each chain's last elif.
[* | nodes:any] -> [*]
word check
    let nodes in
        list-new let ifs in
            nodes list-length for i in
                nodes i list-get dup node-op "if" string-equal? if empty-elif ifs i list-append drop else drop end
            end
            ifs list-length 1 - 0 max for k in
                ifs k list-get let i in
                    ifs k 1 + list-get i 1 + == if nodes i list-get nodes i 1 + list-get pair end
                end
            end
        end
    end
end
compile-only

# A chain whose last part is an elif's if with nothing in it.
[* | chain:any] -> [*]
word empty-elif
    "parts" map-get not if drop ret end
    let parts in
        parts list-length 2 < if ret end
        parts dup list-length 1 - list-get parts dup list-length 2 - list-get let last before in
            last node-op "if" string-equal? before node-op "elif" string-equal? and if
                last "children" map-get if list-length 0 == else drop 1 end if
                    "elif-condition"
                    "nothing is between this `if` and its `end`: what is after the `elif` is all its condition, and runs whenever that is reached; the `if` belongs right behind the condition"
                    last ct-lint-warn
                end
            end
        end
    end
end
compile-only

[*, chain:any | next:any] -> [*]
word pair
    let chain next in
        next "line" map-get drop chain "line" map-get drop let at from in
            at from == if ret end
            chain "parts" map-get not if drop ret end
            0 let parts elifs in
                parts list-length for i in
                    parts i list-get let p in
                        # (an elif at the line starts the count anew)
                        p "line" map-get drop at == if
                            p node-op "elif" string-equal? if 1 elifs! end
                            elifs p node-op "else" string-equal? and if 2 elifs! end
                        end
                    end
                end
                elifs 2 == if
                    "elif-condition"
                    "this `if` is after the chain, not the elif's: an elif's condition ends at its first `if`; give the condition a word of its own, or write it with `and`"
                    next ct-lint-warn
                end
            end
        end
    end
end
compile-only

[*] -> [*]
word plugin-init "elif-condition" "run" ct-lint-define end
compile-only
