import stdlib.sl
import lang/gvars.sl
import lang/short_circuit.sl
import str.sl
import strbuf.sl
import regex.sl

# Look-arounds at a pattern's ends and patterns that begin with many bytes of one set, in texts long enough
# for the search to be prepared: how many matches there are, and a number made of their places (as Python's).

global seed
global text
global found
global sum

[* | n:int] -> [* | k:int]
word rnd
    seed @ 6364136223846793005 * 1442695040888963407 + dup seed!
    33 shr swap %
end
wrapping

[* | pattern:str] -> [*]
word tried
    let p:str in
        p REGEX_MULTILINE regex_compile text@ dup strbuf_len 0 let re sb n at in
            0 found! 0 sum!
            while at n <= and-if re sb strbuf_data n at regex_search_from end do
                re 0 regex_group let from to in
                    1 found+! sum@ 31 * from 7 * + to + 1000000007 % sum!
                    to dup from == if 1 + end at!
                end
            end
            found@ puti " " write_buf sum@ puti " " write_buf p puts
            re regex_free
        end
    end
end

[*] -> [* | int]
word main
    8192 strbuf_new
    6000 for "aaaaaaabbbbcc1__ ( )\n" drop 21 rnd + u8@ strbuf_append_char end
    12 for 40 for "a_b1" drop 4 rnd + u8@ strbuf_append_char end " (the ab) THE b1" strbuf_append end
    text!
    "(?<=the )\\w+" tried
    "(?<=\\()\\w+(?=\\))" tried
    "(?<=\\()\\w*" tried
    "(?<=ab)" tried
    "(?i)(?<=the )[ab]" tried
    "((?<=\\n)a+)" tried
    "(?<=aab)c|(?<=\\()b" tried
    "(?<=\\(a)(a|b)+(?<=ab)" tried
    "(?<!a)b+" tried
    "\\w+(?=\\()" tried
    "(\\w+(?=c))" tried
    "\\w+(?=c)1" tried
    "a+(?=$)" tried
    "[ab]+(?=\\b)" tried
    "a*(?=b(?=c))" tried
    "\\w+(?!\\()" tried
    "\\w+?(?= )" tried
    "\\w{12,}" tried
    "[^\\n]{30,}" tried
    ".{40,}$" tried
    "[ab]{9}" tried
    "(\\w{10,})\\s\\(" tried
    "a\\w{9,}1" tried
    "[a_]{9}(?=b)" tried
    "[^(]{20}[ab]{3}" tried
    "\\w{300}" tried
    text@ strbuf_free
    0
end
