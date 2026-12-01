import stdlib.sl
import strbuf.sl

# A string built from 3000000 numbers and separators, then its length.
word main
    16 strbuf_new
    3000000 for r@ strbuf_append_int 44 strbuf_append_char end
    dup strbuf_len@ puti cr
    strbuf_free
    0
end
