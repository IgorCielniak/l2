# test_lev_ctdebug - :debug --ct in lev (tools/lev/ctdebug.sl): the compiler
# runs under l2 db --ct beside the editor, and each test waits for what the
# screen shows.

import ./lev_screen.sl

const PROG "import stdlib.sl

macro sq (x) `$x $x *` emit ;
macro poly (x) `
    $x sq
    1 +
` emit ;

word twice
    ct-parser-consume let t in
        t token-lexeme try-string>int drop 2 *
        list-new t list-append ct-parser-inject drop
    end
end
immediate
compile-only

word main
    poly 5 puti cr
    twice 21 puti cr
    0
end
"

# lev on the source, as p.sl.
[*, source:ptr, source_len:int, rows:int | cols:int] -> [*]
word debugged
    let s sn rows cols in
        "p.sl" s sn write-scratch 2drop
        "p.sl" rows cols lev-start
        "p.sl" wait-screen
    end
end

test "two places: the compile-time code at its line, the line it reads; next, finish, print, the end"
    PROG 44 130 debugged
    "11Ggb:debug --ct\r" keys
    "breakpoint: twice  p.sl:11" wait-screen
    screen "▶11         t token-lexeme" assert-contains
    screen "▷20     twice 21 puti cr" assert-contains
    # (its window above the code's, the code's is where the keys go)
    "▷20" screen-count 2 assert=
    screen "READING" assert-contains
    screen "  21  p.sl:20" assert-contains
    screen "> twice  p.sl:11" assert-contains
    screen "  t = token `21` at p.sl:20" assert-contains
    "\e[21~" keys "▶12" wait-screen
    screen "DATA STACK  1" assert-contains
    screen "  42" assert-contains
    ":dbg print t token-line\r" keys "20" wait-screen
    ":dbg watch t token-lexeme\r" keys "t token-lexeme = \"21\"" wait-screen
    # (F12: to its end, the text it put in the input)
    "\e[24~" keys "READ NEXT" wait-screen
    "\e[15~" keys "the compile ended with exit code 0" wait-screen
    screen "▷" assert-not-contains
    screen "ended  (r runs it again)" assert-contains
    # (again: the same, by the key)
    "\e[15~" keys "breakpoint: twice  p.sl:11" wait-screen
    ":dbg stop\r" keys "debugging ended" wait-screen
    screen "▷" assert-not-contains
    # (the window above is gone)
    screen "CALLS" assert-not-contains
    "macro sq (x)" screen-count 1 assert=
    # (:debug alone: the program again)
    ":nobreak!\r:debug\r" keys "breakpoint: main" wait-screen
    screen "▷" assert-not-contains
    lev-quit
end

test "a macro of text: its expansion with the token read, into another"
    PROG 44 130 debugged
    # (no breakpoint: the first line that the file runs)
    ":debug --ct\r" keys "poly  p.sl:5" wait-screen
    screen "▶ 5     $x sq" assert-contains
    screen "▷19     poly 5 puti cr" assert-contains
    screen "EXPANDS TO" assert-contains
    screen "5 sq" assert-contains
    ":dbg stepi\r" keys "[sq]" wait-screen
    screen ", of its expansion" assert-contains
    "\e[23~" keys "> sq  p.sl:3" wait-screen
    screen "  poly  p.sl:5" assert-contains
    "\e[24~" keys "▶ 6     1 +" wait-screen
    # (to the cursor's line, in the other word)
    "12G\e[19~" keys "▶12" wait-screen
    lev-quit
end

test "an error in compile-time code: stopped there, its text; code of another file"
    "import stdlib.sl
import lang/enum.sl

enum Color
    red
    red
end

word main 0 end
" 44 130 debugged
    ":debug --ct\r" keys "enum.sl:" wait-screen
    screen "▷" assert-contains
    "\e[15~" keys "error: enum Color" wait-screen
    screen "/enum.sl" assert-contains
    screen "▶" assert-contains
    screen " in __en-err" assert-contains
    # (the callers, down to enum)
    screen "  enum  " assert-contains
    "\e[15~" keys "the compile ended with exit code 1" wait-screen
    lev-quit
end
