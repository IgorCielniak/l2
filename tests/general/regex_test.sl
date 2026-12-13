import stdlib.sl
import regex.sl
import test.sl

# regex.sl: Python's syntax, matched by backtracking.  Written with the test
# runner of test.sl.

#found [*, text, text_len, pattern | pattern_len] -> [* | flag]
word found regex_matches? 0 != end

#group [*, pattern, pattern_len, text, text_len | g] -> [*, addr | len]
# Group g of the first match of the pattern in the text (a part of the
# text), or "" when it did not match.
word group
    with p pn t tn g in
        p @ pn @ 0 regex_compile
        dup t @ tn @ regex_search if
            dup g @ regex_group over - swap t @ + swap
        else
            ""
        end
        rot regex_free
    end
end

#special? [* | byte] -> [* | flag]
# Whether the byte is neither a letter nor a digit.
word special?
    with b in
        b @ 48 >= b @ 57 <= and
        b @ 65 >= b @ 90 <= and or
        b @ 97 >= b @ 122 <= and or not
    end
end

#escape [*, addr | len] -> [*, addr | len]
# A pattern matching exactly the string: a backslash before each byte that
# is not a letter or a digit (free it with str_free).
word escape
    with a n in
        n @ 2 * strbuf_new
        n @ for
            a @ n @ + r@ - c@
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

test "anchors before a final newline"
    "end\n" "end$" found assert-true
    "end\nx" "end$" found assert-false
    "end\n" "end\\Z" found assert-false
end

end-suite

suite "groups"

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

test "a match of nothing keeps the next byte"
    "x*" 0 regex_compile
    dup "abc" "-" regex_replace
    2dup "-a-b-c-" assert-str= str_free
    regex_free
end

end-suite

suite "errors"

test "a wrong pattern says why"
    "a)" 0 regex_compile 0 assert=
    regex_error "unbalanced parenthesis" assert-str=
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
