# regex.sl: regex_escape (as Python's re.escape), regex_split and regex_find_all (Python's empty-match rules).
import stdlib.sl
import regex.sl
import str.sl
import arr.sl
import regex.sl
word showl dup strlist_len puti 58 putc dup strlist_len for j in j over swap strlist_get 91 putc write_buf 93 putc end strlist_free cr end
word sp2 let p pn t tn in p pn 0 regex_compile dup t tn regex_split showl dup t tn regex_find_all showl regex_free end end
word main
  "a.b*c(d)[e]^$ _9-z/" regex_escape 2dup puts str_free
  "x*" "axbc" sp2
  ",\\s*" "a, b,c,,d" sp2
  "\\d+" "ab12cd345" sp2
  "" "abc" sp2
  "z" "abc" sp2
  "a" "" sp2
  # (after a match of nothing, another one at the same place)
  "[a-c]??" "bb." sp2
  "|b" "abc" sp2
  "(?:$|b*|x)" "abbx\n" sp2
  0
end
