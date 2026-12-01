import stdlib.sl
import arr.sl
import dyn_arr.sl
import strbuf.sl
import net.sl
import float.sl
import term.sl

# Stdlib words no other test uses: list copies and searches, sorted byte
# copies, dynamic array clones, byte order, float printing, string buffer
# capacity and digits, terminal control sequences.
word main
    [ 5 3 9 1 ] with l in
        l @ arr_clone with c in
            c @ list_len puti cr
            c @ 2 arr_get puti cr
            2 c @ arr_item_ptr @ puti cr
            c @ 9 arr_contains puti cr
            c @ 7 arr_contains puti cr
            c @ 9 arr_find puti cr
            c @ 7 arr_find puti cr
            c @ arr_free
        end
        3 8 * alloc with dst in
            dst @ l @ list_data 3 arr_copy_elements
            dst @ @ puti " " write_buf dst @ 16 + @ puti cr
            dst @ 3 8 * free
        end
        l @ arr_free
    end
    "dcab" sorted8 dup 4 puts 4 free
    [ 4 2 3 1 ] dup list_data 4 sorted dup @ puti " " write_buf dup 24 + @ puti cr 32 free arr_free
    2 arr_new dup 10 arr_push dup 20 arr_push
    dup dyn_arr_clone
    dup arr_len puti " " write_buf dup 1 dyn_arr_get puti cr
    dyn_arr_free dyn_arr_free
    0x1234 ntohs puti cr
    0x12345678 ntohl puti cr
    1.5 fput cr
    4 strbuf_new 100 strbuf_reserve
    dup strbuf_cap@ 100 >= puti cr
    12345 strbuf_append_digits
    dup strbuf_str puts
    strbuf_free
    term_alt_screen_on term_cursor_hide term_clear term_home term_cursor_show term_alt_screen_off cr
    0
end
