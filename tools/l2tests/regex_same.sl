# regex_same: a pattern of regex_words.sl tried on random texts against the same
# pattern of regex.sl (for test_regex_words.sl's programs)

import stdlib.sl
import regex.sl
import str.sl

global g_wrong                  # how many differences were found
global g_seed
global g_text
global g_len

#random [* | n:int] -> [* | k:int]
# A number from 0 to n - 1.
word random
    g_seed @ 1103515245 * 12345 + 0x7fffffff band g_seed!
    g_seed @ 12 shr swap %
end

#fill [*] -> [*]
# A new text: most are short, some have a few hundred bytes.
word fill
    6 random 0 == if 400 random else 30 random end g_len!
    g_len @ for i in
        g_len @ 100 > if "aabc" else "aabbcabc_A 1\nBa" end let from n in
            from n random + u8@ g_text @ i + swap u8!
        end
    end
end

#differs [*, pattern:str | what:str] -> [*]
word differs
    let p:str w:str in
        g_wrong 1 +!
        g_wrong @ 10 > if ret end
        w write_buf ": " write_buf p write_buf "  text: " write_buf
        g_text @ g_len @ "\n" "\\n" replace puts
    end
end

#same-list? [*, a:ptr | b:ptr] -> [* | flag:flag]
# Whether the lists are the same; both are freed.
word same-list?
    1 let a b same in
        a strlist_len b strlist_len != if 0 same! end
        same if a strlist_len for i in a i strlist_get b i strlist_get streq not if 0 same! break end end end
        a strlist_free b strlist_free
        same
    end
end

#groups-differ? [*, re:ptr, m:ptr | groups:int] -> [* | flag:flag]
word groups-differ?
    let re m groups in
        groups for g in
            re g regex_group m g 16 * + dup @ swap 8 + @ let from to a n in
                from 0 < if a n bor else a g_text @ - from != n to from - != or end if 1 ret end
            end
        end
        0
    end
end

#try-pattern [*, p:str, size:int, search:WordAddr, all:WordAddr, split:WordAddr, count:WordAddr, repl:WordAddr | texts:int] -> [*]
# The words of a pattern (its struct's size, and the addresses of NAME.search_from,
# .find_all, .split, .count and .replace) against regex.sl.
word try-pattern
    let p:str size search all split_ count repl texts in
        g_text @ 0 == if 4096 alloc g_text! end
        p 0 regex_compile size alloc let re m in
            re 0 == if p "refused by regex.sl" differs ret end
            texts for
                fill
                3 random 0 == if g_len @ 1 + random else 0 end let from in
                    re g_text @ g_len @ from regex_search_from
                    m g_text @ g_len @ from search call let f1 f2 in
                        f1 f2 != if p "found by one alone" differs
                        elif f1 if re m size 16 / groups-differ? if p "groups" differs end end
                    end
                end
                re g_text @ g_len @ regex_find_all dup strlist_len swap
                g_text @ g_len @ all call same-list? not if p "find_all" differs end
                g_text @ g_len @ count call != if p "count" differs end
                re g_text @ g_len @ regex_split g_text @ g_len @ split_ call same-list? not if p "split" differs end
                re g_text @ g_len @ "<\\1|\\g<2>\\n>" regex_replace
                g_text @ g_len @ "<\\1|\\g<2>\\n>" repl call let a:str b:str in
                    a b streq not if p "replace" differs end
                    a str_free b str_free
                end
            end
            m size free re regex_free
        end
    end
end

#same-end [*] -> [* | status:int]
# What the program ends with: 1 when something differed.
word same-end g_wrong @ dup if dup puti " differences" puts end 0 != end
