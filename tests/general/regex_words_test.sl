# regex_words.sl: the words of a pattern, its groups by name and number, and
# the code for each form a pattern has.

import stdlib.sl
import regex_words.sl
import threads.sl

regex Date "(?P<year>\\d{4})-(?P<month>\\d\\d)-(?P<day>\\d\\d)"
regex Pair "(?i)"                       # several strings are one pattern
    "(?P<key>[a-z_]+)\\s*"
    "=\\s*(\"([^\"]*)\"|\\d+)?"
regex Comment "(?m)#\\s*(?P<text>.*?)\\s*$"
regex Doubled "\\b(\\w+) \\1\\b"
regex Price "(?<=\\$)\\d+(?:\\.\\d\\d)?(?!\\d|%)"
regex Gap "\\s*[,;]\\s*"
regex Empty "x*"
regex Edged "\\bthe\\b|\\bis\\b"
regex Edge "\\bthat\\b"
regex Inner "\\Bh\\w"
regex Tag "<(/)?([a-z]+)[^>]*?(/?)>"
private
    regex Hidden "h+"
end

const TEXT "# two dates
from 2026-12-24 to 2027-01-06   # that is all
name = \"Ada\"; AGE=36, empty =
the the price is $12.50 or $15% or $7
"

[*, name:str | s:str] -> [*]
word show let n:str s:str in n write_buf " [" write_buf s write_buf "]" puts end end

[* | s:str] -> [*]
word show-one "-" 2swap show end

# (all but NAME.search can run in several threads at once)
[* | n:int] -> [* | count:int]
word on-a-thread
    0 let n sum in
        n for TEXT Date.count sum+! TEXT "" Gap.replace dup sum+! str_free end
        sum
    end
end

word main
    TEXT Date.search let d:Date in
        "year" d.year@ show "month" d.month@ show "day" d.day@ show "all" d.all@ show
        d.year@ parse_int drop 1 + puti cr
    end
    "none" Date.search as int puti " " write_buf "none" Date.matches? puti " " write_buf TEXT Date.matches? puti cr
    # every match, in a place of our own
    Pair.size halloc dup Pair.size memzero let m:Pair in
        while m TEXT Pair.next do
            "key" m.key@ show
            m.g2@ drop if "  value" m.g2@ show else "  no value" puts end
            m.g3@ drop if "  text" m.g3@ show end
        end
        # the first from a place on
        m TEXT 60 Pair.search_from puti cr
        "from 60" m.all@ show
        m "a" 1 Pair.search_from puti cr
        m hfree
    end
    TEXT Comment.find_all let l in l strlist_len for i in l i strlist_get show-one end l strlist_free end
    TEXT Doubled.search let m:Doubled in "doubled" m.g1@ show end
    TEXT Price.find_all let l in l strlist_len for i in l i strlist_get show-one end l strlist_free end
    "a , b;c,,d" Gap.split let l in l strlist_len for i in l i strlist_get show-one end l strlist_free end
    TEXT "\\3.\\2.\\1" Date.replace 2dup puts str_free
    "<b>x</b><br/>" "{\\2\\g<1>\\g<3>\\g<9>}" Tag.replace 2dup puts str_free
    # nothing is a match too: between the bytes, and once in an empty text
    # (a pattern that begins at a word's edge)
    TEXT Edge.count puti " " write_buf "thatx xthat that,that" Edge.count puti " " write_buf TEXT Edged.count puti " " write_buf
    TEXT Inner.count puti cr
    "axxb" Empty.count puti " " write_buf "" Empty.count puti " " write_buf 0 0 Empty.count puti cr
    "axxb" "-" Empty.replace 2dup puts str_free
    "ohh hh" Hidden.count puti cr
    &on-a-thread 200 thread_spawn ignore &on-a-thread 200 thread_spawn ignore 200 on-a-thread
    let a b mine in
        a thread_join mine == puti b thread_join mine == puti cr
        a thread_free b thread_free
    end
    0
end
