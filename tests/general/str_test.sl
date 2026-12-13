import stdlib.sl
# tests/general/str.sl (another test) would hide a plain `import str.sl`
import stdlib/str.sl

# String utilities: byte classes, prefix / suffix tests, searching,
# splitting into string lists and joining, replacing, case changes,
# trimming white space, parsing numbers in several bases with their error
# cases, numbers as text, and UTF-8 (decoding, counting, validating,
# encoding, iterating).

#show [*, addr | len] -> [*]
word show 91 putc write_buf 93 putc cr end

#show_list [* | sl] -> [*]
# Prints the strings of a list and frees it.
word show_list
    dup strlist_count puti 58 putc
    dup strlist_count for
        32 putc dup over strlist_count r@ - strlist_get 91 putc write_buf 93 putc
    end
    cr
    strlist_free
end

#show_parse [*, value | ok] -> [*]
word show_parse puti 32 putc puti cr end

#show_cps [*, addr | len] -> [*]
# Prints the code points of the string.
word show_cps
    while dup 0 > do utf8_next puti 32 putc end 2drop cr
end

word main
    # byte classes
    "a0Z_ \t9f" 0 with s n i in
        s @ n @ for
            s @ i @ + c@
            dup is_digit? puti dup is_upper? puti dup is_lower? puti dup is_alpha? puti
            dup is_alnum? puti dup is_hex_digit? puti dup is_space? puti
            dup char_upper putc char_lower putc 32 putc
            i i @ 1 + !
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
    "copy me" str_copy 2dup show 2dup + c@ puti cr str_free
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
    # overlong '/' (C0 AF), a surrogate (ED A0 80), past U+10FFFF (F4 90 80 80)
    16 alloc
    with b in
        b @ 192 c! b @ 1 + 175 c!
        b @ 2 utf8_decode puti 32 putc puti cr
        b @ 237 c! b @ 1 + 160 c! b @ 2 + 128 c!
        b @ 3 utf8_decode puti 32 putc puti cr
        b @ 244 c! b @ 1 + 144 c! b @ 2 + 128 c! b @ 3 + 128 c!
        b @ 4 utf8_decode puti 32 putc puti cr
        b @ 4 utf8_count puti cr
        b @ 16 free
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
