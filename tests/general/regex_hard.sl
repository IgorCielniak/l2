import stdlib.sl
import str.sl
import strbuf.sl
import regex.sl
import arr.sl

# Patterns a backtracking matcher takes exponential or quadratic time for:
# the choices that failed are not taken again.  Each search is made over the
# text and over pieces of it.

#show [* | re:ptr] -> [*]
word show
    let re in
        re regex_groups upto let g in
            " " write_buf re g regex_group swap puti "-" write_buf puti
        end end
    end
end

word t
    let p:str s:str in
        p write_buf ":" write_buf
        p 0 regex_compile let re in
            re s regex_search if re show else " none" write_buf end
            # pieces of 1000 bytes
            s 999 + 1000 / dup 1 + 16 * halloc
            let a n ps in
                n upto let i in
                    ps i 16 * + dup a i 1000 * + ! 8 + s nip i 1000 * - 1000 min !
                end end
                " |" write_buf
                re ps n 0 regex_search_pieces if re show else " none" write_buf end cr
                ps hfree
            end
            re regex_free
        end
    end
end

#many [*, text:ptr, len:int, n:int, end:ptr, end_len:int, pattern:ptr | pattern_len:int] -> [*]
# Searches for the pattern in the text n times over and the end.
word many
    let s:str n e:str p:str in
        n s nip * e nip + 1 + strbuf_new
        n for s strbuf_append end e strbuf_append strbuf_detach
        2dup p 2swap t str_free
    end
end

word main
    "a" 5000 "" "(a*)*b" many
    "a" 5000 "b" "(a*)*b" many
    "a" 5000 "!" "^(a+)+$" many
    "a" 5000 "!" "(a|a)*$" many
    "a" 5000 "!" "^(a|aa)+$" many
    "x" 5000 "" "(x+x+)+y" many
    "x" 5000 "y" "(x+x+)+y" many
    "ab" 5000 "c" "((ab?)*?b?)*?c" many
    "a" 30000 "" "[a-z]+@" many
    "a" 30000 "@" "([a-z]+)@" many
    "a b" 20000 "" "a.*b.*c" many
    "a b" 20000 "\nc" "(a(.*)\\s)*b\\nc" many
    # 5 repetitions that check their progress: no notes are taken
    "a" 12 "b" "((((((a?)*)*)*)*)*)*c?b" many
    # more choices than places on the stack it starts with
    "ab" 3000 "" "(?:(a)|b)*" many
    # a look-around and a back-reference
    "a" 200 "b" "(?:(?=a*b)a)*b" many
    "ab" 200 "" "(ab)(?:\\1)*$" many
    "word " 2000 "x9" "\\b\\w\\d\\b" many
    0
end
