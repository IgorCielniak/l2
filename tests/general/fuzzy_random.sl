# fuzzy.sl on random texts and words: every score, the letters found and the order, as
# one number for each length of the texts.

import stdlib.sl
import fuzzy.sl
import str.sl
import strs.sl
import strbuf.sl
import lang/gvars.sl

global seed
global sum

[* | n:int] -> [* | r:int]
word rnd
    seed@ 6364136223846793005 * 1442695040888963407 + dup seed! 33 shr swap u%
end
wrapping

[* | x:int] -> [*]
word note sum@ bxor 1099511628211 * dup 29 shr bxor sum! end
wrapping

const BYTES "aaabbccdAABCzZ/_-. 1[@`{\xc3\xa9"

# up to n random bytes
[* | n:int] -> [* | s:str]
word some-text
    1 + rnd let n in
        n 1 + strbuf_new n for BYTES rnd + u8@ strbuf_append_char end strbuf_detach
    end
end

[*, rounds:int, size:int | typed:int] -> [*]
word row
    let rounds size typed in
        rounds for
            strs_new 1 20 rnd + for size some-text strs_push_own end
            let names in
                6 for
                    typed some-text let q:str in
                        q fuzzy_new let f in
                            names strlist_len for i in
                                names i strlist_get let a:str in
                                    f a fuzzy_score note
                                    f a fuzzy_marks let marks in
                                        marks foreach let at:int in at note end end
                                        marks da_free
                                    end
                                end
                            end
                            f fuzzy_free
                        end
                        names q fuzzy_order let order in
                            order foreach let at:int in at note end end
                            order da_free
                        end
                        q str_free
                    end
                end
                names strs_free
            end
        end
        size puti " " write_buf sum@ puti cr
    end
end

word main
    3 seed!
    200 3 3 row
    400 12 4 row
    400 40 6 row
    20 300 9 row
    3 5000 5 row
    5 2000 90 row
    0
end
