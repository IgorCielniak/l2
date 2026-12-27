import ../../stdlib/stdlib.sl
import ../../stdlib/json.sl
import ../../stdlib/arena.sl
import ../../stdlib/strbuf.sl

# An object with many members: built member by member with json_set (linear time overall),
# looked up by key, set again, removed from, emitted, parsed again (on the heap and in an arena),
# a repeated key found at its first member.

# How many of the members "1".."20000" hold their own number.
[* | o:ptr] -> [* | n:int]
word check
    0 20000 for
        over r@ uint>str json_get json_int r@ == if 1 + end
    end
    nip
end

word main
    json_new_object
    20000 for
        r@ uint>str r@ json_new_int json_set
    end
    dup json_len puti cr                       # 20000
    dup check puti cr                           # 20000
    dup "20001" json_get as int puti cr                # 0 (no member)
    dup "7" 70 json_new_int json_set drop      # replaced, not added
    dup json_len puti cr                        # 20000
    dup "7" json_get json_int puti cr           # 70
    dup "8" json_remove puti cr                 # 1
    dup "8" json_get as int puti cr                    # 0
    dup "9" json_get json_int puti cr           # 9: the members after 8 moved
    dup json_len puti cr                        # 19999
    dup "8" 80 json_new_int json_set drop
    dup "8" json_get json_int puti cr           # 80
    # written out and read again, on the heap and in an arena
    64 strbuf_new over json_emit
    let o sb in
        sb strbuf_str json_parse
        dup check puti cr                       # 19998 (7 holds 70, 8 holds 80)
        dup json_len puti cr                    # 20000
        json_free
        65536 arena_new
        let ar in
            ar sb strbuf_str json_parse_in
            dup "19999" json_get json_int puti cr   # 19999
            json_len puti cr                    # 20000
            ar arena_free
        end
        sb strbuf_free
        o json_free
    end
    # a repeated key
    "{\"a\":1,\"b\":2,\"c\":3,\"d\":4,\"e\":5,\"f\":6,\"g\":7,\"h\":8,\"i\":9,\"a\":10}" json_parse
    dup "a" json_get json_int puti cr           # 1
    dup "i" json_get json_int puti cr           # 9
    json_free
    0
end
