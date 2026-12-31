# else-if - a lint: `else COND if ... end end`, which `elif` writes with one end
#
#   l2s -W else-if app.sl
#
# An else part that is a condition and an if, begun on the line of the else.
# An if on a line of its own under the else is left alone, and so is a
# condition with an if in it: elif takes the first if for its own.  So is
# `else if`, whose condition is already on the stack.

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
                        nodes list-length for k in nodes k list-get check end
                    end
                end
            end
        end
    end
end
compile-only

[* | node:any] -> [*]
word check
    let n in
        n "if" node-op-is? not if ret end
        n "parts" map-get not if drop ret end
        let parts in
            parts list-length for i in
                parts i list-get let p in
                    p "else" node-op-is? if p nested end
                end
            end
        end
    end
end
compile-only

[*, node:any | op:any] -> [* | bool]
word node-op-is? swap node-op string-equal? end
compile-only

[* | else-part:any] -> [*]
word nested
    let p in
        p "children" map-get not if drop ret end
        let cs in
            cs list-length 2 < if ret end
            cs list-length 1 - for i in cs i list-get "if" node-op-is? if ret end end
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
