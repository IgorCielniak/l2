import stdlib.sl

# Address arithmetic taken into loads and stores in the SSA form (-O3):
# base + constant + index * 8 where the index's scaling is read by two
# addresses (a skip list's level), or by an address and as a value; a
# shift by 3 as the scaling; byte cells at index * 2 and * 4; an index
# plus a constant.

[*, ptr, s:ptr | lvl:int] -> [* | v:any]
word levels
    let x s lvl in
        x 24 + lvl 8 * + @
        s 40 + lvl 8 * + over !
        s 40 + lvl 8 * + @ +
    end
end noinline

[*, p:ptr | i:int] -> [* | v:any]
word seen
    let p i in
        p i 8 * + @ i 8 * +
    end
end noinline

[*, p:ptr | i:int] -> [* | v:any]
word shifted
    let p i in
        p 16 + i 3 shl + @
    end
end noinline

[*, p:ptr | i:int] -> [* | v:int]
word halves
    let p i in
        p i 2 * + u8@ p i 4 * + 1 + u8@ 100 * +
    end
end noinline

[*, p:ptr | i:int] -> [* | v:any]
word next_cell
    let p i in
        p i 1 + 8 * + @ p i 2 + 8 * + 7 !
    end
end noinline

word main
    128 alloc
    16 for dup 16 r@ - 8 * + r@ 11 * ! end
    dup dup 2 levels puti 32 putc dup dup 0 levels puti cr
    dup 3 seen puti 32 putc dup 0 seen puti cr
    dup 1 shifted puti 32 putc dup 5 shifted puti cr
    dup 9 + 77 u8! dup 16 + 5 u8! dup 17 + 6 u8! dup 8 halves puti 32 putc dup 4 halves puti cr
    dup 3 next_cell puti 32 putc dup 40 + @ puti cr
    128 free
    0
end
