# else-if - a lint: `else COND if ... end end`, which `elif` writes with one end
#
#   l2s -W else-if app.sl
#
# An else part that is a condition and an if, begun on the line of the else.
# An if on a line of its own under the else is left alone, and so is a
# condition with an if in it: elif takes the first if for its own.  So is
# `else if`, whose condition is already on the stack, and an else that stores
# something first (`else 0 n! a b == if`) or leaves more than the condition
# (`else 1 x 0 > if 2 + end`): that is a step, not a condition.

import ../../core/core.sl
import ../../lang/tree.sl
import ../../lang/short_circuit.sl

[* | defs:any] -> [*]
word run
    let defs in
        defs list-length for i in
            defs i list-get ct-def-tree let tree in
                tree nil? not if
                    tree tree-nodes let nodes in
                        nodes list-length for k in
                            nodes k list-get dup node-op "if" string-equal? if defs i list-get swap check else drop end
                        end
                    end
                end
            end
        end
    end
end
compile-only

# An if of the definition.
[*, def:any | node:any] -> [*]
word check
    let d n in
        n "parts" map-get not if drop ret end
        let parts in
            parts list-length for i in
                parts i list-get let p in
                    p "else" node-op-is? if d p nested end
                end
            end
        end
    end
end
compile-only

[*, node:any | op:any] -> [* | bool]
word node-op-is? swap node-op string-equal? end
compile-only

# It stores something: `n!`, `n+!`, `p.a!`, `!`.
[* | node:any] -> [* | bool]
word stores?
    let n in
        n "set" map-get nip if 1 ret end
        n "name" map-get if "!" string-ends-with? else drop 0 end
    end
end
compile-only

# The nodes up to the last leave one cell more than they take.  (So when the
# stack check cannot tell.)
[*, def:any | nodes:any] -> [* | bool]
word condition?
    let d l in
        d l 0 list-get l l list-length 2 - list-get ct-def-tokens-effect let takes leaves in
            leaves nil? or-if leaves takes - 1 == end
        end
    end
end
compile-only

[*, def:any | else-part:any] -> [*]
word nested
    let d p in
        p "children" map-get not if drop ret end
        let cs in
            cs list-length 2 < if ret end
            cs list-length 1 - for i in
                cs i list-get let c in
                    c "if" node-op-is? or-if c stores? end if ret end
                end
            end
            d cs condition? not if ret end
            cs cs list-length 1 - list-get let last in
                last "if" node-op-is? and-if last "line" map-get drop p "line" map-get drop == end if
                    "else-if" "`else ... if ... end end` is `elif ... if ... end`" p ct-lint-warn
                end
            end
        end
    end
end
compile-only

[*] -> [*]
word plugin-init "else-if" "run" ct-lint-define end
compile-only
