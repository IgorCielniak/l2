# What the library's words cost, one at a time: each case runs a word (or the few that belong together) as
# often as asked and gives a number made of its results.  tools/bench/bench_library.sl builds this and
# words.c, which does the same the usual way in C, and shows them side by side.
#
#   words [PART...]      only the cases with PART in their name
#
# A line for each: its name, the time of one round in tenths of a nanosecond (the best of several runs) and
# the number of three rounds, which C's has to match.

import stdlib.sl
import str.sl
import strbuf.sl
import fmt.sl
import dyn_arr.sl
import arr.sl
import smap.sl
import hashmap.sl
import set.sl
import sortedmap.sl
import pq.sl
import deque.sl
import hma.sl
import arena.sl
import json.sl
import regex.sl
import hash.sl
import encoding.sl
import compress.sl
import csv.sl
import rand.sl
import float.sl
import time.sl
import fs.sl
import poll.sl
import uuid.sl
import bufio.sl
import except.sl
import threads.sl
import web/html.sl
import lang/gvars.sl
import lang/short_circuit.sl

# ---- What the cases work on: the same in words.c

global WORDS:List(str)    # eight short texts
global SAME:List(str)     # ... and copies of them
global LINES:List(str)    # eight lines
global NUMBERS:List(str)  # eight numbers as text
global REALS:List(str)    # eight with a fraction
global KEYS:List(str)     # a thousand keys
global INTS:List(int)     # a thousand numbers in no order
global TEXT               # the lines, 64 times
global TEXT_LEN
global ROOM               # as large, and more
global DOC
global DOC_LEN
global FILE
global FILE_LEN

[*] -> [* | own sl:List(str)]
word eight strlist_new end

[*] -> [*]
word prepare
    eight "a" strlist_push "beta" strlist_push "gamma ray" strlist_push "delta wing 4" strlist_push
    "epsilon" strlist_push "zeta function" strlist_push "eta" strlist_push "a theta of some length" strlist_push WORDS!
    eight 8 for i in WORDS@ i strlist_get str_copy strlist_push end SAME!
    eight
    "the quick brown fox jumps over the lazy dog near item17" strlist_push
    "  some words with room around them, and a needle inside   " strlist_push
    "key=value; other=thing; last=one" strlist_push
    "GET /index.html HTTP/1.1 and the rest of the line" strlist_push
    "a line, with commas, and the word the, three times the" strlist_push
    "Nothing To See Here, Move Along NOW please" strlist_push
    "1234 5678 9012 numbers 3456 and words7" strlist_push
    "the last of them has <b>marks</b> & the needle" strlist_push LINES!
    eight "7" strlist_push "-42" strlist_push "1234" strlist_push "99999" strlist_push
    "-7654321" strlist_push "1234567890" strlist_push "0" strlist_push "9007199254740993" strlist_push NUMBERS!
    eight "0.5" strlist_push "-3.25" strlist_push "3.14159265" strlist_push "1e10" strlist_push
    "2.718281828459045" strlist_push "-0.001" strlist_push "123456.789" strlist_push "6.02214076e23" strlist_push REALS!
    eight 1000 for i in i "key%d" sprintf strlist_push end KEYS!
    1000 da_new 1 1000 for i in 6364136223846793005 * 1442695040888963407 + dup 33 shr rot swap da_push swap end drop INTS!
    8192 strbuf_new
    512 for i in LINES@ i 7 band strlist_get strbuf_append 10 strbuf_append_char end
    "zebra" strbuf_append "\x01" strbuf_append
    strbuf_detach TEXT_LEN! TEXT!
    1 20 shl halloc ROOM!
    "{\"name\": \"widget\", \"tags\": [\"a\", \"bb\", \"ccc\"], \"size\": 12345, \"ok\": true, \"nested\": {\"x\": -7, \"y\": [1, 2, 3]}}" DOC_LEN! DOC!
    "/tmp/l2-bench-words.txt" FILE_LEN! FILE!
    FILE @ FILE_LEN @ TEXT @ TEXT_LEN @ file_write ignore
end

[* | i:int] -> [* | s:str]
inline word word-at 7 band WORDS@ swap strlist_get end
[* | i:int] -> [* | s:str]
inline word same-at 7 band SAME@ swap strlist_get end
[* | i:int] -> [* | s:str]
inline word line-at 7 band LINES@ swap strlist_get end
[* | i:int] -> [* | s:str]
inline word key-at 1000 u% KEYS@ swap strlist_get end
[*] -> [*, addr:ptr | len:int]
inline word text TEXT @ TEXT_LEN @ end

# ---- Strings

[* | n:int] -> [* | x:int]
word b-str_copy let n in 0 n for i in i word-at str_copy dup rot rot str_free + end end end
[* | n:int] -> [* | x:int]
word b-str_cat let n in 0 n for i in i word-at i 1 + word-at str_cat dup rot rot str_free + end end end
[* | n:int] -> [* | x:int]
word b-streq let n in 0 n for i in i word-at i same-at streq + end end end
[* | n:int] -> [* | x:int]
word b-starts_with? let n in 0 n for i in i line-at "the " starts_with? + end end end
[* | n:int] -> [* | x:int]
word b-index_of_line let n in 0 n for i in i line-at "needle" index_of + end end end
[* | n:int] -> [* | x:int]
word b-index_of_text let n in 0 n for i in text i 3 band - "zebra" index_of + end end end
[* | n:int] -> [* | x:int]
word b-index_of_byte let n in 0 n for i in text i 3 band - 'z' index_of_byte + text i 3 band 1 - - 1 index_of_byte + end end end
[* | n:int] -> [* | x:int]
word b-count_byte let n in 0 n for i in text i 3 band - 10 count_byte + end end end
[* | n:int] -> [* | x:int]
word b-trim let n in 0 n for i in i line-at trim nip + end end end
[* | n:int] -> [* | x:int]
word b-split_char let n in 0 n for i in i line-at ' ' split_char dup strlist_len swap strlist_free + end end end
[* | n:int] -> [* | x:int]
word b-split_ws let n in 0 n for i in i line-at split_ws dup strlist_len swap strlist_free + end end end
[* | n:int] -> [* | x:int]
word b-lines let n in 0 n for i in text i 3 band - lines dup strlist_len swap strlist_free + end end end
[* | n:int] -> [* | x:int]
word b-join let n in 0 n for i in i 1 band if WORDS else LINES end @ ", " join dup rot rot str_free + end end end
[* | n:int] -> [* | x:int]
word b-replace let n in 0 n for i in text i 3 band - "the" "that" replace dup rot rot str_free + end end end
[* | n:int] -> [* | x:int]
word b-to_lower let n in 0 n for i in i line-at to_lower over u8@ rot rot str_free + end end end
[* | n:int] -> [* | x:int]
word b-parse_int let n in 0 n for i in NUMBERS@ i 7 band strlist_get parse_int drop + end end end
[* | n:int] -> [* | x:int]
word b-int>str let n in 0 n for i in INTS@ i 1000 u% da_get int>str nip + end end end
[* | n:int] -> [* | x:int]
word b-utf8_valid? let n in 0 n for i in text i 3 band - utf8_valid? + end end end

# ---- String buffers, formats

# (a hundred short pieces)
[* | n:int] -> [* | x:int]
word b-strbuf_append let n in 0 n for 16 strbuf_new 100 for i in i word-at strbuf_append end dup strbuf_len swap strbuf_free + end end end
# (a thousand characters)
[* | n:int] -> [* | x:int]
word b-strbuf_append_char let n in 0 n for 16 strbuf_new 1000 for i in i 63 band 32 + strbuf_append_char end dup strbuf_len swap strbuf_free + end end end
# (a hundred numbers)
[* | n:int] -> [* | x:int]
word b-strbuf_append_int let n in 0 n for 16 strbuf_new 100 for i in INTS@ i da_get strbuf_append_int end dup strbuf_len swap strbuf_free + end end end
[* | n:int] -> [* | x:int]
word b-sprintf let n in 0 n for i in i 7 band i word-at "%d of %s" sprintf dup rot rot str_free + end end end
[* | n:int] -> [* | x:int]
word b-sprintf_float let n in 0 n for i in i 1000 u% int>float 8.0 f/ "%.3f" sprintf dup rot rot str_free + end end end
[* | n:int] -> [* | x:int]
word b-str>float let n in 0 n for i in REALS@ i 7 band strlist_get str>float drop float>int 255 band + end end end

# ---- Arrays

# (a thousand numbers)
[* | n:int] -> [* | x:int]
word b-da_push let n in 0 n for 0 da_new 1000 for i in i da_push end dup da_len swap da_free + end end end
[* | n:int] -> [* | x:int]
word b-da_get let n in 0 n for r in INTS@ let a in 0 1000 for i in a i da_get + end end r bxor 1023 band + end end end
[* | n:int] -> [* | x:int]
word b-sort
    let n in
        0 n for
            ROOM @ INTS@ da_data 8000 memcpy 2drop ROOM @ 1000 sort
            ROOM @ 4000 + @ 1023 band +
        end
    end
end
[*, a:any | b:any] -> [* | order:int]
word falling swap cmp end
[* | n:int] -> [* | x:int]
word b-sort_by
    let n in
        0 n for
            ROOM @ INTS@ da_data 8000 memcpy 2drop ROOM @ 1000 q( falling ) sort_by
            ROOM @ 4000 + @ 1023 band +
        end
    end
end
[* | n:int] -> [* | x:int]
word b-lower_bound
    ROOM @ INTS@ da_data 8000 memcpy 2drop ROOM @ 1000 sort
    let n in 0 n for i in ROOM @ 1000 INTS@ i 1000 u% da_get lower_bound + end end
end

# ---- Maps and sets

[* | n:int] -> [* | x:int]
word b-hm_set let n in 0 n for 0 hm_new 1000 for i in INTS@ i da_get i hm_set end dup hm_len swap hm_free + end end end
[* | n:int] -> [* | x:int]
word b-hm_find
    0 hm_new 1000 for i in INTS@ i da_get i hm_set end
    let n m in 0 n for i in m INTS@ i 1000 u% da_get hm_find drop + end m hm_free end
end
[* | n:int] -> [* | x:int]
word b-smap_set let n in 0 n for 0 smap_new 1000 for i in i key-at i smap_set end dup smap_len swap smap_free + end end end
[* | n:int] -> [* | x:int]
word b-smap_find
    0 smap_new 1000 for i in i key-at i smap_set end
    let n m in 0 n for i in m i key-at smap_find drop + end m smap_free end
end
[* | n:int] -> [* | x:int]
word b-iset_add let n in 0 n for 0 iset_new 1000 for i in INTS@ i da_get iset_add drop end dup iset_len swap iset_free + end end end
[* | n:int] -> [* | x:int]
word b-sm_set let n in 0 n for sm_new 1000 for i in INTS@ i da_get i sm_set end dup sm_len swap sm_free + end end end
[* | n:int] -> [* | x:int]
word b-sm_find
    sm_new 1000 for i in INTS@ i da_get i sm_set end
    let n m in 0 n for i in m INTS@ i 1000 u% da_get sm_find drop + end m sm_free end
end
[* | n:int] -> [* | x:int]
word b-pq let n in 0 n for pq_new 1000 for i in INTS@ i da_get i pq_push end 0 swap 1000 for pq_pop swap drop rot + swap end pq_free + end end end
[* | n:int] -> [* | x:int]
word b-deque let n in 0 n for 0 dq_new 1000 for i in i dq_push_back end 0 swap 1000 for dq_pop_front rot + swap end dq_free + end end end

# ---- Memory

[* | n:int] -> [* | x:int]
word b-halloc let n in 0 n for i in i 7 band 8 * 24 + halloc dup i ! dup @ swap hfree 1 band + end end end
# (a hundred blocks of several sizes, all there at once)
[* | n:int] -> [* | x:int]
word b-halloc_many
    let n in
        0 n for
            100 for i in i 37 * 511 band 16 + halloc dup i ! ROOM @ i 8 * + swap ! end
            100 for i in ROOM @ i 8 * + @ dup @ swap hfree + end
        end
    end
end
[* | n:int] -> [* | x:int]
word b-hrealloc let n in 0 n for 16 halloc 10 for i in 32 i shl hrealloc end dup 5 ! dup @ swap hfree + end end end
[* | n:int] -> [* | x:int]
word b-arena_alloc let n in 0 n for 4096 arena_new let a in 1000 for i in a 24 arena_alloc i ! end a arena_free end 1 + end end end
[* | n:int] -> [* | x:int]
word b-memcpy_small let n in 0 n for i in ROOM @ i word-at dup let m in memcpy 2drop ROOM @ u8@ + m + end end end end
[* | n:int] -> [* | x:int]
word b-memcpy_text let n in 0 n for i in ROOM @ text i 3 band - memcpy 2drop ROOM @ i 7 band + u8@ + end end end
[* | n:int] -> [* | x:int]
word b-memeq_text ROOM @ text memcpy 2drop let n in 0 n for i in ROOM @ text i 3 band - memeq + end end end
[* | n:int] -> [* | x:int]
word b-memset let n in 0 n for i in ROOM @ 4096 i 7 band memset_bytes ROOM @ 77 + u8@ + end end end

# ---- Texts of a kind

[* | n:int] -> [* | x:int]
word b-json_parse let n in 0 n for DOC @ DOC_LEN @ json_parse dup json_len swap json_free + end end end
[* | n:int] -> [* | x:int]
word b-json_emit DOC @ DOC_LEN @ json_parse let n d in 0 n for 64 strbuf_new d json_emit dup strbuf_len swap strbuf_free + end d json_free end end
[* | n:int] -> [* | x:int]
word b-json_get DOC @ DOC_LEN @ json_parse let n d in 0 n for i in d i 1 band if "size" else "nested" end json_get json_type + end d json_free end end
[* | n:int] -> [* | x:int]
word b-regex_compile let n in 0 n for "([a-z]+)([0-9]+)" 0 regex_compile dup regex_groups swap regex_free + end end end
[* | n:int] -> [* | x:int]
word b-regex_search "[a-z]+[0-9]+" 0 regex_compile let n re in 0 n for i in re i line-at regex_search + end re regex_free end end
[* | n:int] -> [* | x:int]
word b-csv_parse let n in 0 n for i in text i 3 band - csv_parse dup da_len swap csv_free + end end end
[* | n:int] -> [* | x:int]
word b-html_text let n in 0 n for i in 64 strbuf_new let sb in i line-at sb html_text sb strbuf_len sb strbuf_free end + end end end
[* | n:int] -> [* | x:int]
word b-url_encode let n in 0 n for i in i line-at url_encode dup rot rot str_free + end end end
[* | n:int] -> [* | x:int]
word b-base64_encode let n in 0 n for i in text i 3 band - base64_encode dup rot rot str_free + end end end
[* | n:int] -> [* | x:int]
word b-hex_encode let n in 0 n for i in text i 3 band - ROOM @ hex_encode nip + end end end

# ---- Hashes, compression, random numbers

[* | n:int] -> [* | x:int]
word b-fnv1a64 let n in 0 n for i in i line-at fnv1a64 bxor end 1023 band end end
[* | n:int] -> [* | x:int]
word b-xxh64 let n in 0 n for i in text i 3 band - xxh64 bxor end 1023 band end end
[* | n:int] -> [* | x:int]
word b-crc32 let n in 0 n for i in text i 3 band - crc32 bxor end 1023 band end end
[* | n:int] -> [* | x:int]
word b-sha256 let n in 0 n for i in text i 3 band - ROOM @ sha256 ROOM @ u8@ + end end end
[* | n:int] -> [* | x:int]
word b-deflate let n in 0 n for i in text i 3 band - deflate str_free 1 + end end end
[* | n:int] -> [* | x:int]
word b-inflate text deflate let n a m in 0 n for a m inflate drop dup rot rot str_free + end a m str_free end end
[* | n:int] -> [* | x:int]
word b-rng_next 0 let n x in ROOM @ 7 xs64_init drop n for ROOM @ xs64_next x bxor x! end x 1023 band end end

# ---- The system

[* | n:int] -> [* | x:int]
word b-monotonic_ns let n in 0 n for monotonic_ns 0 > + end end end
[* | n:int] -> [* | x:int]
word b-time_format let n in 0 n for i in "%Y-%m-%d %H:%M:%S" i 86399 * 0 time_format dup rot rot str_free + end end end
[* | n:int] -> [* | x:int]
word b-path_join let n in 0 n for i in "some/dir" i word-at path_join dup rot rot str_free + end end end
[* | n:int] -> [* | x:int]
word b-exists? let n in 0 n for FILE @ FILE_LEN @ exists? + end end end
[* | n:int] -> [* | x:int]
word b-file_read let n in 0 n for FILE @ FILE_LEN @ file_read ignore dup rot rot str_free + end end end
[* | n:int] -> [* | x:int]
word b-read_lines
    let n in
        0 n for
            FILE @ FILE_LEN @ O_RDONLY 0 open_file ignore let fd in
                fd 65536 br_new let br in
                    while br br_line do nip + end 2drop
                    br br_free
                end
                fd close ignore
            end
        end
    end
end

[* | n:int] -> [* | x:int]
word b-listdir let n in 0 n for "/proc/self/task" listdir ignore dup dl_len swap dl_free + end end end
[* | n:int] -> [* | x:int]
word b-uuid4 let n in 0 n for uuid4 dup rot rot str_free + end end end
[* | n:int] -> [* | x:int]
word b-poller_mod
    poller_new ignore 0 eventfd_new ignore let n ep fd in
        ep fd EPOLLIN 1 poller_add ignore
        0 n for ep fd EPOLLIN 2 poller_mod ignore end
        fd close ignore ep close ignore
    end
end

# ---- Calls

[* | n:int] -> [* | x:int]
word b-try let n in 0 n for i in try i 3 band + catch drop end end end end
[* | n:int] -> [* | x:int]
word b-throw let n in 0 n for i in try i 1 band 5 + throw catch err_code + end end end end
[* | n:int] -> [* | x:int]
word b-mutex let n in ROOM @ 64 memzero 0 n for i in ROOM @ mutex_lock i 1 band + ROOM @ mutex_unlock end end end

# ---- Measuring

global chosen

# The case is wanted: no PART was given, or one is in its name.
[* | name:str] -> [* | bool]
word wanted?
    let name:str in
        argc 2 < if 1 ret end
        argc 1 - for i in name i 1 + arg contains? if 1 ret end end
        0
    end
end

[*, code:ptr(n:int -> x:int) | n:int] -> [* | ns:int]
word once-for
    let code n in monotonic_ns n code call drop monotonic_ns swap - end
end

[*, name:str | code:ptr(n:int -> x:int)] -> [*]
word case
    let name:str code in
        name wanted? not if ret end
        3 code call
        1 let check n in
            # (as many rounds as take a millisecond)
            while code n once-for 1000000 < do n 2 * n! end
            0x7fffffffffffffff
            15 for code n once-for min end
            10 * n / let tenths in
                name write_buf 9 putc tenths puti 9 putc check puti cr
            end
        end
    end
end

word main
    prepare
    "str_copy" &b-str_copy case
    "str_cat" &b-str_cat case
    "streq" &b-streq case
    "starts_with?" &b-starts_with? case
    "index_of_line" &b-index_of_line case
    "index_of_text" &b-index_of_text case
    "index_of_byte" &b-index_of_byte case
    "count_byte" &b-count_byte case
    "trim" &b-trim case
    "split_char" &b-split_char case
    "split_ws" &b-split_ws case
    "lines" &b-lines case
    "join" &b-join case
    "replace" &b-replace case
    "to_lower" &b-to_lower case
    "parse_int" &b-parse_int case
    "int>str" &b-int>str case
    "utf8_valid?" &b-utf8_valid? case
    "strbuf_append" &b-strbuf_append case
    "strbuf_append_char" &b-strbuf_append_char case
    "strbuf_append_int" &b-strbuf_append_int case
    "sprintf" &b-sprintf case
    "sprintf_float" &b-sprintf_float case
    "str>float" &b-str>float case
    "da_push" &b-da_push case
    "da_get" &b-da_get case
    "sort" &b-sort case
    "sort_by" &b-sort_by case
    "lower_bound" &b-lower_bound case
    "hm_set" &b-hm_set case
    "hm_find" &b-hm_find case
    "smap_set" &b-smap_set case
    "smap_find" &b-smap_find case
    "iset_add" &b-iset_add case
    "sm_set" &b-sm_set case
    "sm_find" &b-sm_find case
    "pq" &b-pq case
    "deque" &b-deque case
    "halloc" &b-halloc case
    "halloc_many" &b-halloc_many case
    "hrealloc" &b-hrealloc case
    "arena_alloc" &b-arena_alloc case
    "memcpy_small" &b-memcpy_small case
    "memcpy_text" &b-memcpy_text case
    "memeq_text" &b-memeq_text case
    "memset" &b-memset case
    "json_parse" &b-json_parse case
    "json_emit" &b-json_emit case
    "json_get" &b-json_get case
    "regex_compile" &b-regex_compile case
    "regex_search" &b-regex_search case
    "csv_parse" &b-csv_parse case
    "html_text" &b-html_text case
    "url_encode" &b-url_encode case
    "base64_encode" &b-base64_encode case
    "hex_encode" &b-hex_encode case
    "fnv1a64" &b-fnv1a64 case
    "xxh64" &b-xxh64 case
    "crc32" &b-crc32 case
    "sha256" &b-sha256 case
    "deflate" &b-deflate case
    "inflate" &b-inflate case
    "rng_next" &b-rng_next case
    "monotonic_ns" &b-monotonic_ns case
    "time_format" &b-time_format case
    "path_join" &b-path_join case
    "exists?" &b-exists? case
    "file_read" &b-file_read case
    "read_lines" &b-read_lines case
    "listdir" &b-listdir case
    "uuid4" &b-uuid4 case
    "poller_mod" &b-poller_mod case
    "try" &b-try case
    "throw" &b-throw case
    "mutex" &b-mutex case
    0
end
