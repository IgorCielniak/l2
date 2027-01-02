# diff.sl's edits of random lists of lines: of all sizes, with few and many
# differing lines, of few and many kinds of them.  Each list of edits is checked
# (it makes b of a) and noted in one number for each row of sizes.

import stdlib.sl
import str.sl
import strs.sl
import strbuf.sl
import dyn_arr.sl
import diff.sl
import lang/gvars.sl

global seed
global sum
global NAMES:List(str)

[* | n:int] -> [* | r:int]
word rnd
    seed@ 6364136223846793005 * 1442695040888963407 + dup seed! 33 shr swap u%
end
wrapping

[* | x:int] -> [*]
word note sum@ bxor 1099511628211 * dup 29 shr bxor sum! end
wrapping

# n lines of so many kinds.
[*, n:int | kinds:int] -> [* | sl:List(str)]
word some-lines let n kinds in strlist_new n for NAMES@ kinds rnd strlist_get strlist_push end end end

# The list with per of 1000 lines changed, taken out or put in.
[*, sl:List(str), per:int | kinds:int] -> [* | sl2:List(str)]
word changed
    strlist_new let a per kinds b in
        a strlist_len for i in
            1000 rnd per < if
                3 rnd match
                    [0] => b NAMES@ kinds rnd strlist_get strlist_push b!
                    [1] => b NAMES@ kinds rnd strlist_get strlist_push a i strlist_get strlist_push b!
                    [_] =>
                end
            else
                b a i strlist_get strlist_push b!
            end
        end
        b
    end
end

[*, a:List(str) | b:List(str)] -> [*]
word check
    let a b in
        a b diff_lines 0 0 let edits i j in
            edits diff_len for e in
                edits e diff_kind edits e diff_index let kind line in
                    kind note
                    kind DIFF_ADD != if line i != if "wrong line of a" die end 1 i+! end
                    kind DIFF_DEL != if
                        kind DIFF_SAME == if
                            a line strlist_get b j strlist_get streq not if "not the same" die end
                        elif line j != if "wrong line of b" die end
                        1 j+!
                    end
                end
            end
            i a strlist_len != j b strlist_len != or if "lines left" die end
            edits diff_free
        end
        a strlist_free b strlist_free
    end
end

[*, name:str, rounds:int, size:int, per:int | kinds:int] -> [*]
word row
    let name:str rounds size per kinds in
        rounds for
            size 1 + rnd kinds some-lines dup per kinds changed check
        end
        rounds 4 / 1 + for
            size 1 + rnd kinds some-lines size 1 + rnd kinds some-lines check
        end
        name write_buf " " write_buf sum@ puti cr
    end
end

word main
    5 seed!
    strs_new "" strs_push_copy "}" strs_push_copy "    end" strs_push_copy
    9000 for i in
        16 strbuf_new i 3 % 0 == if "a longer line, the number " else "l" end strbuf_append i strbuf_append_int
        strbuf_detach strs_push_own
    end
    NAMES!
    "tiny" 3000 5 400 3 row
    "small" 1000 30 200 12 row
    "of a screen" 300 120 100 80 row
    "a word's edge" 100 70 500 5 row
    "a file" 60 700 30 600 row
    "a file, much changed" 20 900 500 200 row
    "few kinds" 4 2500 300 9 row
    "large" 4 9000 10 9000 row
    "large, much changed" 3 9000 100 9000 row
    NAMES@ strs_free
    0
end
