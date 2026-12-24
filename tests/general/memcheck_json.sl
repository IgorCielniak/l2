import ../../stdlib/stdlib.sl
import ../../stdlib/json.sl

# --check-memory=full: json_free of a node built on the heap read the node's
# flags after it freed it (the 512 flag of an arena's root); nothing is
# reported now.

word main
    json_new_object
    "a" 1 json_new_int json_set
    "b" json_new_object "c" 2 json_new_int json_set json_set
    dup "b" json_get "c" json_get json_int puti cr        # 2
    json_free
    "{\"x\":[1,2,{\"y\":3}]}" json_parse
    dup "x" json_get json_len puti cr                     # 3
    json_free
    0
end
