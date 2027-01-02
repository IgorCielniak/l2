# A greedy loop over one byte that nothing after it can start with gives none
# back, and a search goes on after it: the matches are those of the same
# instructions without that (_REGEX_STEPS).
import stdlib.sl
import regex.sl

global g_seed
global g_text
global g_matches

[* | n:int] -> [* | k:int]
word random g_seed @ 1103515245 * 12345 + 0x7fffffff band g_seed! g_seed @ 12 shr swap % end

# Whether both regexes find the same from everywhere.
[*, a:ptr, b:ptr | n:int] -> [* | bool]
word same?
    let a b n in
        n 1 + for from in
            a g_text @ n from regex_search_from b g_text @ n from regex_search_from let x y in
                x y != if 0 ret end
                x if
                    g_matches 1 +!
                    a regex_groups for g in
                        a g regex_group b g regex_group let s e t f in s t != e f != or if 0 ret end end
                    end
                end
            end
        end
        1
    end
end

[* | pattern:str] -> [*]
word try-it
    let p:str in
        1 g_seed! 0 g_matches!
        p REGEX_MULTILINE regex_compile p REGEX_MULTILINE _REGEX_STEPS bor regex_compile 0 let a b wrong in
            300 for i in
                24 random let n in
                    n for k in "aabbc1 \n" let s m in s m random + u8@ g_text @ k + swap u8! end end
                    a b n same? not if 1 wrong+! end
                end
            end
            a regex_free b regex_free
            p write_buf ": " write_buf wrong puti " wrong" write_buf g_matches @ 100 < if ", few matches" write_buf end cr
        end
    end
end

[*] -> [* | int]
word main
    64 halloc g_text!
    "[a-b]+1" try-it
    "a*b" try-it
    "a{2,}b" try-it
    "([a-c]+)([0-9]+)" try-it
    "[a-z]+$" try-it
    "[^\\n]*$" try-it
    "[a-z]*" try-it
    # (what comes after can start with one of the bytes, or stands on what was before)
    "[a-b]+b" try-it
    "[a-b]+\\b" try-it
    "a+(?<=aa)" try-it
    "a+(?!1)" try-it
    "(a+)[bc]+\\1" try-it
    "(?:a+|b)*c" try-it
    "(?:[ab]+[c1])+ " try-it
    "(?:a*c?)*1" try-it
    "(?:a+c)?a+b" try-it
    "[ab]+(?:c|1|$)" try-it
    "b[a]+c|a+1" try-it
    "(?:(a+)c)+(?:a+1)?" try-it
    "[ab][a]*c" try-it
    # a long text is gone through once
    30000 halloc let t in
        t 30000 'a' memset_bytes
        "[a-z]+[0-9]" 0 regex_compile let re in
            0 1000 for re t 30000 regex_search + end puti cr
            re regex_free
        end
        t hfree
    end
    g_text @ hfree
    0
end
