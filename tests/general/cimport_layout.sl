import stdlib.sl
import float.sl
cimport "cimport_layout.h"

# Structs from a header laid out as the C compiler lays them out: runs of
# bit-fields, a flexible array member, fields of the header's typedefs; and
# the typedefs in the functions' signatures (a real is a double, a byte one
# byte, a color an int).

word p puti cr end
word pf 1000.0 f* float>int puti cr end

word main
    outer_t.size p outer_t.d.offset p outer_t.cb.offset p outer_t.name.offset p
    outer_t.ch.offset p outer_t.uc.offset p outer_t.in2.offset p outer_t.f.offset p
    small_bits.size p small_bits.c.offset p
    split_bits.size p split_bits.s.offset p
    typed.size p typed.w.offset p typed.r.offset p typed.k.offset p typed.tail.offset p
    un.size p
    # (the bit-fields' bytes, and the fields after them, where the C code
    # writes them: flags 5 and more 17 in byte 56, big's low byte next)
    outer_t.size alloc
    dup fill
    dup 56 + u8@ p
    dup 57 + u8@ p
    dup outer_t.ch.offset + u8@ putc cr
    dup outer_t.uc.offset + u8@ p
    outer_t.size free
    3.0 half pf
    3.0 half2 pf
    300 lowb p
    0 next_color p
    0
end
