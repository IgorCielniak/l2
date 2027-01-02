# The HTML of texts put together at random from what means something in Markdown: one number for all of it,
# which stays the same however markdown.sl works inside.

import stdlib.sl
import str.sl
import strbuf.sl
import hma.sl
import hash.sl
import arena.sl
import web/html.sl
import web/markdown.sl
import lang/short_circuit.sl

global sum
global buf
[* | s:str] -> [*]
word note let s:str in sum sum @ 31 * s.len + s fnv1a64 bxor ! end end wrapping
[* | n:int] -> [*]
word noten let n in sum sum @ 1000003 * n + ! end end wrapping

# A page's end: reading past the text faults
global edge
global seed
[* | n:int] -> [* | k:int]
word rnd let n in seed seed @ 6364136223846793005 * 1442695040888963407 + ! seed @ 33 shr 0x7fffffff band n % end end wrapping

[*, chars:str | n:int] -> [* | s:str]
word made
  let chars:str n in
    edge @ n - let p in
      n for i in p i + chars.ptr chars.len rnd + u8@ u8! end
      p n
    end
  end
end

[* | i:int] -> [* | s:str]
word pc match
  [0] => "*"
  [1] => "**"
  [2] => "_"
  [3] => "__"
  [4] => "~~"
  [5] => "`"
  [6] => "``"
  [7] => "```\n"
  [8] => "~~~\n"
  [9] => "\n"
  [10] => "\n\n"
  [11] => "\n"
  [12] => "# "
  [13] => "## "
  [14] => "- "
  [15] => "* "
  [16] => "+ "
  [17] => "1. "
  [18] => "2) "
  [19] => "> "
  [20] => ">"
  [21] => "    "
  [22] => "  "
  [23] => " "
  [24] => "\t"
  [25] => "["
  [26] => "]("
  [27] => "](<"
  [28] => "]"
  [29] => "!["
  [30] => ")"
  [31] => "(a \"t\")"
  [32] => "[x]: /u 't'\n"
  [33] => "[^n]"
  [34] => "[^n]: note\n"
  [35] => "<b>"
  [36] => "</b>"
  [37] => "<div>\n"
  [38] => "</div>"
  [39] => "<script>"
  [40] => "</script>"
  [41] => "<!-- c -->"
  [42] => "<a href=\"x.md#y\">"
  [43] => "<img src=x alt=y>"
  [44] => "http://a.b/c?d=(e)"
  [45] => "https://x_y.z"
  [46] => "www.a.b"
  [47] => "HTTP://Q.r"
  [48] => "ht"
  [49] => "hw"
  [50] => "ww"
  [51] => "hhttp://a.b"
  [52] => "&amp;"
  [53] => "&copy;"
  [54] => "&#65;"
  [55] => "&#x1f600;"
  [56] => "&nope;"
  [57] => "\\*"
  [58] => "\\"
  [59] => "\\\n"
  [60] => "|"
  [61] => "|-|-|\n"
  [62] => "| a | b |\n"
  [63] => "|:-:|--|\n"
  [64] => "---\n"
  [65] => "***\n"
  [66] => "===\n"
  [67] => "a"
  [68] => "b"
  [69] => "word"
  [70] => "some longer text that goes on for a while"
  [71] => "é"
  [72] => "日本"
  [73] => "“"
  [74] => "x\ty"
  [75] => "  \n"
  [76] => "[ ] "
  [77] => "[x] "
  [78] => "<http://a.b>"
  [79] => "<a@b.c>"
  [80] => "A^B"
  [81] => "{x}"
  [82] => "W"
  [83] => "'q'"
  [84] => "\"q\""
  [85] => "-"
  [86] => "="
  [87] => "!"
  [88] => "^"
  [89] => "\r\n"
  [90] => "\0"
  [91] => "\xff"
  [92] => "doc.md"
  [93] => "[x]"
  [94] => "[x][x]"
  [95] => "</td>"
  [96] => "<table>"
  [97] => "<tr><td>"
  [98] => "&"
  [99] => "<"
  [100] => "<?x?>"
  [101] => "<!X y>"
  [102] => "\\|"
  [103] => "``` c\n"
  [104] => "  ```\n"
  [105] => "~"
  [106] => "_a_b_"
  [_] => "" end end
[*, code:str | language:str] -> [* | own html:str] word codef let c:str l:str in 10 strbuf_new "<i>" strbuf_append l strbuf_append let b in c b html_text b strbuf_detach end end end
word main
  777 seed!
  Markdown.size halloc as Markdown let o:Markdown in
  o Markdown.size memzero
  "/r/blob/" o.links! "/r/raw/" o.images! "docs/en" o.folder! &codef o.code!
  400 strbuf_new let b in
    5000 for
      b strbuf_reset drop
      40 rnd 1 + for b 107 rnd pc strbuf_append drop end
      20 rnd 0 == if b strbuf_str rnd + 256 rnd u8! end
      b strbuf_str 2 rnd if o else 0 as Markdown end markdown_html let h:str in h note h str_free end
    end
  end end
  sum @ puti 10 putc 0
end
