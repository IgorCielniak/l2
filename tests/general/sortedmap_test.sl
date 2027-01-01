import stdlib.sl
import sortedmap.sl
import rand.sl

# The skip-list sorted map: set / get / has / del, replacing values, ordered
# iteration after inserting in random order, deleting half, the searches
# (lower, upper, floor, first, last), a custom (descending) order, clear.

[*, key:int | value:int] -> [*]
word show_pair swap puti '=' putc puti space end

# "key=value", or "none" for 0.
[* | node:ptr] -> [*]
word show_node
    dup 0 == if drop "none" write_buf else dup sm_node_key puti '=' putc sm_node_value puti end space
end

# Clears ok when a key is not above the previous one.
[*, prev:int, ok:bool, key:int | value:any] -> [*, prev:int | ok:bool]
word check_order
    drop rot over < rot and
end

[*, total:int, key:int | value:int] -> [* | total:int]
word sum_kv + +
end

# Descending order.
[*, a:int | b:int] -> [* | n:bool]
word desc
    swap 2dup < if 2drop -1 else > end
end

word main
    sm_new
    dup sm_len puti cr                          # 0
    30 300 sm_set 10 100 sm_set 20 200 sm_set -5 -50 sm_set
    dup as SortedMap(int) foreach show_pair end cr                     # -5=-50 10=100 20=200 30=300
    dup 20 sm_find swap puti space puti cr        # 200 1
    dup 25 sm_find swap puti space puti cr        # 0 0
    dup 10 sm_contains? puti dup 11 sm_contains? puti cr # 10
    20 222 sm_set dup 20 sm_find drop puti cr     # 222
    dup sm_len puti cr                          # 4
    20 sm_remove puti 20 sm_remove puti cr              # 10
    dup as SortedMap(int) foreach show_pair end cr                     # -5=-50 10=100 30=300
    dup sm_first show_node dup sm_last show_node cr       # -5=-50 30=300
    dup 10 sm_lower show_node dup 11 sm_lower show_node dup 31 sm_lower show_node cr  # 10=100 30=300 none
    dup 10 sm_upper show_node dup -6 sm_upper show_node dup 30 sm_upper show_node cr  # 30=300 -5=-50 none
    dup 10 sm_floor show_node dup 29 sm_floor show_node dup -6 sm_floor show_node cr  # 10=100 10=100 none
    dup sm_first sm_node_next dup 999 sm_node_value! drop
    dup 10 sm_find drop puti cr                   # 999
    sm_clear dup sm_len puti space dup sm_first show_node dup sm_last show_node cr   # 0 none none

    # 2000 keys (0, 3, 6, .. 5997) in a random order
    RNG_SIZE alloc 12 xs64_init let r in
        16000 alloc let a in
            0 while dup 2000 < do a over 8 * + over 3 * ! 1 + end drop
            r a 2000 rng_shuffle
            0 while dup 2000 < do
                swap a 2 pick 8 * + @ dup 2 * sm_set swap 1 +
            end drop
            a 16000 free
        end
        r RNG_SIZE free
    end
    dup sm_len puti cr                          # 2000
    -1 1 2 pick as SortedMap(int) foreach check_order end puti space drop cr   # 1: strictly ascending
    0 over as SortedMap(int) foreach sum_kv end puti cr                # 3 * (0 + 3 + .. + 5997) = 17991000
    # delete the even keys
    0 while dup 6000 < do swap over sm_remove drop swap 6 + end drop
    dup sm_len puti cr                          # 1000
    -1 1 2 pick as SortedMap(int) foreach check_order end puti space drop cr   # 1
    dup 3000 sm_contains? puti space dup 3003 sm_contains? puti cr # 0 1
    dup 3000 sm_lower show_node dup 3000 sm_floor show_node dup 3003 sm_upper show_node cr   # 3003=6006 2997=5994 3009=6018
    dup sm_first show_node dup sm_last show_node cr    # 3=6 5997=11994
    # walk the nodes from 5900 on
    dup 5900 sm_lower while dup 0 != do dup sm_node_key puti space sm_node_next end drop cr
    sm_free

    # descending order
    q( desc ) sm_new_cmp
    1 10 sm_set 3 30 sm_set 2 20 sm_set
    dup as SortedMap(int) foreach show_pair end cr                     # 3=30 2=20 1=10
    dup 2 sm_upper show_node dup sm_last show_node cr  # 1=10 1=10
    sm_free
    0
end
