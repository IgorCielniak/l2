import stdlib.sl
import set.sl

# Integer and string sets: add / has / remove, growth past the initial
# capacity, re-adding removed members, iteration accumulating on the
# caller's stack, the string set's own copies, clear and free; and
# hashmap.sl's hm_each.

#sum_up [*, total | x] -> [* | total]
word sum_up +
end

#count_str [*, count, total, addr | len] -> [*, count | total]
# Counts a member and adds up its length and first byte.
word count_str
    dup 0 > if over c@ + end nip + swap 1 + swap
end

#key_str [*, buf | i] -> [*, addr | len]
# "k<i>", written at buf.
word key_str
    uint>str with b a n in
        b @ 'k' c!
        b @ 1 + a @ n @ memcpy 2drop
        b @ n @ 1 +
    end
end

#sum_pairs [*, total, key | val] -> [* | total]
word sum_pairs * +
end

word main
    # ── integers ──
    4 iset_new
    5 iset_add puti cr                  # 1
    5 iset_add puti cr                  # 0
    -7 iset_add drop 0 iset_add drop
    5 iset_has? puti cr                  # 1
    6 iset_has? puti cr                  # 0
    0 iset_has? puti cr                  # 1
    5 iset_remove puti cr               # 1
    5 iset_remove puti cr               # 0
    5 iset_has? puti cr                  # 0
    dup iset_len puti cr              # 2
    # 1000 members: the set grows several times
    0 while dup 1000 < do swap over 3 * iset_add drop swap 1 + end drop
    dup iset_len puti cr              # 1001 (-7, 0 and 0, 3, .. 2997)
    0 over q( sum_up ) iset_each puti cr    # 1498493
    0 while dup 1000 < do swap over 6 * iset_remove drop swap 1 + end drop
    dup iset_len puti cr              # 501
    1500 iset_has? puti cr               # 0 (even multiple of 3: removed)
    1503 iset_has? puti cr               # 1
    5 iset_add puti cr                  # 1
    iset_clear dup iset_len puti cr   # 0
    9 iset_add puti cr                  # 1
    iset_free

    # ── strings ──
    2 sset_new
    "apple" sset_add puti cr            # 1
    "apple" sset_add puti cr            # 0
    "pear" sset_add drop "" sset_add puti cr   # 1: the empty string
    "apple" sset_has? puti cr            # 1
    "appl" sset_has? puti cr             # 0
    "" sset_has? puti cr                 # 1
    dup sset_len puti cr              # 3
    # the set keeps its own copy
    16 alloc with buf in
        buf @ "kiwi" memcpy sset_add puti cr     # 1
        buf @ 'K' c!
        "kiwi" sset_has? puti cr                  # 1
        buf @ 4 sset_has? puti cr                 # 0 ("Kiwi")
        "kiwi" sset_find sset_slot_str puts      # kiwi
        buf @ 16 free
    end
    "pear" sset_remove puti cr          # 1
    "pear" sset_remove puti cr          # 0
    "pear" sset_has? puti cr             # 0
    "pear" sset_add puti cr             # 1: back in
    dup sset_len puti cr              # 4
    0 0 2 pick q( count_str ) sset_each swap puti 32 putc puti cr   # 4 and 13 + 'a'+'p'+'k'
    # many members: "k0" .. "k1999", then remove the even ones
    64 alloc with buf in
        0 while dup 2000 < do
            swap buf @ 2 pick key_str sset_add drop swap 1 +
        end drop
        dup sset_len puti cr          # 2004
        0 while dup 2000 < do
            swap buf @ 2 pick key_str sset_remove drop swap 2 +
        end drop
        dup sset_len puti cr          # 1004
        "k1999" sset_has? puti cr        # 1
        "k1998" sset_has? puti cr        # 0
        "k0" sset_has? puti cr           # 0
        buf @ 64 free
    end
    # insert exposes the slot and its value cell
    "apple" sset_insert puti 32 putc sset_value puti cr     # 0 0: present, value 0
    "fig" sset_insert puti 42 sset_value! cr         # 1
    "fig" sset_find sset_value puti cr              # 42
    "nope" sset_find puti cr                         # 0
    sset_clear dup sset_len puti cr                # 0
    "apple" sset_has? puti cr                         # 0
    "apple" sset_add puti cr                         # 1
    sset_free

    # ── hm_each ──
    8 hm_new
    2 10 hm_set 3 100 hm_set 4 1000 hm_set
    0 over q( sum_pairs ) hm_each puti cr                # 4320
    hm_free
    0
end
