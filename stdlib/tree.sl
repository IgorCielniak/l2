# tree - the trees of definitions (ct-def-tree), walked by compile-time code
#
#   import tree.sl
#
#   # in a program.checked handler: every `puts` of the word h an `eputs`
#   h ct-def-tree dup tree-nodes 0 let tree nodes changed in
#       nodes list-length for i in
#           nodes i list-get dup "call" "puts" node-is? if
#               "token" "eputs" map-set 1 changed!
#           end drop
#       end
#       changed if h tree ct-def-replace end
#   end
#
# ct-def-tree gives a word's body as a list of nodes, maps with op, token,
# line, column and, by what they are, name, def, value, names, children,
# parts and end (docs/reference/compilation.md, "Bodies as trees, and
# new bodies").  The lists are the
# tree's own: a node replaced in one (list-set) is replaced in the tree,
# which ct-def-replace then writes as the word's new body.
#
#   tree-lists   every list of nodes in it: the body's, then those of its
#                nodes' children and parts
#   tree-nodes   every node, in the order of the source
#   node-op      a node's op
#   node-is?     a node is an op of a name: n "call" "drop" node-is?

import core.sl
import short_circuit.sl

#node-op [* | node] -> [* | op]
word node-op "op" map-get drop end compile-only

#node-is? [*, node, op | name] -> [* | flag]
word node-is?
    let n op name in
        n node-op op string-equal? and-if
            n "name" map-get if name string-equal? else drop 0 end
        end
    end
end compile-only

#__tree-lists [*, out | list] -> [*]
word __tree-lists
    let out l in
        out l list-append drop
        l list-length for i in
            l i list-get
            let n in
                n "children" map-get if out swap __tree-lists else drop end
                n "parts" map-get if
                    let ps in ps list-length for k in ps k list-get "children" map-get if out swap __tree-lists else drop end end end
                else drop end
            end
        end
    end
end compile-only

#tree-lists [* | tree] -> [* | lists]
# Every list of nodes in the tree, the tree itself first.
word tree-lists
    list-new let t out in out t __tree-lists out end
end compile-only

#__tree-nodes [*, out | list] -> [*]
word __tree-nodes
    let out l in
        l list-length for i in
            l i list-get
            let n in
                out n list-append drop
                n "children" map-get if out swap __tree-nodes else drop end
                n "parts" map-get if out swap __tree-nodes else drop end
            end
        end
    end
end compile-only

#tree-nodes [* | tree] -> [* | nodes]
# Every node of the tree in the order of the source, a block's before those
# in it, its parts among them.
word tree-nodes
    list-new let t out in out t __tree-nodes out end
end compile-only
