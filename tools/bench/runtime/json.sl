import stdlib.sl
import json.sl

# 100000 parses of a small document, each emitted back and freed (the
# heap emptied each round); prints the sum of the emitted lengths.
word main
    0 100000 for
        "{\"name\": \"widget\", \"tags\": [\"a\", \"bb\", \"ccc\"], \"size\": 12345, \"ok\": true, \"nested\": {\"x\": -7, \"y\": [1, 2, 3, 4, 5]}}"
        json_parse dup
        64 strbuf_new swap json_emit dup strbuf_len@ swap strbuf_free
        rot + swap json_free
    end
    puti cr 0
end
