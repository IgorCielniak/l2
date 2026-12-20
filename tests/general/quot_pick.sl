# A quotation's code reads the stack below the cells it was given with
# pick (libl2c's eval runs such code in a context of its own, reached
# through qcall's jump, and has to take those cells from the native stack).

import stdlib.sl
import quot.sl

word main
    5 6
    with a b in
        q( a b | 2 pick puti " " write_buf 0 pick puti " " write_buf a @ b @ + puti cr 2drop drop )
        with qq in
            512 "x" qq @ qcall
            qq @ qfree
        end
    end
    q( 3 pick puti cr 2drop 2drop )
    with qs in 7 8 "yz" qs @ qcall end
    0
end
