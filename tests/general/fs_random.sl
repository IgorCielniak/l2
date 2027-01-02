# path_normalize of random paths, as a hash that the first version of it gave; a folder with
# many names listed in their order with their types, and removed.
import stdlib.sl
import str.sl
import fs.sl
import fmt.sl

global g_seed

[* | n:int] -> [* | k:int]
word random g_seed @ 1103515245 * 12345 + 0x7fffffff band g_seed! g_seed @ 12 shr swap % end

[*] -> [*]
word paths
    1 g_seed! 32 halloc 0 let t h in
        20000 for i in
            20 random let n in
                n for k in "////aab....." let s m in s m random + u8@ t k + swap u8! end end
                t n path_normalize let p:str in
                    h 1000003 * p nip + h!
                    p for c in dup c + u8@ h 31 * + h! end drop
                    i 1000 % 0 == if t n write_buf " -> " write_buf p puts end
                    p drop p nip + u8@ if "no NUL" puts end
                    p str_free
                end
            end
        end
        h puti cr
        t hfree
    end
end
wrapping

[*] -> [* | int]
word main
    paths
    "l2test-" mkdtemp ignore let d:str in
        # names that differ late, in upper and lower case, and one that starts as another ends
        400 for i in
            d i 3 % match [0] => "longer-name-" [1] => "Longer-name-" [_] => "l" end i 7919 * 1000 % "%s/%s%d" sprintf let p:str in
                i 5 % 0 == if p mkdir ignore else p "x" file_write ignore end
                p str_free
            end
        end
        d listdir as int puti cr let dl in
            dl dl_len puti cr
            0 0 dl dl_len for i in
                i if dl i 1 - dl_name dl i dl_name strcmp 0 < not if swap 1 + swap end end
                dl i dl_type DT_DIR == if 1 + end
            end
            puti " folders, " write_buf puti " out of order" puts
            dl 0 dl_name puts dl 250 dl_name puts
            dl dl_free
        end
        d rm_tree as int puti d exists? puti d rm_tree as int puti cr
        d str_free
    end
    0
end
