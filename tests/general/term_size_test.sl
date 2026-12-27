# term.sl: term_size and term_color? off a terminal, and the SGR
# sequences written and appended.
import stdlib.sl
import strbuf.sl
import arr.sl
import term.sl
word main
    99 term_size puti 32 putc puti cr
    99 term_color? puti cr
    SGR_RED term_sgr "red" write_buf term_reset cr
    16 strbuf_new SGR_BOLD strbuf_append_sgr SGR_GREEN 10 + strbuf_append_sgr
    dup strbuf_str
    let a n in n for j in j a swap + u8@ dup 27 == if drop "ESC" write_buf else putc end end end cr
    strbuf_free
    0
end
