import stdlib.sl
import str.sl

# String utilities: byte classes, prefix / suffix tests, searching,
# splitting into string lists and joining, replacing, case changes,
# trimming white space, parsing numbers in several bases with their error
# cases, numbers as text, and UTF-8 (decoding, counting, validating,
# encoding, iterating).

[*, addr:ptr | len:int] -> [*]
word show 91 putc write_buf 93 putc cr end

# Prints the strings of a list and frees it.
[* | sl:List(str)] -> [*]
word show_list
    dup strlist_len puti 58 putc
    dup strlist_len for
        32 putc dup over strlist_len r@ - strlist_get 91 putc write_buf 93 putc
    end
    cr
    strlist_free
end

[*, value:int | ok:bool] -> [*]
word show_parse puti 32 putc puti cr end

# Prints the code points of the string.
[*, addr:ptr | len:int] -> [*]
word show_cps
    while dup 0 > do utf8_next puti 32 putc end 2drop cr
end

# Whether something behind the n bytes makes UTF-8 of them.
[*, buf:ptr | n:int] -> [* | bool]
word can_be_utf8
    let buf n in
        4 for more in
            2 for high in
                buf n + high if 0xbfbfbf else 0x808080 end !
                buf n more + utf8_valid? if 1 ret end
            end
        end
        0
    end
end

# Up to three bytes, each one of those that matter: utf8_whole says of all of them what is so.
[*] -> [*]
word utf8_beginnings
    16 alloc "\x00A\x7f\x80\x8f\x90\x9f\xa0\xbf\xc0\xc1\xc2\xdf\xe0\xe1\xec\xed\xee\xef\xf0\xf1\xf3\xf4\xf5\xff" 0 let buf of_:str wrong in
        1 4 range n in
            of_.len of_.len * of_.len * for i in
                buf of_.ptr i of_.len % + u8@ u8!
                buf 1 + of_.ptr i of_.len / of_.len % + u8@ u8!
                buf 2 + of_.ptr i of_.len / of_.len / + u8@ u8!
                buf n utf8_whole buf n can_be_utf8 let whole can in
                    whole 0 >= can != if 1 wrong+! end
                    whole 0 > and-if buf whole utf8_valid? not end if 1 wrong+! end
                end
            end
        end
        "beginnings, wrong: " write_buf wrong puti cr
        buf 16 free
    end
end

word main
    # byte classes
    "a0Z_ \t9f" 0 let s n i in
        s n for
            s i + u8@
            dup is_digit? puti dup is_upper? puti dup is_lower? puti dup is_alpha? puti
            dup is_alnum? puti dup is_hex_digit? puti dup is_space? puti
            dup char_upper putc char_lower putc 32 putc
            1 i+!
        end
    end
    cr

    "hello world" "hello" starts_with? puti
    "hello world" "world" starts_with? puti
    "hello world" "world" ends_with? puti
    "hello world" "hello" ends_with? puti
    "ld" "world" ends_with? puti
    "abc" "" ends_with? puti
    "" "" ends_with? puti cr

    # searching
    "abcabcab" "cab" index_of puti 32 putc
    "abcabcab" "cab" last_index_of puti 32 putc
    "abcabcab" "cab" 3 index_of_from puti 32 putc
    "abcabcab" "cab" 6 index_of_from puti 32 putc
    "abcabcab" "x" index_of puti 32 putc
    "abcabcab" "" index_of puti 32 putc
    "abcabcab" "" last_index_of puti 32 putc
    "ab" "abc" index_of puti 32 putc
    "aaaa" "aa" count_of puti 32 putc
    "abcabcab" "ab" count_of puti 32 putc
    "abc" "" count_of puti 32 putc
    "hello" "ll" contains? puti
    "hello" "lo!" contains? puti cr

    # splitting and joining
    "a,b,,c" 44 split_char show_list
    "a,b,,c," 44 split_char show_list
    "" 44 split_char show_list
    "no commas" 44 split_char show_list
    "one :: two :: three" " :: " split show_list
    "::" "::" split show_list
    "abc" "" split show_list
    "x--y--z" "--" split
    dup "+" join 2dup show str_free
    dup "" join 2dup show str_free
    strlist_free
    strlist_new dup ", " join 2dup show str_free strlist_free
    strlist_new "only" strlist_push dup ", " join 2dup show str_free strlist_free

    # new strings
    "a-b-c" "-" "+" replace 2dup show str_free
    "aaaa" "aa" "b" replace 2dup show str_free
    "hello" "l" "" replace 2dup show str_free
    "hello" "" "x" replace 2dup show str_free
    "x" "x" "long text" replace 2dup show str_free
    "Hello, World 42!" to_upper 2dup show str_free
    "Hello, World 42!" to_lower 2dup show str_free
    "copy me" str_copy 2dup show 2dup + u8@ puti cr str_free
    "MiXeD" str_copy to_lower! 2dup show str_free

    # white space (utils.sl)
    " \t padded \r\n" 2dup trim show 2dup ltrim nip puti cr rtrim show
    " \n\t " trim show
    "" trim show

    # parsing numbers
    "42" parse_int show_parse
    "-42" parse_int show_parse
    "+7" parse_int show_parse
    "0x1F" parse_int show_parse
    "-0x10" parse_int show_parse
    "0b1011" parse_int show_parse
    "0o777" parse_int show_parse
    "0xffffffffffffffff" parse_int show_parse
    "9223372036854775807" parse_int show_parse
    "-9223372036854775808" parse_int show_parse
    "9223372036854775808" parse_int show_parse
    "-9223372036854775809" parse_int show_parse
    "0x10000000000000000" parse_int show_parse
    "" parse_int show_parse
    "-" parse_int show_parse
    "0x" parse_int show_parse
    "12a" parse_int show_parse
    " 1" parse_int show_parse
    "0" parse_int show_parse
    "007" parse_int show_parse
    "ff" parse_hex show_parse
    "0XdeadBEEF" parse_hex show_parse
    "g" parse_hex show_parse
    "zz" 36 parse_base show_parse
    "102" 2 parse_base show_parse
    "18446744073709551615" 10 parse_base show_parse
    "18446744073709551616" 10 parse_base show_parse

    # numbers as text
    0 int>str show
    -9223372036854775807 1 - int>str show
    9223372036854775807 int>str show
    -1 int>hex show
    255 int>hex show
    5 2 int>base show
    35 36 int>base show
    -1 8 int>base show
    5 1 int>base show                   # no such base: ""
    5 37 int>base show

    # UTF-8: é is 2 bytes, € 3, 𝄞 4
    "héllo €𝄞" utf8_count puti 32 putc "héllo €𝄞" nip puti cr
    "héllo €𝄞" show_cps
    "héllo €𝄞" utf8_valid? puti cr
    # broken: a lone continuation byte, a cut sequence, an overlong '/'
    "aé" drop 2 show_cps
    "aé" 2 - swap 2 + swap utf8_valid? puti cr
    "aé" drop 2 utf8_valid? puti cr
    # the whole characters at the start, -1: it cannot become UTF-8 any more
    "héllo €𝄞" utf8_whole puti " " write_buf "aé" drop 2 utf8_whole puti " " write_buf "a\xff" utf8_whole puti " " write_buf "a\xf4\x90" utf8_whole puti cr
    utf8_beginnings
    # overlong '/' (C0 AF), a surrogate (ED A0 80), past U+10FFFF (F4 90 80 80)
    16 alloc
    let b in
        b 192 u8! b 1 + 175 u8!
        b 2 utf8_decode puti 32 putc puti cr
        b 237 u8! b 1 + 160 u8! b 2 + 128 u8!
        b 3 utf8_decode puti 32 putc puti cr
        b 244 u8! b 1 + 144 u8! b 2 + 128 u8! b 3 + 128 u8!
        b 4 utf8_decode puti 32 putc puti cr
        b 4 utf8_count puti cr
        b 16 free
    end
    "" utf8_decode puti 32 putc puti cr
    "é" utf8_decode puti 32 putc puti cr
    16 strbuf_new
    65 strbuf_append_utf8 233 strbuf_append_utf8 8364 strbuf_append_utf8
    119070 strbuf_append_utf8 55296 strbuf_append_utf8 1114112 strbuf_append_utf8
    dup strbuf_str 2dup show 2dup nip puti 32 putc show_cps
    strbuf_free
    0
end
