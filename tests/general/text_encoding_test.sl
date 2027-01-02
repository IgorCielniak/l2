# str.sl's newer text helpers (str_cut, strip_prefix, strcasecmp, split_ws,
# edit_distance, padding, indent, escapes, string-list words, digit_value),
# encoding.sl (hex, base64, percent-encoding, LEB128) and process.sl's
# shell_quote.

import stdlib.sl
import str.sl
import arr.sl
import strbuf.sl
import process.sl
import encoding.sl
word q 34 putc write_buf 34 putc space end
word qf 2dup q str_free end
# A new string's bytes in hex, then frees it.
[*, addr:ptr | len:int] -> [*]
word qh 2dup to_hex qf str_free end
word showlist dup strlist_len for j in j over swap strlist_get q end strlist_free cr end
word main
  "key=value=x" 61 str_cut puti space q q cr
  "novalue" 61 str_cut puti space q q cr
  "prefix_rest" "prefix_" strip_prefix puti space q "abc" "x" strip_prefix puti space q cr
  "file.sl" ".sl" strip_suffix puti space q "a" "abc" strip_suffix puti space q cr
  "Hello" "hELLO" strcasecmp puti space "abc" "ABD" strcasecmp 0 < puti space "ab" "ABC" strcasecmp 0 < puti space "Hello" "hello" streq_ci puti space "a" "ab" streq_ci puti cr
  "  a  bb\tccc \n d " split_ws showlist "" split_ws showlist "   " split_ws showlist
  "kitten" "sitting" 10 edit_distance puti space "ab" "ba" 10 edit_distance puti space "" "abc" 10 edit_distance puti space "abcdef" "azced" 10 edit_distance puti space "kitten" "sitting" 2 edit_distance puti space "a" "abcdef" 2 edit_distance puti cr
  "ab" 3 str_repeat qf "ab" 0 str_repeat qf "7" 4 48 pad_left qf "abcdef" 3 32 pad_left qf "x" 3 46 pad_right qf cr
  "ab" 1 63 shl 48 pad_left qf "ab" 1 63 shl 48 pad_right qf cr
  "a\nb\n\nc" 2 indent qf "    a\n      b\n\n    c\n" dedent qf "  x" dedent qf cr
  "a\"b\\c\n\t" str_escape qf 8 strbuf_new 1 strbuf_append_char 255 strbuf_append_char dup strbuf_str str_escape qh strbuf_free
  "a\\n\\t\\x41\\\"\\\\" str_unescape puti space qf "bad\\q" str_unescape puti space qf "bad\\x4" str_unescape puti space qf cr
  "Hi!" to_hex qf "48692A" from_hex puti space qf "4G" from_hex puti space qf "abc" from_hex puti space qh cr
  "hi!" base64_encode qf "hi" base64_encode qf "h" base64_encode qf "" base64_encode qf 8 strbuf_new 251 strbuf_append_char 255 strbuf_append_char dup strbuf_str base64url_encode qf strbuf_free cr
  "aGkh" base64_decode puti space qf "aGk=" base64_decode puti space qf "aA" base64_decode puti space qf "-_8" base64_decode puti space qh "a*==" base64_decode puti space qf "aGkaaa==" base64_decode puti space qh "aGka====" base64_decode puti space qh cr
  "a b&c=d/~" url_encode qf "a+b%20c%2F%zz" url_decode puti space qf cr
  16 strbuf_new 0 strbuf_append_uleb 127 strbuf_append_uleb 128 strbuf_append_uleb 624485 strbuf_append_uleb -1 strbuf_append_sleb 63 strbuf_append_sleb -64 strbuf_append_sleb 64 strbuf_append_sleb -123456 strbuf_append_sleb
  dup strbuf_str to_hex qf
  dup strbuf_str 4 - swap 4 + swap uleb_decode puti space puti space
  dup strbuf_str 1 - swap 1 + swap uleb_decode puti space puti space
  dup strbuf_data 8 + 3 sleb_decode puti space puti space
  dup strbuf_data 3 + 2 uleb_decode puti space puti space
  strbuf_free cr
  strlist_new "b" strlist_push "a" strlist_push "c" strlist_push "a" strlist_push
  dup "c" strlist_index_of puti space dup "z" strlist_index_of puti space dup "a" strlist_contains? puti space
  strlist_new "x" strlist_push dup >r strlist_extend r> strlist_free dup strlist_len puti space
  strlist_sort showlist
  "héllo" 2 utf8_offset puti space "héllo" 9 utf8_offset puti space "héllo" 2 utf8_truncate q "héllo" 3 utf8_truncate q "ab" 5 utf8_truncate q cr
  "abc-1.2/x_y" shell_quote qf "" shell_quote qf "a b" shell_quote qf "it's" shell_quote qf cr
  "Hello World" "o wO" contains_ci? puti space "Hello" "" contains_ci? puti space "" "" contains_ci? puti space
  "Hello" "lox" contains_ci? puti space "lo" "hello" contains_ci? puti cr
  "7" drop u8@ 10 digit_value puti space "f" drop u8@ 16 digit_value puti space "F" drop u8@ 16 digit_value puti space
  "g" drop u8@ 16 digit_value puti space "z" drop u8@ 36 digit_value puti space "9" drop u8@ 8 digit_value puti cr
  0
end
