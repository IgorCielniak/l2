# regex_words.sl: random patterns and a list of hard ones do on random texts
# what regex.sl does, the errors of a wrong pattern are at their place, and a
# program has the code of its patterns and nothing else.
#
#   tools/l2tests/run.sh tools/l2tests/test_regex_words.sl

import ./support.sl
import regex.sl

# ---------------------------------------------------------------------------
#  Random patterns
# ---------------------------------------------------------------------------

global g_fuzz                   # the fuzzer this suite built, or 0
global g_seed
global g_groups                 # the groups of the pattern so far
global g_looks                  # whether it may have look-arounds and back-references

#draw [* | n:int] -> [* | k:int]
# A number from 0 to n - 1.
word draw
    g_seed @ 1103515245 * 12345 + 0x7fffffff band g_seed!
    g_seed @ 12 shr swap %
end

#one-of [* | words:str] -> [* | s:str]
# One of the words (between spaces).
word one-of split_ws let l in l l strlist_len draw strlist_get end end

#literal [*] -> [* | s:str]
word literal "a b c a b ab abc \\n _ A" one-of end

#bytes-of [*] -> [* | s:str]
word bytes-of "\\w \\d \\s [ab] [^a] [^b\\n] [a-c] \\W . [^ab] [A-Za-z] [0-9a] \\D [ac1_] [^a-c] \\S" one-of end

#put [*, sb:ptr | s:str] -> [* | sb:ptr]
word put strbuf_append end

#atom [*, sb:ptr | deep:int] -> [* | sb:ptr]
word atom
    100 draw let sb deep r in
        deep 0 <= r 38 < or if sb literal put ret end
        r 62 < if sb bytes-of put ret end
        r 67 < if sb "^ $ \\b \\B \\A \\Z \\b $" one-of put ret end
        r 72 < if sb literal put ret end
        r 86 < if g_groups 1 +! sb "(" put deep 1 - alternatives ")" put ret end
        r 92 < g_looks @ 0 == or if sb "(?:" put deep 1 - alternatives ")" put ret end
        r 95 < if sb "(?= (?!" one-of put deep 1 - alternatives ")" put ret end
        r 97 < if sb "(?<= (?<!" one-of put literal put bytes-of put ")" put ret end
        g_groups @ if sb "\\" put g_groups @ 9 min draw 1 + int>str put else sb literal put end
    end
end

#sequence [*, sb:ptr | deep:int] -> [* | sb:ptr]
# Atoms, some of them repeated.
word sequence
    let sb deep in
        4 draw 1 + for
            64 strbuf_new deep atom strbuf_str let a:str in
                # (no repetition of a place in the text)
                a "^" streq a "$" streq or a "\\b" streq or a "\\B" streq or a "\\A" streq or a "\\Z" streq or
                a "(?" starts_with? a "(?:" starts_with? not and or 2 draw or if
                    sb a put drop
                else
                    a.len 1 > a.ptr u8@ let c in c '(' != c '[' != and c '\\' != and end and if
                        sb "(?:" put a put ")" put drop
                    else sb a put drop end
                    sb "* + ? * + {2} {1,3} {0,2} {2,} {,2}" one-of put drop
                    3 draw 0 == if sb "?" put drop end
                end
            end
        end
        sb
    end
end

#alternatives [*, sb:ptr | deep:int] -> [* | sb:ptr]
word alternatives
    let sb deep in
        6 draw 3 - 0 max for i in
            i if sb "|" put drop end
            20 draw if sb deep sequence drop end
        end
        6 draw if sb deep sequence drop end
        sb
    end
end

#pattern [*] -> [* | s:str]
# A new one, up to 60 bytes.
word pattern
    begin
        0 g_groups! 3 draw 0 == g_looks!
        64 strbuf_new
        4 draw 0 == if "(?i) (?m) (?s) (?im) (?ms)" one-of put end
        3 alternatives strbuf_str
        dup 60 <= if ret end
        2drop
    again
end

#quoted [* | s:str] -> [* | literal:str]
word quoted
    "\\" "\\\\" replace "\"" "\\\"" replace let s:str in "\"" s "\"" s+3 end
end

#s+3 [*, a:str, b:str | c:str] -> [* | s:str]
word s+3 let c n in str_cat c n str_cat end end

#compare [*, lib:str, patterns:ptr, texts:int | args:str] -> [*]
# Compiles a program with the patterns as words and runs it: each does what
# regex.sl's does.
word compare
    8192 strbuf_new let lib:str ps texts a:str sb in
        sb "import stdlib.sl\nimport \"" put lib put "\"\nimport \"" put "tools/l2tests/regex_same.sl" root-path put "\"\n" put drop
        ps strlist_len for i in
            sb "regex P" put i int>str put " " put ps i strlist_get quoted put "\n" put drop
        end
        sb "word main\n" put drop
        ps strlist_len for i in
            "    PATTERN P#.size &P#.search_from &P#.find_all &P#.split &P#.count &P#.replace " "#" i int>str replace
            "PATTERN" ps i strlist_get quoted replace let l:str in
                sb l put texts int>str put " try-pattern\n" put drop
            end
        end
        sb "    same-end\nend\n" put drop
        "same.sl" sb strbuf_str write-scratch let p:str in
            scratch l2s-in p cmd_arg "--no-cache" cmd_arg a args "-o" cmd_arg "same" cmd_arg run
            err "" assert-str=
            code 0 assert=
        end
        "same" scratch-path cmd_new run
        out "" assert-str=
        code 0 assert=
    end
end

#random-patterns [* | n:int] -> [* | sl:ptr]
word random-patterns strlist_new swap for pattern strlist_push end end

@timeout 300000
test-each "random patterns"
    ( 1 "" ) ( 2 "-O0" ) ( 3 "-O3" ) ( 4 "--check-memory --check-overflow" )
    let seed a:str in
        seed g_seed!
        "regex_words.sl" 50 random-patterns 40 a compare
    end
end

#small-library [*] -> [* | path:str]
# regex_words.sl with little room for the choices to go back to, and a search
# that begins to note them at once: what is for long texts happens in short ones.
word small-library
    "stdlib/regex_words.sl" root-path file_read 1 assert= let t:str in
        t "lea r9, [4 * rdx + 2000]" "mov r9d, 3" replace
        "const __RG_ROOM 1024" "const __RG_ROOM 64" replace
        "mov eax, 65536" "mov eax, 80" replace
        let u:str in
            # (all three were there)
            t.len u.len - 19 assert=
            "small.sl" u write-scratch
        end
    end
end

@timeout 300000
test-each "random patterns, with the code for long texts"
    ( 11 "" ) ( 12 "-O3" )
    let seed a:str in
        seed g_seed!
        small-library 60 random-patterns 40 a compare
    end
end

#hard-ones [*] -> [* | sl:ptr]
word hard-ones
    strlist_new
    # nothing, and what matches nothing
    "" strlist_push "a*" strlist_push "|ab" strlist_push "(?i)|a[^b\\n]b^|ab" strlist_push "(a*)*" strlist_push "(a*)+b" strlist_push
    "(?:a?){3}b" strlist_push "(?:|a)+" strlist_push "(a|b*)*?c" strlist_push "(?:(a)|b)*" strlist_push "(?:a*?)*?b" strlist_push
    # a group of a turn that failed is as it was
    "(b+A\\Wa|\\w{,2}b)*(_)[A-Za-z]{,2}" strlist_push "(a|ab)(c|bcd)*(d*)" strlist_push "((a)|(b)|(c))*" strlist_push
    "(?:(a+)(b)?)+?c" strlist_push "(?im)ab(\\D+|\\bb{0,2}?_)*([ac1_]{1,3}?a+?){2,}" strlist_push
    # loops over one byte or set
    "\\w+a" strlist_push "\\w+?a" strlist_push "\\w*\\d" strlist_push "[a-c]+[^a]" strlist_push ".*?b" strlist_push "(?s).*b" strlist_push
    "(?s).*" strlist_push "(?s).+?$" strlist_push "a+a+a+b" strlist_push "(\\w+)\\s*=?\\s*(\\d*)" strlist_push "[^\\n]*\\n" strlist_push "a*?$" strlist_push
    # many bytes before a match, and two of them to look for
    "aabcabc" strlist_push "bbb" strlist_push "(?:ab|ac|cc)c" strlist_push "(?i)ABCA" strlist_push "abcabcabcabcabcabc" strlist_push
    # more bytes to look for 16 at a time than there are registers
    "ab[^b]*b[^c]*c[^A]*A[^1]*1[^_]*_[^ ]* [^B]*B[^x]*[^y]*[^z]*[^C]*[^\\n]*\\n[^b\\n]*[^c_]*[^D-Z]*c?" strlist_push
    # places
    "^a" strlist_push "(?m)^a" strlist_push "(?m)a$" strlist_push "a$" strlist_push "\\Aa" strlist_push "a\\Z" strlist_push "\\ba\\B" strlist_push "(?m)^$" strlist_push "$" strlist_push "\\b" strlist_push
    # look-arounds and back-references
    "(\\w)\\1" strlist_push "(?i)(\\w+)\\1" strlist_push "(a*)b\\1" strlist_push "\\w(?=a)" strlist_push "(?<!a)b" strlist_push "(?<=ab)c+" strlist_push
    "(?!ab|ac)a\\w" strlist_push "(?=(a+))a*b\\1" strlist_push "(?:(?!bb).)*bb" strlist_push "(?<=(a)b)c" strlist_push "(?!(?=ab)a)\\w" strlist_push
    "(?=.*b)(?!.*c)a" strlist_push "(?:(?=a)a*)*b" strlist_push "((?<=[^a][ab])|Ac*){,2}|(a{1,3}|[ab]+?)+[^a]abcc*" strlist_push
end

@timeout 300000
test-each "a list of patterns"
    ( 0 "" ) ( 0 "-O3" ) ( 1 "" )
    let small a:str in
        small if small-library else "regex_words.sl" end hard-ones 100 a compare
    end
end

# ---------------------------------------------------------------------------
#  Long texts
# ---------------------------------------------------------------------------

test-each "long texts: more choices than there is room for, and none twice"
    ( "" ) ( "-O3" )
    let a:str in
        "long.sl" "import regex_words.sl
import math.sl
regex Nested \"(a*)*b\"
regex Turns \"(?:\\\\w\\\\w?\\\\s?)*!\"
regex Word \"[a-z]+@\"
regex Any \"(?s)(?:a|[^b])*c\"
regex Pairs \"(?:(a)(a))*$\"
word main
    1000001 alloc let t in
        t 1000000 'a' memset_bytes
        t 1000000 Nested.matches? puti cr
        t 1000000 Turns.matches? puti cr
        t 1000000 Word.matches? puti cr
        t 999999 + 'c' u8!
        t 1000000 Any.search let m:Any in m.all@ puti cr drop end
        t 999998 Pairs.search let m:Pairs in m.all@ puti cr drop m.g2@ puti cr t - puti cr end
        t 999999 + '!' u8!
        t 1000000 Turns.search let m:Turns in m.all@ puti cr drop end
    end
    0
end
" write-scratch let p:str in
            scratch l2s-in p cmd_arg a args "-o" cmd_arg "long" cmd_arg run
            err "" assert-str=
        end
        "long" scratch-path cmd_new run
        out "0\n0\n0\n1000000\n999998\n1\n999997\n1000000\n" assert-str=
        code 0 assert=
    end
end

# ---------------------------------------------------------------------------
#  Errors
# ---------------------------------------------------------------------------

test-each "a wrong pattern"
    ( "regex A \"ab*+c(d\"" "missing ), unterminated subpattern" "2:17" )
    ( "regex A \"a\\\\d**{2}(b))\"" "unbalanced parenthesis" "2:22" )
    ( "regex A \"x{3,1}y\"" "min repeat greater than max repeat" "2:15" )
    ( "regex A \"\\t\\\"é[z-a]\"" "bad character range" "2:18" )
    ( "regex A \"(a+?)\\\\2x\"" "invalid group reference" "2:17" )
    ( "regex A \"ab\"\n    \"c(?<=x+)y\"" "look-behind requires fixed-width pattern" "3:13" )
    ( "regex A \"[abc\"" "unterminated character set" "2:14" )
    ( "regex A \"\\\\\"" "bad escape (end of pattern)" "2:12" )
    ( "regex A \"a(?Lx)\"" "unsupported group syntax after (?" "2:13" )
    ( "regex A \"*a\"" "nothing to repeat" "2:10" )
    ( "regex A \"a|\\\\n(+\"" "nothing to repeat" "2:16" )
    ( "regex A \"\\\\xzz\"" "bad escape \\x" "2:12" )
    ( "regex A \"a{1001}\"" "repetition count too large (over 1000)" "2:16" )
    ( "regex A \"(?P<a\"" "missing >, unterminated name" "2:15" )
    ( "regex A \"(?P<a-b>x)\"" "a group's name is a field: a-b cannot be one" "2:14" )
    ( "regex A \"[(](?P<a>x)(?P<a>y)\"" "the match has a field a already" "2:25" )
    ( "regex A \"(?P<all>x)\"" "the match has a field all already" "2:14" )
    ( "regex A \"(x)(?P<g1>x)\"" "the match has a field g1 already" "2:17" )
    ( "regex A" "regex needs a pattern, a string: regex Date \"\\d+-\\d+\"" "2:7" )
    ( "regex \"abc\"" "regex needs a name: regex Date \"\\d+-\\d+\"" "2:7" )
    ( "word w regex A \"x\" end" "regex stands at the top level" "2:8" )
    let s:str m:str at:str in
        "bad.sl" "import regex_words.sl\n" s "\nword main 0 end\n" s+3 write-scratch let p:str in
            scratch l2s-in p cmd_arg "--check" cmd_arg run
        end
        code 1 assert=
        err "error[regex-invalid]: " m "\n" s+3 assert-contains
        err "bad.sl:" at "\n" s+3 assert-contains
    end
end

# ---------------------------------------------------------------------------
#  The program
# ---------------------------------------------------------------------------

#assembly [*, name:str | source:str] -> [* | text:str]
word assembly
    let n:str s:str in
        n ".sl" str_cat s write-scratch let p:str in
            scratch l2s-in p cmd_arg "--emit-asm" cmd_arg "-o" cmd_arg "out.asm" cmd_arg run
        end
        code 0 assert=
        "out.asm" read-scratch
    end
end

test "a pattern that is not used, and the library, leave nothing in a program"
    "same.sl" "import stdlib.sl\nword main 0 end\n" assembly
    "same.sl" "import stdlib.sl\nimport regex_words.sl\nword main 0 end\n" assembly assert-str=
end

test "a pattern's code is all there is: no regex.sl, no table"
    "one" "import regex_words.sl\nregex Key \"(\\\\w+)\\\\s*=\\\\s*(.*)\"\nword main \"a = 1\" Key.matches? end\n" assembly
    let t:str in
        t "w_Key_2e__run:" assert-contains
        t "regex_words" contains? 0 assert=
        t "w_regex" contains? 0 assert=
        t "hma" contains? 0 assert=
    end
end

test "the kinds of the words"
    "kinds.sl" "import regex_words.sl
regex Pair \"(?P<key>\\\\w+)=(\\\\w+)\"
regex Other \"x\"
word main
    \"a=b\" Pair.search let m:Pair in m.key@ puts m.g2@ + puts end
    0 as Pair \"a\" Other.next drop
    \"a=b\" Pair.search let m:Pair in m.value@ puts end
    0
end
" write-scratch let p:str in scratch l2s-in p cmd_arg "--check" cmd_arg run end
    code 1 assert=
    err "the struct 'Pair' has no field 'value' (it has all, key, g2)" assert-contains
end

test "with l2 fuzz --same"
    "fuzz.sl" "import regex_words.sl
import str.sl
regex Item \"(\\\\w+)\\\\s*=\\\\s*(\\\\d+|\\\"[^\\\"]*\\\")\"
#with_regex [* | s:str] -> [* | r:str]
word with_regex
    let s:str in
        \"(\\\\w+)\\\\s*=\\\\s*(\\\\d+|\\\"[^\\\"]*\\\")\" 0 regex_compile let re in re s \"<\\\\1|\\\\2>\" regex_replace re regex_free end
    end
end
#with_words [* | s:str] -> [* | r:str]
# (what regex.sl leaves in its globals is left here too)
word with_words let s:str in s \"<\\\\1|\\\\2>\" Item.replace s with_regex str_free end end
word main 0 end
" write-scratch let p:str in
        scratch g_fuzz "l2fuzz" _sup_tool dup strlen _sup_command "--same with_regex with_words" args p cmd_arg
        "--runs 300 --seed 1 --compiler" args compiler-path cmd_arg 60000 cmd_timeout run
    end
    out+err "no difference found" assert-contains
    code 0 assert=
end

