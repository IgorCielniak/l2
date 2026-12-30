import stdlib.sl
import str.sl
import strbuf.sl
import regex.sl
import hma.sl
import arr.sl

# Patterns a backtracking matcher takes exponential or quadratic time for:
# the choices that failed are not taken again.  Each search is made over the
# text and over pieces of it.

[* | re:ptr] -> [*]
word show
    let re in
        re regex_groups for g in
            " " write_buf re g regex_group swap puti "-" write_buf puti
        end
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
                n for i in
                    ps i 16 * + dup a i 1000 * + ! 8 + s nip i 1000 * - 1000 min !
                end
                " |" write_buf
                re ps n 0 regex_search_pieces if re show else " none" write_buf end cr
                ps hfree
            end
            re regex_free
        end
    end
end

# Searches for the pattern in the text n times over and the end.
[*, text:ptr, len:int, n:int, end:ptr, end_len:int, pattern:ptr | pattern_len:int] -> [*]
word many
    let s:str n e:str p:str in
        n s nip * e nip + 1 + strbuf_new
        n for s strbuf_append end e strbuf_append strbuf_detach
        2dup p 2swap t str_free
    end
end

# "NAME: " and where the pattern matches the text first (its first groups
# too), or the error.
word first
    let what:str p:str t:str in
        what write_buf ": " write_buf
        p 0 regex_compile let re in
            re 0 == if regex_error puts ret end
            re t regex_search not if "none" puts re regex_free ret end
            re regex_groups 4 min for g in re g regex_group swap puti "-" write_buf puti " " write_buf end cr
            re regex_free
        end
    end
end

# s n times.
word times
    let s:str n in
        n s nip * 1 + strbuf_new n for s strbuf_append end strbuf_detach
    end
end

# A pattern of pre, open n times, "a", close n times; matched with the text.
word nested
    let what:str pre:str open:str close:str n text:str in
        open n times close n times
        let o:str c:str in
            pre o str_cat "a" str_cat c str_cat o str_free c str_free
        end
        let p:str in what p text first p str_free end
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
    # look-arounds without a choice in them: noted as any other, no search gives up
    "a" 5000 "!" "(?:(?=a)(?:a|aa))+$|!" many
    "ab" 3000 "!" "(?:(?<!c)(?:ab|(a)b)+)*c|!" many
    # patterns that are long, and nested
    "20000 atoms" "" "x?" "" 20000 "xxa" nested
    "20000 ways" "" "b|" "" 20000 "xa" nested
    "200 groups deep" "" "(" ")" 200 "a" nested
    "201 groups deep" "" "(" ")" 201 "a" nested
    "200 loops deep" "" "(?:" ")*" 200 "aaa" nested
    "200 look-behinds deep" "" "(?<=" ")" 200 "ab" nested
    "201 more repetitions" "" "" "{1}" 202 "a" nested
    # a turn of a bounded repetition that matched nothing is the last one
    "nothing, then x" "((((?:abc)?|(?<=ab))|x)){,2}" "abx" first
    "nothing, then x, with a rest" "(a?|x){0,3}y" "axxy" first
    "lazy" "(a?|b){0,3}?c" "abc" first
    # (one repetition of a repetition is as fast as one)
    "stars" ".***********a" "a0b0c0d0a" first
    "a star of a plus" "(?:(?:a+)*)?b" "aaab" first
    hshutdown
    0
end
