# Each construct l2s takes, its output compared with the program l2c builds
# (tools/test_selfhost.py).
import ../prims.sl
import out.sl
import ../tests/out.sl

# forward reference and recursion
word fact
    dup 2 < if
        drop 1
    else
        dup 1 - fact *
    end
end

word sq dup * end

word hyp2
    with a b in
        a @ a @ * b @ b @ * +
    end
end

word shadow
    1 2
    with x y in
        x @ putn sp
        10
        with x in
            x @ putn sp y @ putn sp
            x 11 !
            x @ putn sp
        end
        x @ putn cr
    end
end

word early
    with n in
        10 for
            n @ r@ == if
                r@ ret
            end
        end
        -1
    end
end

word loops
    5 for r@ putn end cr
    3 for 2 for r@ putn end sp end cr
    0 begin 1 + dup 5 == if break end again putn cr
    5 for r@ 2 % 0 == if continue end r@ putn end cr
    3 while dup 0 > do dup putn 1 - end drop cr
    10 while dup 0 > do
        1 -
        dup 7 == if continue end
        dup 3 == if break end
        dup putn
    end drop cr
    0 for 99 putn end
    -3 for 99 putn end
    4 for
        r@
        with k in
            k @ 2 == if continue end
            k @ 1 == if break end
            k @ putn
        end
    end cr
end

word lits
    0xff putn sp 0b101 putn sp 0o17 putn sp 1_000_000 putn sp -7 putn sp +7 putn sp
    0xffffffffffffffff putn sp -0x10 putn cr
    'A' putn sp '\n' putn sp '\x41' putn sp '\'' putn sp '\\' putn sp 'é' putn sp '\0' putn sp '"' putn cr
    "tab\there \"q\" back\\slash\n" puts
    "multi
line" puts cr
    "abc" drop "abc" drop == putn sp "abc" nip putn sp "" nip putn cr
end

const ten 10
const greeting "hi\n"
const plus +

inline word twice 2 * end

inline word clamp0
    with v in
        v @ 0 < if 0 else v @ end
    end
end

# a name the caller binds too: the caller's is hidden here
inline word tally
    with n in
        n @ 1 +
    end
end

preserve word kept 1 end

word plain 2 end noinline

word goto-loop
    0
    label again
    1 +
    dup 3 < if goto again end
    putn cr
end

word consts-and-inline
    ten putn sp greeting puts
    3 4 plus putn sp
    21 twice putn sp
    -5 clamp0 putn sp 7 clamp0 putn sp
    100 with n in 5 tally putn sp n @ putn end cr
    4 for r@ twice putn end sp kept plain + putn cr
end

word main
    5 fact putn sp 3 4 hyp2 putn sp 9 &sq call putn cr
    shadow
    3 early putn sp 20 early putn cr
    loops
    lits
    argc putn cr
    goto-loop
    consts-and-inline
    1 2 3 drop drop
end
