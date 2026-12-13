# strbuf - a growable string buffer
#
# Build a string piece by piece, then read it back with strbuf_str:
#
#   64 strbuf_new
#   "count: " strbuf_append 42 strbuf_append_int 10 strbuf_append_char
#   dup strbuf_str write_buf
#   strbuf_free
#
# strbuf_detach hands the contents over as a string of its own (and frees
# the rest of the buffer); such strings, and those the str, fmt, fs and
# process libraries return, are freed with str_free.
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
# The address of the contents; it changes when the buffer grows.
word strbuf_data@ @ end

#strbuf_len@ [* | sb] -> [* | len]
# The number of bytes in the buffer.
word strbuf_len@ 8 + @ end

#strbuf_cap@ [* | sb] -> [* | cap]
# The number of bytes the buffer holds before it has to grow.
word strbuf_cap@ 16 + @ end

#strbuf_new [* | capacity] -> [* | sb]
# A new, empty buffer with room for `capacity` bytes (at least 16).
word strbuf_new
    16 max
    with cap in
        24 halloc
        dup 0 == if "strbuf: out of memory" die end
        cap @ halloc
        dup 0 == if "strbuf: out of memory" die end
        over swap !
        dup 8 + 0 !
        dup 16 + cap @ !
    end
end

#strbuf_free [* | sb] -> [*]
# Frees the buffer and its contents.
word strbuf_free
    dup strbuf_data@ hfree
    hfree
end

#strbuf_detach [* | sb] -> [*, addr | len]
# The contents as a string of their own, NUL-terminated (the terminator is
# not counted in len); the buffer itself is freed.  Free the string with
# str_free.
word strbuf_detach
    0 strbuf_append_char
    dup strbuf_data@ over strbuf_len@ 1 -
    rot hfree
end

#str_free [*, addr | len] -> [*]
# Frees a string from strbuf_detach (or a word built on it).
word str_free
    drop hfree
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
# Makes room for `extra` more bytes.  When the memory cannot be had, the
# program ends with "strbuf: out of memory" (a buffer that did not grow
# would be written past its end).
word strbuf_reserve
    with sb extra in
        sb @ strbuf_len@ extra @ +
        dup sb @ strbuf_cap@ > if
            dup 0 < if "strbuf: out of memory" die end
            sb @ strbuf_cap@ 2 * max
            with cap in
                sb @ strbuf_data@ cap @ hrealloc
                dup 0 == if "strbuf: out of memory" die end
                sb @ swap !
                sb @ 16 + cap @ !
            end
        else
            drop
        end
        sb @
    end
end

#strbuf_append [*, sb, addr | len] -> [* | sb]
# Appends the len bytes at addr, growing the buffer as needed.
word strbuf_append
    with sb src n in
        sb @ n @ strbuf_reserve
        dup strbuf_data@ over strbuf_len@ + src @ n @ memcpy 2drop
        dup 8 + over strbuf_len@ n @ + !
    end
end

#strbuf_append_char [*, sb | byte] -> [* | sb]
# Appends one byte, growing the buffer as needed.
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
    # the number of digits (powers of 10 up to n: 19 at most), room for
    # them all at once, then the digits from the last
    1 10
    while 2 pick over >= 2 pick 19 < and do
        10 * swap 1 + swap
    end
    drop
    with sb n d in
        sb @ d @ strbuf_reserve
        dup strbuf_data@ over strbuf_len@ + d @ +
        n @ swap
        d @ for
            1 - swap dup 10 / tuck 10 * - 48 +
            2 pick swap c! swap
        end
        2drop
        dup 8 + over strbuf_len@ d @ + !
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
