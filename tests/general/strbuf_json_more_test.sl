# mem.sl's uint>buf; strbuf.sl's number, binary and editing words;
# json.sl's json_new_float, json_float, json_remove, json_to_str and
# json_emit_pretty; float.sl's f>str_short; fmt.sl's bprintf.

import stdlib.sl
import strbuf.sl
import json.sl
import float.sl
import arr.sl
import str.sl
import fmt.sl
word sh dup strbuf_str 34 putc write_buf 34 putc cr strbuf_free end
word main
  64 alloc with b in
    b @ 255 16 4 uint>buf b @ - b @ swap write_buf 32 putc
    b @ 0 10 0 uint>buf b @ - b @ swap write_buf 32 putc
    b @ -1 10 0 uint>buf b @ - b @ swap write_buf 32 putc
    b @ 5 2 8 uint>buf b @ - b @ swap write_buf 32 putc
    b @ 35 36 0 uint>buf b @ - b @ swap write_buf 32 putc
    b @ 7 10 99 uint>buf b @ - puti cr
    b @ 64 free
  end
  8 strbuf_new -1 strbuf_append_uint 32 strbuf_append_char 0 strbuf_append_uint 32 strbuf_append_char 48879 strbuf_append_hex sh
  8 strbuf_new 12345 2 strbuf_append_fixed 32 strbuf_append_char -5 3 strbuf_append_fixed 32 strbuf_append_char 7 0 strbuf_append_fixed 32 strbuf_append_char -120 1 strbuf_append_fixed sh
  8 strbuf_new 0x0102 2 strbuf_append_le 0x0304 2 strbuf_append_be 2 strbuf_append_zeros dup strbuf_data swap strbuf_len upto over swap + c@ puti 32 putc end drop cr
  8 strbuf_new "ab" strbuf_append 5 46 strbuf_pad_to 3 strbuf_truncate 1 "XY" strbuf_insert 99 "!" strbuf_insert 0 ">" strbuf_insert sh
  json_new_object "a" 1 json_new_int json_set "b" json_new_array 1 json_new_int json_push "x" json_new_str json_push json_new_array json_push json_set "c" json_new_object json_set "d" 2.5 json_new_float json_set "e" F_NAN json_new_float json_set "f" 0.1 json_new_float json_set
  dup json_to_str 2dup puts str_free
  64 strbuf_new over 2 json_emit_pretty sh
  "b" json_remove puti 32 putc "zz" json_remove puti 32 putc dup json_to_str 2dup puts str_free
  dup "d" json_get json_float 3 f>str_f puts dup "a" json_get json_float 1 f>str_f puts dup "f" json_get json_float 17 f>str_g puts
  json_free
  0.1 f>str_short puts 100.0 f>str_short puts 1e16 f>str_short puts -0.0 f>str_short puts 1e-5 f>str_short puts 123.456 f>str_short puts
  16 alloc with b in
    b @ 16 42 "abc" "[%d|%s]" bprintf puti 32 putc b @ dup strlen puts
    b @ 6 42 "abc" "[%d|%s]" bprintf puti 32 putc b @ dup strlen puts
    b @ 0 "xyz" bprintf puti cr
    b @ 16 free
  end
  0
end

