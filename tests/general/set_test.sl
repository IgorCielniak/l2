import stdlib.sl
import set.sl

# Integer and string sets: add / has / remove, growth past the initial
# capacity, re-adding removed members, iteration accumulating on the
# caller's stack, the string set's own copies, clear and free; and
# foreach over hashmap.sl's map.

[*, total:int | int] -> [* | total:int]
word sum_up +
end

# Counts a member and adds up its length and first byte.
[*, count:int, total:int, addr:ptr | len:int] -> [*, count:int | total:int]
word count_str
    dup 0 > if over u8@ + end nip + swap 1 + swap
end

# "k<i>", written at buf.
[*, buf:ptr | i:int] -> [*, addr:ptr | len:int]
word key_str
    uint>str let b a n in
        b 'k' u8!
        b 1 + a n memcpy 2drop
        b n 1 +
    end
end

[*, total:int, key:int | val:int] -> [* | total:int]
word sum_pairs * +
end

word main
    # ── integers ──
    4 iset_new
    5 iset_add puti cr                  # 1
    5 iset_add puti cr                  # 0
    -7 iset_add drop 0 iset_add drop
    dup 5 iset_contains? puti cr         # 1
    dup 6 iset_contains? puti cr         # 0
    dup 0 iset_contains? puti cr         # 1
    5 iset_remove puti cr               # 1
    5 iset_remove puti cr               # 0
    dup 5 iset_contains? puti cr         # 0
    dup iset_len puti cr              # 2
    # 1000 members: the set grows several times
    0 while dup 1000 < do swap over 3 * iset_add drop swap 1 + end drop
    dup iset_len puti cr              # 1001 (-7, 0 and 0, 3, .. 2997)
    0 over as Set(int) foreach sum_up end puti cr    # 1498493
    0 while dup 1000 < do swap over 6 * iset_remove drop swap 1 + end drop
    dup iset_len puti cr              # 501
    dup 1500 iset_contains? puti cr      # 0 (even multiple of 3: removed)
    dup 1503 iset_contains? puti cr      # 1
    5 iset_add puti cr                  # 1
    iset_clear dup iset_len puti cr   # 0
    9 iset_add puti cr                  # 1
    iset_free

    # ── strings ──
    2 sset_new
    "apple" sset_add puti cr            # 1
    "apple" sset_add puti cr            # 0
    "pear" sset_add drop "" sset_add puti cr   # 1: the empty string
    dup "apple" sset_contains? puti cr   # 1
    dup "appl" sset_contains? puti cr    # 0
    dup "" sset_contains? puti cr        # 1
    dup sset_len puti cr              # 3
    # the set keeps its own copy
    16 alloc let buf in
        buf "kiwi" memcpy sset_add puti cr     # 1
        buf 'K' u8!
        dup "kiwi" sset_contains? puti cr         # 1
        dup buf 4 sset_contains? puti cr        # 0 ("Kiwi")
        dup "kiwi" sset_slot sset_slot_str puts  # kiwi
        buf 16 free
    end
    "pear" sset_remove puti cr          # 1
    "pear" sset_remove puti cr          # 0
    dup "pear" sset_contains? puti cr    # 0
    "pear" sset_add puti cr             # 1: back in
    dup sset_len puti cr              # 4
    0 0 2 pick as Set(str) foreach count_str end swap puti 32 putc puti cr   # 4 and 13 + 'a'+'p'+'k'
    # many members: "k0" .. "k1999", then remove the even ones
    64 alloc let buf in
        0 while dup 2000 < do
            swap buf 2 pick key_str sset_add drop swap 1 +
        end drop
        dup sset_len puti cr          # 2004
        0 while dup 2000 < do
            swap buf 2 pick key_str sset_remove drop swap 2 +
        end drop
        dup sset_len puti cr          # 1004
        dup "k1999" sset_contains? puti cr # 1
        dup "k1998" sset_contains? puti cr # 0
        dup "k0" sset_contains? puti cr  # 0
        buf 64 free
    end
    # insert exposes the slot and its value cell
    "apple" sset_insert puti 32 putc sset_value puti cr     # 0 0: present, value 0
    "fig" sset_insert puti 42 sset_value! cr         # 1
    dup "fig" sset_slot sset_value puti cr          # 42
    dup "nope" sset_slot as int puti cr                     # 0
    sset_clear dup sset_len puti cr                # 0
    dup "apple" sset_contains? puti cr                # 0
    "apple" sset_add puti cr                         # 1
    sset_free

    # ── foreach over a map ──
    8 hm_new
    2 10 hm_set 3 100 hm_set 4 1000 hm_set
    0 over as Map(int int) foreach sum_pairs end puti cr                # 4320
    hm_free
    0
end
