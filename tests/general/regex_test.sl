import stdlib.sl
import regex.sl
import test.sl
import lang/is.sl

# regex.sl: Python's syntax, matched by backtracking.  Written with the test
# runner of test.sl.

[*, text:ptr, text_len:int, pattern:ptr | pattern_len:int] -> [* | bool]
word found regex_matches? 0 != end

# Group g of the first match of the pattern in the text (a part of the
# text), or "" when it did not match.
[*, pattern:ptr, pattern_len:int, text:ptr, text_len:int | g:int] -> [*, addr:ptr | len:int]
word group
    let p pn t tn g in
        p pn 0 regex_compile
        dup t tn regex_search if
            dup g regex_group over - swap t + swap
        else
            ""
        end
        rot regex_free
    end
end

# Whether the byte is neither a letter nor a digit.
[* | byte:int] -> [* | bool]
word special?
    let b in
        b is? [48..57 | 65..90 | 97..122] not
    end
end

# A pattern matching exactly the string: a backslash before each byte that
# is not a letter or a digit (free it with str_free).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word escape
    let a n in
        n 2 * strbuf_new
        n for
            a n + r@ - u8@
            dup special? if swap 92 strbuf_append_char swap end
            strbuf_append_char
        end
        strbuf_detach
    end
end

suite "matching"

test-each "matches" ( "hello world" "wor" ) ( "abc123" "\\d+$" ) ( "x=42\n" "^x=\\d{2}\\n$" )
        ( "hello\nworld" "(?m)^wor" ) ( "Hello" "(?i)hello" ) ( "ab" "a|b|c" )
        ( "xyz" "[^a-c]{3}" ) ( "foo" "fo{2,}" ) ( "aXb" "a.b" ) ( "a\nb" "(?s)a.b" )
        ( "    call w_dup_top\n" "call\\s+w_dup_top\\b" ) ( "a-b" "\\Aa\\W" )
    found assert-true
end

test-each "does not match" ( "hello world" "^wor" ) ( "abc" "\\d" ) ( "foo" "fo{3,}" )
        ( "a\nb" "a.b" ) ( "aaa" "(a*)*b" ) ( "    call w_dup_top2\n" "call\\s+w_dup_top\\b" )
        ( "ab" "[" ) ( "ab" "(a" )
    found assert-false
end

# (look-arounds take nothing: the match is the word alone)
test-each "looks ahead and behind" ( "foobar" "foo(?=bar)" "foo" ) ( "foobaz" "foo(?!bar)" "foo" )
        ( "xbar" "(?<=x)bar" "bar" ) ( "ybar" "(?<!x)bar" "bar" ) ( "say end." "(?<![\\w-])end(?![\\w-])" "end" )
        ( "ab12" "(?<=[a-z]{2})\\d+" "12" ) ( "q: abc" "(?<=(?:q|r): )a(?=bc)" "a" )
        ( "word main" "(?P<kw>word)\\s+(?P<name>\\w+)" "word main" )
    let t tn p pn want wn in
        p pn t tn 0 group want wn assert-str=
    end
end

test-each "look-arounds that fail" ( "foobaz" "foo(?=bar)" ) ( "foobar" "foo(?!bar)" ) ( "ybar" "(?<=x)bar" )
        ( "xbar" "(?<!x)bar" ) ( "endian" "\\bend(?![\\w-])" ) ( "the-end" "(?<![\\w-])end" ) ( "bar" "(?<=x)bar" )
    found assert-false
end

test "a look-around backtracks inside, and the match around it"
    # (the look-ahead's own choices: a+ gives back to see the b)
    "(?=a+b)a" "aaab" 0 group "a" assert-str=
    # (the match backtracks into its own choices around one)
    "\\w+(?<=c)d" "abcd" 0 group "abcd" assert-str=
    "^(?:a|ab)(?=c)" "abc" 0 group "ab" assert-str=
end

test "anchors before a final newline"
    "end\n" "end$" found assert-true
    "end\nx" "end$" found assert-false
    "end\n" "end\\Z" found assert-false
end

end-suite

suite "groups"

test-each "back-references match what the group matched" ( "abab" "(ab)\\1" "abab" )
        ( "say \"hi\" 'x'" "([\"'])\\w+\\1" "\"hi\"" ) ( "xaayaa" "(a+)y\\1" "aayaa" )
        ( "abcabc" "(a)(b)(c)\\1\\2\\3" "abcabc" ) ( "aa" "(a)\\1" "aa" ) ( "abcbd" "(ab)(c)\\1" "" )
        ( "ABab" "(?i)(ab)\\1" "ABab" ) ( "1212" "(\\d)(\\d)\\1\\2" "1212" ) ( "xyzzy" "(\\w)\\1" "zz" )
        ( "aXaX" "(?P<p>a.)\\1" "aXaX" ) ( "abba" "(.)(.)\\2\\1" "abba" ) ( "" "()\\1" "" )
    let t tn p pn want wn in
        p pn t tn 0 group want wn assert-str=
    end
end

test-each "back-references that do not match" ( "abAB" "(ab)\\1" ) ( "abac" "(ab)\\1" ) ( "ab" "(ab)\\1" )
        ( "a" "(a)?\\1b" ) ( "aab" "(a)\\1\\1" ) ( "abcabd" "(ab)c\\1$" )
    found assert-false
end

test "a back-reference follows the last pass of a group in a repetition"
    "(?:(a)|b)*\\1" "aba" 0 group "aba" assert-str=
    "(\\w)+\\1" "abcc" 0 group "abcc" assert-str=
    "(a|b)\\1" "abba" 0 group "bb" assert-str=
end

test "a back-reference to a group not opened is an error"
    "\\1(a)" 0 regex_compile 0 assert=
    regex_error "invalid group reference" assert-str=
    "(a)\\2" 0 regex_compile 0 assert=
    # (a group not closed yet matches nothing)
    "(a\\1)" 0 regex_compile dup 0 != assert-true
    dup "aa" regex_search assert-false
    regex_free
    "(a)\\9" 0 regex_compile 0 assert=
end

test "a back-reference in a look-behind is refused"
    "(a)(?<=\\1)b" 0 regex_compile 0 assert=
    regex_error "look-behind requires fixed-width pattern" assert-str=
    "(a)(?=\\1)a" 0 regex_compile dup 0 != assert-true
    dup "aa" regex_search assert-true
    regex_free
end

test "a back-reference and the search start"
    "(\\w+) \\1" "this is is a test" 0 group "is is" assert-str=
    "(\\w+) \\1" "no dup here" 0 group "" assert-str=
    "(\\d+)-\\1" "9 12-12 8-9" 1 group "12" assert-str=
end

test "numbers groups by their parenthesis"
    "(\\w+)=(\\d+)" "limit=42;" 1 group "limit" assert-str=
    "(\\w+)=(\\d+)" "limit=42;" 2 group "42" assert-str=
    "(?:a)(b)" "ab" 1 group "b" assert-str=
end

test "repetition is greedy, or lazy with ?"
    "<(.+)>" "<a><b>" 1 group "a><b" assert-str=
    "<(.+?)>" "<a><b>" 1 group "a" assert-str=
end

test "a group that took no part"
    "a(x)?b" 0 regex_compile
    dup "ab" regex_search assert-true
    dup 1 regex_group -1 assert= -1 assert=
    dup regex_groups 2 assert=
    regex_free
end

test "searches from a position"
    "\\d" 0 regex_compile
    dup "a1b2" 2 regex_search_from assert-true
    dup 0 regex_group 4 assert= 3 assert=
    regex_free
end

test "fullmatch takes the whole text"
    "a+" 0 regex_compile
    dup "aaa" regex_fullmatch assert-true
    dup "aab" regex_fullmatch assert-false
    regex_free
end

# (what is tried first ends too early)
test-each "fullmatch goes back for a match that ends at the end"
    ( "a|ab" "ab" 1 ) ( ".*?" "abc" 1 ) ( "(?:a|ab)(?:c|bcd)?" "abcd" 1 ) ( "a?" "" 1 ) ( "a??" "a" 1 )
    ( "b" "ab" 0 ) ( "b|ab" "ab" 1 ) ( "^b" "a\nb" 0 ) ( "a$" "a\n" 0 ) ( "(a+)+" "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaab" 0 )
    let p:str t:str want in
        p REGEX_MULTILINE regex_compile let re in
            re t regex_fullmatch want assert=
            # (a search is as before)
            re "ab" regex_search re "ab" 0 regex_search_from assert=
            re regex_free
        end
    end
end

test "an iteration that matches nothing ends the repetition"
    "(|a)*" "aab" 0 group "" assert-str=
    "(a|)*" "aab" 0 group "aa" assert-str=
    "(a|)*" "aab" 1 group "" assert-str=
    "(a|)+b" "aab" 1 group "" assert-str=
    "(|a)+?b" "aab" 1 group "a" assert-str=
end

test "\\b in a set is a backspace"
    "b" "[\\b]" found assert-false
end

end-suite

suite "replacing"

test "replaces every match, with groups"
    "(\\w+)@(\\w+)" 0 regex_compile
    dup "a@b, c@d" "\\2 at \\g<1>" regex_replace
    2dup "b at a, d at c" assert-str= str_free
    regex_free
end

test-each "matches of nothing are replaced as Python's re.sub does"
    ( "x*" "abc" "-a-b-c-" ) ( "x*" "abxd" "-a-b--d-" ) ( "x*?" "ax" "-a---" ) ( "|x" "xax" "---a---" ) ( "$" "a\n" "a-\n-" ) ( "" "" "-" )
    let p:str t:str want:str in
        p 0 regex_compile let re in
            re t "-" regex_replace 2dup want assert-str= str_free
            re regex_free
        end
    end
end

end-suite

suite "errors"

test "a wrong pattern says why"
    "a)" 0 regex_compile 0 assert=
    regex_error "unbalanced parenthesis" assert-str=
end

test "a look-behind of a varying width is refused"
    "(?<=a+)b" 0 regex_compile 0 assert=
    regex_error "look-behind requires fixed-width pattern" assert-str=
    "(?<=ab|c)d" 0 regex_compile 0 assert=
    "(?<=ab|cd)e" 0 regex_compile dup 0 != assert-true regex_free
    "(?P<a" 0 regex_compile 0 assert=
    regex_error "missing >, unterminated name" assert-str=
end

test "huge or nested counts are refused"
    "a{9223372036854775808}" 0 regex_compile 0 assert=
    regex_error "repetition count too large (over 1000)" assert-str=
    "a{1000}{1000}{1000}" 0 regex_compile 0 assert=
    regex_error "pattern too large (over 100000 instructions)" assert-str=
    "[ab]{100}{100}" 0 regex_compile dup 0 != assert-true regex_free
end

end-suite

property "an escaped string matches itself, whole" ( 0 12 gen-string )
    2dup escape
    2dup 0 regex_compile -rot str_free
    dup 0 != assert-true
    dup 2swap regex_fullmatch assert-true
    regex_free
end
