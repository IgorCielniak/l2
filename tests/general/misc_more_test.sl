import stdlib.sl
import dyn_arr.sl
import arr.sl
import math.sl
import net.sl
import hash.sl
import encoding.sl
import argparse.sl
import fs.sl
import str.sl

# dyn_arr.sl's edits at an index and the rest; io.sl's console words and
# arg; math.sl's div_round and mix64; net.sl's Unix sockets, timeouts and
# shutdown; hash.sl's hmac_sha256; argparse's ap_get_all.

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

[* | da:ptr] -> [* | da:ptr]
word show dup da_data over da_len put_cells end

[*, acc:int | int] -> [* | acc:int]
word add_to + end

[*, a:int | b:int] -> [* | order:int]
word by_desc swap cmp end

[* | sl:List(str)] -> [*]
word showall
    dup strlist_len puti space
    dup strlist_len for j in j over swap strlist_get write_buf space end
    strlist_free cr
end

word main
    4 da_new 1 da_push 2 da_push 3 da_push
    0 9 da_insert 99 8 da_insert 2 7 da_insert show
    1 da_remove puti space 99 da_remove puti space -1 da_remove puti space show
    0 da_swap_remove puti space show
    dup da_last puti space dup 7 da_find puti space dup 42 da_find puti cr
    [ 10 20 30 ] let xs in xs arr_data 3 da_extend xs arr_free end show
    da_reverse show
    0 over as List(int) foreach add_to end puti cr
    q( by_desc ) da_sort_by show
    2 da_truncate show 9 da_truncate show da_clear dup da_len puti dup da_last puti cr
    da_free

    space 3 spaces 0 spaces -2 spaces 42 putiln -1 putuln
    [ 1 -2 3 ] dup arr_put arr_free [ ] dup arr_put arr_free
    0 arg nip 0 > puti 99 arg puti as int puti -1 arg puti as int putiln

    7 2 div_round puti space -7 2 div_round puti space 5 3 div_round puti space
    -5 3 div_round puti space 7 -2 div_round puti space 1 3 div_round puti cr
    0 mix64 puti space 1 mix64 puti space 1 mix64 2 mix64 != puti cr

    # Unix sockets: listen, connect, accept, a timeout, shutdown (the path
    # is under /tmp, short: a deep $TMPDIR would pass the 108-byte limit)
    "/tmp/l2u-" mkdtemp ignore
    let d dn in
        d dn "sock" path_join
        let pa pn in
            pa pn 4 unix_listen either
            dup 0 >= puti space
            pa pn unix_connect either dup 0 >= puti space
            let srv cl in
                srv tcp_accept either dup 0 >= puti space
                let conn in
                    cl "ping" sock_send_all as int puti space
                    8 alloc let buf in
                        conn buf 4 1000 sock_recv_exact either puti space buf 4 write_buf space
                        conn 100 sock_set_timeout as int puti space
                        conn buf 1 sock_recv either puti space
                        cl SHUT_WR sock_shutdown as int puti space
                        conn buf 1 sock_recv either puti space
                        buf 8 free
                    end
                    conn close ignore
                end
                cl close ignore srv close ignore
            end
            "x" 200 str_repeat 2dup 4 unix_listen nip as int puti cr str_free
            pa pn unlink ignore
            pa pn str_free
        end
        d dn rmdir ignore d dn str_free
    end

    # RFC 4231 test cases 1 and 2, and a key longer than a block
    64 alloc let out in
        20 alloc dup 20 11 memset_bytes
        dup 20 "Hi There" out hmac_sha256 20 free
        out 32 to_hex 2dup puts str_free
        "Jefe" "what do ya want for nothing?" out hmac_sha256
        out 32 to_hex 2dup puts str_free
        "k" 100 str_repeat 2dup "msg" out hmac_sha256 str_free
        out 32 to_hex 2dup puts str_free
        out 64 free
    end

    "t" "" ap_new "inc" 73 "include dir" ap_option "file" "input" ap_positional
    4 cells alloc let av in
        av 0 "-Ia" drop cell! av 1 "--inc=b" drop cell!
        av 2 "f.sl" drop cell! av 3 "-Ic" drop cell!
        dup av 4 ap_parse_args puti cr
        dup "inc" ap_get_all showall
        dup "file" ap_get_all showall
        dup "nope" ap_get_all showall
        dup av 1 ap_parse_args drop
        dup "inc" ap_get_all showall
        av 4 cells free
    end
    ap_free
    0
end
