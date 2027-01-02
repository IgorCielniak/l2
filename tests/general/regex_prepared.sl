# What is found out about a regex that has searched a few thousand bytes (tables to go
# on by, a text every match has, loops that go back at once) changes no match: they
# are those of the same instructions without it (_REGEX_STEPS).
import stdlib.sl
import regex.sl

global g_seed
global g_text
global g_matches
global g_pieces

[* | n:int] -> [* | k:int]
word random g_seed @ 1103515245 * 12345 + 0x7fffffff band g_seed! g_seed @ 12 shr swap % end

[*, re:ptr | n:int] -> [* | found:bool]
word in-pieces?
    let re n in
        g_pieces @ let p in
            p g_text @ ! p 8 + n 3 / ! p 16 + g_text @ n 3 / + ! p 24 + n n 3 / - !
            re p 2 0 regex_search_pieces
        end
    end
end

# Whether both regexes find the same from everywhere, the first in two pieces too.
[*, a:ptr, b:ptr | n:int] -> [* | bool]
word same?
    let a b n in
        n 2 + for from in
            from n > if a n in-pieces? b g_text @ n regex_search
            else a g_text @ n from regex_search_from b g_text @ n from regex_search_from end
            let x y in
                x y != if 0 ret end
                x if
                    g_matches 1 +!
                    a regex_groups for g in
                        a g regex_group b g regex_group let s e t f in s t != e f != or if 0 ret end end
                    end
                end
            end
        end
        a g_text @ n regex_fullmatch b g_text @ n regex_fullmatch ==
    end
end

[* | pattern:str] -> [*]
word try-it
    let p:str in
        1 g_seed! 0 g_matches!
        p 0 regex_compile p _REGEX_STEPS regex_compile 0 let a b wrong in
            200 for i in
                i 3 % 0 == if 20 else 90 end random let n in
                    n for k in
                        i 2 band if "aabbc1 \nx_" else "abcdefgxyzABX01 _-\n.\"" end
                        let s m in s m random + u8@ g_text @ k + swap u8! end
                    end
                    a b n same? not if 1 wrong+! end
                end
            end
            a regex_free b regex_free
            p "\n" "\\n" replace write_buf ": " write_buf wrong puti " wrong" write_buf g_matches @ 50 < if ", few matches" write_buf end cr
        end
    end
end

[*] -> [* | int]
word main
    128 halloc g_text! 32 halloc g_pieces!
    # the first bytes' sets
    "ab|bc|x1" try-it
    "(?:abc|b1|c)[a-c]" try-it
    "[a-c][0-9]" try-it
    "[A-Z0-9_]{2}" try-it
    "\\b[a-b]\\w\\b" try-it
    "(?i)[x-z]b?[0-1]" try-it
    "a?b?c?1" try-it
    "(?:x|(?=a)|1)b" try-it
    # a loop first, and what can come after it
    "[a-z]+[0-9]" try-it
    "([a-c]+)([0-9]+)x?" try-it
    "\\s+$" try-it
    "(?m)[ x]+$" try-it
    "[a-b]{2,}?[b1]" try-it
    "(?:[a-c]+)(?:1|_|$)" try-it
    # a text every match has
    "\\w+_\\w+" try-it
    "(?i)ab" try-it
    "(?i)x_?a" try-it
    "[^\\n]*x1?" try-it
    "(?m)^.*_.*$" try-it
    "(?:a|b(?:b|c)|x)*1 " try-it
    "(?:[a-c]|1)+_(?:x|a)" try-it
    "a{1,2}x{0,2}1_" try-it
    "(?s).*x_" try-it
    "(?<=a)_|x-" try-it
    "(?=a_)\\w+" try-it
    "(a|b)\\1_" try-it
    # loops that give back, and lazy ones
    "[a-c]+ab" try-it
    "[a-c]*?1" try-it
    "(\\w*)(a|1)(\\w*?)b" try-it
    "(?:\\w+ )*x" try-it
    "(?:[a-b]*c?)*1" try-it
    ".*$" try-it
    ".*?$" try-it
    "(?m)[ab]+$" try-it
    "\\w*\\b" try-it
    ".*(?=b)" try-it
    "(.+)_\\1" try-it
    "(?:a*b|a*c)*_" try-it
    "[ab]+[ab]+c" try-it
    "(?:(a+?)b)+" try-it
    "[a-z]{2,}x" try-it
    # long texts are gone through once, or a few times
    30000 halloc let t in
        t 30000 'a' memset_bytes
        "[a-z]+b" 0 regex_compile let re in re t 30000 regex_search puti cr re regex_free end
        ".*?b" 0 regex_compile let re in re t 30000 regex_search puti cr re regex_free end
        "(?:a|aa)+?[0-9]" 0 regex_compile let re in re t 30000 regex_search puti cr re regex_free end
        "[a-b]*[a-c]*[a-d]*1" 0 regex_compile let re in re t 3000 regex_search puti cr re regex_free end
        t hfree
    end
    g_text @ hfree g_pieces @ hfree
    0
end
