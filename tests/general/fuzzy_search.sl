# fuzzy.sl: what matches, which comes first, which letters were found.
import stdlib.sl
import fuzzy.sl
import str.sl
import strbuf.sl

const NAMES "src/web/main.sl|README.md|str_cat|strcat|stdlib/strs.sl|MainCat|domain|tools/very/long/path/main.sl|main"

[*, q:ptr | qn:int] -> [*]
word first-to-last
    let q qn in
        q qn write_buf ":" write_buf
        NAMES "|" split let names in
            names q qn fuzzy_order let order in
                order foreach let i:int in " " write_buf names i strlist_get write_buf end end
                order da_free
            end
            names strlist_free
        end
        cr
    end
end

[*, text:ptr, text_len:int, q:ptr | qn:int] -> [*]
word found-at
    fuzzy_new let a n f in
        f a n fuzzy_score 0 > if "yes" else f a n fuzzy_score int>str end write_buf
        f a n fuzzy_marks let marks in
            marks foreach let at:int in " " write_buf at int>str write_buf end end
            marks da_free
        end
        cr
        f fuzzy_free
    end
end

word main
    "main" first-to-last
    "STRCAT" first-to-last
    "mc" first-to-last
    "main src" first-to-last
    "  sl   main tools " first-to-last
    "" first-to-last
    "zz" first-to-last
    # (the letters side by side, not the first ones)
    "mxaxixn main" "main" found-at
    "axmain" "main" found-at
    "abcabc" "abc ab" found-at
    "getHttpServer" "hs" found-at
    "abc" "abcd" found-at
    "" "a" found-at
    "a" "" found-at
    # (a text longer than what is looked at)
    5000 strbuf_new 5000 for "x" strbuf_append end "main" strbuf_append let sb in
        sb strbuf_str "main" found-at
        sb strbuf_str "xx" found-at
        sb strbuf_free
    end
    0
end
