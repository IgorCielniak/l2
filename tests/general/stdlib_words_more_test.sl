# Stdlib words no other test calls: str.sl's count_byte, to_upper!,
# utf8_encode and strlist_each; hash.sl's one-shot sha256, sha1 and
# adler32 (and adler32_update in pieces); encoding.sl's hex_decode;
# bigint.sl's big_copy, big_neg, big_abs, big_div and big_mod (floored, as
# Python's // and %; 0, no number, for a division by zero); bitset.sl's bitset_len; core.sl's 3dup, 2over and
# envp; csv.sl's strbuf_append_csv_field; mt.sl's mt_next32 and
# mt_randrange (Python's random.Random(42).getrandbits(32) and
# randrange(10, 20)); uuid.sl's uuid4_bytes.
import stdlib.sl
import str.sl
import hash.sl
import encoding.sl
import bigint.sl
import bitset.sl
import csv.sl
import mt.sl
import uuid.sl

#show [*, addr | len] -> [*]
# Prints the string and a newline.
word show write_buf cr end

#hex [*, addr | len] -> [*]
# Prints the bytes in lowercase hexadecimal and a newline.
word hex
    dup 2 * alloc with a n out in
        a @ n @ out @ hex_encode show
        out @ n @ 2 * free
    end
end

#print_item [*, addr | len] -> [*]
# Prints "<" the string ">" (strlist_each's callback).
word print_item 60 putc write_buf 62 putc end

#big_show [* | big] -> [*]
# Prints the number and frees it.
word big_show dup big_to_str 2dup show str_free big_free end

#big_of [*, addr | len] -> [* | big]
# The number the decimal text stands for.
word big_of big_parse drop end

word strings
    "banana" 97 count_byte puti cr
    "" 97 count_byte puti cr
    "Hello, world" str_copy 2dup to_upper! 2dup show str_free
    8 alloc with buf in
        buf @ 65 utf8_encode puti 32 putc
        buf @ 233 utf8_encode puti 32 putc buf @ 2 write_buf 32 putc
        buf @ 8364 utf8_encode puti 32 putc buf @ 3 write_buf 32 putc
        buf @ 128512 utf8_encode puti 32 putc buf @ 4 write_buf 32 putc
        buf @ 55296 utf8_encode puti 32 putc buf @ 3 hex
        buf @ 8 free
    end
    "a,b,,c" 44 split_char
    dup q( print_item ) strlist_each cr
    strlist_free
end

word hashes
    32 alloc with out in
        "abc" out @ sha256 out @ 32 hex
        "abc" out @ sha1 out @ 20 hex
        out @ 32 free
    end
    "Wikipedia" adler32 puti cr
    "Wiki" adler32 "pedia" adler32_update puti cr
    1 "" adler32_update puti cr
end

word decoding
    16 alloc with out in
        "48656C6c6f" out @ hex_decode puti 32 putc puti 32 putc out @ 5 write_buf cr
        "abc" out @ hex_decode puti 32 putc puti 32 putc drop cr
        "41zz" out @ hex_decode puti 32 putc puti 32 putc drop cr
        out @ 16 free
    end
end

word bigints
    "100000000000000000000" big_of
    with a in
        a @ big_copy with c in
            c @ a @ big_cmp puti cr
            c @ big_neg dup big_abs swap big_show big_show
            c @ big_free
        end
        "7" big_of "-7" big_of
        with p m in
            a @ p @ big_div big_show
            a @ p @ big_mod big_show
            a @ big_neg dup p @ big_div big_show
            dup p @ big_mod big_show
            dup m @ big_div big_show
            dup m @ big_mod big_show
            big_free
            "-7" big_of "2" big_of 2dup big_div big_show 2dup big_mod big_show big_free big_free
            "7" big_of "-2" big_of 2dup big_div big_show 2dup big_mod big_show big_free big_free
            # (no number for a division by zero: 0)
            a @ "0" big_of 2dup big_div puti cr 2dup big_mod puti cr nip big_free
            "0" big_of dup big_neg big_show big_free
            p @ big_free m @ big_free
        end
        a @ big_free
    end
end

word misc
    100 bitset_new dup bitset_len puti cr bitset_free
    0 bitset_new dup bitset_len puti cr bitset_free
    1 2 3 3dup puti puti puti puti puti puti cr
    1 2 3 4 2over puti puti puti puti puti puti cr
    envp @ 0 != puti cr
    64 strbuf_new
    "plain" strbuf_append_csv_field 44 strbuf_append_char
    "a,b" strbuf_append_csv_field 44 strbuf_append_char
    "say \"hi\"" strbuf_append_csv_field 44 strbuf_append_char
    "two\nlines" strbuf_append_csv_field 44 strbuf_append_char
    "" strbuf_append_csv_field
    dup strbuf_str show strbuf_free
    42 mt_new
    dup mt_next32 puti 32 putc dup mt_next32 puti 32 putc dup mt_next32 puti cr
    mt_free
    42 mt_new
    5 for dup 10 20 mt_randrange puti 32 putc end cr
    mt_free
    16 alloc with u in
        u @ uuid4_bytes
        u @ 6 + c@ 4 shr puti 32 putc
        u @ 8 + c@ 6 shr puti cr
        u @ 16 free
    end
end

word main strings hashes decoding bigints misc 0 end
