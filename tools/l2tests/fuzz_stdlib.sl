# Words over the standard library's parsers, writers and containers for
# `l2 fuzz`: each takes texts and numbers, makes what the library makes of
# them, checks what must hold (what is written reads back, an order, the same
# as a simpler way) and frees it.
#
#   l2 fuzz tools/l2tests/fuzz_stdlib.sl fuzz_json --leaks -I libs
#
# test_stdlib_fuzz.sl runs all of them.

import stdlib.sl
import str.sl
import strbuf.sl
import json.sl
import csv.sl
import url.sl
import ini.sl
import encoding.sl
import decimal.sl
import regex.sl
import unicode.sl
import compress.sl
import fmt.sl
import tz.sl
import time.sl
import uuid.sl
import hash.sl
import bigint.sl
import diff.sl
import fs.sl
import hma.sl
import bufio.sl
import http.sl
import dns.sl
import float.sl
import sortedmap.sl
import hashmap.sl
import smap.sl
import set.sl
import pq.sl
import deque.sl
import bitset.sl
import dyn_arr.sl
import intern.sl
import argparse.sl
import linedit.sl
import vt.sl
import l2fmt.sl
import text.sl
import inotify.sl

#fuzz_json [* | s:str] -> [*]
# A text that parses is printed and parsed again: the same text comes out.
word fuzz_json
    let a n in
        a n json_parse let j in
            j not if ret end
            j json_to_str let t tn in
                t tn json_parse let k in
                    k not if "printed JSON does not parse" die end
                    k json_to_str let u un in
                        t tn u un streq not if "JSON changes when printed twice" die end
                        u un str_free
                    end
                    k json_free
                end
                t tn str_free
            end
            j json_free
        end
    end
end

#fuzz_json_pretty [*, s:str | indent:int] -> [*]
word fuzz_json_pretty
    let a n ind in
        a n json_parse let j in
            j not if ret end
            64 strbuf_new j ind 40 min 0 max json_emit_pretty strbuf_free
            j json_free
        end
    end
end

#fuzz_csv [*, s:str | sep:byte] -> [*]
word fuzz_csv let a n sep in a n sep csv_parse_sep csv_free end end

#fuzz_url [*, s:str | key:str] -> [*]
word fuzz_url
    let a n k kn in
        a n url_parse let u in
            u not if ret end
            u url_scheme 2drop u url_host 2drop u url_path 2drop u url_fragment 2drop u url_port drop
            u k kn url_query_get drop 2drop
            u url_free
        end
    end
end

#fuzz_ini [*, s:str, sec:str | key:str] -> [*]
word fuzz_ini
    let a n s sn k kn in
        a n ini_parse drop let i in
            i not if ret end
            i s sn k kn ini_get drop 2drop
            i ini_len for j in i j ini_entry 2drop 2drop 2drop end
            i ini_free
        end
    end
end

#fuzz_hex [* | s:str] -> [*]
word fuzz_hex
    let a n in
        a n to_hex let h hn in
            h hn from_hex not if "hex" die end
            let b bn in a n b bn streq not if "hex round" die end b bn str_free end
            h hn str_free
        end
        a n from_hex drop str_free
    end
end

#fuzz_base64 [* | s:str] -> [*]
word fuzz_base64
    let a n in
        a n base64_encode let h hn in
            h hn base64_decode not if "base64" die end
            let b bn in a n b bn streq not if "base64 round" die end b bn str_free end
            h hn str_free
        end
        a n base64_decode drop str_free
    end
end

#fuzz_urlenc [* | s:str] -> [*]
word fuzz_urlenc
    let a n in
        a n url_encode let h hn in
            h hn url_decode not if "url" die end
            let b bn in a n b bn streq not if "url round" die end b bn str_free end
            h hn str_free
        end
        a n url_decode drop str_free
    end
end

#fuzz_leb [* | n:int] -> [*]
word fuzz_leb
    let n in
        16 strbuf_new n strbuf_append_uleb let sb in
            sb strbuf_str uleb_decode let v z in v n != z sb strbuf_len != or if "uleb" die end end
            sb strbuf_reset n strbuf_append_sleb drop
            sb strbuf_str sleb_decode let v z in v n != z sb strbuf_len != or if "sleb" die end end
            sb strbuf_free
        end
    end
end

#fuzz_leb_text [* | s:str] -> [*, a:int, b:int, c:int | d:int]
word fuzz_leb_text let a n in a n uleb_decode a n sleb_decode end end

#fuzz_dec [*, s:str, t:str, places:int | mode:Rounding] -> [*]
word fuzz_dec
    let a n b bn places mode in
        mode 7 band 6 min mode!
        a n dec_parse not if drop ret end
        b bn dec_parse not if drop dec_free ret end
        let x y in
            x y dec_add dup y dec_sub dup x dec_cmp if "a+b-b" die end dec_free dec_free
            x y dec_mul dec_free
            x y dec_cmp drop
            y dec_zero? not if x y places 60 min -60 max mode dec_div dec_free end
            x places 60 min -60 max mode dec_round dec_free
            x dec_trim dup x dec_cmp if "trim" die end dec_free
            x dec_to_str let t tn in
                t tn dec_parse not if "dec_to_str does not parse" die end
                dup x dec_cmp if "dec round" die end dec_free
                t tn str_free
            end
            x mode dec_to_int 2drop
            x dec_to_float drop
            x dec_free y dec_free
        end
    end
end

#fuzz_dec_float [* | x:float] -> [*]
word fuzz_dec_float let x in x dec_from_float if dup dec_to_float x f== not if "float round" die end dec_free else drop end end end

#fuzz_big [*, s:str | t:str] -> [*]
word fuzz_big
    let a n b bn in
        a n big_parse not if drop ret end
        b bn big_parse not if drop big_free ret end
        let x y in
            x y big_mul big_free
            x y big_add dup y big_sub dup x big_cmp if "a+b-b" die end big_free big_free
            y big_zero? not if
                x y big_divmod let q r in
                    q y big_mul dup r big_add dup x big_cmp if "q*b+r" die end big_free big_free
                    q big_free r big_free
                end
            end
            x big_to_str let t tn in
                t tn big_parse not if "big text" die end dup x big_cmp if "big round" die end big_free
                t tn str_free
            end
            x big_to_int 2drop
            x big_free y big_free
        end
    end
end

#__cut? [*, a:int | b:int] -> [* | flag]
# Whether a big quotient of the two can be another than /'s: below 0 with a
# remainder, or MIN / -1 (which / and % do not take).
word __cut?
    let a b in b -1 == if 1 ret end a 0 < b 0 < != a b % 0 != and end
end

#fuzz_big_int [*, a:int | b:int] -> [*]
word fuzz_big_int
    let a b in
        a big_from_int b big_from_int let x y in
            x big_to_int not if "to_int" die end a != if "to_int value" die end
            x y big_cmp a b < if -1 else a b > end != if "big_cmp" die end
            b if
                x y big_divmod let q r in
                    q big_to_int drop a b __cut? if drop else a b / != if "div" die end end
                    r big_to_int drop a b __cut? if drop else a b % != if "mod" die end end
                    q big_free r big_free
                end
            end
            x big_free y big_free
        end
    end
end

#fuzz_regex [*, pat:str, s:str | flags:int] -> [*]
word fuzz_regex
    let p pn a n f in
        p pn f 7 band regex_compile let re in
            re not if ret end
            re a n regex_search if
                re 0 regex_group let s e in s 0 < e s < or e n > or if "bad group" die end end
            end
            re a n regex_fullmatch drop
            re a n "<$0>" regex_replace str_free
            re a n regex_split strlist_free
            re regex_free
        end
    end
end

#fuzz_regex_escape [* | s:str] -> [*]
word fuzz_regex_escape
    let a n in
        a n regex_escape let e en in
            e en 0 regex_compile let re in
                re not if "escaped does not compile" die end
                re a n regex_fullmatch not if "escaped does not match" die end
                re regex_free
            end
            e en str_free
        end
    end
end

#fuzz_utf8 [* | s:str] -> [*]
word fuzz_utf8
    let a n in
        a n utf8_upper str_free a n utf8_lower str_free a n utf8_fold str_free
        a n grapheme_count drop a n str_width drop a n utf8_count drop
        a n let p k in while k 0 > do p k grapheme_next 2drop k! p! end end
        a n let p k in while k 0 > do p k utf8_next drop k! p! end end
    end
end

#fuzz_utf8_cp [* | cp:int] -> [*]
word fuzz_utf8_cp
    let cp in
        16 halloc let b in
            b cp utf8_encode let k in
                k 0 > if
                    b k utf8_decode let c z in z k != if "size" die end end
                end
            end
            b hfree
        end
        cp uc_width drop cp uc_gcb drop cp uc_emoji? drop cp uc_upper drop cp uc_lower drop cp uc_fold drop
    end
end

#fuzz_utf8_at [*, s:str | i:int] -> [*]
word fuzz_utf8_at let a n i in a n i utf8_offset drop a n i utf8_truncate 2drop end end

#fuzz_inflate [* | s:str] -> [*]
word fuzz_inflate let a n in a n inflate if str_free else 2drop end end end

#fuzz_deflate [* | s:str] -> [*]
# What is compressed reads back as it was.
word fuzz_deflate
    let a n in
        a n deflate
        let c cn in
            c cn inflate not if "deflate: does not read back" die end
            2dup a n streq not if "deflate: other bytes" die end
            str_free c cn str_free
        end
    end
end

#fuzz_zlib [* | s:str] -> [*]
word fuzz_zlib let a n in a n zlib_decompress if str_free else 2drop end end end

#fuzz_gunzip [* | s:str] -> [*]
word fuzz_gunzip let a n in a n gunzip if str_free else 2drop end end end

#fuzz_fmt [* | s:str] -> [*]
# (as many values as the format takes, each a small number: `%s` is not for this)
word fuzz_fmt
    let a n in
        a n "s" contains? a n "v" contains? or a n "*" contains? or if ret end
        a n fmt_cells let k in
            k 0 < k 40 > or if ret end
            64 strbuf_new let sb in
                sb k for j in j 7 * end a n strbuf_printf strbuf_free
            end
        end
    end
end

#fuzz_tz [*, s:str | t:int] -> [*]
word fuzz_tz
    let a n t in
        a n tz_parse let z in z if z t tz_offset drop z tz_free end end
        a n tz_from_tzif let z in z if z t tz_offset drop z tz_free end end
    end
end

#fuzz_time [* | t:int] -> [*]
word fuzz_time
    let t in
        t unix>utc utc>unix t != if "unix>utc" die end
        t 0 rfc3339 str_free
    end
end

#fuzz_time_format [*, f:str, t:int | off:int] -> [*]
word fuzz_time_format let f fn t o in f fn t o time_format str_free end end

#fuzz_uuid [* | s:str] -> [*]
word fuzz_uuid let a n in 16 halloc let b in a n b uuid_parse if b uuid_format str_free end b hfree end end end

#fuzz_diff [*, a:str, b:str | ctx:int] -> [*]
word fuzz_diff let a an b bn c in a an b bn c diff_text str_free end end

#fuzz_path [*, a:str | b:str] -> [*]
word fuzz_path
    let a an b bn in
        a an b bn path_join str_free
        a an path_base 2drop a an path_dir 2drop a an path_ext 2drop a an path_stem 2drop
        a an path_normalize let p pn in
            p pn path_normalize let q qn in p pn q qn streq not if "normalize twice" die end q qn str_free end
            p pn str_free
        end
        a an b bn path_relative str_free
    end
end

#fuzz_str2 [*, a:str | b:str] -> [*]
word fuzz_str2
    let a an b bn in
        a an b bn split let l in
            bn if l b bn join let j jn in j jn a an streq not if "split join" die end j jn str_free end end
            l strlist_free
        end
        a an b bn index_of let i in i -1 != if i 0 < i bn + an > or if "index_of" die end end end
        a an b bn last_index_of drop a an b bn count_of drop
        a an b bn glob_match? drop a an b bn strcasecmp drop a an b bn streq_ci drop
        a an b bn strip_prefix drop 2drop a an b bn strip_suffix drop 2drop
        a an b bn utf8_eq_ci drop
        a an b bn str_cat str_free
    end
end

#fuzz_str1 [* | a:str] -> [*]
word fuzz_str1
    let a n in
        a n trim 2drop a n lines strlist_free a n split_ws strlist_sort strlist_free
        a n to_upper str_free a n to_lower str_free a n dedent str_free
        a n str_escape let e en in
            e en str_unescape not if "unescape" die end
            let b bn in b bn a n streq not if "escape round" die end b bn str_free end
            e en str_free
        end
        a n str_unescape drop str_free
        a n parse_int 2drop a n parse_hex 2drop
    end
end

#fuzz_replace [*, a:str, b:str | c:str] -> [*]
word fuzz_replace replace str_free end

#fuzz_edit [*, a:str, b:str | limit:int] -> [*]
word fuzz_edit edit_distance drop end

#fuzz_pad [*, a:str, w:int | c:byte] -> [*]
word fuzz_pad let a n w c in a n w 2000 min c pad_left str_free a n w 2000 min c pad_right str_free a n w 100 min indent str_free a n w 50 min str_repeat str_free end end

#fuzz_base [*, n:int | base:int] -> [*]
word fuzz_base
    let n b in
        b 2 < b 36 > or if ret end
        n b int>base let t tn in
            t tn b parse_base not if "parse_base" die end n != if "base round" die end
        end
    end
end

#fuzz_sb [*, a:str, n:int | d:int] -> [*]
word fuzz_sb
    let a an n d in
        16 strbuf_new let sb in
            sb n d 18 min 0 max strbuf_append_fixed drop
            sb n d 7 band 1 + strbuf_append_le drop
            sb n d 7 band 1 + strbuf_append_be drop
            sb d 0 max sb strbuf_len min a an strbuf_insert drop
            sb n strbuf_append_hex n strbuf_append_uint drop
            sb strbuf_free
        end
    end
end

#fuzz_br [* | fd:Fd] -> [*]
word fuzz_br
    let fd in
        fd 5 br_new let r in
            r br_int 2drop r br_skip_space drop r br_line drop 2drop r br_peek drop r br_getc drop
            while r br_line do 2drop end 2drop
            r br_free
        end
    end
end

#fuzz_http [* | fd:Fd] -> [*]
word fuzz_http
    let fd in
        256 http_request_new let r in
            r fd http_read if
                r http_method 2drop r http_path 2drop r http_query 2drop
                r "Host" http_header drop 2drop r http_content_length drop
                r fd 64 http_read_body if str_free else 2drop end
            end
            r http_request_free
        end
    end
end

#fuzz_dns_name [*, m:str | off:int] -> [*]
word fuzz_dns_name
    let m n off in
        off 0 max off!
        DNS_NAME_SIZE halloc let out in m n off out dns_name_read 2drop out hfree end
        m n off dns_name_skip drop
    end
end

#fuzz_dns_answers [*, m:str, id:int | aaaa:flag] -> [*]
word fuzz_dns_answers
    let m n id t in
        64 halloc let out in m n id t if DNS_AAAA else DNS_A end out 4 dns_answers drop out hfree end
    end
end

#fuzz_dns_query [*, s:str | id:int] -> [*]
word fuzz_dns_query
    let a n id in
        DNS_MSG_SIZE halloc let b in
            b id a n DNS_A dns_query_build let k in
                k 0 > if
                    DNS_NAME_SIZE halloc let out in b k 12 out dns_name_read nip 0 < if "query name" die end out hfree end
                end
            end
            b hfree
        end
    end
end

#fuzz_dns_server [* | s:str] -> [*]
word fuzz_dns_server let a n in 32 halloc let b in a n b dns_server_parse drop b hfree end end end

#fuzz_dns_hosts [*, s:str, name:str | six:flag] -> [*]
word fuzz_dns_hosts let a n b bn t in 64 halloc let out in a n b bn t if DNS_AAAA else DNS_A end out 4 dns_hosts_find drop out hfree end end end

#fuzz_maps [* | s:str] -> [*]
# The same operations on a sorted map, a hash map and an int set.
word fuzz_maps
    let a n in
        sm_new 1 hm_new 1 iset_new let sm hm st in
            n 2 / for i in
                a i 2 * + u8@ a i 2 * 1 + + u8@ let op k in
                    op 3 % 0 == if
                        sm k sm_remove nip hm k hm_remove nip != if "remove differs" die end
                        st k iset_remove 2drop
                    else
                        sm k op sm_set drop hm k op hm_set drop st k iset_add 2drop
                    end
                    sm k sm_get rot drop hm k hm_get rot drop
                    let v f w g in f g != v w != or if "get differs" die end end
                end
            end
            sm sm_len hm hm_len != hm hm_len st iset_len != or if "len differs" die end
            0 let nn in
                sm sm_first let p in while p do nn 1 + nn! p sm_node_next p! end end
                nn sm sm_len != if "walk differs" die end
            end
            sm sm_free hm hm_free st iset_free
        end
    end
end

#fuzz_strmaps [* | s:str] -> [*]
word fuzz_strmaps
    let a n in
        1 smap_new 1 sset_new intern_new let m s t in
            0 let i in
                while i n < do
                    a i + u8@ 5 % n i - min let k in
                        k 1 band if
                            m a i + k smap_remove nip s a i + k sset_remove nip != if "remove differs" die end
                        else
                            m a i + k i smap_set drop s a i + k sset_add 2drop
                        end
                        t a i + k intern let id in id intern_str a i + k streq not if "intern" die end end
                        i k 1 + + i!
                    end
                end
            end
            m smap_len s sset_len != if "len differs" die end
            m smap_free s sset_free t intern_free
        end
    end
end

#fuzz_deque [* | s:str] -> [*]
# A deque against a dyn_arr.
word fuzz_deque
    let a n in
        1 dq_new 1 da_new let q d in
            n for i in
                a i + u8@ let c in
                    c 5 % let op in
                        op 0 == if q c dq_push_front q! d 0 c da_insert d!
                        elif op 1 == if d da_len if q dq_pop_front swap q! d 0 da_remove swap d! != if "front" die end end
                        elif op 2 == if d da_len if q dq_pop_back swap q! d da_pop swap d! != if "back" die end end
                        else q c dq_push_back q! d c da_push d! end
                    end
                end
                q dq_len d da_len != if "len" die end
            end
            q dq_len for i in q i dq_get d i da_get != if "get" die end end
            q dq_free d da_free
        end
    end
end

#fuzz_pq [* | s:str] -> [*]
word fuzz_pq
    let a n in
        pq_new let q in
            n for i in q a i + u8@ i pq_push q! end
            -1 -1 let p v in
                n for i in q pq_pop let np nv in q! np p < np p == nv v < and or if "order" die end np p! nv v! end end
            end
            q pq_free
        end
    end
end

#fuzz_bitset [*, s:str | n:int] -> [*]
word fuzz_bitset
    let a k n in
        n 300 min 1 max n!
        n bitset_new let b in
            k for i in a i + u8@ n % let j in b j bitset_flip end end
            0 b 0 bitset_next let c i in
                while i 0 >= do c 1 + c! b i 1 + bitset_next i! end
                c b bitset_count != if "count" die end
            end
            b bitset_free
        end
    end
end

#fuzz_args [* | s:str] -> [*]
# The words of the text as a command line.
word fuzz_args
    let a n in
        a n split_ws let l in
            l strlist_len 1 + cells halloc let v in
                l strlist_len for i in l i strlist_get str_copy drop v i cells + swap ! end
                "prog" "what it does" ap_new
                "verbose" 'v' "more" ap_flag "out" 'o' "the file" ap_option "in" "the input" ap_positional
                let p in
                    p v l strlist_len ap_parse_args drop
                    p "verbose" ap_count drop p "out" ap_get drop 2drop
                    p ap_free
                end
                l strlist_len for i in v i cells + @ hfree end
                v hfree
            end
            l strlist_free
        end
    end
end

#fuzz_vt [*, s:str, rows:int | cols:int] -> [*]
word fuzz_vt
    let a n r c in
        r 1 max 30 min c 1 max 60 min vt_new let v in
            v a n vt_feed
            v vt_text drop str_free
            v c 7 + 40 min 1 max r 5 + 30 min 1 max vt_resize
            v a n vt_feed
            v vt_cursor 2drop
            v vt_free
        end
    end
end

#fuzz_l2fmt [* | s:str] -> [*]
# Formatting twice is formatting once.
word fuzz_l2fmt
    let a n in
        a n l2fmt_format let t tn in
            t tn l2fmt_format let u un in
                t tn u un streq not if "l2fmt twice" die end
                u un str_free
            end
            t tn str_free
        end
    end
end

#fuzz_text [* | s:str] -> [*]
# Edits of a text buffer, undone.
word fuzz_text
    let a n in
        "one\ntwo\nthree" tb_from let t in
            0 let i in
                while i 3 + n < do
                    t tb_len 1 + let k in
                        a i + u8@ k % let p in
                            t p a i 1 + + u8@ 4 % t tb_len p - min a i 2 + + a i + u8@ 3 % n i 2 + - min tb_replace
                        end
                    end
                    i 3 + i!
                end
            end
            t tb_line_count for i in t i tb_line str_free end
            while t tb_undo do end
            t tb_text let x xn in x xn "one\ntwo\nthree" streq not if "undo" die end x xn str_free end
            t tb_free
        end
    end
end

#fuzz_float [* | x:float] -> [*]
word fuzz_float
    let x in
        x f>str_short 2drop x 6 f>str_g 2drop x 20 f>str_f 2drop x 17 f>str_e 2drop
        x fnan? not if x f>str_short str>float not if "str>float" die end x f== not if "float round" die end end
    end
end

#fuzz_float_text [* | s:str] -> [*]
word fuzz_float_text str>float 2drop end

word main 0 end
