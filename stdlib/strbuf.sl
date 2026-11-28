# strbuf - a growable string buffer
#
# Build a string piece by piece, then read it back with strbuf_str:
#
#   64 strbuf_new
#   "count: " strbuf_append 42 strbuf_append_int 10 strbuf_append_char
#   dup strbuf_str write_buf
#   strbuf_free
#
# The append words leave the buffer on the stack, so calls chain.  The
# buffer grows as needed (to at least twice its size), so the address
# strbuf_str returns is valid only until the next append.
#
# Layout (24 bytes, heap allocated):
#   [sb + 0]   data address
#   [sb + 8]   length
#   [sb + 16]  capacity

import stdlib.sl
import hma.sl

#strbuf_data@ [* | sb] -> [* | addr]
word strbuf_data@ @ end

#strbuf_len@ [* | sb] -> [* | len]
word strbuf_len@ 8 + @ end

#strbuf_cap@ [* | sb] -> [* | cap]
word strbuf_cap@ 16 + @ end

#strbuf_new [* | capacity] -> [* | sb]
# A new, empty buffer with room for `capacity` bytes (at least 16).
word strbuf_new
    16 max
    with cap in
        24 halloc
        dup cap @ halloc !
        dup 8 + 0 !
        dup 16 + cap @ !
    end
end

#strbuf_free [* | sb] -> [*]
word strbuf_free
    dup strbuf_data@ hfree
    hfree
end

#strbuf_reset [* | sb] -> [* | sb]
# Empties the buffer, keeping its memory.
word strbuf_reset
    dup 8 + 0 !
end

#strbuf_str [* | sb] -> [*, addr | len]
# The contents so far (not NUL-terminated).
word strbuf_str
    dup strbuf_data@ swap strbuf_len@
end

#strbuf_reserve [*, sb | extra] -> [* | sb]
# Makes room for `extra` more bytes.
word strbuf_reserve
    with sb extra in
        sb @ strbuf_len@ extra @ +
        dup sb @ strbuf_cap@ > if
            sb @ strbuf_cap@ 2 * max
            with cap in
                sb @ 16 + cap @ !
                sb @ dup strbuf_data@ cap @ hrealloc !
            end
        else
            drop
        end
        sb @
    end
end

#strbuf_append [*, sb, addr | len] -> [* | sb]
word strbuf_append
    with sb src n in
        sb @ n @ strbuf_reserve
        dup strbuf_data@ over strbuf_len@ + src @ n @ memcpy 2drop
        dup 8 + over strbuf_len@ n @ + !
    end
end

#strbuf_append_char [*, sb | byte] -> [* | sb]
word strbuf_append_char
    with sb c in
        sb @ 1 strbuf_reserve
        dup strbuf_data@ over strbuf_len@ + c @ c!
        dup 8 + over strbuf_len@ 1 + !
    end
end

# strbuf_append_digits [*, sb | n] -> [* | sb]
# Appends a non-negative n in decimal.
word strbuf_append_digits
    dup 10 < if
        48 + strbuf_append_char
    else
        over over 10 / strbuf_append_digits drop
        10 % 48 + strbuf_append_char
    end
end

#strbuf_append_int [*, sb | n] -> [* | sb]
# Appends n in decimal.
word strbuf_append_int
    dup 0 < if
        swap 45 strbuf_append_char swap
        # Negate the quotient and the last digit separately, so the most
        # negative number works too.
        dup 10 / neg dup 0 > if
            rot swap strbuf_append_digits swap
        else
            drop
        end
        10 % neg 48 + strbuf_append_char
    else
        strbuf_append_digits
    end
end
