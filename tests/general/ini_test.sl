# ini.sl: sections, both separators, comments, continued values, a key set twice, errors with their line.
import stdlib.sl
import ini.sl
word q 91 putc write_buf 93 putc end
word dump dup ini_len upto over swap ini_entry with sa sn ka kn va vn in sa @ sn @ q ka @ kn @ q va @ vn @ q cr end end drop end
word main
  "top = 1\n; c\n[server]\n port = 8080 \nname: demo = x\n  # indented comment\n[ db ]\nurl=postgres://h\n  more\n\tlast\nport=1\nport = 2\n" ini_parse puti cr
  dup "server" "port" ini_get puti q cr dup "" "top" ini_get puti q cr dup "db" "url" ini_get puti q cr dup "db" "nope" ini_get puti q cr
  dup dump ini_free
  "[ok]\nbad line\n" ini_parse puti cr dup dump ini_free
  "[unclosed\n" ini_parse puti cr ini_free
  0
end
