import stdlib.sl
import strbuf.sl

# The string builder: appends of strings, characters and numbers (all of
# the int range), growth past the initial capacity, and reset.
word main
    4 strbuf_new
    "count: " strbuf_append 42 strbuf_append_int 32 strbuf_append_char
    -7 strbuf_append_int 32 strbuf_append_char
    0 strbuf_append_int 32 strbuf_append_char
    -9223372036854775807 1 - strbuf_append_int 32 strbuf_append_char
    9223372036854775807 strbuf_append_int
    dup strbuf_str puts
    dup strbuf_len@ puti cr
    dup strbuf_cap@ 55 >= puti cr

    # 1000 appends grow the buffer many times; the contents survive.
    strbuf_reset
    0 while dup 1000 < do
        swap over 10 % 48 + strbuf_append_char swap 1 +
    end drop
    dup strbuf_len@ puti cr
    dup strbuf_str drop 990 + 10 write_buf cr
    "" strbuf_append dup strbuf_len@ puti cr
    strbuf_free
    0
end
