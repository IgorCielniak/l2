# csv.sl: quoted fields, CRLF, empty fields and lines, another separator, and writing rows.
import stdlib.sl
import csv.sl
word show
  dup da_len for j in
    j over swap da_get dup strlist_len puti 58 putc
    dup strlist_len for k in k over swap strlist_get 91 putc write_buf 93 putc end drop cr
  end
end
word main
  "name,qty\n\"a, b\",2\r\n\"say \"\"hi\"\"\",\"multi\nline\"\n,\nlast,\"\"" csv_parse show csv_free
  "" csv_parse dup da_len puti cr csv_free
  "a;b;c\n" 59 csv_parse_sep show csv_free
  64 strbuf_new strlist_new "x" strlist_push "say \"hi\"" strlist_push "a,b" strlist_push "" strlist_push
  let sb l in sb l csv_append_row l csv_append_row strbuf_str write_buf l strlist_free sb strbuf_free end
  # (a lone empty field: not an empty line, which others pass over)
  64 strbuf_new strlist_new "" strlist_push let sb l in sb l csv_append_row strbuf_str 2dup write_buf csv_parse show csv_free l strlist_free sb strbuf_free end
  0
end
