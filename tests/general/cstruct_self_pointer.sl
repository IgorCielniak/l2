import stdlib.sl

# A cfield pointing to a struct (also the one being defined, with or
# without a space before the *) is a pointer.
cstruct Node
    cfield v i64
    cfield next struct Node *
    cfield prev struct Node*
end

word main
    Node.size puti cr
    Node.prev.offset puti cr
    0
end
