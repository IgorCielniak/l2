import stdlib.sl

# ct-definition-body gives a body with control flow as the parser's ops:
# its labels, branches, for loops, with blocks and lists, for a
# runtime word and for a compile-only one.
word f
    1 if 2 else 0 if 3 else 4 end end
    3 for 1 if break end end
    while 0 do end
    begin 1 again
end
word g
    1 2 with a b in a @ b @ + end
    [ 1 [ 2 ] ] drop "x\ty" drop
end
compile-only
word body-of
    ct-definition-body-by-name drop
    "" swap
    dup list-length for
        list-pop-front drop
        dup "op" map-get drop
        swap "data" map-get drop repr
        " " swap string-append string-append "\n" string-append
        rot swap string-append swap
    end
    drop
end
compile-only
word fbody "literal" "f" body-of ct-op-emit end
immediate
word gbody "literal" "g" body-of ct-op-emit end
immediate

word main
    fbody puts
    gbody puts
    0
end
