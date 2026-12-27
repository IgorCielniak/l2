import stdlib.sl
import arr.sl
import str.sl
import strbuf.sl
import json.sl

# strbuf_append of every length to 40 from every place in a cell, at every
# fill of a small buffer (so with and without growth), from the buffer
# itself too: against a copy made byte by byte.

global want

word check
    let sb n what:str in
        sb strbuf_len n != if "wrong length after " write_buf what puts ret end
        sb strbuf_data want @ n memeq not if "wrong bytes after " write_buf what puts end
    end
end

word one
    let src fill len in
        16 strbuf_new let sb in
            fill for i in sb 200 i + 255 band strbuf_append_char drop want @ i + 200 i + 255 band u8! end
            sb src len strbuf_append drop
            len for i in src i + u8@ want @ fill + i + swap u8! end
            sb fill len + "a copy" check
            # a part of the buffer after itself
            sb strbuf_len 2 / let half in
                sb sb strbuf_data half + half strbuf_append drop
                half for i in want @ half + i + u8@ want @ fill + len + i + swap u8! end
                sb fill len + half + "a part of itself" check
            end
            sb strbuf_free
        end
    end
end

word main
    256 halloc want!
    64 halloc let from in
        64 for i in from i + i 7 * 3 + u8! end
        41 for len in 8 for at in 20 for fill in from at + fill len one end end end
        from hfree
    end
    want @ hfree
    "abc" "" str_cat 2dup puts str_free "" "" str_cat 2dup puts dup puti cr str_free
    64 strbuf_new "" json_emit_string "a \"b\"\n" json_emit_string "plain" json_emit_string strbuf_detach 2dup puts str_free
    0
end
