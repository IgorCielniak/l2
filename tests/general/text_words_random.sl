# The string words that read many bytes at once, against what they gave before they did:
# random strings that end where the memory does (to read past them is a fault), UTF-8 with
# mistakes in it, all encodings there and back.  The results of each sort are one number.

import stdlib.sl
import str.sl
import strs.sl
import strbuf.sl
import encoding.sl
import unicode.sl
import secret.sl
import scan.sl
import lang/gvars.sl

global seed
global sum
global END:ptr

[* | n:int] -> [* | r:int]
word rnd
    seed@ 6364136223846793005 * 1442695040888963407 + dup seed! 33 shr swap u%
end
wrapping

[* | x:int] -> [*]
word note sum@ bxor 1099511628211 * dup 29 shr bxor sum! end
wrapping

[* | s:str] -> [*]
word note-it let s:str in s.len note s.len for i in s.ptr i + u8@ note end end end

[* | own s:str] -> [*]
word note-str let s:str in s note-it s.ptr s.len + u8@ note s str_free end end

[* | what:str] -> [*]
word show write_buf " " write_buf sum@ puti cr end

# n bytes of the set, at the end of the memory
[*, n:int | set:str] -> [* | s:str]
word text
    let n set:str in END@ n - let a in n for i in a i + set.ptr set.len rnd + u8@ u8! end a n end end
end

[* | n:int] -> [* | s:str]
word any let n in END@ n - let a in n for i in a i + 256 rnd u8! end a n end end end

# A string of 1 to 10 bytes of the set, to be freed.
[* | set:str] -> [* | own s:str]
word pattern let set:str in 16 strbuf_new 10 rnd 1 + for set.ptr set.len rnd + u8@ strbuf_append_char end strbuf_detach end end

[*] -> [* | n:int]
word size 20 rnd dup 0 == if drop 3000 rnd elif 10 < if 9 rnd else 70 rnd end end

# n pieces of UTF-8, some with mistakes
[* | n:int] -> [* | s:str]
word utf
    let n in
        64 strbuf_new let sb in
            n for
                14 rnd match
                    [0] => sb 0xe0 64 rnd + 0xff band strbuf_append_char sb!
                    [1] => sb 256 rnd strbuf_append_char sb!
                    [2] => sb 20 rnd for 'a' strbuf_append_char end sb!
                    [3] => sb 0x10000 0x100000 rnd + strbuf_append_utf8 sb!
                    [4] => sb 0x780 0x100 rnd + strbuf_append_utf8 sb!
                    [5] => sb 0xd700 0x1000 rnd + strbuf_append_utf8 sb!
                    [6] => sb 0xed strbuf_append_char 0x80 64 rnd + strbuf_append_char 0x80 64 rnd + strbuf_append_char sb!
                    [7] => sb 0xf0 5 rnd + strbuf_append_char 0x80 64 rnd + strbuf_append_char 0x80 64 rnd + strbuf_append_char 0x80 64 rnd + strbuf_append_char sb!
                    [8] => sb 0xe0 strbuf_append_char 0x80 64 rnd + strbuf_append_char 0x80 64 rnd + strbuf_append_char sb!
                    [9] => sb 0xc0 32 rnd + strbuf_append_char 0x80 64 rnd + strbuf_append_char sb!
                    [_] => sb 0x800 0x6000 rnd + strbuf_append_utf8 sb!
                end
            end
            sb strbuf_str let s:str in END@ s.len - dup s memcpy 2drop s.len end
            sb strbuf_free
        end
    end
end

[* | s:str] -> [* | s:str]
word spoil let s:str in 3 rnd 0 == s.len 0 > and if 256 rnd s.ptr s.len rnd + swap u8! end s end end

[*] -> [*]
word searching
    3000 for
        size "ab" text let s:str in
            "abc" pattern let q:str in
                s q contains_ci? note s q count_of note
                s q "xyz" 4 rnd min replace note-str
                s q "" replace note-str
                s "" q replace note-str
                q str_free
            end
        end
    end
    "replace" show
    5000 for
        size "aAbBzZ@[`{ \xe1\xc1" text let s:str in
            "aAbBzZ@[`{ \xe1\xc1" pattern let q:str in
                4 for i in s q.ptr q.len i min contains_ci? note end
                s q contains_ci? note
                s.len if
                    s.len rnd let at in s.ptr at + s.len at - 20 min rnd str_copy let c:str in
                        c.len for i in c.ptr i + dup u8@ 2 rnd if char_upper else char_lower end u8! end
                        s c contains_ci? note
                        c str_free
                    end end
                end
                q str_free
            end
        end
    end
    "in any case" show
    20000 for
        20 rnd "abcd" text let s:str in
            "abcd**?*[]!-a*" pattern let p:str in s p glob_match? note p str_free end
        end
    end
    "patterns" show
    2000 for
        strlist_new 8 rnd for size "abcde" text str_copy strlist_push end let sl in
            sl "-+*/,.;:abcdefghijklmnop" 20 rnd min join note-str
            sl strlist_len for i in sl i strlist_get str_free end
            sl strlist_free
        end
    end
    "join" show
    2000 for
        strs_new 9 rnd for "abcdefghijklmnopqrstuvwxyz" 20 rnd min strs_push_copy end let l in
            8 for
                12 rnd 1 - let i in
                    2 rnd if l i strs_remove_at l! else
                        l i strs_take_at let s:str in l! s note-it s.ptr 0 != if s str_free end end
                    end
                end
                l strlist_len for i in l i strlist_get note-it end
            end
            l strs_free
        end
    end
    "lists" show
end

[* | own sl:List(str)] -> [*]
word note-list let sl in sl strlist_len note sl strlist_len for i in sl i strlist_get note-it end sl strlist_free end end

[*] -> [*]
word fields
    4000 for
        size 5 rnd 0 == if 300 + end "ab \t\n\r\v\f\x08\x0e!\x80\xa0\x00" text let s:str in
            s split_ws note-list
            s lines note-list
            s "b" split note-list
            s "ab" split note-list
            3 for i in s "a\x80\x00" drop i + u8@ count_byte note end
            s 256 count_byte note
        end
    end
    "fields" show
end

[*] -> [*]
word padding
    3000 for
        40 rnd any let s:str in
            s 12 rnd 1 - str_repeat note-str
            s 60 rnd 1 - '.' pad_left note-str
            s 60 rnd 1 - '.' pad_right note-str
        end
    end
    "padding" show
end

[*] -> [*]
word characters
    10000 for
        30 rnd 0 == if 60 else 6 end rnd utf let s:str in
            s utf8_count note s utf8_valid? note s utf8_whole note
            s 12 rnd 1 - utf8_offset note
            s s.len 1 + rnd utf8_offset note
            s utf8_decode note note
            s while dup do utf8_next note end 2drop
            s utf8_upper note-str s utf8_lower note-str s utf8_fold note-str
        end
    end
    "characters" show
end

[*] -> [*]
word encodings
    3000 for
        size any to_hex let s:str in s spoil from_hex note note-str s note-str end
        size any base64_encode let s:str in s spoil base64_decode note note-str s note-str end
        size any base64url_encode let s:str in s spoil base64_decode note note-str s note-str end
        size any base32_encode let s:str in s spoil base32_decode note note-str s note-str end
        size any url_encode let s:str in s spoil url_decode note note-str s note-str end
        size "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz234567" text base32_decode note note-str
        size "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz2345672345672345672345672345672345672345 =" text
        base32_decode note note-str
        size "0123456789abcdefABCDEF%%%%" text url_decode note note-str
    end
    "encodings" show
    # (so large that their memory is a mapping)
    700000 halloc let a in
        700000 for i in a i + 256 rnd u8! end
        a 262144 to_hex 2dup from_hex note note-str note-str
        a 700000 base64_encode 2dup base64_decode note note-str note-str
        a 300000 base32_encode 2dup base32_decode note note-str note-str
        a 87382 url_encode 2dup url_decode note note-str note-str
        a hfree
    end
    "large" show
end

[*] -> [*]
word others
    5000 for
        60 rnd 1 + let n in
            n any str_copy let b:str in
                END@ n - let a in
                    a b.ptr n memcpy 2drop
                    a n b secret_eq? note a n b.ptr n 1 - secret_eq? note
                    a n rnd + 256 rnd u8!
                    a n b secret_eq? note
                    4 for i in a n b.ptr n i min scan_until note drop note drop end
                    a n "\x00" scan_until note drop note drop
                end
                b str_free
            end
        end
        16 strbuf_new 9 rnd for 1 62 rnd shl 1 30 rnd shl * 77777 * 8 rnd 1 + strbuf_append_be end
        strbuf_detach note-str
    end
    "others" show
end
wrapping

word main
    11 seed!
    0 69632 3 34 -1 0 mmap dup 0 < if "no memory" die end 65536 + END!
    END@ 4096 munmap drop
    searching fields padding characters encodings others
    END@ 65536 - 65536 munmap drop
    0
end
