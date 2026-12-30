# A let name without a type of its own has that of the value in it: q.x@ is a
# field of the struct a list, a word or a field gave.
import stdlib.sl
import dyn_arr.sl
import str.sl

struct Node
    field x int
    field next Node*
    field name str
end

[*, l:List(Node) | i:int] -> [* | n:Node]
word elem da_get end

[* | x:int] -> [* | n:Node]
word node Node.size alloc as Node let x n:Node in x n.x! n end end

# (no name of the word has a type)
[* | n:Node] -> [* | int]
word twice let q in 2 q.x+! q.x@ q.x@ + end end

[*] -> [* | status:int]
word main
    20 node dup twice puti cr Node.size free
    4 da_new 1 node 2 node let l:List(Node) a:Node b:Node in
        b a.next! "bo" b.name!
        l a da_push b da_push l!
        # taken out of a list, read and set
        l 0 da_get let q in q.x@ puti cr 5 q.x+! q.x@ puti cr 1 q.x! end
        # a field that is a struct's address, a str in it
        l 0 da_get let q in q.next@ let n in n.x@ puti cr n.name@ puts end end
        # what a word gives
        l 1 elem let e in e.x@ puti cr end
        # the ends of a chain: the name goes on being a Node
        a let q in while q do q.x@ puti cr q.next@ q! end end
        # set again in a loop, to 0 too
        a let q in 2 for q.x@ puti cr b q! end 0 q! q 0 == if "none" puts end end
        # one of two
        l da_len 5 > if a else b end let y in y.x@ puti cr end
        # a list in a name without a type
        l let m in m da_len for i in m i da_get let z in z.x@ puti cr end end end
        l da_free a Node.size free b Node.size free
    end
    0
end
