# The editor (tools/lev/main.sl, `l2 lev`), built by the compiler under test:
# its commands run without a terminal (--screen, --keys) on files in the
# scratch directory, each checked by the file it leaves (the keys end
# with :w) or by the screen it shows; and, when `script` is there, a run
# on a pseudo-terminal.
#
#   selfhost/l2s tools/l2tests/test_lev.sl -o build/l2tests/test_lev
#   build/l2tests/test_lev

import ./tools_support.sl
import pty.sl
import poll.sl

global __lev_tool           # the editor this test built (a path), or 0
global __lev_init           # the script lev runs with -u (a scratch file's name), or 0
global __lev_args           # more arguments before the file (a strlist), or 0

# The keys with ^X written for Ctrl-X (^? for Backspace, ^^ for ^), a new
# string.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word ctl-keys
    let a n in
        n strbuf_new
        0
        let i in
            while i n < do
                a i + u8@ 94 == i 1 + n < and if
                    a i + 1 + u8@
                    dup 94 == if drop 94 elif dup 63 == if drop 127 else 64 - end
                    strbuf_append_char
                    2 i+!
                    continue
                end
                a i + u8@ strbuf_append_char
                1 i+!
            end
        end
        strbuf_detach
    end
end

# The editor, killed after two minutes, and when the test ends before it
# (a test stopped must not leave one running).
[*] -> [* | cmd:ptr]
word lev-cmd __lev_tool "lev" _sup_tool dup strlen cmd_new 120000 cmd_timeout cmd_tied end

# Writes the text to the file (in the scratch directory) and runs the
# editor on it with the keys (^X for Ctrl-X, see ctl-keys) on a screen of
# the size (ROWSxCOLS): out is the screen.
[*, file:ptr, file_len:int, text:ptr, text_len:int, keys:ptr, keys_len:int, size:ptr | size_len:int] -> [*]
word lev lev-run ok end

# lev, which may fail.
[*, file:ptr, file_len:int, text:ptr, text_len:int, keys:ptr, keys_len:int, size:ptr | size_len:int] -> [*]
word lev-run
    2swap ctl-keys 2swap
    let fa fn ta tn ka kn sa sn in
        fa fn ta tn write-scratch
        let pa pn in
            lev-cmd
            # (the file by its name: the editor runs in the scratch directory)
            "--screen" cmd_arg sa sn cmd_arg "--keys" cmd_arg ka kn cmd_arg
            __lev_args @ if __lev_args @ strlist_len for j in j __lev_args @ swap strlist_get cmd_arg end end
            fa fn cmd_arg
            # (its L2 tree, and the compiler under test for :check)
            "--compiler" cmd_arg compiler-path cmd_arg "L2_ROOT" root cmd_env
            # (the clipboard lev's own, its state in the scratch directory)
            "LEV_CLIPBOARD" "internal" cmd_env "XDG_STATE_HOME" "state" scratch-path cmd_env
            __lev_init @ if "-u" cmd_arg __lev_init @ dup strlen cmd_arg end
            scratch cmd_cwd run
        end
    end
end

# lev with more arguments (split at spaces) before the file.
[*, file:ptr, file_len:int, text:ptr, text_len:int, keys:ptr, keys_len:int, size:ptr, size_len:int, args:ptr | args_len:int] -> [*]
word lev-args
    32 split_char __lev_args!
    lev
    __lev_args @ strlist_free 0 __lev_args!
end

# The file the keys (then :w) leave of the text.
[*, text:ptr, text_len:int, keys:ptr, keys_len:int, expected:ptr | expected_len:int] -> [*]
word edits
    let ta tn ka kn ea en in
        "e.txt" ta tn ka kn "\n:w\r" str_cat "6x40" lev
        "e.txt" read-scratch ea en assert-str=
    end
end

[*] -> [*, addr:ptr | len:int]
word text3 "hello world\nsecond line\n  third\n" end

test "moving, inserting, writing"
    text3 "jwiNEW \e" "hello world\nsecond NEW line\n  third\n" edits
    text3 "jjA!\e" "hello world\nsecond line\n  third!\n" edits
    text3 "GI-\e" "hello world\nsecond line\n  -third\n" edits
    text3 "oNEXT\e" "hello world\nNEXT\nsecond line\n  third\n" edits
    text3 "jjOprev\e" "hello world\nsecond line\n  prev\n  third\n" edits
    text3 "$a.\e" "hello world.\nsecond line\n  third\n" edits
    # (a file that ends without a newline gets one)
    "x" "A!\e" "x!\n" edits
    "" "ihello\e" "hello\n" edits
end

test "a count: the lines o and O open, a command after r, m and q"
    "a\nb\n" "2o1\r2\e" "a\n1\n2\n1\n2\nb\n" edits
    "  a\nb\n" "3Ox\e\niy\e" "  x\n  x\n  yx\n  a\nb\n" edits
    "aaa\nb\nc\n" "2rxhd$" "\nb\nc\n" edits
    "aaa\nb\nc\n" "2maD" "\nb\nc\n" edits
    "aaa\nb\nc\n" "2\"add" "c\n" edits
end

test "a . in the keys of the change . repeats does nothing"
    "" "^Vjjc^X.ifoo \e\n2." ".ifoofoo  \n" edits
end

test "a line past the last one is an error for a command, and the last line for a jump"
    "a\nb\n" ":2,3d\r" "a\nb\n" edits
    "a\nb\n" ":9s/b/x/\r" "a\nb\n" edits
    "a\nb\n" ":9\rx" "a\n\n" edits
    "a\nb\n" ":1,$d\r" "" edits
end

test "operators and motions"
    text3 "dd" "second line\n  third\n" edits
    text3 "2dd" "  third\n" edits
    text3 "Gdd" "hello world\nsecond line\n" edits
    text3 "dw" "world\nsecond line\n  third\n" edits
    text3 "d$" "\nsecond line\n  third\n" edits
    text3 "wD" "hello \nsecond line\n  third\n" edits
    text3 "3x" "lo world\nsecond line\n  third\n" edits
    text3 "$X" "hello word\nsecond line\n  third\n" edits
    text3 "cwHEY\e" "HEY world\nsecond line\n  third\n" edits
    text3 "jjccnew\e" "hello world\nsecond line\n  new\n" edits
    text3 "wC!\e" "hello !\nsecond line\n  third\n" edits
    text3 "dfo" " world\nsecond line\n  third\n" edits
    text3 "dto" "o world\nsecond line\n  third\n" edits
    text3 "2fox" "hello wrld\nsecond line\n  third\n" edits
    text3 "$Fox" "hello wrld\nsecond line\n  third\n" edits
    text3 "fo;x" "hello wrld\nsecond line\n  third\n" edits
    text3 "dj" "  third\n" edits
    text3 "jdk" "  third\n" edits
    text3 "dG" "" edits
    text3 "jdgg" "  third\n" edits
    text3 "yyp" "hello world\nhello world\nsecond line\n  third\n" edits
    text3 "yyjP" "hello world\nhello world\nsecond line\n  third\n" edits
    text3 "ddp" "second line\nhello world\n  third\n" edits
    text3 "xp" "ehllo world\nsecond line\n  third\n" edits
    text3 "ywP" "hello hello world\nsecond line\n  third\n" edits
    text3 "J" "hello world second line\n  third\n" edits
    text3 "3J" "hello world second line third\n" edits
    text3 ">>" "    hello world\nsecond line\n  third\n" edits
    text3 "jj<<" "hello world\nsecond line\nthird\n" edits
    text3 ">j" "    hello world\n    second line\n  third\n" edits
    text3 "3rX" "XXXlo world\nsecond line\n  third\n" edits
    text3 "~~~" "HELlo world\nsecond line\n  third\n" edits
    text3 "gUw" "HELLO world\nsecond line\n  third\n" edits
    text3 "g~~" "HELLO WORLD\nsecond line\n  third\n" edits
    "a (b) c\n" "%x" "a (b c\n" edits
    "a\nb\n\nc\n" "}dd" "a\nb\nc\n" edits
end

test "visual mode"
    text3 "vjd" "econd line\n  third\n" edits
    text3 "Vjd" "  third\n" edits
    text3 "wvey$p" "hello worldworld\nsecond line\n  third\n" edits
    text3 "vj~" "HELLO WORLD\nSecond line\n  third\n" edits
    text3 "Vj>" "    hello world\n    second line\n  third\n" edits
    text3 "lvlohd" "lo world\nsecond line\n  third\n" edits
    text3 "VjJ" "hello world second line\n  third\n" edits
    text3 "jVjJ" "hello world\nsecond line third\n" edits
    text3 "GVJ" "hello world\nsecond line\n  third\n" edits
    text3 "yiwwviwp" "hello hello\nsecond line\n  third\n" edits
    text3 "yiwjviwp" "hello world\nhello line\n  third\n" edits
    text3 "yyjVp" "hello world\nhello world\n  third\n" edits
    text3 "yyGVp" "hello world\nsecond line\nhello world\n" edits
end

[*] -> [*, addr:ptr | len:int]
word text4 "abcdef\nghijkl\nmn\nopqrst\n" end

test "visual block mode and inserts on many lines"
    text4 "l^Vjjjld" "adef\ngjkl\nm\norst\n" edits
    text4 "l^Vjjly$p" "abcdefbc\nghijklhi\nmn    n\nopqrst\n" edits
    text4 "l^VjjjlyP" "abcbcdef\nghihijkl\nmnn\nopqpqrst\n" edits
    text4 "l^VjjjlIXX\e" "aXXbcdef\ngXXhijkl\nmXXn\noXXpqrst\n" edits
    text4 "l^VjjjlAYY\e" "abcYYdef\nghiYYjkl\nmn YY\nopqYYrst\n" edits
    text4 "l^Vjjj$AZ\e" "abcdefZ\nghijklZ\nmnZ\nopqrstZ\n" edits
    text4 "l^VjjjlrQ" "aQQdef\ngQQjkl\nmQ\noQQrst\n" edits
    text4 "l^VjjjlcNEW\e" "aNEWdef\ngNEWjkl\nmNEW\noNEWrst\n" edits
    text4 "l^Vjl~" "aBCdef\ngHIjkl\nmn\nopqrst\n" edits
    "abcdef\nghijkl\n" "ll^VjlOhd" "aef\ngkl\n" edits
    "abcdef\nghijkl\n" "ll^Vjlu" "abcdef\nghijkl\n" edits
    # (lines and characters: at each line's first non-blank, at its end)
    "a\n  b\nc\n" "VjjI-\e" "-a\n  -b\n-c\n" edits
    "a\nb\nc\n" "vjA;\e" "a;\nb;\nc\n" edits
    "abc\ndef\n" "vjrx" "xxx\nxef\n" edits
    # (undone at once)
    text4 "l^VjjjlIXX\eu" text4 edits
    "e.txt" text4 "^Vj" "6x40" lev last-row "-- VISUAL BLOCK --" assert-contains
end

test "text objects"
    "hello world foo\n" "wdiw" "hello  foo\n" edits
    "hello world foo\n" "wdaw" "hello foo\n" edits
    "hello world foo\n" "$daw" "hello world\n" edits
    "a b c d\n" "wwciwX\e" "a b X d\n" edits
    "f(a, (b), c)\n" "fbdi(" "f(a, (), c)\n" edits
    "f(a, (b), c)\n" "fbda(" "f(a, , c)\n" edits
    "f(a, (b), c)\n" "fadib" "f()\n" edits
    # (before the bracket: the next pair on the line)
    "f(a, (b), c)\n" "di(" "f()\n" edits
    "f a, b\n" "di(" "f a, b\n" edits
    "x [1 2] y\n" "f1ci[z\e" "x [z] y\n" edits
    "say \"abc\" and \"d\"\n" "fbdi\"" "say \"\" and \"d\"\n" edits
    "say \"abc\" and \"d\"\n" "fdda\"" "say \"abc\" and \n" edits
    "a\nb\n\nc\n" "dip" "\nc\n" edits
    "a\nb\n\nc\n" "dap" "c\n" edits
    "one two three\n" "wviwd" "one  three\n" edits
    # (i{ of a block on lines of its own: the lines)
    "x {\n    a\n    b\n}\n" "jdi{" "x {\n}\n" edits
    "x {\n    a\n    b\n}\n" "jci{y\e" "x {\n    y\n}\n" edits
    "x {a b}\n" "fadi{" "x {}\n" edits
end

test "operators as vim's: what a motion takes, counts of text objects, the column kept after a change"
    # (a motion that ends at a line's start ends at the line before; lines when it began in the indentation)
    "end a b\n\nx\n" "wd}" "end \n\nx\n" edits
    "end a b\n\nx\n" "y}P" "end a b\nend a b\n\nx\n" edits
    "end a b\n\nx\n" "c}(\e" "(\n\nx\n" edits
    "\nend a b\n" "dw" "end a b\n" edits
    # (nowhere to go: nothing done)
    "end a b\n" "dge" "end a b\n" edits
    "end a b\n" "cb\e" "end a b\n" edits
    "end a b\n" "gUgE" "end a b\n" edits
    "a\nb\nc\nd\n" "d50%" "c\nd\n" edits
    # (gE does not make the next w a W)
    "a b.c d\n" "$gEwix\e" "a b.c xd\n" edits
    "a.b c.d e.f\n" "$gE0wx" "ab c.d e.f\n" edits
    "    bar  a  =\n" "5diw" "=\n" edits
    "a b c d\n" "2daw" "c d\n" edits
    "a b c d\n" "ww2daw" "a b\n" edits
    "a b  c d\n" "wldaw" "a b d\n" edits
    "\nend a b\n" "vd" "end a b\n" edits
    "end a b\n0123456789\n" "yw2Pjx" "end end end a b\n012345689\n" edits
    "é b é = b\n" "*x" "é b  = b\n" edits
    "é bé é\n" "*x" "é bé \n" edits
    # (with autoindent, the spaces after the cursor are no indentation)
    "foo  bar\n" "elr\r" "foo\nbar\n" edits
    "foo  bar\n" "ea\r\e" "foo\nbar\n" edits
    "    foo\n" "lli\r\e" "  \n  foo\n" edits
end

test "undo, redo, the repeat"
    text3 "ddu" text3 edits
    text3 "dwdwuu" text3 edits
    text3 "dwu^R" "world\nsecond line\n  third\n" edits
    text3 "ccA\e\nuccB\e\nu" text3 edits
    # (an insertion is one change: one undo)
    text3 "ione \e\nitwo \e\nu" "one hello world\nsecond line\n  third\n" edits
    text3 "iab\e\n." "aabbhello world\nsecond line\n  third\n" edits
    text3 "iab\e\nj." "abhello world\nsabecond line\n  third\n" edits
    text3 "cwX\e\nw." "X X\nsecond line\n  third\n" edits
    text3 "x.." "lo world\nsecond line\n  third\n" edits
    text3 "ddj." "second line\n" edits
    text3 "A;\e\nj." "hello world;\nsecond line;\n  third\n" edits
    text3 "x3." "o world\nsecond line\n  third\n" edits
end

test "the undo tree: g- g+, :earlier, :later, :undolist"
    # (a, then b; undone, and c on another branch: g- goes to b's text)
    "x\n" "ia\e\nib\e\nuic\e\ng-" "bax\n" edits
    "x\n" "ia\e\nib\e\nuic\e\ng-g-g-g+g+" "bax\n" edits
    "x\n" "ia\e\nib\e\nuic\e\n3g-g+" "ax\n" edits
    "x\n" "ia\e\nib\e\nuic\e\n:earlier 3\r" "x\n" edits
    "x\n" "ia\e\nib\e\nuic\e\n:earlier 3\r:later 2\r" "bax\n" edits
    "x\n" "ia\e\nib\e\n:earlier 1h\r" "x\n" edits
    "x\n" "ia\e\nib\e\n:earlier 1h\r:later 1h\r" "bax\n" edits
    "e.txt" "x\n" "g-" "6x50" lev last-row "already at oldest change" assert-str=
    "e.txt" "x\n" "ia\e\ng-" "6x50" lev last-row "the text as opened" assert-contains
    "e.txt" "x\n" "ia\e\nib\e\nuic\e\n:undolist\r" "10x50" lev
    out "number  changes  when" assert-contains
    out "2        0 s ago" assert-contains
end

test "fixes: ^ and $ in searches, e over UTF-8, pastes in normal mode, a map typing itself"
    "x\nyy\nfoo\n" "/^^foo\r\nx" "x\nyy\noo\n" edits
    "foo\nyy foo\n" "/foo$\r\nx" "foo\nyy oo\n" edits
    "aż bż\n" "eex" "aż b\n" edits
    # (a paste in normal mode goes in as text, its tabs kept; . types it again)
    "abc\n" "l^[[200~dd ggdG\tx^[[201~" "add ggdG\txbc\n" edits
    "abc\n" "l^[[200~XY^[[201~." "aXXYYbc\n" edits
    # (a plain click lets the other cursors go: u undoes what came after alone)
    "ab\nab\nab\n" "^N^NcZ\e\n^[[<0;2;3M^[[<0;2;3m\nx\nu" "Z\nZ\nab\n" edits
end

test "motions as vim: cw at a word's end, d3w over lines, t next to it, f non-ASCII, N., >> in columns, huge counts"
    "ab cd\n" "lcwX\e" "aX cd\n" edits
    "abc def ghi\n" "llc2wZ\e" "abZ ghi\n" edits
    "a b\nc d\n" "d3w" "d\n" edits
    "a b\nc\n" "wdw" "a \nc\n" edits
    "ax\n" "txiY\e" "Yax\n" edits
    "abcx\n" "llctxY\e" "abYx\n" edits
    "abżcż\n" "2fżx" "abżc\n" edits
    "1\n2\n3\n4\n5\n6\n7\n8\n9\n" "2dd3." "6\n7\n8\n9\n" edits
    "abcdefghij\n" "2x.3." "hij\n" edits
    "a\n" ":set noet\r\n>>>>" "\ta\n" edits
    "\t\tfoo\n" ":set noet\r\n<<" "\t    foo\n" edits
    "abcdef\n" "999999999lx" "abcde\n" edits
    "a b c\n" "99999999wx" "a b \n" edits
end

test "Shift and Ctrl with Left and Right: a word, in normal, visual, insert mode and on the command line"
    "foo bar.baz qux\n" "^[[1;2C^[[1;2Cx" "foo barbaz qux\n" edits
    "foo bar.baz qux\n" "^[[1;5C^[[1;5Cx" "foo bar.baz ux\n" edits
    "foo bar.baz qux\n" "$^[[1;2Dx" "foo bar.baz ux\n" edits
    "foo bar.baz qux\n" "$^[[1;5D^[[1;5Dx" "foo ar.baz qux\n" edits
    "foo bar.baz qux\n" "v^[[1;5Cd" "ar.baz qux\n" edits
    "foo bar.baz qux\n" "d^[[1;2C" "bar.baz qux\n" edits
    "foo bar.baz qux\n" "A^[[1;2DZ\e" "foo bar.baz Zqux\n" edits
    "foo bar.baz qux\n" "A^[[1;5D^[[1;5DZ\e" "foo Zbar.baz qux\n" edits
    "foo bar\n" "i^[[1;5CZ\e" "foo Zbar\n" edits
    # (the command line: a word between spaces)
    "foo bar\n" ":/foo/QQ/^[[1;2Ds\r" "QQ bar\n" edits
    "foo bar\n" ":s/foo/QQ/ x^[[1;5D^[[1;5D^[[1;5C^[[1;5C^H\r" "QQ bar\n" edits
end

test "registers: \"0, \"_, \"A-\"Z, \"x in visual mode, the clipboard (between lev's too), clipboard=unnamed"
    "foo\n" "\"Ayy\"ayy\"Ayy\"ap" "foo\nfoo\nfoo\n" edits
    "a\nb\n" "yyjdd\"0p" "a\na\n" edits
    "a\nb\n" "yyj\"_ddp" "a\na\n" edits
    "hello world\n" "viw\"ay$\"ap" "hello worldhello\n" edits
    "  hello\n" "flyyiY\e" "  heYllo\n" edits
    # (the clipboard: one lev's yank another's paste, a block as a block)
    "ab\ncd\n" "l^Vj\"+y" "ab\ncd\n" edits
    "xy\nzw\n" "\"+p" "xby\nzdw\n" edits
    "q\n" ":set cb=unnamed\r\nyyp" "q\nq\n" edits
    "e.txt" "a\n" ":set ts=3 ts? \r" "6x40" lev last-row "tabstop=3" assert-str=
    "e.txt" "a\n" ":set bogus\r" "6x40" lev last-row "unknown option: bogus" assert-str=
    "e.txt" "a\n" ":set nu! nu?\r" "6x40" lev last-row "nonumber" assert-str=
    # (ignorecase, smartcase)
    "x\nFoo\n" ":set ic\r\n/foo\r\nx" "x\noo\n" edits
    "x\nfoo\nFoo\n" ":set ic scs\r\n/Foo\r\nx" "x\nfoo\noo\n" edits
end

test "a file that is there and cannot be read: :w does not put an empty text in its place"
    "u.txt" "kept\n" write-scratch 2drop "chmod 0 u.txt; cat u.txt" sh
    # (root reads it all the same)
    code 0 != if
        "e.txt" "one\n" ":e u.txt\rinew^[:w\r" "6x120" lev
        last-row "not written: what the file has could not be read: " assert-starts-with
        "chmod 600 u.txt; cat u.txt; chmod 0 u.txt" sh out "kept\n" assert-str=
        # (it is again, and it is written over when that is wanted)
        "e.txt" "one\n" ":e u.txt\r:1!sh -c 'chmod 600 u.txt; cat'\r:e!\rinew^[:w\r" "6x120" lev
        "u.txt" read-scratch "newkept\n" assert-str=
        "chmod 0 u.txt" sh
        "e.txt" "one\n" ":e u.txt\rinew^[:w!\r" "6x120" lev
        "chmod 600 u.txt; cat u.txt" sh out "new\n" assert-str=
        # (read before, not any more: its text stays)
        "e.txt" "one\n" ":1!sh -c 'chmod 0 e.txt; cat'\ru:e!\r" "6x120" lev
        last-row "cannot read e.txt: Permission denied" assert-str= out " 1 one" assert-contains
        "chmod 600 e.txt" sh
    end
end

test "the clipboard's file cannot be written: said, and the register has the text"
    "state/lev/clipboard/x" scratch-path mkdir_p ignore
    "e.txt" "ab\n" "\"+yy\"+p:w\r\"+yy" "6x200" lev
    last-row "the clipboard is only this lev's: cannot write " assert-starts-with
    last-row "/state/lev/clipboard: Is a directory" assert-ends-with
    "e.txt" read-scratch "ab\nab\n" assert-str=
    "state" scratch-path rm_tree ignore
end

test "writing: :w FILE, :wa, :wqa refused when a buffer cannot be written"
    # (:w FILE over a file there only with !; a copy when the buffer has a file)
    "w" scratch-path mkdir_p ignore "w/b.txt" "bee\n" write-scratch 2drop
    "w/a.txt" "ay\n" "ix\e\n:w w/b.txt\r" "6x60" lev last-row "the file exists (add ! to write over it)" assert-str=
    "w/b.txt" read-scratch "bee\n" assert-str=
    "w/a.txt" "ay\n" "ix\e\n:w! w/b.txt\r" "6x60" lev
    "w/b.txt" read-scratch "xay\n" assert-str= "w/a.txt" read-scratch "ay\n" assert-str=
    # (a file written over keeps its permissions, a new one is as any other)
    "printf x > w/x.sh; chmod 755 w/x.sh" sh
    "w/a.txt" "ay\n" ":w! w/x.sh\r:w w/n1\r:1,1w w/n2\r" "6x60" lev
    "stat -c %a w/x.sh w/n1 w/n2; cat w/x.sh" sh out "755\n644\n644\nay\n" assert-str=
    # (:w to a place that cannot be written: the buffer's file stays)
    "w/a.txt" "ay\n" "ix\e\n:w /nonexistent/x\r\n:w\r" "6x60" lev
    "w/a.txt" read-scratch "xay\n" assert-str=
    # (:wqa: not while a changed buffer has no file)
    "w/a.txt" "ay\n" ":tabnew\r\nihello\e\n:wqa\r" "6x60" lev
    last-row "a changed buffer has no file (:w FILE in it)" assert-str=
    "w/a.txt" "ay\n" "ix\e\n:sp w/b.txt\r\niy\e\n:wa\r" "8x60" lev last-row "2 written" assert-str=
end

test "ranges, :s, gv, Vp, :b, windows, directories and :open"
    # (ranges: the selection's, marks, offsets, ;)
    "1\n2\n3\n4\n5\n" "jVj:s/$/x/\r" "1\n2x\n3x\n4\n5\n" edits
    "1\n2\n3\n4\n5\n" "jmajmb:'a,'bd\r" "1\n4\n5\n" edits
    "1\n2\n3\n4\n5\n" ":.+1,$-1d\r" "1\n5\n" edits
    "1\n2\n3\n4\n5\n" ":2;+2d\r" "1\n5\n" edits
    "e.txt" "1\n" ":'zd\r" "6x40" lev last-row "mark not set" assert-str=
    "e.txt" "1\n" ":2,3bogus\r" "6x40" lev last-row "not a command: bogus" assert-str=
    # (:s: \/, &, \r, the i flag, the last search, :s again)
    "a/b\nc/d\n" ":%s/\\//-/\r" "a-b\nc-d\n" edits
    "ab ab\n" ":%s/ab/<&>/g\r" "<ab> <ab>\n" edits
    "a,b\nc,d\n" ":%s/,/\\r/\r" "a\nb\nc\nd\n" edits
    "Foo foo\n" ":s/foo/x/gi\r" "x x\n" edits
    "foo\nfoo\n" "/foo\r\n:%s//bar/\r" "bar\nbar\n" edits
    "a1\na2\n" ":s/a/b/\r\nj:s\r" "b1\nb2\n" edits
    # (gv; Vp with characters; r and Ctrl-C)
    "1\n2\n3\n4\n" "jVj\eggjgvd" "1\n4\n" edits
    "abc\nx\ny\n" "lyljVp" "abc\nb\ny\n" edits
    "abc\n" "r^[[Bx" "bc\n" edits
    "abc\n" "iX^Cx" "abc\n" edits
    # (:b N and NAME; Ctrl-W s keeps the column; :q's room and focus to the
    # window next to it)
    "e.txt" "1\n" ":b 5\r" "6x40" lev last-row "no buffer 5" assert-str=
    "abcdefgh\nab\nabcdefgh\n" "$^Wsjjx" "abcdefgh\nab\nabcdefg\n" edits
    "d" scratch-path mkdir_p ignore "d/sub" scratch-path mkdir_p ignore
    "d/b.txt" "bee\n" write-scratch 2drop "d/c.txt" "cee\n" write-scratch 2drop
    "d/a.txt" "ay\n" ":sp d/b.txt\r\n:sp d/c.txt\r\n^Wj:q\r\nx:w\r" "14x40" lev
    "d/a.txt" read-scratch "y\n" assert-str=
    # (a directory's listing: Enter, -, :open)
    "d/a.txt" "ay\n" ":open d\r" "8x40" lev
    out "../\nsub/\na.txt\nb.txt\nc.txt\n" assert-contains
    "d/a.txt" "ay\n" ":open d\r\njj\rx:w\r" "8x40" lev
    "d/a.txt" read-scratch "y\n" assert-str=
    "d/a.txt" "ay\n" ":e d/sub\r\n-" "8x40" lev
    out "sub/" assert-contains out "d/ " assert-contains out "2:1" assert-contains
    "d/a.txt" "ay\n" ":open\r" "8x40" lev
    out "[No Name]" assert-contains
end

test ":s as vim's: its patterns, the replacement's \\u \\U ~, the flags c n e & and a count, & g& :&& :~, | after a command"
    # (vim's patterns: \( \) \{n} \< \> \+ \= \| \v \V \c, classes, \n)
    "ab\n" ":s/\\(a\\)\\(b\\)/\\2\\1/\r" "ba\n" edits
    "ab ab\n" ":s/\\v(a|b)+/<&>/g\r" "<ab> <ab>\n" edits
    "aaa\n" ":s/a\\{2}/X/\r" "Xa\n" edits
    "aaaa\n" ":s/a\\{-1,}/X/\r" "Xaaa\n" edits
    "foo bar barn\n" ":s/\\<bar\\>/X/g\r" "foo X barn\n" edits
    "aab b\n" ":s/a\\+b/X/g\r" "X b\n" edits
    "ab b\n" ":s/a\\=b/X/g\r" "X X\n" edits
    "a+b(c)\n" ":s/a+b(c)/X/\r" "X\n" edits
    "ab\n" ":s/a\\|b/X/g\r" "XX\n" edits
    "a.b\n" ":s/\\V./X/\r" "aXb\n" edits
    "Foo\n" ":s/\\cfoo/X/\r" "X\n" edits
    "x1y\n" ":s/[[:digit:]]/N/\r" "xNy\n" edits
    "aXb\n" ":s/\\u/_/\r" "a_b\n" edits
    "a|b\n" ":s/a|b/X/\r" "X\n" edits
    "a\nb\nc\n" ":%s/\\n//\r" "abc\n" edits
    "a\nb\nc\n" ":1s/\\n/-/\r" "a-b\nc\n" edits
    "foo foo.\n" "*:s//X/g\r" "X X.\n" edits
    "a.b axb\n" ":s/a.b/X/g\r" "X X\n" edits
    "e.txt" "a\n" ":s/\\zsa/b/\r" "6x40" lev last-row "\\zs and \\ze are not supported" assert-str=
    # (the replacement: \u \U \E, \0, ~ the last one, \& and \\)
    "foo bar\n" ":s/\\w\\+/\\u&/g\r" "Foo Bar\n" edits
    "foo bar\n" ":s/foo/\\U&x\\Ey/\r" "FOOXy bar\n" edits
    "ab\n" ":s/a/[\\0]/\r" "[a]b\n" edits
    "ab\n" ":s/a/1/\r:s/b/~2/\r" "112\n" edits
    "x\n" ":s/x/a\\&b\\\\c/\r" "a&b\\c\n" edits
    # (flags: n counts, e no error, c asks, & keeps the last; a count)
    "aaa\naaa\n" ":%s/a/b/gn\r" "aaa\naaa\n" edits
    "e.txt" "aaa\naaa\n" ":%s/a/b/gn\r" "6x40" lev last-row "6 matches on 2 lines" assert-str=
    "e.txt" "aaa\naaa\naaa\n" ":%s/a/b/g\r" "6x40" lev last-row "9 substitutions on 3 lines" assert-str=
    "e.txt" "a\nb\n" ":%s/z/y/\r" "6x40" lev last-row "pattern not found: z" assert-str=
    "e.txt" "a\nb\n" ":%s/z/y/e\r" "6x40" lev last-row "" assert-str=
    "e.txt" "a\n" ":s/a/b/q\r" "6x40" lev last-row "unknown flag: q" assert-str=
    "e.txt" "a\na\n" ":%s/a/b/c\r" "6x40" lev last-row "replace with b (y/n/a/q/l)?" assert-str=
    "a\na\na\n" ":%s/a/b/gc\rynq" "b\na\na\n" edits
    "a a a\n" ":s/a/b/gc\rnyy" "a b b\n" edits
    "a a a\n" ":s/a/b/gc\ra" "b b b\n" edits
    "a a a\n" ":s/a/b/gc\rl" "b a a\n" edits
    "a\na\n" ":%s/a/b/c\ryyu" "a\na\n" edits
    "a a\na a\n" ":s/a/b/g\rj:s/a/c/&\r" "b b\nc c\n" edits
    "a\nb\nd\ne\n" ":s/$/!/ 3\r" "a!\nb!\nd!\ne\n" edits
    # (again: & on the line without the flags, g& everywhere with them, :&&
    # with them, :~ with the last search)
    "a a\na a\n" ":s/a/b/g\rj&" "b b\nb a\n" edits
    "a a\na a\n" ":s/a/b/\rg&" "b b\nb a\n" edits
    "a a\na a\n" ":s/a/b/g\rj:&&\r" "b b\nb b\n" edits
    "xa\nxa\n" ":s/x/y/\r/a\r:~\r" "yy\nxa\n" edits
    "e.txt" "a\n" "&" "6x40" lev last-row "no previous substitute" assert-str=
    # (while :s/PAT or :g/PAT is typed, PAT is what is highlighted)
    "e.txt" "a\n" ":l2 \"%s#wo#x\" cmd-pattern puts\r" "6x40" lev last-row "wo" assert-str=
    "e.txt" "a\n" ":l2 \"'<,'>g/a\\\\/b\" cmd-pattern puts\r" "6x40" lev last-row "a\\/b" assert-str=
    "e.txt" "a\n" ":l2 \"set x/y\" cmd-pattern puts\r" "6x40" lev last-row "" assert-str=
    # (| between commands; in :s after its text)
    "a\nb\n" ":s/a/x/ | 2s/b/y/\r" "x\ny\n" edits
    "a\nb\n" ":%s/a\\|b/z/g | 1d\r" "z\n" edits
end

test "folds, terminals' keys and output, :l2, cursor!, wide characters, ? on a big file"
    # (O o p P on a closed fold: above or below it, not in it)
    "1\n2\n3\n4\n5\n" ":2,3fold\r\nggjonew\e" "1\n2\n3\nnew\n4\n5\n" edits
    "1\n2\n3\n4\n5\n" ":2,3fold\r\nggjOnew\e" "1\nnew\n2\n3\n4\n5\n" edits
    "e.txt" "1\n2\n3\n4\n5\n" ":2,3fold\r\nggjOnew\e" "8x40" lev out " 3 +-- 2 lines: 2" assert-contains
    "1\n2\n3\n4\n5\n" ":2,3fold\r\nyyggjp" "1\n2\n3\n2\n3\n4\n5\n" edits
    "s.sl" "word a\n  1\nend\n" ":folddefs\r\n:folddefs\r\nzo" "6x40" lev out "  1\n" assert-contains
    # (the keys a terminal's program gets: Alt, Shift-Tab, Ctrl-Up, Insert, F5, F1)
    "e.txt" "x\n" ":term od -c\r\ni^[b^[[Z^[[1;5A^[[2~^[[15~^[OP^D^D" "30x70" lev
    out "033   b 033   [   Z 033" assert-contains out "[   1   5   ~ 033   O   P" assert-contains
    # (all of the output read; no empty line after [exited N])
    "e.txt" "x\n" ":term seq 1 3000\r" "14x40" lev out "2999\n3000\n[exited 0]\n [term]" assert-contains
    # (:l2: a definition without a false error; cursor! kept in the text)
    "e.txt" "x\n" ":l2 word foo 42 end\r\n:l2 foo puti\r" "8x40" lev last-row "42" assert-str=
    "e.txt" "aż\nb\n" ":l2 99999 cursor!\r" "6x40" lev out "3:1" assert-contains
    "e.txt" "aż\nb\n" ":l2 2 cursor! cursor puti\r" "6x40" lev last-row "1" assert-str=
    # (a wide character at the right edge scrolled into view)
    "e.txt" "abcdefghijklmnopqrstuvwx世界\n" "$" "5x20" lev out "世界" assert-contains
    # (? back over a big file at once)
    "big.txt" "line foo3 and more words\n" 40000 str_repeat "G?foo3\rnnnnnnnnnnnnnnnnnnnnnnnn" "6x50" lev
    out "39975:6" assert-contains
end

test "buffers: :bd, Ctrl-^, :e #, :e again, the cursor kept; :r, :!, :g, :v, :sort, :normal, @:"
    "d" scratch-path mkdir_p ignore "d/b.txt" "bee\n1\n2\n" write-scratch 2drop
    "d/a.txt" "ay\n" ":e d/b.txt\r\n:bd\r\n:ls\r" "6x60" lev last-row "1% d/a.txt" assert-str=
    "d/a.txt" "ay\n" "ix\e:bd\r" "6x60" lev last-row "no write since last change in d/a.txt (add ! to override)" assert-str=
    "d/a.txt" "ay\n" ":e d/b.txt\r\nx:w\r" "6x60" lev "d/a.txt" read-scratch "y\n" assert-str=
    "d/a.txt" "ay\n" ":e d/b.txt\r\n:e #\r\nx:w\r" "6x60" lev "d/a.txt" read-scratch "y\n" assert-str=
    "d/a.txt" "ay\n" ":e d/b.txt\r\nG:e #\r\n:e #\r" "6x60" lev out "3:1" assert-contains
    "d/a.txt" "ay\n" "x:e\r" "6x60" lev last-row "no write since last change (:e! drops the changes)" assert-str=
    # (:r FILE, :r !CMD, :%!filter, :g, :v, :sort, :normal, @:)
    "a\nb\n" ":r d/b.txt\r" "a\nbee\n1\n2\nb\n" edits
    "a\nb\n" ":r !echo hi\r" "a\nhi\nb\n" edits
    "c\nb\na\nz\n" ":1,3!sort\r" "a\nb\nc\nz\n" edits
    "a\n" ":%!false\r" "a\n" edits
    "a1\nb\na2\nc\n" ":g/a/d\r" "b\nc\n" edits
    "a1\nb\na2\nc\n" ":v/a/d\r" "a1\na2\n" edits
    "a1\nb\na2\nc\n" ":g/a/normal Ax\r" "a1x\nb\na2x\nc\n" edits
    "c\nb\na\nb\n" ":sort! u\r" "c\nb\na\n" edits
    "x10\nx9\n-3\nq\n" ":sort n\r" "q\n-3\nx9\nx10\n" edits
    "b\nA\na\nB\n" ":sort i\r" "A\na\nb\nB\n" edits
    "a\nb\nc\n" ":%norm I<<\r" "<<a\n<<b\n<<c\n" edits
    "a\nb\nd\n" ":s/$/!/\r\nj@:j@@" "a!\nb!\nd!\n" edits
    # (the history keeps its lines)
    "e.txt" "a\n" ":set ts=3 ts?\r\n:set sw=2\r\n:^[[A^[[A\r" "6x40" lev last-row "tabstop=3" assert-str=
end

test "vim's : commands on lines: :y :pu :m :t :j :le :ri :ce :retab :d x :="
    "a\nb\nc\nd\n" ":2y\r:pu\r" "a\nb\nb\nc\nd\n" edits
    "a\nb\nc\nd\n" ":2,3y x\r:$pu x\r:1pu!\r" "b\nc\na\nb\nc\nd\nb\nc\n" edits
    "a\nb\nc\nd\n" "jyy:0put\r" "b\na\nb\nc\nd\n" edits
    "a\nb\nc\nd\n" ":2,3d q 1\r\"qp" "a\nb\nd\nc\n" edits
    "a\nb\nc\nd\n" ":1m$\r" "b\nc\nd\na\n" edits
    "a\nb\nc\nd\n" ":3,4m0\r" "c\nd\na\nb\n" edits
    "a\nb\nc\nd\n" ":m+1\r" "b\na\nc\nd\n" edits
    "a\nb\nc\nd\n" "j:m-2\rx" "\na\nc\nd\n" edits
    "a\nb\nc\nd" ":m0\r:$\r:m0\r" "d\na\nb\nc\n" edits
    "a\nb\nc\nd\n" ":1,2t.\r:t0\r" "b\na\na\nb\nb\nc\nd\n" edits
    "a\nb\nc\nd\n" ":co$\r" "a\nb\nc\nd\na\n" edits
    "e.txt" "a\nb\nc\nd\n" ":2,3m2\r" "6x60" lev last-row "the lines cannot go inside themselves" assert-str=
    "a\n  b\nc\nd\n" ":j\r" "a b\nc\nd\n" edits
    "a\n  b\nc\nd\n" ":1,3j!\r" "a  bc\nd\n" edits
    "a\n  b\nc\nd\n" ":2j 3\r" "a\n  b c d\n" edits
    "hello\n  world  \nx\n" ":set et\r:%ri 20\r" "               hello\n               world  \n                   x\n" edits
    "hello\nx\n" ":set et\r:%ce 20\r" "       hello\n         x\n" edits
    "   hello\n\tworld\n" ":%le 2\r" "  hello\n  world\n" edits
    "   hello\n\tworld\n" ":%le\r" "hello\nworld\n" edits
    "\ta\tb\n        c\n" ":set et\r:retab\r" "        a       b\n        c\n" edits
    "\ta\tb\n        c\n    d\n" ":set noet\r:retab!\r" "\ta\tb\n\tc\n    d\n" edits
    "\ta\tb\n" ":set noet ts=8\r:retab 4\r" "\t\ta\t\tb\n" edits
    "e.txt" "a\n" ":set noet ts=8\r:retab 4\r:set ts?\r" "6x40" lev last-row "tabstop=4" assert-str=
    "e.txt" "a\nb\nc\n" ":=\r" "6x40" lev last-row "3" assert-str=
    "e.txt" "a\nb\nc\n" "j:.=\r" "6x40" lev last-row "2" assert-str=
end

test "vim's : commands: marks, registers, jumps, undo, files, buffers, windows"
    # marks: :k :mark :marks :delmarks
    "a\nb\nc\n" ":2ka\r:1\r:'ad\r" "a\nc\n" edits
    "a\nb\nc\n" ":3mark b\r'bx" "a\nb\n\n" edits
    "e.txt" "hello\n  world\nthird\n" ":2ka\r:3mark b\r:marks\r" "12x60" lev
    out " a      2    0 world" assert-contains out " b      3    0 third" assert-contains
    "e.txt" "hello\n  world\nthird\n" ":2ka\r:3mark b\r:delm a\r:marks\r" "12x60" lev
    out " a      2" assert-not-contains out " b      3" assert-contains
    "e.txt" "hello\nworld\n" ":2ka\r:delm!\r:marks\r" "6x60" lev last-row "no marks set" assert-str=
    # :registers, :jumps
    "e.txt" "hello\nworld\n" "\"ayyjyy:reg\r" "12x60" lev
    out "Type Name Content" assert-contains out "  l  \"a   hello^J" assert-contains out "  c  \":   reg" assert-contains
    "e.txt" "hello\nworld\n" ":di a\r" "12x60" lev last-row "the registers are empty" assert-str=
    "e.txt" "hello\n  world\nthird\n" "Gggj:ju\r" "12x60" lev
    out "    2    1    0 hello" assert-contains out "    1    3    0 third" assert-contains out ">  " assert-contains
    # :undo :redo
    "abc\n" "xxx:u\r" "c\n" edits
    "abc\n" "xxx:u\r:u\r:red\r" "c\n" edits
    "abc\n" "xxx:undo 1\r" "bc\n" edits
    # files: :up :sav :f :w FILE (a part) :w >> :w !CMD :cd :pwd
    "abc\n" "x:up\r" "bc\n" edits
    "e.txt" "abc\nd\n" "x:sav s1.txt\r:f\r" "6x40" lev last-row "\"s1.txt\" 2 lines" assert-str=
    "s1.txt" read-scratch "bc\nd\n" assert-str= "e.txt" read-scratch "abc\nd\n" assert-str=
    "e.txt" "abc\nd\n" ":f s2.txt\r:w\r" "6x40" lev "s2.txt" read-scratch "abc\nd\n" assert-str=
    "e.txt" "abc\nd\n" ":2w p.txt\r:w >> p.txt\r" "6x40" lev "p.txt" read-scratch "d\nabc\nd\n" assert-str=
    "e.txt" "abc\nd\n" ":2w\r" "6x60" lev last-row "a part of the buffer: :w! writes it over its file" assert-str=
    "e.txt" "abc\nd\n" ":w !wc -l\r" "6x40" lev last-row "2" assert-str=
    "d" scratch-path mkdir_p ignore
    "e.txt" "abc\n" ":cd d\r:pwd\r" "6x300" lev last-row "/d" assert-ends-with
    "e.txt" "abc\n" ":cd d\rx:w\r" "6x60" lev
    "e.txt" read-scratch "bc\n" assert-str=
    "e.txt" "abc\n" ":cd d\r:cd -\r:ls\r" "6x60" lev last-row "1% e.txt" assert-str=
    # buffers: :bf :bl :b# :ene :bw
    "e.txt" "abc\n" ":e o.txt\r:bf\r:ls\r" "6x60" lev last-row "1% e.txt  2# o.txt" assert-str=
    "e.txt" "abc\n" ":e o.txt\r:bf\r:bl\r:b#\r:ls\r" "6x60" lev last-row "1% e.txt  2# o.txt" assert-str=
    "e.txt" "abc\n" "x:ene\r" "6x60" lev last-row "no write since last change (add ! to override)" assert-str=
    "e.txt" "abc\n" ":ene\r:bw 1\r:ls\r" "6x60" lev last-row "1% [No Name]" assert-str=
    # windows: :new :vnew :sview :hide :wincmd :windo :bufdo :tabdo :cwindow
    "e.txt" "abc\n" ":new\r:vnew\r:ls\r" "12x60" lev last-row "1  e.txt  2  [No Name]  3% [No Name]" assert-str=
    "e.txt" "abc\n" ":sv e.txt\rx:w\r" "12x60" lev last-row "opened read-only (-R): :w! writes it" assert-str=
    "e.txt" "abc\n" ":sp\r:hide\rx:w\r" "8x60" lev out " e.txt   " assert-contains "e.txt" read-scratch "bc\n" assert-str=
    "abc\n" ":sp\r:wincmd j\rx:wincmd k\r:wincmd c\r" "bc\n" edits
    "g.txt" "one\n" write-scratch 2drop
    "e.txt" "abc\n" ":sp g.txt\r:windo normal IX\r:wa\r" "8x60" lev
    "e.txt" read-scratch "Xabc\n" assert-str= "g.txt" read-scratch "Xone\n" assert-str=
    "g.txt" "one\n" write-scratch 2drop
    "e.txt" "abc\n" ":e g.txt\r:bufdo normal Ay\r:wa\r" "8x60" lev
    "e.txt" read-scratch "abcy\n" assert-str= "g.txt" read-scratch "oney\n" assert-str=
    "g.txt" "one\n" write-scratch 2drop
    "e.txt" "abc\n" ":tabnew g.txt\r:tabdo normal Iz\r:wa\r" "8x60" lev
    "e.txt" read-scratch "zabc\n" assert-str= "g.txt" read-scratch "zone\n" assert-str=
    "e.txt" "abc\n" ":grep abc e.txt\r:cclose\r:cw\r" "12x60" lev out "[Quickfix List]" assert-contains
    # (a name and its argument at once: :b2, :m0, :ka; one lev does not know)
    "a\nb\n" ":2\r:m0\r" "b\na\n" edits
    "e.txt" "abc\n" ":sortx\r" "6x40" lev last-row "not a command: sortx" assert-str=
end

test "vim's : commands: maps (:map :nmap :noremap :imap :cmap :omap :xmap, :unmap, :mapclear)"
    "abc def\nxyz\n" ":nmap Q dd\rQ" "xyz\n" edits
    # (a map's keys mapped again, but a nore map's)
    "abc def\nxyz\n" ":nnoremap x dd\r:nmap Q x\rQ" "xyz\n" edits
    "abc def\nxyz\n" ":nnoremap Q x\r:nnoremap x dd\rQ" "bc def\nxyz\n" edits
    "abc def\nxyz\n" ":nnoremap j k\r:nnoremap k j\rkx" "abc def\nyz\n" edits
    # (<Leader>, keys that start a map and turn out not to be one)
    "abc def\nxyz\n" ":nmap <leader>w wD\r\\w" "abc \nxyz\n" edits
    # (Alt and a key: the map's, else Esc and the key)
    "abc def\nxyz\n" ":nmap <M-h> x\r\eh\el\eh" "b def\nxyz\n" edits
    "abc def\nxyz\n" ":nmap <M-h>g dd\rl\ex\ehg" "xyz\n" edits
    "abc def\nxyz\n" ":nmap gx wD\rggdw" "def\nxyz\n" edits
    "abc def\nxyz\n" ":nmap gx wD\rjgg$x" "abc de\nxyz\n" edits
    # insert mode, the command line, after an operator, visual mode
    "abc def\nxyz\n" ":imap jk <Esc>\riXjjkx" "Xabc def\nxyz\n" edits
    "abc def\nxyz\n" ":inoremap jk <Esc>\rAjkjx" "abc def\nxy\n" edits
    "abc def\nxyz\n" ":cnoremap <C-a> <Home>\r:s/$/x/^A2\r" "abc def\nxyzx\n" edits
    "abc def\nxyz\n" ":onoremap p iw\rdp" " def\nxyz\n" edits
    "abc def\nxyz\n" ":xnoremap Q d\rvlQ" "c def\nxyz\n" edits
    "abc def\nxyz\n" ":nnoremap x <Nop>\rx" "abc def\nxyz\n" edits
    "abc\nd\n" ":nnoremap x dd\r:normal x\r" "d\n" edits
    "abc\nd\n" ":nnoremap x dd\r:normal! x\r" "bc\nd\n" edits
    # . and u: the keys that made the map
    "abc def\nxyz\n" ":nnoremap <silent> Q A!<Esc>\rQj." "abc def!\nxyz!\n" edits
    "abc def\nxyz\n" ":nmap Q :s/a/b/<CR>\rQu" "abc def\nxyz\n" edits
    # (its own keys first: not mapped again; maps that type each other stop)
    "abc def\nxyz\n" ":nmap a ab\ra-\e" "ab-bc def\nxyz\n" edits
    "e.txt" "abc\n" ":nmap Q W\r:nmap W Q\rQ" "6x60" lev last-row "maps nested too deep (a map that types its own keys?)" assert-str=
    # listed, taken away
    "e.txt" "abc\n" ":nmap <silent> Q dd\r:vnoremap <C-x> d\r:imap jk <Esc>\r:map\r" "10x60" lev
    out "n  Q             dd" assert-contains out "v  <C-x>       * d" assert-contains out "jk" assert-not-contains
    "e.txt" "abc\n" ":map! jk <Esc>\r:imap\r" "6x60" lev last-row "i  jk            <Esc>" assert-str=
    "abc def\nxyz\n" ":nmap Q dd\r:nunmap Q\rQ" "abc def\nxyz\n" edits
    "e.txt" "abc\n" ":nmap Q dd\r:mapclear\r:map\r" "6x60" lev last-row "no maps" assert-str=
    "e.txt" "abc\n" ":unmap Q\r" "6x60" lev last-row "no such map: Q" assert-str=
end

test "counts on i a o, gi, ge, '', Ctrl-E, * on the next word, Ctrl-R, : completion, read-only lists, :q and :qa"
    "ab\n" "3ax\e" "axxxb\n" edits
    "a\n" "3ofoo\e" "a\nfoo\nfoo\nfoo\n" edits
    "a b\n" "3ix\ew." "xxxa xxxb\n" edits
    "abc\nd\n" "Ax\ejgiy\e" "abcxy\nd\n" edits
    "abc def\n" "$gex" "ab def\n" edits
    "a.b c\n" "$gEx" "a. c\n" edits
    "  foo x\n" "0*x" "  oo x\n" edits
    "a\nb\nc\nd\n" "G''x" "\nb\nc\nd\n" edits
    "foo bar\n" "yiwA ^R\"\e" "foo bar foo\n" edits
    "foo bar\nfoo\n" ":s/^R^W/X/\r" "X bar\nfoo\n" edits
    "e.txt" "1\n2\n3\n4\n5\n6\n7\n8\n9\n" "^E^E" "6x40" lev out " 3 3" assert-starts-with
    # (completion on the : line: names, files, options)
    "d" scratch-path mkdir_p ignore "d/b.txt" "bee\n" write-scratch 2drop
    "e.txt" "x\n" ":tabne\t" "6x40" lev last-row ":tabnew" assert-str=
    "e.txt" "x\n" ":e d/b.t\t" "6x40" lev last-row ":e d/b.txt" assert-str=
    "e.txt" "x\n" ":set nonu\t" "6x40" lev last-row ":set nonumber" assert-str=
    # (the quickfix list, the help, a listing: not changed)
    "q1.txt" "one\nfoo\nfoo\n" ":grep foo q1.txt\r\n:copen\r\n^Wjdd" "12x60" lev
    last-row "the buffer cannot be changed" assert-str= out "q1.txt:2:1: foo" assert-contains
    "q1.txt" "one\nfoo\nfoo\n" ":grep foo q1.txt\r\n:cn\r\n:cn\r" "12x60" lev last-row "no entry after the last" assert-str=
    "e.txt" "x\n" "x:qa\r" "6x60" lev last-row "no write since last change in e.txt (:wa, or :qa!)" assert-str=
    # (a jump into a closed fold opens it)
    "e.txt" "1\n2\nthree\n4\n5\n" ":2,3fold\r\ngg/three\r" "9x40" lev out " 3 three" assert-contains
end

test "CRLF files, a file changed on disk, recovery copies, a script's fault"
    "a\r\nb\r\n" "Ax^[" "ax\r\nb\r\n" edits
    "a\r\nb\n" "Ax^[" "a\rx\nb\n" edits
    "e.txt" "a\r\n" "x" "6x40" lev out "[+] [dos]" assert-contains
    # (written by something else since it was read: :w refused, :w! writes)
    "e.txt" "one\n" "x:1!sh -c 'echo new > e.txt; cat'\r\n:w\r" "6x90" lev
    last-row "the file changed on disk since it was read: e.txt" assert-starts-with
    "e.txt" read-scratch "new\n" assert-str=
    "e.txt" "one\n" "x:1!sh -c 'echo new > e.txt; cat'\r\n:w!\r" "6x90" lev
    "e.txt" read-scratch "ne\n" assert-str=
    # (a buffer shown again with no changes: read again)
    "e.txt" "one\n" ":open\r\n:1!sh -c 'echo new > e.txt; cat'\r\nu:b 1\r" "6x90" lev
    last-row "read again (it changed on disk): e.txt" assert-str= out " 1 new" assert-contains
    # (a recovery copy left: said, taken, dropped; one with the file's text removed)
    "r.txt" "orig\n" "Achanged^[:l2 rec-all g_rec_keep 1 !\r" "6x90" lev
    "r.txt" "orig\n" "" "6x90" lev last-row "r.txt has a recovery copy (:recover takes it, :recover! drops it)" assert-str=
    "r.txt" "orig\n" ":recover\r" "6x90" lev out " 1 origchanged" assert-contains
    "r.txt" "orig\n" ":recover\r\nu:recover!\r" "6x90" lev last-row "the recovery copy dropped" assert-str=
    "r.txt" "orig\n" "" "6x90" lev last-row "" assert-str=
    "r.txt" "orig\n" "Ax^[:l2 rec-all g_rec_keep 1 !\r" "6x90" lev
    "r.txt" "origx\n" "" "6x90" lev last-row "" assert-str=
    # (a script's fault stops the script, not lev)
    "e.txt" "a\n" ":l2 1 0 /\r\n:l2 0 @\r" "6x60" lev last-row "script: it faulted: SIGSEGV" assert-str=
    "e.txt" "a\n" ":l2 1 and-if 5 end 0 or-if 7 end\r" "6x60" lev last-row "[5 7]" assert-str=
    "e.txt" "a\n" ":l2 word ff ff end\r\n:l2 ff\r\n:l2 1 0 /\r" "6x60" lev last-row "script: it faulted: SIGFPE" assert-str=
end

# lev on c.txt, its recovery copies removed first: the keys end with a
# script that sets g_script_depth to 0, which makes its fault the editor's.
[*, text:ptr, text_len:int, keys:ptr | keys_len:int] -> [*]
word crash-run
    "\r" str_cat
    let ta tn ka kn in
        "rm -rf state/lev/recover" sh
        "c.txt" ta tn ka kn "6x40" lev-run
    end
end

# The text of c.txt's recovery copy ("" for none); err and code are its
# reading's after it.
[*] -> [*, addr:ptr | len:int]
word recovered "tail -n +3 state/lev/recover/*c.txt.lev 2>/dev/null" sh out end

test "a crash: lev ends at once by the signal, the changes written and where they are said"
    # (one fault; the changes, each buffer's; none)
    "one\n" "Ax^[:l2 0 g_script_depth! 0 @" crash-run
    code 139 assert= err "lev: crashed (SIGSEGV)\n  c.txt: its changes are in " assert-starts-with
    err " (:recover takes them back)\n" assert-contains recovered "onex\n" assert-str=
    "one\n" ":l2 0 g_script_depth! 1 0 /" crash-run
    code 136 assert= err "lev: crashed (SIGFPE); there were no unsaved changes\n" assert-str=
    # (a kill, whose instruction does not fault again)
    "one\n" "Ax^[:l2 0 g_script_depth! getpid 11 kill drop" crash-run code 139 assert= recovered "onex\n" assert-str=
    # (in the heap's own code, its lock held; the heap damaged)
    "one\n" "Ax^[:l2 0 g_script_depth! 12345 hfree" crash-run code 139 assert= recovered "onex\n" assert-str=
    "one\n" "Ax^[:l2 0 g_script_depth! h_state 64 255 memset 0 @" crash-run code 139 assert= recovered "onex\n" assert-str=
    # (a buffer damaged, a second fault: the others' changes are written; the buffers' list damaged)
    "one\n" "Ax^[:l2 tb_new buf-new 1 Buf.tb! 0 g_script_depth! 0 @" crash-run
    code 139 assert= err "\n  a buffer could not be written\n" assert-contains recovered "onex\n" assert-str=
    "one\n" "Ax^[:l2 0 g_script_depth! 1 g_bufs! 0 @" crash-run code 139 assert= err "lev: crashed (SIGSEGV)" assert-starts-with
    # (an overflow of a stack, by lev's own code: it says which)
    "one\n" "Ax^[:l2 word ff begin 1 again end\r\n:l2 0 g_script_depth! ff" crash-run
    code 139 assert= err "lev: crashed (data stack overflow)\n  c.txt: its changes are in " assert-starts-with recovered "onex\n" assert-str=
    "one\n" "Ax^[:l2 word ff begin 1 >r again end\r\n:l2 0 g_script_depth! ff" crash-run
    code 139 assert= err "lev: crashed (return stack overflow)\n  c.txt: its changes are in " assert-starts-with recovered "onex\n" assert-str=
    "one\n" "Ax^[:l2 word ff ff 1 end\r\n:l2 0 g_script_depth! ff" crash-run
    code 139 assert= err "lev: crashed (native stack overflow)\n  c.txt: its changes are in " assert-starts-with recovered "onex\n" assert-str=
    # (in a script: its error, and lev goes on)
    "one\n" "Ax^[:l2 word ff begin 1 again end\r\n:l2 ff" crash-run code 0 assert= last-row "script: it faulted: data stack overflow" assert-str= out " 1 onex" assert-contains
    # (the same fault in a script: its error, and the heap still works)
    "one\n" ":l2 12345 hfree\r\nAx^[:w" crash-run code 0 assert= "c.txt" read-scratch "onex\n" assert-str=
end

test "a crash: no file, no state directory, one that cannot be written, a stderr that is closed or takes nothing"
    lev-cmd "--screen" cmd_arg "6x40" cmd_arg "--keys" cmd_arg "ix^[:l2 0 g_script_depth! 0 @\r" ctl-keys cmd_arg
    "L2_ROOT" root cmd_env "XDG_STATE_HOME" "state" scratch-path cmd_env scratch cmd_cwd run
    code 139 assert= err "\n  [No Name] (it has no file): its changes are in " assert-contains
    lev-cmd "--screen" cmd_arg "6x40" cmd_arg "--keys" cmd_arg "ix^[:l2 0 g_script_depth! 0 @\r" ctl-keys cmd_arg
    "L2_ROOT" root cmd_env "XDG_STATE_HOME" cmd_unset_env "HOME" cmd_unset_env scratch cmd_cwd run
    code 139 assert= err "its changes are lost (no state directory: HOME is not set)" assert-contains
    lev-cmd "--screen" cmd_arg "6x40" cmd_arg "--keys" cmd_arg "ix^[:l2 0 g_script_depth! 0 @\r" ctl-keys cmd_arg
    "L2_ROOT" root cmd_env "XDG_STATE_HOME" "/dev/null" cmd_env scratch cmd_cwd run
    code 139 assert= err "its changes are lost, cannot write /dev/null/lev/recover/crash-" assert-contains
    # (a pipe no one reads, full; then its other end closed)
    2 for closed in
        "rm -rf state/lev/recover" sh "c.txt" "one\n" write-scratch 2drop
        lev-cmd "--screen" cmd_arg "6x40" cmd_arg "--keys" cmd_arg "Ax^[:l2 0 g_script_depth! 0 @\r" ctl-keys cmd_arg
        "c.txt" cmd_arg "L2_ROOT" root cmd_env "XDG_STATE_HOME" "state" scratch-path cmd_env scratch cmd_cwd
        open_pipe 0 assert=
        let cmd r w in
            closed if r close ignore else
                w F_SETFL O_NONBLOCK syscall.fcntl drop
                4096 alloc
                let buf in while w buf 4096 syscall.write 0 > do end buf 4096 free end
                w F_SETFL 0 syscall.fcntl drop
            end
            monotonic_ns cmd -1 w w cmd_spawn_fds 0 assert=
            let t0 pid in
                cmd pid cmd_wait_status exit_code 139 assert=
                # (CRASH_MS, 8 s, not waited for)
                monotonic_ns t0 - 7000000000 assert<
            end
            w close ignore closed not if r close ignore end
            cmd cmd_free
        end
        recovered "onex\n" assert-str=
    end
end

test "arguments: -o -O -p, +N, +, +/PAT, -c, +CMD, -R, --, a bad option; narrow status lines; sessions"
    "b.txt" "bee\n" write-scratch 2drop "c.txt" "cee\n" write-scratch 2drop
    # (the files in their order: b.txt c.txt e.txt)
    "e.txt" "a\n" "" "14x40" "-o b.txt c.txt" lev-args out " 1 bee" assert-starts-with
    out "\n 1 cee" assert-contains out "\n 1 a" assert-contains
    "e.txt" "a\n" "" "6x60" "-O b.txt" lev-args out " 1 bee" assert-starts-with out "│ 1 a" assert-contains
    "e.txt" "a\n" "" "6x60" "-p b.txt c.txt" lev-args out " 1 b.txt   2 c.txt   3 e.txt" assert-starts-with
    "e.txt" "1\n2\nfoo\n4\n" "" "6x40" "+" lev-args out "4:1" assert-contains
    "e.txt" "1\n2\nfoo\n4\n" "" "6x40" "+2" lev-args out "2:1" assert-contains
    "e.txt" "1\n2\nfoo\n4\n" "" "6x40" "+/foo" lev-args out "3:1" assert-contains
    "e.txt" "1\n2\n" ":w\r" "6x40" "-c 2d" lev-args "e.txt" read-scratch "1\n" assert-str=
    "e.txt" "1\n2\n" ":w\r" "6x40" "+1d" lev-args "e.txt" read-scratch "2\n" assert-str=
    "e.txt" "1\n" "x:w\r" "6x40" "-R" lev-args last-row "opened read-only (-R): :w! writes it" assert-str=
    out "[+] [RO]" assert-contains "e.txt" read-scratch "1\n" assert-str=
    "e.txt" "1\n" "x:w!\r" "6x40" "-R" lev-args "e.txt" read-scratch "\n" assert-str=
    "e.txt" "1\n" "" "6x40" "-- -o" lev-args out " -o " assert-contains
    lev-cmd "-x" cmd_arg "e.txt" cmd_arg dup cmd_capture
    let cmd oa on ea en code in
        code 2 assert= ea en "lev: unknown option -x (lev --help)" assert-contains
        cmd cmd_free oa on str_free ea en str_free
    end
    # (a window too narrow for all: its marks, the end of the name)
    "a-long-file-name.txt" "1\n" "x^Wv^Wv" "6x30" lev out " [+]  │ [+]   │ …name.txt [+]" assert-contains
    # (a session: the help's window left out, folds kept)
    "e.txt" "1\n2\n3\n" ":sp b.txt\r\n:vs\r\n:help\r\n^Wj:2,3fold\r\n:mksession! s.sl\r" "20x60" lev
    "s.sl" read-scratch "\"e.txt\" 1 2 1 ses-fold" assert-contains
    "e.txt" "1\n2\n3\n" "" "20x60" "-S s.sl" lev-args out "+-- 2 lines: 2" assert-contains out "[help]" assert-not-contains
end

test "registers, marks, macros"
    text3 "\"ayyj\"ap" "hello world\nsecond line\nhello world\n  third\n" edits
    text3 "\"ayyjyy\"aP" "hello world\nhello world\nsecond line\n  third\n" edits
    text3 "ma$`ax" "ello world\nsecond line\n  third\n" edits
    text3 "jjma gg'ax" "hello world\nsecond line\n  hird\n" edits
    text3 "qaxjq@a" "ello world\necond line\n  third\n" edits
    text3 "qaxjq2@a" "ello world\necond line\n third\n" edits
    text3 "qaxjq@a@@" "ello world\necond line\n third\n" edits
    # (a macro that calls itself: until a motion cannot move; one with
    # none: stopped at 100 deep, not crashed)
    "1\n2\n3\n" "qaqqaA!\ej@aq@a" "1!\n2!\n3!\n" edits
    "e.txt" "1\n" "qaqqaA!\e@aq@a" "6x40" lev last-row "macros nested too deep" assert-str=
    # (the jump list: Ctrl-O back, Tab forward; its places follow the edits)
    "a\nb\nc\nd\n" "G^Ox" "\nb\nc\nd\n" edits
    "a\nb\nc\nd\n" "G^O\tx" "a\nb\nc\n\n" edits
    "a\nb\nc\nd\n" "Ggg^O^Ox" "\nb\nc\nd\n" edits
    "a\nb\nc\nd\n" "3Gggdd^Ox" "b\n\nd\n" edits
    "a\nb\nc\nd\n" "/c\r^Ox" "\nb\nc\nd\n" edits
    "a\nb\nc\nd\n" ":3\r^Ox" "\nb\nc\nd\n" edits
end

test "search, substitute and other commands"
    text3 "/sec\rx" "hello world\necond line\n  third\n" edits
    text3 "/o\rnx" "hello wrld\nsecond line\n  third\n" edits
    text3 "G?o\rx" "hello world\nsecnd line\n  third\n" edits
    text3 "?o\rx" "hello world\nsecnd line\n  third\n" edits
    text3 "*x" "ello world\nsecond line\n  third\n" edits
    text3 "d/th\r" "third\n" edits
    text3 ":%s/o/0/g\r" "hell0 w0rld\nsec0nd line\n  third\n" edits
    text3 ":s/o/0/\r" "hell0 world\nsecond line\n  third\n" edits
    text3 ":2,3s/i/I/\r" "hello world\nsecond lIne\n  thIrd\n" edits
    text3 ":%s/\\(\\w\\+\\) \\(\\w\\+\\)/\\2 \\1/\r" "world hello\nline second\n  third\n" edits
    text3 ":%s/\\v(\\w+) (\\w+)/\\2 \\1/\r" "world hello\nline second\n  third\n" edits
    text3 ":2d\r" "hello world\n  third\n" edits
    text3 ":%d\r" "" edits
    text3 ":3\rx" "hello world\nsecond line\n  hird\n" edits
    text3 "3Gx" "hello world\nsecond line\n  hird\n" edits
    text3 ":2,3>\r" "hello world\n    second line\n      third\n" edits
    text3 ":3<\r" "hello world\nsecond line\nthird\n" edits
end

# The keys, then :l2 code that shows the attribute of the screen's cell
# at row, col as the message (a new string).
[*, keys:ptr, keys_len:int, row:int | col:int] -> [*, addr:ptr | len:int]
word cell-attr-keys
    let ka kn r c in
        64 strbuf_new ka kn strbuf_append ":l2 draw g_scr @ " strbuf_append r strbuf_append_int
        32 strbuf_append_char c strbuf_append_int " tui_cell nip puti\r" strbuf_append strbuf_detach
    end
end

test "search: the matches highlighted, :noh, incsearch"
    # (a match's cells black on yellow: tui.sl's attribute 524544; "world"
    # is at column 9, after the numbers)
    "e.txt" text3 "/wor\r" 0 9 cell-attr-keys "6x40" lev last-row "524544" assert-str=
    "e.txt" text3 "/wor\r" 0 3 cell-attr-keys "6x40" lev last-row "0" assert-str=
    "e.txt" text3 "/wor\r:noh\r" 0 9 cell-attr-keys "6x40" lev last-row "0" assert-str=
    "e.txt" text3 "/wor\r:noh\rn" 0 9 cell-attr-keys "6x40" lev last-row "524544" assert-str=
    "e.txt" text3 ":set nohls\r/wor\r" 0 9 cell-attr-keys "6x40" lev last-row "0" assert-str=
    # (while / is typed: the matches of what is typed so far, the cursor
    # at the next; Esc puts it back)
    "e.txt" text3 "/thi" "6x40" lev out "3:3" assert-contains
    "e.txt" text3 "/thi\e\n:l2 cpos puti\r" "6x40" lev last-row "0" assert-str=
    "e.txt" text3 ":set nois\r/thi" "6x40" lev out "1:1" assert-contains
    # (an operator's motion from where the search began)
    text3 "jd/th\r" "hello world\nthird\n" edits
end

test "insert mode: indentation, Tab, Backspace, words"
    "    a\n" "A\rb\e" "    a\n    b\n" edits
    "    a\n" "o^Hx\e" "    a\nx\n" edits
    "    a\n" "o^H^Hx\e" "    ax\n" edits
    "    a\n" ":set noai\rA\rb\e" "    a\nb\n" edits
    "x\n" "A\ty\e" "x   y\n" edits
    "x\n" ":set noet\rA\ty\e" "x\ty\n" edits
    "a\n" "A\r^?b\e" "ab\n" edits
    "a\n" "A\r^?^?b\e" "b\n" edits
    "one two\n" "A^W^Wx\e" "x\n" edits
    "ab\n" "ix\e" "xab\n" edits
    # (an indentation autoindent gave and nothing followed: taken away)
    "    a\n" "o\e" "    a\n\n" edits
    "    a\n" "o\r\rb\e" "    a\n\n\n    b\n" edits
    "    a\n" "ob\e" "    a\n    b\n" edits
end

test "insert mode: completion, the effect of the word typed"
    # (Ctrl-N, Ctrl-P: the words of the buffers that go on what is typed,
    # round through what was typed; Ctrl-E puts that back)
    "alpha alphabet beta\nalpine\n" "Goal^N\e" "alpha alphabet beta\nalpine\nalpha\n" edits
    "alpha alphabet beta\nalpine\n" "Goal^N^N\e" "alpha alphabet beta\nalpine\nalphabet\n" edits
    "alpha alphabet beta\nalpine\n" "Goal^P\e" "alpha alphabet beta\nalpine\nalpine\n" edits
    "alpha alphabet beta\nalpine\n" "Goal^N^N^N^N\e" "alpha alphabet beta\nalpine\nal\n" edits
    "alpha alphabet beta\nalpine\n" "Goal^N^E\e" "alpha alphabet beta\nalpine\nal\n" edits
    "alpha alphabet beta\nalpine\n" "Goal^N x\e" "alpha alphabet beta\nalpine\nalpha x\n" edits
    "e.txt" "alpha\n" "ozz^N" "6x40" lev last-row "no completion" assert-str=
    # (the candidates in a box under the word)
    "e.txt" "alpha alphabet beta\nalpine\n" "oal^N" "12x40" lev out "│alphabet│" assert-contains
    # (an L2 file: the names the analysis knows, and the effect of the
    # word before the cursor)
    "h.sl" "import stdlib.sl\nword main\n    1 2 swa\n" "GA^N\e\n:w\r" "12x60" lev
    "h.sl" read-scratch "    1 2 swap" assert-contains
    "h.sl" "import stdlib.sl\nword main\n    1 2 swap\n" "GA " "12x60" lev
    last-row "swap  [*, b | a] -> [*, a | b]" assert-contains
end

test "the quickfix list: :grep, :cn :cp :cc, its window, gr, :cdiag"
    "q2.txt" "nothing\nfoo two\n" write-scratch 2drop
    "q1.txt" "foo bar\nbaz foo\n" ":grep foo q1.txt q2.txt\r" "16x60" lev
    out "q1.txt:2:5: baz foo" assert-contains
    out "q2.txt:2:1: foo two" assert-contains
    out "[Quickfix List]" assert-contains
    last-row "(1 of 3) foo bar" assert-str=
    "q1.txt" "foo bar\nbaz foo\n" ":grep foo q1.txt q2.txt\r\n:cn 2\r" "16x60" lev
    last-row "(3 of 3) foo two" assert-str=
    out " q2.txt " assert-contains
    "q1.txt" "foo bar\nbaz foo\n" ":grep foo q1.txt q2.txt\r\n:clast\r\n:cp\r" "16x60" lev
    last-row "(2 of 3) baz foo" assert-str=
    "q1.txt" "foo bar\nbaz foo\n" ":grep foo q1.txt q2.txt\r\n:cc 2\r\n:cclose\r" "16x60" lev
    out "[Quickfix List]" assert-not-contains
    out "2:5" assert-contains
    # (Enter on a line of the list's window: to its place, in the window
    # above)
    "q1.txt" "foo bar\nbaz foo\n" ":grep foo q1.txt q2.txt\r\n^Wjjj\r" "16x60" lev
    last-row "(3 of 3) foo two" assert-str=
    "q1.txt" "foo bar\n" ":grep zzz q1.txt\r" "16x60" lev
    last-row "nothing found: grep zzz q1.txt" assert-str=
    # (gr in an L2 file: the name's tokens, &NAME too)
    "m.sl" "import stdlib.sl\nword helper 1 end\nword main\n    helper helper drop &helper drop\nend\n"
    "jw\ngr" "16x70" lev
    out "m.sl:4:25: helper helper drop &helper drop" assert-contains
    last-row "(1 of 4) word helper 1 end" assert-str=
    # (elsewhere, the lines with the word as a whole word, in the buffers)
    "w.txt" "ab abc\nabc\nabc ab\n" "gr" "16x60" lev
    out "w.txt:3:5: abc ab" assert-contains
    out "w.txt:2:" assert-not-contains
    last-row "(1 of 2) ab abc" assert-str=
    "d.sl" "import stdlib.sl\nword main\n    nosuchword\nend\n" ":check\r\n:cdiag\r" "16x70" lev
    last-row "(1 of 1) unknown word 'nosuchword'" assert-str=
end

test "the picker: Ctrl-P and :files, :buffers, pick-from"
    "pk/sub" scratch-path mkdir_p ignore
    "pk/sub/lev_tools.sl" "x\n" write-scratch 2drop
    "pk/levels.txt" "y\n" write-scratch 2drop
    "pk/.hidden/lev.sl" scratch-path path_dir mkdir_p ignore "pk/.hidden/lev.sl" "z\n" write-scratch 2drop
    "pk/a.txt" "a\n" ":l2 \"pk\" chdir ignore\r\n^P" "16x60" lev
    out "files 0/" assert-not-contains
    out "sub/lev_tools.sl" assert-contains
    out ".hidden" assert-not-contains
    # (the letters in order, not side by side; the best first)
    "pk/a.txt" "a\n" ":l2 \"pk\" chdir ignore\r\n^Plvsl" "16x60" lev
    out "files 1/" assert-contains
    out "│  sub/lev_tools.sl" assert-contains
    out "levels.txt" assert-not-contains
    "pk/a.txt" "a\n" ":l2 \"pk\" chdir ignore\r\n^Plev" "16x60" lev
    out "files 2/" assert-contains
    # (Enter opens the one chosen; Down chooses the next; Esc closes)
    "pk/a.txt" "a\n" ":l2 \"pk\" chdir ignore\r\n^Plvsl\r" "16x60" lev
    out " sub/lev_tools.sl " assert-contains
    "pk/a.txt" "a\n" ":l2 \"pk\" chdir ignore\r\n^Pl\e" "16x60" lev
    out "files" assert-not-contains
    "pk/a.txt" "a\n" ":l2 \"pk\" chdir ignore\r\n^Plevx^H^H^H^Hzzz^U\e\n:files\r" "16x60" lev
    out "files 3/3" assert-contains
    "pk/a.txt" "a\n" ":e pk/levels.txt\r\n:buffers\r" "16x60" lev
    out "buffers 2/2" assert-contains
    "pk/a.txt" "a\n" ":e pk/levels.txt\r\n:buffers\ra\r" "16x60" lev
    out " pk/a.txt " assert-contains
    # (a script's list)
    "pk/a.txt" "a\n" ":l2 strlist_new \"one\" str_copy strlist_push \"two\" str_copy strlist_push \"pick\" q( str_copy say-str ) pick-from\r\ntw\r" "16x60" lev
    last-row "two" assert-str=
    # (what is typed may be long)
    "pk/a.txt" "a\n" ":l2 strlist_new \"one of these is a long name to type\" str_copy strlist_push \"two\" str_copy strlist_push \"pick\" q( str_copy say-str ) pick-from\r\none of these is a long name to type\r" "16x60" lev
    last-row "one of these is a long name to type" assert-str=
end

test "completion: the effect above an :asm word, without its registers"
    "a.sl" "import stdlib.sl\n[*, a:int:rax | b:any:rbx] -> [* | c:int:rax]\n:asm plusplus { add rax, rbx } ;\nword main\n    \n    0\nend\n" "5GAplusp\x0e" ctl-keys "14x70" lev
    last-row "plusplus  [*, a:int | b:any] -> [* | c:int]" assert-contains
    "a.sl" "import stdlib.sl\n[*, a:int:rax | b:any:rbx] -> [* | c:int:rax]\n:asm plusplus { add rax, rbx } ;\nword main\n    1 2 plusplus\n    drop 0\nend\n" "5G3wK" "14x70" lev
    out "[*, a:int:rax | b:any:rbx] -> [* | c:int:rax]" assert-contains
end

[*] -> [*, addr:ptr | len:int]
word lines12 "l1\nl2\nl3\nl4\nl5\nl6\nl7\nl8\nl9\nl10\nl11\nl12\n" end

test "folds: zf zF :fold, zo zc za zR zM zd zE, j k dd over them, :folddefs"
    "f.txt" lines12 "jzf2j" "10x50" lev
    out " 2 +-- 3 lines: l2 ---" assert-contains
    out " 5 l5" assert-contains
    out " 3 l3" assert-not-contains
    # (j and k step over a closed fold; the cursor on it in column 1)
    "f.txt" lines12 "jzf2j\nj" "10x50" lev out "5:1" assert-contains
    "f.txt" lines12 "jzf2j\njk" "10x50" lev out "2:1" assert-contains
    "f.txt" lines12 "jzf2j\nzo" "10x50" lev out " 3 l3" assert-contains
    "f.txt" lines12 "jzf2j\nzozc" "10x50" lev out " 3 l3" assert-not-contains
    "f.txt" lines12 "jzf2j\nza" "10x50" lev out " 3 l3" assert-contains
    "f.txt" lines12 "jzf2j\nzaza" "10x50" lev out " 3 l3" assert-not-contains
    "f.txt" lines12 "jzf2j\nzd" "10x50" lev out " 3 l3" assert-contains
    "f.txt" lines12 "jzf2j\nzdzo" "10x50" lev last-row "no fold here" assert-str=
    "f.txt" lines12 "jzF\n3zF" "10x50" lev out "+-- 3 lines: l2" assert-contains
    "f.txt" lines12 ":3,5fold\r" "10x50" lev out " 3 +-- 3 lines: l3" assert-contains
    "f.txt" lines12 "Vjjzf" "10x50" lev out " 1 +-- 3 lines: l1" assert-contains
    # (nested: zR zM all, zE deletes them)
    "f.txt" lines12 ":2,9fold\r\nzo:4,6fold\r\ngg" "12x50" lev
    out " 4 +-- 3 lines: l4" assert-contains out " 3 l3" assert-contains
    "f.txt" lines12 ":2,9fold\r\nzo:4,6fold\r\nzM" "12x50" lev out " 2 +-- 8 lines: l2" assert-contains
    "f.txt" lines12 ":2,9fold\r\nzo:4,6fold\r\nzR" "12x50" lev out " 5 l5" assert-contains
    "f.txt" lines12 ":2,9fold\r\nzo:4,6fold\r\nzEzM" "12x50" lev out " 5 l5" assert-contains
    # (zj zk; dd deletes a closed fold whole; insert mode opens it)
    "f.txt" lines12 ":5,7fold\r\nzRggzj" "10x50" lev out "5:1" assert-contains
    "f.txt" lines12 ":5,7fold\r\nzRGzk" "10x50" lev out "7:1" assert-contains
    "a\nb\nc\nd\n" ":2,3fold\r\ndd" "a\nd\n" edits
    "a\nb\nc\nd\n" ":2,3fold\r\n2dd" "a\n" edits
    "f.txt" lines12 ":2,4fold\r\nix" "10x50" lev out " 2 xl2" assert-contains
    # (a fold moves with the text)
    "f.txt" lines12 ":3,5fold\r\nggOnew\e" "10x50" lev out " 4 +-- 3 lines: l3" assert-contains
    # (G past a fold: the window scrolls by display lines)
    "f.txt" lines12 ":2,9fold\r\nG" "6x50" lev out " 2 +-- 8 lines: l2" assert-contains
    "f.sl" "import stdlib.sl\n\nword two\n    1\n    1 +\nend\nword one 1 end\n:asm nop {\n    nop\n}\n" ":folddefs\r" "12x60" lev
    out " 3 +-- 4 lines: word two" assert-contains
    out " 7 word one 1 end" assert-contains
    out " 8 +-- 3 lines: :asm nop {" assert-contains
    last-row "folded 2 definitions" assert-str=
    "f.sl" "import lang/enum.sl\nenum C r g end\nvariant S\n    case a x:int\n    case b\nend\n" ":folddefs\r" "12x60" lev
    out " 2 enum C r g end" assert-contains
    out " 3 +-- 4 lines: variant S" assert-contains
end

# git with the words of args, in the scratch directory's gr/.
[*, args:ptr | args_len:int] -> [*]
word git-in
    32 split_char
    let sl in
        "git" cmd_new "-c" cmd_arg "user.name=T" cmd_arg "-c" cmd_arg "user.email=t@t" cmd_arg
        "-c" cmd_arg "commit.gpgsign=false" cmd_arg
        sl strlist_len for j in j sl swap strlist_get cmd_arg end
        "gr" scratch-path cmd_cwd run
        sl strlist_free
    end
end

test "git: the gutter's signs, ]c [c, :blame, :gdiff, :git"
    "gr" scratch-path mkdir_p ignore
    "gr/f.txt" "one\ntwo\nthree\nfour\nfive\nsix\n" write-scratch 2drop
    "init -q ." git-in "add f.txt" git-in "commit -q -m first" git-in
    "gr/f.txt" "one\ntwo\nthree\nfour\nfive\nsix\n" "" "10x40" lev
    out "  1 one" assert-contains
    # (a line added, one changed, one deleted after another)
    "gr/f.txt" "one\ntwo\nthree\nfour\nfive\nsix\n" "jjcwTHREE\e\njjdd\nggOzero\e" "10x40" lev
    out "+ 1 zero" assert-contains
    out "~ 4 THREE" assert-contains
    out "_ 5 four" assert-contains
    out "  6 six" assert-contains
    "gr/f.txt" "one\ntwo\nthree\nfour\nfive\nsix\n" "Gdd\nggOz\e" "10x40" lev
    out "‾ 1 z" assert-not-contains out "+ 1 z" assert-contains out "_ 6 five" assert-contains
    "gr/f.txt" "one\ntwo\nthree\nfour\nfive\nsix\n" "dd" "10x40" lev out "‾ 1 two" assert-contains
    # (]c [c from change to change)
    "gr/f.txt" "one\ntwo\nthree\nfour\nfive\nsix\n" "jjcwTHREE\e\nGkdd\ngg]c]c" "10x40" lev out "4:1" assert-contains
    "gr/f.txt" "one\ntwo\nthree\nfour\nfive\nsix\n" "jjcwTHREE\e\nGkdd\nG2[c" "10x40" lev out "3:1" assert-contains
    "gr/f.txt" "one\ntwo\nthree\nfour\nfive\nsix\n" "jjcwTHREE\e\n:set nogit\r" "10x40" lev out " 3 THREE" assert-contains
    "gr/f.txt" "one\ntwo\nthree\nfour\nfive\nsix\n" ":blame\r" "10x40" lev
    out "first" assert-contains out "  T  " assert-contains
    "gr/f.txt" "one\ntwo\nthree\nfour\nfive\nsix\n" "Onew\e\n:blame\r" "10x40" lev out "not committed yet" assert-contains
    "gr/f.txt" "one\ntwo\nthree\nfour\nfive\nsix\n" "jjcwTHREE\e\n:gdiff\r" "14x50" lev
    out "- three" assert-contains out "+ THREE" assert-contains out "[gdiff] f.txt" assert-contains
    "gr/f.txt" "one\ntwo\nthree\nfour\nfive\nsix\n" ":gdiff\r" "14x50" lev last-row "gdiff: no changes" assert-str=
    "gr/new.txt" "x\n" write-scratch 2drop
    "gr/f.txt" "one\ntwo\nthree\nfour\nfive\nsix\n" ":git status --short\r" "14x60" lev
    out "?? new.txt" assert-contains
    # (a file outside git's index: no signs, no column for them)
    "nogit.txt" "a\n" "Ob\e" "6x40" lev out " 1 b" assert-contains
end

test "sessions: :mksession, :source"
    "ses" scratch-path mkdir_p ignore
    "ses/b.txt" lines12 write-scratch 2drop "ses/c.txt" "c1\nc2\nc3\nc4\nc5\nc6\n" write-scratch 2drop
    # (run from ses/: the session's paths from there)
    "ses/a.txt" lines12 ":l2 \"ses\" chdir ignore\r\n9G\n:vs b.txt\r\n7G\n:sp c.txt\r\n5G\n:set sw=7\r\n:mksession!\r" "20x60" lev
    last-row "session written to Session.sl" assert-str=
    "ses/Session.sl" read-scratch
    let ta tn in
        ta tn "\"c.txt\" 4 0 " assert-contains
        ta tn " ses-cols\n" assert-contains
        ta tn " ses-rows\n" assert-contains
        ta tn " sw=7 " assert-contains
    end
    "ses/a.txt" lines12 ":l2 \"ses\" chdir ignore\r\n9G\n:vs b.txt\r\n7G\n:sp c.txt\r\n5G\n:mks\r" "20x60" lev
    last-row "mksession: Session.sl is there (add ! to write over it)" assert-str=
    "ses/a.txt" lines12 ":l2 \"ses\" chdir ignore\r\n9G\n:vs b.txt\r\n7G\n:sp c.txt\r\n5G" "20x60" lev
    out str_copy
    let oa on in
        # (the windows, files, cursors and sizes again: the same screen)
        "ses/a.txt" lines12 ":l2 \"ses\" chdir ignore\r\n:source Session.sl\r\n:l2 \"\" str_copy say-str\r" "20x60" lev
        out oa on assert-str=
        oa on str_free
    end
    "ses/a.txt" lines12 ":l2 \"ses\" chdir ignore\r\n:source Session.sl\r\n:l2 g_sw @ int>str str_copy say-str\r" "20x60" lev
    last-row "7" assert-str=
end

[*] -> [*, addr:ptr | len:int]
word lines50 64 strbuf_new 50 for j in j 1 + swap "line " strbuf_append swap strbuf_append_int 10 strbuf_append_char end strbuf_detach end

test "the mouse: clicks, the wheel, drags (selections, status lines, separators)"
    lines50
    let ta tn in
        # (SGR reports: ESC [ < button ; column ; row M, m when let go; from 1)
        "m.txt" ta tn "\e[<0;8;5M\e[<0;8;5m" "12x40" lev out "5:5" assert-contains
        "m.txt" ta tn "\e[<65;8;5M" "12x40" lev out " 4 line 4" assert-contains out " 3 line 3" assert-not-contains
        "m.txt" ta tn "\e[<65;8;5M\e[<65;8;5M\e[<64;8;5M" "12x40" lev out " 4 line 4\n" assert-contains
        "m.txt" ta tn "\e[<65;8;5M" "12x40" lev out "4:1" assert-contains
        "m.txt" ta tn "\e[<0;6;2M\e[<32;8;4M\e[<0;8;4m" "12x40" lev last-row "-- VISUAL --" assert-str=
        # (a click in another window makes it the current one; a status
        # line and a separator move with a drag)
        "m.txt" ta tn ":sp\r\n\e[<0;5;10M" "14x40" lev out "4:2" assert-contains
        "m.txt" ta tn ":sp\r\n\e[<0;5;6M\e[<32;5;9M\e[<0;5;9m" "14x40" lev
        out 10 split_char
        let rows in rows 8 strlist_get " m.txt" starts_with? assert-true rows strlist_free end
        "m.txt" ta tn ":vs\r\n\e[<0;40;3M\e[<32;30;3M\e[<0;30;3m" "14x80" lev
        out " m.txt              1:1  Top │" assert-contains
        # (:set nomouse: the clicks do nothing)
        "m.txt" ta tn ":set nomouse\r\n\e[<0;8;5M" "12x40" lev out "1:1" assert-contains
        ta tn str_free
    end
    "abcdef\nghijkl\n" "\e[<0;6;2M\e[<32;7;1M\e[<0;7;1m\nd" "abcjkl\n" edits
end

test "tab pages: :tabnew, gt gT, :tabclose, :tabonly, :tabs, the tab line, sessions"
    "tb" scratch-path mkdir_p ignore
    "tb/b.txt" "bee\n" write-scratch 2drop "tb/c.txt" "sea\n" write-scratch 2drop
    "tb/a.txt" "ay\n" ":l2 \"tb\" chdir ignore\r\n:tabnew b.txt\r" "8x50" lev
    out " 1 a.txt   2 b.txt" assert-contains out " 1 bee" assert-contains
    "tb/a.txt" "ay\n" ":l2 \"tb\" chdir ignore\r\n:tabnew b.txt\r\ngt" "8x50" lev out " 1 ay" assert-contains
    "tb/a.txt" "ay\n" ":l2 \"tb\" chdir ignore\r\n:tabnew b.txt\r\n:tabnew c.txt\r\n2gt" "8x50" lev out " 1 bee" assert-contains
    "tb/a.txt" "ay\n" ":l2 \"tb\" chdir ignore\r\n:tabnew b.txt\r\n:tabnew c.txt\r\ngT" "8x50" lev out " 1 bee" assert-contains
    "tb/a.txt" "ay\n" ":l2 \"tb\" chdir ignore\r\n:tabnew b.txt\r\n:tabnew c.txt\r\n:tabfirst\r" "8x50" lev out " 1 ay" assert-contains
    # (each its own windows; :q on a tab page's last window closes it)
    "tb/a.txt" "ay\n" ":l2 \"tb\" chdir ignore\r\n:sp b.txt\r\n:tabnew c.txt\r" "12x50" lev out " a.txt " assert-not-contains
    "tb/a.txt" "ay\n" ":l2 \"tb\" chdir ignore\r\n:sp b.txt\r\n:tabnew c.txt\r\ngt" "12x50" lev out " b.txt " assert-contains
    "tb/a.txt" "ay\n" ":l2 \"tb\" chdir ignore\r\n:tabnew b.txt\r\n:q\r" "8x50" lev
    out "2 b.txt" assert-not-contains out " 1 ay" assert-contains
    "tb/a.txt" "ay\n" ":l2 \"tb\" chdir ignore\r\n:tabnew b.txt\r\n:tabnew c.txt\r\n:tabonly\r" "8x50" lev
    out " 1 sea" assert-contains out "a.txt" assert-not-contains
    "tb/a.txt" "ay\n" ":tabclose\r" "8x50" lev last-row "the last tab page" assert-str=
    "tb/a.txt" "ay\n" ":l2 \"tb\" chdir ignore\r\n:tabnew b.txt\r\n:tabs\r" "12x50" lev out "Tab page 2 (current)" assert-contains
    # (a click on a label goes to its tab page; a change shows +)
    "tb/a.txt" "ay\n" ":l2 \"tb\" chdir ignore\r\n:tabnew b.txt\r\n\e[<0;3;1M" "8x50" lev out " 1 ay" assert-contains
    "tb/a.txt" "ay\n" ":l2 \"tb\" chdir ignore\r\nx\n:tabnew b.txt\r" "8x50" lev out " 1 a.txt +" assert-contains
    # (closing a tab page with more than one window: the others intact)
    "tb/a.txt" "ay\n" ":l2 \"tb\" chdir ignore\r\n:help\r\n:tabnew b.txt\r\n:q\r\n:q\r" "8x50" lev out " ay" assert-contains
    "tb/a.txt" "ay\n" ":l2 \"tb\" chdir ignore\r\n:tabnew b.txt\r\n:help\r\n:tabonly\r" "12x50" lev out "HELP" assert-contains
    "tb/a.txt" "ay\n" ":l2 \"tb\" chdir ignore\r\n:tabnew\r\n:help\r\n:tabnew b.txt\r\n:tabclose\r" "12x50" lev out "HELP" assert-contains
    # (closing a later one stays on the current one)
    "tb/a.txt" "ay\n" ":l2 \"tb\" chdir ignore\r\n:tabnew b.txt\r\n:tabnew c.txt\r\n:tabfirst\r\n:tabclose 3\r" "8x50" lev out " 1 ay" assert-contains
    # (a session has them all)
    "tb/a.txt" "ay\n" ":l2 \"tb\" chdir ignore\r\n:vs b.txt\r\n:tabnew c.txt\r\n:mksession!\r" "8x50" lev
    "tb/a.txt" "ay\n" ":l2 \"tb\" chdir ignore\r\n:source Session.sl\r" "8x50" lev
    out " 1 b.txt   2 c.txt" assert-contains out " 1 sea" assert-contains
end

test "cursors: Ctrl-N, Ctrl-X, Ctrl-P, Ctrl-Down, V Ctrl-N, :mcall, clicks, one change for u"
    # (Ctrl-N: the word, then each next place with it; a command at each)
    "foo bar foo\nfoo baz\n" "^N^N^Ncqux\e" "qux bar qux\nqux baz\n" edits
    "foo bar foo\nfoo baz\n" "^N^N^Xc1\e" "1 bar foo\n1 baz\n" edits
    "foo bar foo\nfoo baz\n" "^N^N^N^PcZ\e" "Z bar Z\nfoo baz\n" edits
    "foo bar foo\nfoo baz\n" "^N^N^Ncqux\e\nu" "foo bar foo\nfoo baz\n" edits
    # (a whole word from normal mode; the selection's text from visual mode)
    "ab abc ab\n" "^N^Nc-\e" "- abc -\n" edits
    "ab abc ab\n" "vl^N^Nc-\e" "- -c -\n" edits
    # (insert mode at each, counts, text objects, .)
    "a1\nb2\nc3\n" "^[[1;5B^[[1;5BAx\e" "a1x\nb2x\nc3x\n" edits
    "a(1)\na(2)\n" "^[[1;5Bf(ci(z\e" "a(z)\na(z)\n" edits
    "ab cd\nab cd\n" "^[[1;5Bwiq\e\n." "ab qqcd\nab qqcd\n" edits
    "abcdef\nabcdef\n" "^[[1;5B2x" "cdef\ncdef\n" edits
    # (insert mode's completion: the main cursor's word at each)
    "alpha alps\nx\ny\n" "j^[[1;5BA al^N^N!\e" "alpha alps\nx alps!\ny alps!\n" edits
    # (each its own unnamed register)
    "x1 y\nx2 y\n" "^[[1;5Byiw$p" "x1 yx1\nx2 yx2\n" edits
    # (V or Ctrl-V then Ctrl-N: one on each line)
    "a1\nb2\nc3\n" "Vjj^NIy\e" "ya1\nyb2\nyc3\n" edits
    "a1\nb2\nc3\n" "l^Vjj^NAy\e" "a1y\nb2y\nc3y\n" edits
    # (:mcall, at each match)
    "k=1\nk=2\n" ":mcall =\r\nr:" "k:1\nk:2\n" edits
    "one two\none two\n" "w:mcall\r\ndw" "one \none \n" edits
    # (Ctrl- or Alt-click: one there, or not)
    "abcdef\nabcdef\n" "^[[<16;7;2M^[[<16;7;2m\nx" "bcdef\nabcef\n" edits
    "abcdef\nabcdef\n" "^[[<16;7;2M^[[<16;7;2m\n^[[<16;7;2M^[[<16;7;2m\nx" "bcdef\nabcdef\n" edits
    # (Esc: one again; :, u run once)
    "a\nb\n" "^[[1;5B\e\nx" "a\n\n" edits
    "a\nb\n" "^[[1;5B:s/$/!/\r" "a\nb!\n" edits
    # (a plain click or drag: one cursor again)
    "abcdef\nabcdef\n" "^[[1;5B^[[<0;9;1M^[[<32;11;1M^[[<0;11;1m\nd" "abcde\nabcdef\n" edits
    # (drawn, counted)
    "e.txt" "a b\na b\n" "^[[1;5B" "6x40" lev last-row "2 cursors" assert-starts-with
    "e.txt" "a b\na b\n" "^[[1;5B\e" "6x40" lev last-row "one cursor again" assert-str=
end

test "the screen: line numbers, the status line, the mode"
    "s.txt" text3 "jw" "6x40" lev
    out " 1 hello world
 2 second line
 3   third
~
 s.txt                         2:8  All

" assert-str=
    "s.txt" text3 "i" "5x40" lev
    out "-- INSERT --" assert-contains
    "s.txt" text3 "V" "5x40" lev
    out "-- VISUAL LINE --" assert-contains
    "s.txt" text3 "dd:set nonu\r" "5x40" lev
    out "second line
  third
~
 s.txt [+]                     1:1  All

" assert-str=
    "s.txt" text3 ":nope\r" "5x40" lev
    out "not a command: nope" assert-contains
    "s.txt" text3 ":q\r" "5x40" lev
    out "" assert-str=
    "s.txt" text3 "x:q\r" "5x40" lev
    out "no write since last change" assert-contains
end

test "windows: split, side by side, moving, closing"
    "b.txt" "b1\nb2\n" "" "4x10" lev
    "s.txt" text3 ":sp b.txt\r" "12x40" lev
    out " 1 b1
 2 b2
~
~
 b.txt                         1:1  All
 1 hello world
 2 second line
 3   third
~
~
 s.txt                         1:1  All

" assert-str=
    "s.txt" text3 ":vs b.txt\r^Wlj" "6x40" lev
    out " 1 b1              │ 1 hello world
 2 b2              │ 2 second line
~                  │ 3   third
~                  │~
 b.txt    1:1  All │ s.txt     2:1  All

" assert-str=
    "s.txt" text3 ":sp\r^Wc:q\r" "6x40" lev
    out "" assert-str=
    "s.txt" text3 ":sp\r:vs\r^Wo" "6x40" lev
    out "│" assert-not-contains
end

test "long lines, tabs, wide characters"
    "w.txt" "\tTab\t|x\n日本語 wide\nLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLEND\n" "" "6x30" lev
    out " 1         Tab     |x
 2 日本語 wide
 3 LLLLLLLLLLLLLLLLLLLLLLLLLLL
~
 w.txt               1:1  All

" assert-str=
    "w.txt" "\tTab\t|x\n日本語 wide\nLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLEND\n" "jj$" "6x30" lev
    out "LLLLLLLLLLLLLLLLLLLLEND" assert-contains
    out " 3:43  All" assert-contains
end

test "an L2 file: drawn highlighted all the way through"
    # (the editor's own source: strings over lines, comments, effects)
    "lev.sl" "tools/lev/main.sl" root-path file_read ignore "G^B^B^Bgg/q( \r" "30x100" lev
    out "lev.sl" assert-contains
end

# A program with a mistake on its fourth line.
[*] -> [*, ptr | int]
word mistake-prog
    "import stdlib.sl\n\n[* | a:any] -> [* | b:any]\nword twice\n    2 * dup\n    drop\nend\n\nword main\n    3 twice nosuchword puti cr 0\nend\n"
end

# The screen's last row (the message row), its spaces at the end cut.
[*] -> [*, addr:ptr | len:int]
word last-row
    out
    let a n in
        n 0 > if a n + 1 - u8@ 10 == if -1 n+! end end
        a n 10 last_index_of_byte
        dup 0 < if drop a n else 1 + a over + n rot - end
        rtrim
    end
end

const BARE "import stdlib.sl\n\nword twice dup + end\n\n# says it\nword say2\n    let text:str n in\n        text puts n puti cr\n    end\nend\nword main 3 twice puti cr \"x\" 4 say2 0 end\n"

test "an L2 file: g[ writes the effect the compiler finds above the word"
    "e.sl" BARE
    "8Gg[:w\r" "14x60" lev last-row "\"e.sl\"" assert-contains
    "e.sl" read-scratch "\n# says it\n[*, text:str | n:int] -> [*]\nword say2\n" assert-contains
    # (on another one of the text not saved, and one that has it; u takes it out)
    "e.sl" BARE "3Gg[" "14x60" lev last-row "[* | int] -> [* | int]" assert-str=
    out "[* | int] -> [* | int]\n" assert-contains
    "e.sl" BARE "3Gg[g[" "14x60" lev last-row "effect: it stands above the word" assert-str=
    "e.sl" BARE "3Gg[u:w\r" "14x60" lev "e.sl" read-scratch "import stdlib.sl\n\nword twice" assert-contains
    "e.sl" BARE "1G:effect\r" "14x60" lev last-row "effect: no word here" assert-str=
end

test "an L2 file: the stack at the cursor, K, gd, :check, ]d, :fmt"
    # (the stack after the token at the cursor, as `l2 stack` follows it)
    "p.sl" mistake-prog "5Gww" "12x60" lev last-row "[any any]" assert-str=
    "p.sl" mistake-prog "5G" "12x60" lev last-row "[a:any 2:int]" assert-str=
    "p.sl" mistake-prog "10Gw" "12x60" lev last-row "[b:any]" assert-str=
    # (an elif's way starts from the stack the if had)
    "q.sl" "import stdlib.sl\n\n[* | a:any] -> [* | b:any]\nword f\n    dup if 1 elif 2 if 3 end\nend\n"
    "5Gwwwwww" "12x60" lev last-row "[a:any 3:int]" assert-str=
    # (outside a word's body: no stack)
    "p.sl" mistake-prog "3G" "12x60" lev last-row "" assert-str=
    # (:set nostack)
    "p.sl" mistake-prog ":set nostack\r5Gw" "12x60" lev last-row "" assert-str=
    # K: the effect, the file and line, the comment
    "p.sl" mistake-prog "5GwwK" "16x60" lev
    out "dup  [* | a:rax] -> [*, a | a]" assert-contains
    out "stdlib/core/core.sl:" assert-contains
    out "Copies the top value." assert-contains
    out "┌" assert-contains
    # (any key closes it)
    "p.sl" mistake-prog "5GwwKl" "16x60" lev out "┌" assert-not-contains
    # gd: to the definition (its name), ^O back
    "p.sl" mistake-prog "10Gwgd" "12x60" lev out " p.sl                                              4:6  Top" assert-contains
    "p.sl" mistake-prog "10Gwgd^O" "12x60" lev out "10:7  Top" assert-contains
    "p.sl" mistake-prog "10Gwwwwgd" "12x60" lev out "stdlib/core/io.sl" assert-contains
    # :check: the compiler's diagnostics, the cursor's line's under the windows
    "p.sl" mistake-prog ":check\r" "12x60" lev last-row "1 diagnostic" assert-str=
    "p.sl" mistake-prog ":check\r]d" "12x60" lev
    last-row "unknown word 'nosuchword'" assert-str=
    out "10:13  Top" assert-contains
    "p.sl" mistake-prog ":check\rG[d" "12x60" lev out "10:13  Top" assert-contains
    "p.sl" "word main\n    0\nend\n" ":check\r" "12x60" lev last-row "no diagnostics" assert-str=
    "e.txt" "text\n" ":check\r" "12x60" lev last-row "check: not an L2 file" assert-str=
    # :fmt: formatted as l2 fmt formats, undone as one change
    "f.sl" "word f\n1 +\n  dup\nend\n" ":fmt\r:w\r" "8x40" lev
    "f.sl" read-scratch "word f\n    1 +\n    dup\nend\n" assert-str=
    "f.sl" "word f\n1 +\nend\n" ":fmt\ru:w\r" "8x40" lev
    "f.sl" read-scratch "word f\n1 +\nend\n" assert-str=
end

# The script lev runs at start from now on (init.sl in the scratch
# directory).
[*, script:ptr | script_len:int] -> [*]
word init "init.sl" 2swap write-scratch 2drop __lev_init "init.sl" drop ! end

test "scripting: a script's modes, keys"
    "\"win\" mode-define\n\"win\" \"h\" q( \"left\" message ) mode-map\n\"win\" \"q\" q( mode-leave ) mode-map\n\"<C-y>\" q( \"win\" mode-enter ) nmap\n\"<C-u>\" q( mode message ) nmap\n\"<C-u>\" q( mode message ) vmap\n\"zz\" q( \"jj\" keys ) nmap\n" init
    "m.txt" "a\nb\nc\nd\n" "^Y" "6x40" lev last-row "-- win --" assert-str=
    "m.txt" "a\nb\nc\nd\n" "^Yh" "6x40" lev last-row "left" assert-str=
    # (the other keys as in normal mode, the mode kept)
    "m.txt" "a\nb\nc\nd\n" "^Yj" "6x40" lev last-row "-- win --" assert-str= out "2:1" assert-contains
    "m.txt" "a\nb\nc\nd\n" "^Y^U" "6x40" lev last-row "win" assert-str=
    # (Esc and mode-leave leave it)
    "m.txt" "a\nb\nc\nd\n" "^Y^[^U" "6x40" lev last-row "normal" assert-str=
    "m.txt" "a\nb\nc\nd\n" "^Yq^U" "6x40" lev last-row "normal" assert-str=
    "m.txt" "a\nb\nc\nd\n" "v^U" "6x40" lev last-row "visual" assert-str=
    # keys: typed as if by the user
    "m.txt" "a\nb\nc\nd\n" "zz" "6x40" lev out "3:1" assert-contains
    "m.txt" "a\nb\nc\nd\n" ":l2 \"nope\" mode-enter\r" "6x40" lev last-row "no mode nope" assert-contains
    0 __lev_init!
end

test "an L2 file: :rename of a global from its NAME@"
    "g.sl" "import stdlib.sl\nimport lang/gvars.sl\nglobal total\nword main 1 total! total@ puti total @ drop 0 end\n"
    "4Gf@:rename sum@\r:w\r" "16x80" lev
    last-row "\"g.sl\"" assert-contains
    "g.sl" read-scratch "global sum\nword main 1 sum! sum@ puti sum @ drop 0 end" assert-contains
end

test "an L2 file: :rename and gr of a local, in its block alone"
    "l.sl" "import stdlib.sl\nword n 7 end\nword main\n    1 let n in 2 n+! n puti 3 n! end n\nend\n"
    "4Gf+:rename count\r:w\r" "16x80" lev
    "l.sl" read-scratch "import stdlib.sl\nword n 7 end\nword main\n    1 let count in 2 count+! count puti 3 count! end n\nend\n" assert-str=
    "l.sl" "import stdlib.sl\nword n 7 end\nword main\n    1 let n in 2 n+! n puti 3 n! end n\nend\n"
    "4Gf+:rename count\ru:w\r" "16x80" lev
    "l.sl" read-scratch "1 let n in 2 n+! n puti 3 n! end n" assert-contains
    "l.sl" "import stdlib.sl\nword n 7 end\nword main\n    1 let n in 2 n+!\n    n puti\n    3 n! end n\nend\n"
    "4Gf+gr" "16x70" lev
    last-row "(1 of 4) 1 let n in 2 n+!" assert-str=
end

test "an L2 file: :rename of a local made of a struct's field"
    "l.sl" "import stdlib.sl\nimport lang/fill.sl\nstruct P field x int field y int end\n[* | p:P] -> [*]\nword f let { x y: h }:P in\n    x h + puti 3 x!\nend end\nword main 0 end\n"
    "6G:rename across\r:w\r" "16x80" lev
    "l.sl" read-scratch "word f let { x: across y: h }:P in\n    across h + puti 3 across!\nend end" assert-contains
    "l.sl" "import stdlib.sl\nimport lang/fill.sl\nstruct P field x int field y int end\n[* | p:P] -> [*]\nword f let { x y: h }:P in\n    x h + puti 3 x!\nend end\nword main 0 end\n"
    "6Gw:rename y\r:w\r" "16x80" lev
    "l.sl" read-scratch "word f let { x y: y }:P in\n    x y + puti 3 x!\nend end" assert-contains
end

test "an L2 file: :rename"
    # (the word at the cursor, in the L2 buffers open: its uses, &NAME, its
    # definition and its effect; one change for u)
    "b.sl" "import stdlib.sl\n\n[* | any] -> [* | y:any]\nword helper twice 1 + end\n" write-scratch 2drop
    "a.sl" "import stdlib.sl\nimport ./b.sl\n\n[* | any] -> [* | y:any]\nword twice 2 * end\n\nword main\n    3 twice puti cr\n    &twice drop\n    0\nend\n"
    ":e b.sl\r:b 1\r5Gw:rename double\r" "16x60" lev
    last-row "renamed 4 in 2 buffers" assert-str=
    "a.sl" "import stdlib.sl\nimport ./b.sl\n\n[* | any] -> [* | y:any]\nword twice 2 * end\n\nword main\n    3 twice puti cr\n    &twice drop\n    0\nend\n"
    ":e b.sl\r:b 1\r5Gw:rename double\r:wa\r" "16x60" lev
    "a.sl" read-scratch "import stdlib.sl\nimport ./b.sl\n\n[* | any] -> [* | y:any]\nword double 2 * end\n\nword main\n    3 double puti cr\n    &double drop\n    0\nend\n" assert-str=
    "b.sl" read-scratch "import stdlib.sl\n\n[* | any] -> [* | y:any]\nword helper double 1 + end\n" assert-str=
    "a.sl" "import stdlib.sl\n\nword one 1 end\nword main one 0 end\n" "4G2w:rename uno\ru:w\r" "16x60" lev
    "a.sl" read-scratch "import stdlib.sl\n\nword one 1 end\nword main one 0 end\n" assert-str=
    # (refused: no word, or one defined in a file not open)
    "c.sl" "import stdlib.sl\nimport ./b.sl\nword main 4 helper 0 end\n" "3G3w:rename aid\r" "16x80" lev
    last-row "rename: helper is defined in b.sl, which is not open" assert-str=
    "c.sl" "import stdlib.sl\nimport ./b.sl\nword main 4 helper 0 end\n" "3G2w:rename aid\r" "16x80" lev
    last-row "rename: no definition of 4" assert-str=
end

test "an L2 file: :fix"
    # (the compiler's fix for the diagnostic on the line: the name it means)
    "f.sl" "import stdlib.sl\nword main\n    3 putti cr\n    0\nend\n" ":check\r3G:fix\r:w\r" "10x60" lev
    "f.sl" read-scratch "import stdlib.sl\nword main\n    3 puti cr\n    0\nend\n" assert-str=
    "f.sl" "import stdlib.sl\nword main\n    3 putti cr\n    0\nend\n" ":check\r3G:fix\r" "10x60" lev
    last-row "fix: " assert-starts-with
    # (the import that defines it)
    "f.sl" "import stdlib.sl\nword main\n    3 halloc free\n    0\nend\n" ":check\r3G:fix\rAx^[:w\r" "10x60" lev
    "f.sl" read-scratch "import stdlib.sl\nimport hma.sl\nword main\n    3 halloc freex\n    0\nend\n" assert-str=
    "f.sl" "import stdlib.sl\nword main\n    3 putti cr\n    0\nend\n" ":check\r2G:fix\r" "10x60" lev
    last-row "fix: no message on this line (]d goes to the next)" assert-str=
    "f.sl" "import stdlib.sl\nword main\n    3 putti cr\n    0\nend\n" ":check\r3GAx^[u:fix\r" "10x60" lev
    out " 3     3 puti cr\n" assert-contains
    # (a text not checked yet: checked first)
    "f.sl" "import stdlib.sl\nword main\n    3 putti cr\n    0\nend\n" "3GA 1 drop^[:fix\r" "10x60" lev
    out " 3     3 puti cr 1 drop\n" assert-contains
end

test "an L2 file: :expand"
    # (the compiler's --macro-preview for the cursor's line: one on the
    # message line, more in a window)
    "m.sl" "import stdlib.sl\nmacro twice2 (x) `$x $x +` emit ;\nword main\n    twice2 3 puti cr\n    twice2 3 twice2 4 + puti cr\n    0\nend\n"
    "4G:expand\r" "16x60" lev
    last-row "twice2 (5): 3 3 +" assert-str=
    "m.sl" "import stdlib.sl\nmacro twice2 (x) `$x $x +` emit ;\nword main\n    twice2 3 puti cr\n    twice2 3 twice2 4 + puti cr\n    0\nend\n"
    "5G:expand\r" "16x60" lev
    out " 1 twice2 (5): 3 3 +\n 2 twice2 (14): 4 4 +\n" assert-contains
    "m.sl" "import stdlib.sl\nword main\n    0\nend\n" "3G:expand\r" "16x60" lev
    last-row "expand: no macro on this line" assert-str=
end

test "scripting: :l2, init scripts, maps, commands, errors, :source"
    # :l2 CODE: its output, and what it leaves on the stack
    "s.txt" "abc\n" ":l2 1 2 + 3\r" "6x40" lev last-row "[3 3]" assert-str=
    "s.txt" "abc\n" ":l2 \"hi\" puts\r" "6x40" lev last-row "hi" assert-str=
    "s.txt" "abc\n" ":l2 line-count cur-line\r" "6x40" lev last-row "[1 0]" assert-str=
    "s.txt" "abc\n" ":l2 nosuchword\r" "6x80" lev last-row "unknown word 'nosuchword'" assert-contains
    # (an error thrown: reported, and the editor goes on)
    "s.txt" "abc\n" ":l2 \"it broke\" throw_msg\r" "6x80" lev last-row "script: it broke" assert-str=
    "s.txt" "abc\n" ":l2 1 \"it broke\" throw_msg\r:l2 7\r" "6x80" lev last-row "[7]" assert-str=
    # maps and commands, calling the editor's words
    "\"<C-t>\" q( \"<\" insert ) nmap\n\"wrap\" q( 0 cursor! \"(\" insert buf-text nip 1 - cursor! \")\" insert ) command\n\"Q\" q( 0 ) omap\n" init
    "s.txt" "abc\n" "l^T:w\r" "6x40" lev "s.txt" read-scratch "a<bc\n" assert-str=
    "s.txt" "abc\n" ":wrap\r:w\r" "6x40" lev "s.txt" read-scratch "(abc)\n" assert-str=
    "s.txt" "abc\n" "$dQ:w\r" "6x40" lev "s.txt" read-scratch "c\n" assert-str=
    # (undone and repeated as other changes are)
    "s.txt" "abc\n" "^T^Tu:w\r" "6x40" lev "s.txt" read-scratch "<abc\n" assert-str=
    "s.txt" "abc\n" "^T.:w\r" "6x40" lev "s.txt" read-scratch "<<abc\n" assert-str=
    # a command's argument; what a script prints; an error thrown in one
    "\"twice\" q( cmd-arg 2dup str_cat message ) command\n\"boom\" q( \"it broke\" throw_msg ) command\n\"say\" q( \"said\" puts ) command\n\"caught\" q( try \"inner\" throw_msg catch err_msg message end ) command\n\"sum\" q( 0 1 5 range j in j + end puti cr ) command\n" init
    "s.txt" "abc\n" ":twice ab\r" "6x40" lev last-row "abab" assert-str=
    "s.txt" "abc\n" ":say\r" "6x40" lev last-row "said" assert-str=
    "s.txt" "abc\n" ":boom\r" "6x40" lev last-row "script: it broke" assert-str=
    "s.txt" "abc\nd\n" ":boom\rj" "6x40" lev out "2:1  All" assert-contains
    "s.txt" "abc\n" ":caught\r" "6x40" lev last-row "inner" assert-str=
    "s.txt" "abc\n" ":sum\r" "6x40" lev last-row "10" assert-str=
    # a script that does not compile: reported, the editor goes on
    "\"x\" q( nosuchword ) command\n" init
    "s.txt" "abc\n" "" "8x60" lev last-row "unknown word 'nosuchword'" assert-contains
    "s.txt" "abc\n" "x:w\r" "8x60" lev "s.txt" read-scratch "bc\n" assert-str=
    # hooks (on): after a write, a file first shown (at start, after :e);
    # pane and run: windows of text and of a program
    "\"write\" q( \"wrote \" buf-path str_cat message ) on\n\"open\" q( \"opened \" buf-path str_cat message ) on\n\"note\" q( \"[notes]\" \"one\\ntwo\\n\" pane ) command\n\"echo2\" q( \"echo from-run\" run ) command\n" init
    "s.txt" "abc\n" "" "6x40" lev last-row "opened s.txt" assert-str=
    "s.txt" "abc\n" ":w\r" "6x40" lev last-row "wrote s.txt" assert-str=
    "o.txt" "a\n" write-scratch 2drop
    "s.txt" "abc\n" ":e o.txt\r" "6x40" lev last-row "opened o.txt" assert-str=
    "s.txt" "abc\n" ":note\r" "10x40" lev out " 1 one\n 2 two\n~\n [notes] " assert-contains
    "s.txt" "abc\n" ":echo2\r" "10x40" lev out "from-run\n[exited 0]\n" assert-contains
    # (without a terminal run-out waits for the command, and every runs once)
    "\"count\" q( \"seq 5000; exit 2\" q( let out:str code in code out '\\n' count_byte \"%d lines %d\" sprintf message end ) run-out ) command\n1 q( \"[again]\" message ) every\n" init
    "s.txt" "abc\n" ":count\r" "6x40" lev last-row "2 lines 5000" assert-str=
    "s.txt" "abc\n" "" "6x40" lev last-row "[again]" assert-str=
    # :source FILE
    "NONE" drop __lev_init!
    "more.sl" "\"hey\" q( \"hey there\" message ) command\n" write-scratch 2drop
    "s.txt" "abc\n" ":source more.sl\r:hey\r" "6x40" lev last-row "hey there" assert-str=
    "s.txt" "abc\n" ":hey\r" "6x40" lev last-row "not a command: hey" assert-str=
    # (the words a script defined: taken away by :unload, the ones they hid
    # back)
    "w1.sl" "word greet \"first greet\" message end\n" write-scratch 2drop
    "w2.sl" "word greet \"second greet\" message end\nword only \"only\" message end\n" write-scratch 2drop
    "s.txt" "abc\n" ":source w1.sl\r:source w2.sl\r:l2 greet\r" "6x60" lev last-row "second greet" assert-str=
    "s.txt" "abc\n" ":source w1.sl\r:source w2.sl\r:unload w2.sl\r:l2 greet\r" "6x60" lev last-row "first greet" assert-str=
    "s.txt" "abc\n" ":source w1.sl\r:source w2.sl\r:unload w2.sl\r:l2 only\r" "6x60" lev last-row "unknown word 'only'" assert-contains
    "s.txt" "abc\n" ":source w2.sl\r:source w2.sl\r:l2 only\r" "6x60" lev last-row "only" assert-str=
    # (an error thrown at a script's top level: reported, what it registered
    # undone, the editor goes on)
    "bad.sl" "\"hey\" q( \"hey there\" message ) command\n\"it broke\" throw_msg\n" write-scratch 2drop
    "s.txt" "abc\n" ":source bad.sl\r" "6x60" lev last-row "[error] eval: uncaught error: it broke" assert-str=
    "s.txt" "abc\n" ":source bad.sl\r:hey\r" "6x60" lev last-row "not a command: hey" assert-str=
    # (a script's maps and commands: replaced when it is sourced again, taken
    # away by :unload, the ones before put back; and when it fails)
    "p1.sl" "\"x\" q( \"p1 x\" message ) nmap\n\"hi\" q( \"p1 hi\" message ) command\n" write-scratch 2drop
    "p2.sl" "\"x\" q( \"p2 x\" message ) nmap\n" write-scratch 2drop
    "p3.sl" "\"x\" q( \"p3 x\" message ) nmap\nnosuchword\n" write-scratch 2drop
    "s.txt" "abc\n" ":so p1.sl\r:so p1.sl\rx" "6x40" lev last-row "p1 x" assert-str=
    "s.txt" "abc\n" ":so p1.sl\r:unload p1.sl\rx:w\r" "6x40" lev "s.txt" read-scratch "bc\n" assert-str=
    "s.txt" "abc\n" ":so p1.sl\r:unload p1.sl\r:hi\r" "6x40" lev last-row "not a command: hi" assert-str=
    "s.txt" "abc\n" ":so p1.sl\r:so p2.sl\r:unload p1.sl\rx" "6x40" lev last-row "p2 x" assert-str=
    "s.txt" "abc\n" ":so p1.sl\r:so p2.sl\r:unload p2.sl\rx" "6x40" lev last-row "p1 x" assert-str=
    "s.txt" "abc\n" ":so p1.sl\r:so p2.sl\r:unload p1.sl\r:unload p2.sl\rx:w\r" "6x40" lev
    "s.txt" read-scratch "bc\n" assert-str=
    "s.txt" "abc\n" ":so p3.sl\rx:w\r" "6x60" lev "s.txt" read-scratch "bc\n" assert-str=
    "s.txt" "abc\n" ":unload p9.sl\r" "6x60" lev last-row "unload: nothing of p9.sl" assert-str=
    # (a hook too)
    "p4.sl" "\"write\" q( \"p4 wrote\" message ) on\n" write-scratch 2drop
    "s.txt" "abc\n" ":so p4.sl\r:w\r" "6x60" lev last-row "p4 wrote" assert-str=
    "s.txt" "abc\n" ":so p4.sl\r:so p4.sl\r:unload p4.sl\r:w\r" "6x60" lev last-row "\"s.txt\" 1L, 4B written" assert-str=
    0 __lev_init!
end

test "windows: sizes and places"
    "b.txt" "b1\nb2\n" write-scratch 2drop
    "c.txt" "c1\n" write-scratch 2drop
    # Ctrl-W + - _ and :res: the height, a count before Ctrl-W or after it;
    # never less than a line and the status line; the room taken from the next
    # window, given to it (to the one before, for the last)
    "s.txt" text3 ":sp b.txt\r^W2+" "10x30" lev
    out " 1 b1
 2 b2
~
~
~
 b.txt               1:1  All
 1 hello world
 2 second line
 s.txt               1:1  Top

" assert-str=
    "s.txt" text3 ":sp b.txt\r2^W-" "10x30" lev
    out " 1 b1
 b.txt               1:1  Top
 1 hello world
 2 second line
 3   third
~
~
~
 s.txt               1:1  All

" assert-str=
    "s.txt" text3 ":sp b.txt\r^W2-" "10x30" lev out " 1 b1\n b.txt               1:1  Top\n 1 hello world" assert-contains
    "s.txt" text3 ":sp b.txt\r^W9-" "10x30" lev out " 1 b1\n b.txt               1:1  Top\n 1 hello world" assert-contains
    "s.txt" text3 ":sp b.txt\r^W_" "10x30" lev
    out " 1 b1
 2 b2
~
~
~
~
 b.txt               1:1  All
 1 hello world
 s.txt               1:1  Top

" assert-str=
    "s.txt" text3 ":sp b.txt\r:res\r" "10x30" lev out " b.txt               1:1  All\n 1 hello world\n s.txt" assert-contains
    "s.txt" text3 ":sp b.txt\r^W3_" "10x30" lev
    out " 1 b1
 2 b2
~
 b.txt               1:1  All
 1 hello world
 2 second line
 3   third
~
 s.txt               1:1  All

" assert-str=
    "s.txt" text3 ":sp b.txt\r:res 3\r" "10x30" lev out " 1 b1\n 2 b2\n~\n b.txt" assert-contains
    "s.txt" text3 ":sp b.txt\r:res -2\r" "10x30" lev out " 1 b1\n b.txt" assert-contains
    "s.txt" text3 ":sp b.txt\r:res 6\r^Wj:res +1\r" "10x30" lev
    out " 1 b1
 2 b2
~
~
~
 b.txt               1:1  All
 1 hello world
 2 second line
 s.txt               1:1  Top

" assert-str=
    # Ctrl-W =: the same height each
    "s.txt" text3 ":sp b.txt\r:sp c.txt\r:res 1\r^W=" "10x30" lev
    out " 1 c1
~
 c.txt               1:1  All
 1 b1
 2 b2
 b.txt               1:1  All
 1 hello world
 2 second line
 s.txt               1:1  Top

" assert-str=
    # Ctrl-W > < | and :vert res: the width, never less than a column
    "s.txt" text3 ":vs b.txt\r^W5>" "6x40" lev
    out " 1 b1                   │ 1 hello world
 2 b2                   │ 2 second line
~                       │ 3   third
~                       │~
 b.txt         1:1  All │ s.txt

" assert-str=
    "s.txt" text3 ":vs b.txt\r^Wl^W2<" "6x40" lev
    out " 1 b1                │ 1 hello world
 2 b2                │ 2 second line
~                    │ 3   third
~                    │~
 b.txt      1:1  All │ s.txt   1:1  All

" assert-str=
    "s.txt" text3 ":vs b.txt\r:vert res 4\r" "6x40" lev
    out " 1 b│ 1 hello world
 2 b│ 2 second line
~   │ 3   third
~   │~
 …t │ s.txt                    1:1  All

" assert-str=
    "s.txt" text3 ":vs b.txt\r^W|" "6x40" lev out " b.txt                       1:1  All │" assert-contains
    "s.txt" text3 ":vs b.txt\r^W10|" "6x40" lev out " 1 b1     │ 1 hello world" assert-contains
    "s.txt" text3 ":vs b.txt\r^W50<" "6x40" lev
    out " │ 1 hello world
 │ 2 second line
~│ 3   third
~│~
 │ s.txt                       1:1  All

" assert-str=
    "s.txt" text3 ":vert sp b.txt\r" "6x40" lev out " b.txt    1:1  All │ s.txt     1:1  All" assert-contains
    # (no room for another window: refused)
    "s.txt" text3 ":sp\r:sp\r" "6x40" lev last-row "not enough room" assert-str=
    "s.txt" text3 ":vs b.txt\r^W50<^Wv" "6x40" lev last-row "not enough room" assert-str=
    # (the │ beside each window on the left, split or not)
    "s.txt" text3 ":vs\r:sp\r" "12x40" lev
    out " 1 hello world     │ 1 hello world
 2 second line     │ 2 second line
 3   third         │ 3   third
~                  │~
 s.txt    1:1  All │~
 1 hello world     │~
 2 second line     │~
 3   third         │~
~                  │~
~                  │~
 s.txt    1:1  All │ s.txt     1:1  All

" assert-str=
    # the terminal's new size: each window keeps its share, at least its
    # least size
    "s.txt" text3 ":sp b.txt\r^W2-:l2 g_scr @ 20 30 tui_screen_resize\r" "10x30" lev
    out " 1 b1
 2 b2
~
 b.txt               1:1  All
 1 hello world
 2 second line
 3   third
~
~
~
~
~
~
~
~
~
~
~
 s.txt               1:1  All

" assert-str=
    "s.txt" text3 ":sp b.txt\r^W_:l2 g_scr @ 5 30 tui_screen_resize\r" "10x30" lev
    out " 1 b1
 b.txt               1:1  Top
 1 hello world
 s.txt               1:1  Top

" assert-str=
    "s.txt" text3 ":vs b.txt\r^W5<:l2 g_scr @ 6 60 tui_screen_resize\r" "6x40" lev
    out " 1 b1                │ 1 hello world
 2 b2                │ 2 second line
~                    │ 3   third
~                    │~
 b.txt      1:1  All │ s.txt                       1:1  All

" assert-str=
    # Ctrl-W x: the window and the next change places, the cursor staying
    # where it was on the screen (the dd is in b.txt)
    "s.txt" text3 ":sp b.txt\r:sp c.txt\r^Wxdd" "10x30" lev
    out " 1 b2
 b.txt [+]           1:1  All
 1 c1
 c.txt               1:1  All
 1 hello world
 2 second line
 3   third
~
 s.txt               1:1  All

" assert-str=
    # Ctrl-W r R: rotated, each window keeping its size and its cursor
    "s.txt" text3 ":sp b.txt\r:sp c.txt\r^Wr" "10x30" lev
    out " 1 hello world
 2 second line
 3   third
~
 s.txt               1:1  All
 1 c1
 c.txt               1:1  All
 1 b1
 b.txt               1:1  Top

" assert-str=
    "s.txt" text3 ":sp b.txt\r:sp c.txt\r^WRdd" "10x30" lev
    out " 1 b1
 b.txt               1:1  Top
 1 hello world
 2 second line
 3   third
~
 s.txt               1:1  All
 1
 c.txt [+]           1:1  All

" assert-str=
    "s.txt" text3 ":sp b.txt\r:sp c.txt\r2^Wr" "10x30" lev out " 1 b1\n b.txt               1:1  Top\n 1 hello world" assert-contains
    "s.txt" text3 ":sp b.txt\r:vs c.txt\r^Wj^Wr" "10x60" lev last-row "cannot rotate: a window beside it is split" assert-str=
    # Ctrl-W K J H L: to the top, the bottom, the far left, the far right,
    # its cursor kept
    "s.txt" text3 ":sp b.txt\r:vs c.txt\r^Wjj^WK" "10x30" lev
    out " 1 hello world
 2 second line
 3   third
 s.txt               2:1  All
 1 c1         │ 1 b1
~             │ 2 b2
~             │~
~             │~
 c.txt        │ b.txt

" assert-str=
    "s.txt" text3 ":sp b.txt\r:vs c.txt\r^WJ" "10x30" lev
    out " 1 b1
 b.txt               1:1  Top
 1 hello world
 s.txt               1:1  Top
 1 c1
~
~
~
 c.txt               1:1  All

" assert-str=
    "s.txt" text3 ":sp b.txt\r:vs c.txt\r^WH" "10x30" lev
    out " 1 c1         │ 1 b1
~             │ 2 b2
~             │~
~             │ b.txt
~             │ 1 hello world
~             │ 2 second line
~             │ 3   third
~             │~
 c.txt        │ s.txt

" assert-str=
    "s.txt" text3 ":sp b.txt\r:vs c.txt\r^WL" "10x30" lev
    out " 1 b1         │ 1 c1
 2 b2         │~
~             │~
 b.txt        │~
 1 hello world│~
 2 second line│~
 3   third    │~
~             │~
 s.txt        │ c.txt

" assert-str=
    "s.txt" text3 ":sp b.txt\r:vs c.txt\r3^WK" "10x30" lev out " 1 c1\n~\n~\n c.txt" assert-contains
    # the help tells of them
    "s.txt" text3 ":help windows\r" "80x100" lev
    out "  x <C-x>" assert-contains out "  K J" assert-contains out "  :res [N]" assert-contains
    "s.txt" text3 ":help :vert\r" "8x80" lev out "  :vert CMD" assert-contains
end

test "programs in windows: :term, :run, :repl, a place's line, :doc"
    # :term CMD: its output as a terminal shows it (vt.sl: colours, a lone
    # \r writing its line again, a line too long for the window on rows of
    # its own, no line numbers), then its exit code
    "t.txt" "x\n" ":term printf 'one\\033[31mred\\033[0m\\r\\n50%%\\r100%%\\n'; exit 3\r" "12x50" lev
    out "onered\n100%\n[exited 3]\n" assert-contains
    "t.txt" "x\n" ":term printf '%060d\\n'\r" "12x50" lev
    out "00000000000000000000000000000000000000000000000000\n0000000000\n[exited 0]\n" assert-contains
    # (a full-screen program's: the alternate screen, the cursor moved)
    "t.txt" "x\n" ":term printf '\\033[?1049h\\033[2;3Hfull\\033[4;1Hrow4'; sleep 100\r" "12x50" lev
    out "\n  full\n\nrow4\n" assert-contains
    "t.txt" "x\n" ":term true\r" "12x50" lev out " [term] true " assert-contains
    # (no file's buffer: :w refuses it)
    "t.txt" "x\n" ":term echo a\r:w\r" "12x60" lev last-row "not a file's buffer" assert-contains
    # :run: the file built and run
    "r.sl" "import stdlib.sl\nword main\n    \"hi from run\" puts\n    0\nend\n" ":run\r" "12x60" lev
    out "\nhi from run\n[exited 0]\n" assert-contains
    # Enter on an error's line: to its place, in the file's buffer
    "r2.sl" "import stdlib.sl\nword main\n    nosuch\n    0\nend\n" ":run\r\ngg/-->\r\r" "14x70" lev
    out " r2.sl                                                       3:5  All" assert-contains
    # :repl: typed to in insert mode
    "t.txt" "x\n" ":repl\r\ni1 2 + puti cr\r" "16x60" lev
    out "l2> 1 2 + puti cr\n" assert-contains
    out "\n3\n" assert-contains
    # (the stack after each line, when there is one)
    "t.txt" "x\n" ":repl\r\ni1 2\r" "16x60" lev
    out "\n<2> 1:int 2:int\n" assert-contains
    # :send: the definition at the cursor, then a line, typed to the REPL
    # (started for it; the cursor stays in the file's window)
    "s.sl" "import stdlib.sl\n\nword sq\n    dup *\nend\n\n7 sq puti cr\n" "4G:send\r7G:send\r" "24x60" lev
    out "l2> word sq\n" assert-contains out "...     dup *\n" assert-contains
    # (the echo of what is typed may come before the REPL's answer)
    out "\n49\n" assert-contains
    out " s.sl                                              7:1  All" assert-contains
    last-row "sent to the REPL" assert-contains
    # a program's request (OSC 51, as l2docs' E sends it): open FILE:LINE
    "o.txt" "a\nb\nc\nd\n" write-scratch 2drop
    "t.txt" "x\n" ":term printf '\\033]51;open o.txt:3\\007'; sleep 100\r" "14x50" lev
    out " 3 c\n 4 d\n~\n~\n o.txt                                   3:1  All" assert-contains
    # :db: the file built with --debug and run in l2db, in a window that takes
    # the keys; a stop shown in the file's window; :break from there (each
    # command a part of its own: one typed ahead while l2db runs the last is
    # echoed by the terminal, l2db's line editor not reading yet)
    "d.sl" "import stdlib.sl\n[* | int] -> [* | int]\nword sq\n    dup *\nend\n\nword main\n    7 sq puti cr\n    0\nend\n" ":db\r\nbreak sq\r\nrun\r" "24x60" lev
    out "(l2db) break sq\nBreakpoint 1 at 0x" assert-contains
    out "Breakpoint 1, sq at d.sl:4\n4           dup *\n" assert-contains
    out " d.sl                                              4:1  " assert-contains
    last-row "-- INSERT --" assert-contains
    "d.sl" "import stdlib.sl\n[* | int] -> [* | int]\nword sq\n    dup *\nend\n\nword main\n    7 sq puti cr\n    0\nend\n" ":db\r\n\e\n^Ww8G:break\r\n^Wwirun\r" "24x60" lev
    out "(l2db) break d.sl:8\nBreakpoint 1 at 0x" assert-contains
    out "Breakpoint 1, main at d.sl:8\n" assert-contains
    # (without one a breakpoint of lev's own: test_lev_debug.sl)
    "d.sl" "x\n" ":break\r" "6x60" lev
    out "● 1 x" assert-contains
    # :doc WORD
    "r.sl" "import stdlib.sl\nword main\n    \"hi from run\" puts\n    0\nend\n" ":doc puts\r" "20x70" lev
    out " 1 puts  [*, addr:ptr | len:int] -> [*]\n 2 stdlib/core/io.sl:" assert-contains
    out "Writes len bytes at addr" assert-contains
    out "word puts" assert-contains
    out " [doc] puts" assert-contains
end

test "the help: :help, F1, topics, keys and commands looked up, q"
    # F1 and :help: the index, in the window, its topics listed
    "s.txt" text3 "\eOP" "40x80" lev
    out "lev help: index" assert-contains out "TOPICS" assert-contains
    out "  |motions|" assert-contains out " [help] index" assert-contains
    "s.txt" text3 ":help\r" "20x80" lev out " [help] index" assert-contains
    "s.txt" text3 ":h\r" "20x80" lev out " [help] index" assert-contains
    # (F1 in insert mode and in visual mode too)
    "s.txt" text3 "ix\eOP" "20x80" lev out " [help] index" assert-contains
    "s.txt" text3 "vj\eOP" "20x80" lev out " [help] index" assert-contains
    # a topic, the start of its name
    "s.txt" text3 ":help motions\r" "60x80" lev
    out "MOTIONS" assert-contains out "  w W" assert-contains out " [help] motions" assert-contains
    "s.txt" text3 ":help mot\r" "20x80" lev out " [help] motions" assert-contains
    # (every key and command lev starts with described: no others listed)
    "s.txt" text3 ":help normal\r" "200x80" lev out "OTHER KEYS" assert-not-contains out "  <C-w>" assert-contains
    "s.txt" text3 ":help motions\r" "200x80" lev out "OTHER KEYS" assert-not-contains out "  i( a( i) a) ib ab" assert-contains
    "s.txt" text3 ":help visual\r" "200x80" lev out "OTHER KEYS" assert-not-contains
    "s.txt" text3 ":help commands\r" "200x80" lev out "OTHER COMMANDS" assert-not-contains out "  :[range]s/re/text/[flags] [count]" assert-contains
    # a key's line, an operator's twice, a command's, a script word's
    "s.txt" text3 ":help gU\r" "8x80" lev out "  gU gu" assert-contains out " [help] normal" assert-contains
    "s.txt" text3 ":help dd\r" "8x80" lev out "  d                   delete" assert-contains
    "s.txt" text3 ":help iw\r" "8x80" lev out "  iw aw" assert-contains out " [help] motions" assert-contains
    "s.txt" text3 ":help :w\r" "8x80" lev out "  :w [FILE]" assert-contains out " [help] commands" assert-contains
    "s.txt" text3 ":help cursor!\r" "8x80" lev out "Moves the cursor (kept in the text" assert-contains out " [help] api" assert-contains
    # the options as they are
    "s.txt" text3 ":set ts=3 noet\r:help options\r" "20x80" lev out "  ts=3" assert-contains out "  noet" assert-contains
    # Enter follows the line's link, Ctrl-O back
    "s.txt" text3 ":help\rG\r" "20x80" lev out " [help] api" assert-contains
    "s.txt" text3 ":help\rG\r^O" "20x80" lev out " [help] index" assert-contains
    "s.txt" text3 ":help\r\t\t\r" "20x80" lev out " [help] modes" assert-contains
    # q, Esc and :q close it: the window as it was, its buffer intact
    "s.txt" text3 "jw\eOPq" "6x40" lev
    out " 1 hello world
 2 second line
 3   third
~
 s.txt                         2:8  All

" assert-str=
    "s.txt" text3 "jw:help l2\rG\e" "6x40" lev out " s.txt                         2:8  All" assert-contains
    "s.txt" text3 "jw:help\r:q\r" "6x40" lev out " s.txt                         2:8  All" assert-contains
    text3 "x\eOPq" "ello world\nsecond line\n  third\n" edits
    text3 "ia\eOPq" "ahello world\nsecond line\n  third\n" edits
    # (the help is not edited: what would change it is undone)
    "s.txt" text3 ":help\rdd" "8x60" lev last-row "the help is not for editing (q closes it)" assert-str=
    "s.txt" text3 ":help\rdd" "8x60" lev out "lev help: index" assert-contains
    text3 ":help\rddixy\e\nq" text3 edits
    # (what is no name is searched for: test_lev_help.sl), Esc: the window as it was
    "s.txt" text3 ":help qwertzu\r" "6x60" lev out "nothing in the help has \"qwertzu\"" assert-contains
    "s.txt" text3 ":help qwertzu\r\e" "6x60" lev out " s.txt " assert-contains out "[help]" assert-not-contains
    # a script's keys and commands, with what it says of them
    "\"<C-t>\" q( \"hi\" message ) nmap\n\"normal\" \"<C-t>\" \"says hi\" key-doc\n\"hey\" q( ) command\n\"x\" q( ) nmap\n" init
    "s.txt" text3 ":help normal\r" "200x80" lev
    out "OTHER KEYS" assert-contains out "  <C-t>               says hi (init.sl)" assert-contains
    out "  x                   (init.sl)" assert-contains out "  x <Del>" assert-not-contains
    "s.txt" text3 ":help :hey\r" "8x80" lev out "  :hey                (init.sl)" assert-contains
    0 __lev_init!
end

global __lev_fake           # the fake language server this test built (a path), or 0

# The fake language server (lev_fake_lsp.sl), built into the scratch
# directory the first time, lev's server for .fk files (run with the
# options, its log lsp.log; the scratch directory their root, marked by
# fake.root): lev's init script from now on.
[*, opts:ptr | opts_len:int] -> [*]
word fake-lsp
    let oa on in
        __lev_fake @ 0 == if
            "fake_lsp" scratch-path str_copy drop __lev_fake!
            l2s "tools/l2tests/lev_fake_lsp.sl" root-path cmd_arg "--no-cache" cmd_arg
            "--temp-dir" cmd_arg "fake-build" scratch-path cmd_arg
            "-o" cmd_arg __lev_fake @ dup strlen cmd_arg target-env 300000 cmd_timeout run
            code 0 != if "building lev_fake_lsp.sl failed:\n" err str_cat fail-test end
        end
        "fake.root" "" write-scratch 2drop
        "lsp.log" scratch-path unlink ignore
        256 strbuf_new "\"fake\" \".fk\" \"" strbuf_append __lev_fake @ dup strlen strbuf_append
        " --log " strbuf_append "lsp.log" scratch-path strbuf_append 32 strbuf_append_char oa on strbuf_append
        "\" lsp-server\n\"fake\" \"fake.root\" lsp-root\n" strbuf_append
        strbuf_detach init
    end
end

# What the fake server logged.
[*] -> [*, addr:ptr | len:int]
word lsp-log "lsp.log" read-scratch end

test "language servers: started for a file, initialize, shutdown and exit at the end, a missing one said once"
    "" fake-lsp
    "a.fk" "def foo\n" "" "6x40" lev
    lsp-log "initialize\ninitialized\n" assert-contains
    lsp-log "end 0\n" assert-contains
    # (one server for the files of a root, the nearest directory with a marker)
    "sub" mkdir-scratch 2drop
    "sub/b.fk" "x\n" write-scratch 2drop
    "a.fk" "def foo\n" ":e sub/b.fk\r:l2 g_lsp_servers @ da_len puti\r" "6x40" lev last-row "1" assert-str=
    "a.fk" "def foo\n" ":l2 g_lsp_servers @ 0 da_get dup Ls.root@ swap Ls.rootn@ write_buf\r" "6x300" lev
    last-row scratch assert-str=
    # (:lsp: the servers)
    "a.fk" "def foo\n" ":lsp\r" "16x100" lev out "fake: running (pid" assert-contains
    out "c (.c .h .cc .cpp .cxx .c++ .hpp .hh .hxx .h++ .m .mm): clangd" assert-contains
    # (no server for other files)
    "lsp.log" scratch-path unlink ignore
    "t.txt" "x\n" "" "6x40" lev "lsp.log" scratch-path exists? 0 assert=
    "\"fake\" \".fk\" \"no-such-lsp-xyz --stdio\" lsp-server\n" init
    "a.fk" "def foo\n" "" "6x60" lev last-row "lsp (fake): no-such-lsp-xyz not found" assert-str=
    "a.fk" "def foo\n" ":e sub/b.fk\r:e a.fk\r" "6x60" lev last-row "lsp (fake): no-such-lsp-xyz not found" assert-not-contains
    "a.fk" "def foo\n" ":lsp\r" "16x100" lev out "fake: not running (:lsp restart)" assert-contains
    0 __lev_init!
end

test "language servers: one that ends started again"
    "--die die" fake-lsp
    "a.fk" "def foo\n" "jk" "6x60" lev
    lsp-log "initialize\ninitialized\ndied\ninitialize\ninitialized\n" assert-contains
    "lsp.log" scratch-path unlink ignore "die" scratch-path unlink ignore
    "a.fk" "def foo\n" "j:lsp\r" "16x100" lev out "fake: running (pid" assert-contains
    0 __lev_init!
end

test "language servers: one that does not answer, does not read or writes without end is stopped, and lev ends"
    # (its end of the pipe closed; silent; nonsense, and messages, for ever)
    "a.fk" "bad\n" write-scratch 2drop
    "exec >&-; exec sleep 100\nexec sleep 100\nexec yes junk\nexec yes 'Content-Length: 2\r\n\r\n{}'\n" lines
    let ss in
        ss strlist_len for j in
            j ss swap strlist_get "hung.sh" 2swap write-scratch 2drop
            "\"fake\" \".fk\" \"sh " "hung.sh" scratch-path str_cat "\" lsp-server\n500 g_lsp_wait_ms!\n" str_cat init
            "a.fk" "bad\n" "Ax^[:%action\rRepl\r:w\r" "8x60" lev
            "a.fk" read-scratch "badx\n" assert-str=
        end
    end
    "exec sleep 100\n" "hung.sh" 2swap write-scratch 2drop
    "a.fk" "bad\n" "" "8x70" lev last-row "lsp (fake): it does not answer: stopped (:lsp restart starts it again)" assert-str=
    0 __lev_init!
end

# The keys (then :w) on a.fk: the text the fake server has is the file's.
[*, keys:ptr | keys_len:int] -> [*]
word sync-same
    let ka kn in
        "a.fk" "é one bad\ntwo 😀 x\nthree meh\n" ka kn "\n:w\r" str_cat "6x40" lev
        "a.fk.srv" read-scratch "a.fk" read-scratch assert-str=
    end
end

test "language servers: the text's changes (as ranges, whole), didSave, didClose, diagnostics, ]d [d"
    "" fake-lsp
    # (the changes as ranges in UTF-16, the text the server has the buffer's)
    "AXü\e" sync-same
    "jAüy\e0ffré" sync-same
    "jddpkJu" sync-same
    ":%s/o/0/g\r" sync-same
    ":%s/e/\\r/g\r" sync-same
    "ggdGu^R" sync-same
    "50ix\e" sync-same
    lsp-log "didOpen v1\n" assert-contains lsp-log "didChange v2\n" assert-contains lsp-log "didSave\n" assert-contains
    # (more than 64 changes at once: the whole text)
    ":%s/x/yy/g\r" sync-same
    # (whole texts, for a server that wants them)
    "--full" fake-lsp
    "AXü\e" sync-same
    "jddp" sync-same
    # (:bd: didClose)
    "" fake-lsp
    "a.fk" "x\n" ":e t.txt\r:bd a.fk\r" "6x40" lev lsp-log "didClose\n" assert-contains
    # (diagnostics: the message on the cursor's line, ]d [d)
    "a.fk" "x bad\nok\nyy meh\n" "" "6x40" lev last-row "bad word" assert-str=
    "a.fk" "x bad\nok\nyy meh\n" "]d" "6x40" lev last-row "meh word" assert-str= out "3:4" assert-contains
    "a.fk" "x bad\nok\nyy meh\n" "G[d" "6x40" lev out "1:3" assert-contains
    "a.fk" "x bad\nok\nyy meh\n" ":l2 cbuf Buf.diags@ da_len puti\r" "6x40" lev last-row "2" assert-str=
    # (as the text changes)
    "a.fk" "x\n" "obad\e" "6x40" lev last-row "bad word" assert-str=
    "a.fk" "x bad\n" "dd" "6x40" lev last-row "" assert-str=
    # (a diagnostic's place underlined: undercurl, red, tui.sl's 576)
    "a.fk" "x bad\n" "" 0 5 cell-attr-keys "6x40" lev last-row "576" assert-str=
    0 __lev_init!
end

[*] -> [*, addr:ptr | len:int]
word nav-text "def foo\ndecl foo\n😀 foo é foo\n" end

test "language servers: K, gd, gD, gr (its list), a server that crashes started again"
    "" fake-lsp
    # (K: the hover in a box; the place in UTF-16 past 😀)
    "a.fk" nav-text "jjwK" "10x40" lev out "│hover foo│" assert-contains
    "a.fk" nav-text "jjwwwK" "10x40" lev out "│hover foo│" assert-contains
    "a.fk" nav-text "jjwKl" "10x40" lev out "│hover foo│" assert-not-contains
    lsp-log "hover\n" assert-contains
    # (gd, gD: to the definition, the declaration; Ctrl-O back)
    "a.fk" nav-text "jjwgd" "10x40" lev out "1:5  All" assert-contains
    "a.fk" nav-text "jjwgD" "10x40" lev out "2:6  All" assert-contains
    "a.fk" nav-text "jjwgd^O" "10x40" lev out "3:4  All" assert-contains
    "a.fk" nav-text "jgd" "10x40" lev last-row "no definitions found" assert-str=
    # (gr: the references on the quickfix list, in its window)
    "a.fk" nav-text "jjwgr" "12x40" lev
    out " 1 a.fk:1:5: def foo
 2 a.fk:2:6: decl foo
 3 a.fk:3:6: 😀 foo é foo
 4 a.fk:3:13: 😀 foo é foo
 [Quickfix List]" assert-contains
    last-row "(1 of 4) def foo" assert-str=
    # (a server that crashes: said, started again, the documents opened again)
    "a.fk" "crash foo\n" "K" "10x60" lev last-row "lsp (fake): it ended (exit code 3); started again" assert-str=
    "a.fk" "crash foo\n" "KwK" "10x60" lev out "│hover foo│" assert-contains
    lsp-log "hover\ncrashed\ninitialize\ninitialized\ndidOpen v2\n" assert-contains lsp-log "didOpen v2\ninlayHint\nsemanticTokens\nhover\n" assert-contains
    0 __lev_init!
end

# The screen's first row without its line number (" 1 ").
[*] -> [*, addr:ptr | len:int]
word line1
    out
    let a n in a 3 + a 3 + n 3 - 10 index_of_byte dup 0 < if drop n 3 - end rtrim end
end

test "language servers: completion (Ctrl-N, a trigger character, snippets, Tab), signature help"
    "" fake-lsp
    # (Ctrl-N: the server's candidates that start with what is typed, in a list)
    "a.fk" "x\n" "ial^N" "8x40" lev
    out " 1 alpha(x, y)x
~  ┌───────────────┐
~  │alpha  fn alpha│
~  │alps  var      │
~  └───────────────┘" assert-contains
    lsp-log "completion\n" assert-contains
    "a.fk" "x\n" "ial^N^N^Y\e" "8x40" lev line1 "alpsx" assert-str=
    # (Ctrl-Y on a snippet: Tab goes through its places, what is typed takes their place)
    "a.fk" "x\n" "ial^N^Yab\tcd\tZ\e" "8x40" lev line1 "alpha(ab, cd)Zx" assert-str=
    "a.fk" "x\n" "ial^N^Y\tq\e" "8x40" lev line1 "alpha(x, q)x" assert-str=
    "a.fk" "x\n" "ial^N^Ya^?b\e" "8x40" lev line1 "alpha(b, y)x" assert-str=
    # (an item's textEdit)
    "a.fk" "x\n" "ib^N^Y\e" "8x40" lev line1 "beta_editx" assert-str=
    # (a trigger character: the list, nothing chosen)
    "a.fk" "x\n" "ix." "8x40" lev out "│beta  fn beta  │" assert-contains line1 "x.x" assert-str=
    # (signature help on ( and , with the active parameter; ) and Esc let it go)
    "a.fk" "x\n" "if(a," "8x40" lev last-row "-- INSERT --  f(a, b)" assert-str=
    "a.fk" "x\n" "if(a,\e:l2 g_lsp_sig_s @ puti 32 putc g_lsp_sig_e @ puti\r" "8x40" lev last-row "5 6" assert-str=
    "a.fk" "x\n" "if(a)" "8x40" lev last-row "-- INSERT --" assert-str=
    "a.fk" "x\n" "if(a^K" "8x40" lev last-row "-- INSERT --  f(a, b)" assert-str=
    lsp-log "signatureHelp\n" assert-contains
    0 __lev_init!
end

test "language servers: :rename (in the buffers and on the disk), :action (an edit, a command, resolved), g. and :fixall, :fmt"
    "" fake-lsp
    # (rename: the buffer's, one change; other.fk not open: on the disk)
    "other.fk" "zz foo\n" write-scratch 2drop
    "a.fk" "foo x\nfoo\n" ":rename bar\r" "8x40" lev
    out " 1 bar x\n 2 bar\n" assert-contains last-row "renamed in 2 files" assert-str=
    "other.fk" read-scratch "zz bar\n" assert-str=
    "a.fk" "foo x\nfoo\n" ":rename bar\ru" "8x40" lev line1 "foo x" assert-str=
    # (other.fk open: its buffer the server's, the file kept)
    "other.fk" "zz foo\n" write-scratch 2drop
    "a.fk" "foo x\n" ":e other.fk\r:b a.fk\r:rename bar\r:b other.fk\r" "8x40" lev
    last-row "renamed in 1 file" assert-not-contains line1 "zz foo" assert-str=
    "other.fk" read-scratch "zz foo\n" assert-str=
    "a.fk" "foo x\n" ":rename\r" "8x40" lev last-row "rename: a new name" assert-str=
    # (:action: a menu of the server's actions)
    "a.fk" "bad bad\nbad\n" ":action\r" "12x50" lev
    out "│  Insert header" assert-contains out "│  Lazy" assert-contains out "│  Replace bad with good" assert-contains
    lsp-log "codeAction\n" assert-contains
    # (an edit, for the cursor's line or the lines given; one change)
    "a.fk" "bad bad\nbad\n" ":action\rRepl\r" "8x50" lev out " 1 good good\n 2 bad\n" assert-contains
    "a.fk" "bad bad\nbad\n" ":%action\rRepl\r" "8x50" lev out " 1 good good\n 2 good\n" assert-contains
    "a.fk" "bad bad\nbad\n" ":%action\rRepl\ru" "8x50" lev line1 "bad bad" assert-str=
    # (a command: the server's applyEdit made; one resolved first)
    "a.fk" "bad\n" ":action\rInsert\r" "8x50" lev out " 1 header\n 2 bad\n" assert-contains
    lsp-log "executeCommand\n" assert-contains
    "a.fk" "bad\n" ":action\rLazy\r" "8x50" lev line1 "lazy bad" assert-str=
    lsp-log "resolve\n" assert-contains
    # (g.: the certain fix of the line made at once, a menu of several, one that is resolved)
    "a.fk" "x teh y\n" "" "8x50" lev last-row "teh word  g. fixes it" assert-str=
    "a.fk" "x bad y\n" "" "8x50" lev last-row "bad word" assert-str=
    "a.fk" "x teh y\n" "$g." "8x50" lev out " 1 x the y\n" assert-contains out "1:7" assert-contains last-row "fix: write `the`" assert-str=
    "a.fk" "x huh y\n" "g." "12x50" lev out "│  write `hum`" assert-contains out "│  write `hah`" assert-contains
    "a.fk" "x huh y huh\n" "g.hah\r" "12x50" lev line1 "x hah y huh" assert-str=
    "a.fk" "x lzy\n" "g." "8x50" lev line1 "x lazy" assert-str=
    "a.fk" "x bad\n" "g." "8x50" lev last-row "fix: none is known for the message here" assert-str= line1 "x bad" assert-str=
    "a.fk" "x huh\nteh\n" "Vjg." "8x50" lev out " 1 x huh\n 2 the\n" assert-contains
    # (:fixall: the certain ones, those that touch in a second round, one change)
    "a.fk" "teh teh teh lzy\nhuh teh\n" ":fixall\r" "8x80" lev out " 1 the the the lazy\n 2 huh the\n" assert-contains
    last-row "5 fixes made, others to choose at their lines (]d, then g.)" assert-str=
    "a.fk" "teh teh teh lzy\nhuh teh\n" "Aq\e:fixall\ru" "8x80" lev out " 1 teh teh teh lzyq\n 2 huh teh\n" assert-contains
    "a.fk" "teh teh teh\n" ":fixall\ru^R" "8x80" lev line1 "the the the" assert-str=
    "a.fk" "x bad\n" ":fixall\r" "8x80" lev last-row "fixall: no certain fix" assert-str=
    # (:fmt: the server's edits, one change, the cursor kept on its line)
    "a.fk" "a  \nb \nc\n" "jj:fmt\r:w\r" "8x40" lev out "3:1" assert-contains
    "a.fk" read-scratch "a\nb\nc\n" assert-str=
    "a.fk" "a  \nb \nc\n" ":fmt\ru:w\r" "8x40" lev "a.fk" read-scratch "a  \nb \nc\n" assert-str=
    "a.fk" "a\n" ":fmt\r" "8x40" lev last-row "already formatted" assert-str=
    lsp-log "formatting\n" assert-contains
    0 __lev_init!
end

test "language servers: inlay hints, semantic tokens, :symbols, :wsymbols"
    "" fake-lsp
    # (hints after the line's end, dim and italic: tui.sl's 2308; :set nohints)
    "a.fk" "let x = 1\nfn 23\n" "" "8x40" lev out " 1 let x = 1 : int\n" assert-contains
    "a.fk" "let x = 1\nfn 23\n" "" 0 14 cell-attr-keys "8x40" lev last-row "2308" assert-str=
    "a.fk" "let x = 1\nfn 23\n" ":set nohints\r" "8x40" lev out " 1 let x = 1\n" assert-contains
    "a.fk" "let x = 1\nfn 23\n" ":set nohints\r:set hints\r" "8x40" lev out " 1 let x = 1 : int\n" assert-contains
    # (asked for again as the text changes)
    "a.fk" "let x = 1\n" "Olet yy\e" "8x40" lev out " 1 let yy : int\n 2 let x = 1 : int\n" assert-contains
    lsp-log "inlayHint\n" assert-contains
    # (tokens: the legend's keyword yellow, number magenta; :set nosemantic)
    "a.fk" "😀 fn 23\n" "" 0 6 cell-attr-keys "8x40" lev last-row "1024" assert-str=
    "a.fk" "😀 fn 23\n" "" 0 9 cell-attr-keys "8x40" lev last-row "1536" assert-str=
    "a.fk" "😀 fn 23\n" "" 0 8 cell-attr-keys "8x40" lev last-row "0" assert-str=
    "a.fk" "😀 fn 23\n" ":set nosemantic\r" 0 6 cell-attr-keys "8x40" lev last-row "0" assert-str=
    "a.fk" "x\n" "O😀 fn\e" 0 6 cell-attr-keys "8x40" lev last-row "1024" assert-str=
    lsp-log "semanticTokens\n" assert-contains
    # (:symbols, :wsymbols: pickers; to the one chosen)
    "a.fk" "x\ndef foo\ndef bar\n" ":symbols\r" "10x40" lev
    out "│  bar (function) 3" assert-contains out "│  foo (function) 2" assert-contains
    "a.fk" "x\ndef foo\ndef bar\n" ":symbols\rbar\r" "10x40" lev out "3:5  All" assert-contains
    "a.fk" "x\ndef foo\ndef bar\n" ":wsymbols ba\r" "10x40" lev
    out "│  bar (function) a.fk:3" assert-contains out "foo (function)" assert-not-contains
    "a.fk" "x\ndef foo\ndef bar\n" ":wsymbols\rfoo\r" "10x40" lev out "2:5  All" assert-contains
    lsp-log "documentSymbol\n" assert-contains lsp-log "workspaceSymbol\n" assert-contains
    "t.txt" "x\n" ":symbols\r" "10x40" lev last-row "symbols: no language server with symbols" assert-str=
    0 __lev_init!
end

test "language servers: L2 files through one with :set l2lsp, else analysed in lev"
    "" fake-lsp
    "\"l2\" \".sl\" \"" __lev_fake @ dup strlen str_cat " --log " str_cat "lsp.log" scratch-path str_cat "\" lsp-server\n" str_cat init
    "p.sl" "import stdlib.sl\nword main bad 0 end\n" "jw" "8x40" lev
    "lsp.log" scratch-path exists? assert-false
    "p.sl" "import stdlib.sl\nword main bad 0 end\n" ":set l2lsp\rj" "8x40" lev last-row "bad word" assert-str=
    "p.sl" "import stdlib.sl\nword main bad 0 end\n" ":set l2lsp\rjwwK" "8x40" lev out "│hover bad│" assert-contains
    lsp-log "didOpen v1\n" assert-contains
    0 __lev_init!
end

test "grapheme clusters: drawn whole in their cells, the cursor, x and Backspace by cluster"
    # (e and a combining accent, a flag, a skin tone, a family: one cell or two each)
    "g.txt" "éx 🇵🇱y 👍🏽z 👨‍👩‍👧w\n" ":l2 draw g_scr @ 0 3 tui_cell_text g_scr @ 0 6 tui_cell_text str_cat g_scr @ 0 14 tui_cell_text str_cat message\r" "4x40" lev
    last-row "é🇵🇱👨‍👩‍👧" assert-str=
    "g.txt" "éx 🇵🇱y 👍🏽z 👨‍👩‍👧w\n" "" "4x40" lev out " 1 éx 🇵🇱y 👍🏽z 👨‍👩‍👧w\n" assert-contains
    "g.txt" "éx 🇵🇱y 👍🏽z 👨‍👩‍👧w\n" "lllx" "4x40" lev out " 1 éx y 👍🏽z" assert-contains out "1:4 " assert-contains
    "g.txt" "éx 🇵🇱y 👍🏽z 👨‍👩‍👧w\n" "x" "4x40" lev out " 1 x 🇵🇱y" assert-contains
    "g.txt" "éx 🇵🇱y 👍🏽z 👨‍👩‍👧w\n" "$i^?^?\e" "4x40" lev out " 1 éx 🇵🇱y 👍🏽zw\n" assert-contains
    "g.txt" "éx 🇵🇱y 👍🏽z 👨‍👩‍👧w\n" "$h" "4x40" lev out "1:12 " assert-contains
end

test "an L2 file: the stack after each line as virtual text (:set stackhints, stackline)"
    "q.sl" "import stdlib.sl\n\nword main\n    3 dup\n    + puti\n    0\nend\n" ":set stackhints\r" "10x40" lev
    out " 4     3 dup [3:int 3:int]\n 5     + puti []\n 6     0 [0:int]\n" assert-contains
    "q.sl" "import stdlib.sl\n\nword main\n    3 dup\n    + puti\n    0\nend\n" ":set stackhints stackline\r5G" "10x40" lev
    out " 4     3 dup\n 5     + puti []\n 6     0\n" assert-contains
    "q.sl" "import stdlib.sl\n\nword main\n    3 dup\n    + puti\n    0\nend\n" "" "10x40" lev out " 4     3 dup\n" assert-contains
    # (as the text changes; dim and italic)
    "q.sl" "import stdlib.sl\n\nword main\n    3 dup\n    + puti\n    0\nend\n" ":set stackhints\r4GA 1\e" "10x40" lev out " 4     3 dup 1 [3:int 3:int 1:int]\n 5     + puti [3:int]\n" assert-contains
    "q.sl" "import stdlib.sl\n\nword main\n    3 dup\n    + puti\n    0\nend\n" ":set stackhints\r" 3 14 cell-attr-keys "10x40" lev last-row "2308" assert-str=
end

[*] -> [*, addr:ptr | len:int]
word kinds-prog "import stdlib.sl\nmacro twice2 `2 *` emit ;\n:asm nop2 {\n} ;\nword ctw 1 end compile-only\nword main\n    3 let a b in a twice2 nop2 end\n    3 for k in k drop end\n    ctw 0\nend\n" end

# 400 words with locals, some of them compile-time words, all used.
[*] -> [*, addr:ptr | len:int]
word kinds-long
    32768 strbuf_new "import stdlib.sl\n" strbuf_append
    400 for k in
        "word w" strbuf_append k strbuf_append_int "\n    b1 a\n    let a b" strbuf_append k 7 % strbuf_append_int
        " in a b1 w" strbuf_append k 37 * 400 % strbuf_append_int " let c in c w60 w120 end end\nend\n" strbuf_append
        k 60 % 59 == if "immediate\n" strbuf_append end
    end
    strbuf_detach
end

test "an L2 file: the colours by kind after changes are those of the whole text"
    # (kinds-check: every line's colours, as found from the ones known before
    # the change, and from the whole text; both added to files)
    "word kinds-dump 65536 strbuf_new line-count for l in cbuf l l line-text nip kinds-line if g_semb @ strbuf_str strbuf_append end 10 strbuf_append_char end 2 pick 2 pick 2 pick strbuf_str file_append ignore strbuf_free 2drop end\nword kinds-check \"kinds.txt\" kinds-dump kinds-forget \"whole.txt\" kinds-dump end\n" init
    # (block ends missing and too many, a word marked and no longer, new
    # words, names, a comment and a quote, lines gone)
    "|:302\rA let x in let b1 in let a in\e|:9\rA end\e|:240\rA immediate\e|:240\r$dawx|:20\rO    b3 let b1 in end\e|:400\r3dd|:301\rA end end end\e|:2\rOword b1 1 end immediate\e|:500\rA # \"\e|:120\rA \"\e|:120\r$x|:7\rdd|:2\rdd" "|" split
    let ks in
        ":l2 kinds-check\r" "" str_cat
        let keys keysn in
            ks strlist_len for k in keys keysn ks k strlist_get str_cat ":l2 kinds-check\r" str_cat keysn! keys! end
            "k.sl" kinds-long keys keysn "14x40" lev
        end
    end
    "kinds.txt" read-scratch
    let a n in
        n 50000 assert>
        a n "whole.txt" read-scratch assert-str=
    end
end

[*] -> [*, addr:ptr | len:int]
word lets-prog "import stdlib.sl\nword main\n    1 \"x\" let n s:str in s.len n+! end 0\nend\n" end

test-each "an L2 file: a page's text is coloured as HTML, the code in it as L2"
    # (row, column with the 3 of the line numbers; yellow 1024, green 768, blue 3329, grey 2304, a compile-time word 2560)
    ( 1 3 "2560" ) ( 1 8 "3329" )
    ( 2 7 "1024" ) ( 2 8 "1024" ) ( 2 10 "0" ) ( 2 16 "768" ) ( 2 19 "768" ) ( 2 22 "1024" )
    ( 2 23 "0" ) ( 2 28 "3329" ) ( 2 29 "0" ) ( 2 31 "1024" ) ( 2 33 "3329" ) ( 2 35 "0" ) ( 2 36 "1024" )
    ( 3 7 "2304" ) ( 3 19 "0" ) ( 3 24 "3329" ) ( 3 25 "1024" ) ( 4 3 "1024" ) ( 5 3 "1024" ) ( 5 8 "3329" )
    let row col attr:str in
        "p.sl" "import web/html.sl\npage p(n:int)\n    <b title=\"it's\">word {n if} x</b>\n    {# a word } word {end}\nend\nword main 0 end\n" "" row col cell-attr-keys "14x50" lev last-row attr assert-str=
    end
end

test "an L2 file: words coloured by kind (macros, :asm words, compile-time words, locals), :set nowordkinds"
    # (tui.sl's attributes: bright magenta 3584, bright green 2816, bright red 2560,
    # bright cyan italic 3844)
    "k.sl" kinds-prog "" 6 22 cell-attr-keys "14x40" lev last-row "3584" assert-str=
    "k.sl" kinds-prog "" 6 29 cell-attr-keys "14x40" lev last-row "2816" assert-str=
    "k.sl" kinds-prog "" 8 7 cell-attr-keys "14x40" lev last-row "2560" assert-str=
    "k.sl" kinds-prog "" 6 13 cell-attr-keys "14x40" lev last-row "3844" assert-str=
    "k.sl" kinds-prog "" 6 20 cell-attr-keys "14x40" lev last-row "3844" assert-str=
    "k.sl" kinds-prog "" 7 13 cell-attr-keys "14x40" lev last-row "3844" assert-str=
    "k.sl" kinds-prog "" 7 18 cell-attr-keys "14x40" lev last-row "3844" assert-str=
    # (the definition's name keeps its colour)
    "k.sl" kinds-prog "" 4 8 cell-attr-keys "14x40" lev last-row "3329" assert-str=
    "k.sl" kinds-prog ":set nowordkinds\r" 6 22 cell-attr-keys "14x40" lev last-row "0" assert-str=
    # (the same from l2lsp's semantic tokens, the definition's name too; ctw's
    # use there is underlined as an error)
    "k.sl" kinds-prog ":set l2lsp\r" 6 29 cell-attr-keys "14x40" lev last-row "2816" assert-str=
    "k.sl" kinds-prog ":set l2lsp\r" 4 8 cell-attr-keys "14x40" lev last-row "2560" assert-str=
    "k.sl" kinds-prog ":set l2lsp\r" 6 20 cell-attr-keys "14x40" lev last-row "3844" assert-str=
    "k.sl" kinds-prog ":set l2lsp\r" 7 18 cell-attr-keys "14x40" lev last-row "3844" assert-str=
    # (the operands an :asm word declares)
    "o.sl" "import stdlib.sl\n[*, a:any:rax | b:any:rbx] -> [* | c:any:rax]\n:asm f { add rax, rbx } ;\nword main 0 end\n" "" 1 14 cell-attr-keys "14x70" lev last-row "1792" assert-str=
    "o.sl" "import stdlib.sl\n[*, a:any:rax | b:any:rbx] -> [* | c:any:rax]\n:asm f { add rax, rbx } ;\nword main 0 end\n" "" 1 37 cell-attr-keys "14x70" lev last-row "1792" assert-str=
    # (an effect above a word: cyan as its comments, the word named `*` too)
    "o.sl" "import stdlib.sl\n[*, a:any:rax | b:any:rbx] -> [* | c:any:rax]  # sum\n:asm f { add rax, rbx } ;\nword main 0 end\n" "" 1 14 cell-attr-keys "14x70" lev last-row "1792" assert-str=
    "o.sl" "import stdlib.sl\n[*, a:any:rax | b:any:rbx] -> [* | c:any:rax]  # sum\n:asm f { add rax, rbx } ;\nword main 0 end\n" "" 1 7 cell-attr-keys "14x70" lev last-row "1792" assert-str=
    # (a let's names, NAME:KIND, NAME.len and NAME!)
    "l.sl" lets-prog "" 2 17 cell-attr-keys "14x50" lev last-row "3844" assert-str=
    "l.sl" lets-prog "" 2 19 cell-attr-keys "14x50" lev last-row "3844" assert-str=
    "l.sl" lets-prog "" 2 28 cell-attr-keys "14x50" lev last-row "3844" assert-str=
    "l.sl" lets-prog "" 2 31 cell-attr-keys "14x50" lev last-row "3844" assert-str=
end

[*] -> [*, addr:ptr | len:int]
word asm-prog "import stdlib.sl\n\nword twice\n    2 *\n    dup drop\nend\n\nword main\n    3 twice\n    puti cr 0\nend\n" end

test "an L2 file: :asm, the word's machine code in a pane, its cursor and the source's together"
    # (the word whose body the cursor is in; its size and -O level at the top)
    "a.sl" asm-prog "4G:asm\r" "16x100" lev
    out "│ 1 ; twice  " assert-contains out " bytes  -O2\n" assert-contains
    out "│ 2     ; a.sl:4  2 *\n" assert-contains out "│ [asm]" assert-contains
    out "imul qword [r12]" assert-contains
    # (the source's line moved to: the pane's cursor on its code; and back)
    "a.sl" asm-prog "4G:asm\r" "16x100" lev out "[asm]                                   2:5" assert-contains
    "a.sl" asm-prog "4G:asm\rj" "16x100" lev out "│10     ; a.sl:5  dup drop" assert-contains
    "a.sl" asm-prog "4G:asm\rj" "16x100" lev out "[asm]                                  10:5" assert-contains
    "a.sl" asm-prog "4G:asm\r^Wl8j" "16x100" lev out " a.sl                                   5:5" assert-contains
    # (the word a token names; -O0 to -O3; built again at :w; another window's size)
    "a.sl" asm-prog "9Gw:asm -O0\r" "16x100" lev out "│ 1 ; twice  " assert-contains out " bytes  -O0\n" assert-contains
    "a.sl" asm-prog "4G:asm\r^Wl:asm -O3\r" "16x100" lev out " bytes  -O3\n" assert-contains
    "a.sl" asm-prog "4G:asm\r5Go    7 drop\e:w\r" "20x100" lev out "; a.sl:6  7 drop" assert-contains
    "a.sl" asm-prog "4G:asm\r^W>" "16x100" lev out "│ 1 ; twice  " assert-contains
    # (a build error in the pane; outside a word, or not L2)
    "a.sl" "import stdlib.sl\nword main bad 0 end\n" "2G:asm main\r" "12x100" lev
    out "│ 1 ; main  -O2: the build failed\n" assert-contains out "unknown word 'bad" assert-contains
    "a.sl" asm-prog ":asm\r" "12x100" lev last-row "asm: no word here" assert-str=
    "t.txt" "x\n" ":asm\r" "12x100" lev last-row "asm: not an L2 file" assert-str=
    # (its copy and the files it built removed)
    "." scratch-path listdir ignore
    let dl in 0 dl dl_len for j in j dl swap dl_name ".lev-" starts_with? or end assert-false dl dl_free end
end

test "an L2 file: :effect, the words with a stack effect's shape in a picker"
    "q.sl" "import stdlib.sl\n\n[* | a:any] -> [* | b:any]\nword twice 2 * end\n\n[* | a:any] -> [*, b:any | c:any]\nword pair dup end\n" ":effect [* | any] -> [* | y:any]\r" "16x80" lev
    out "│  twice  [* | a:any] -> [* | b:any]  q.sl" assert-contains out "pair  [" assert-not-contains
    out "│  neg  [* | x:any] -> [* | any]  core.sl" assert-contains
    "q.sl" "import stdlib.sl\n\n[* | a:any] -> [* | b:any]\nword twice 2 * end\n\n[* | a:any] -> [*, b:any | c:any]\nword pair dup end\n" ":effect [*|n]->[*,a|b]\rpair\r" "16x80" lev out "7:6" assert-contains
    "q.sl" "import stdlib.sl\n" ":effect nothing\r" "16x80" lev last-row "effect: a stack effect, as [*, ptr | int] -> [* | int]" assert-str=
    "q.sl" "import stdlib.sl\n" ":effect [*, a:any, ...] -> [*]\r" "16x80" lev last-row "effect: a stack effect, as [*, ptr | int] -> [* | int]" assert-str=
    # (with :set l2lsp: the server's workspace/symbol, effect:EFFECT)
    "" fake-lsp
    "\"l2\" \".sl\" \"" __lev_fake @ dup strlen str_cat " --log " str_cat "lsp.log" scratch-path str_cat "\" lsp-server\n" str_cat init
    "q.sl" "import stdlib.sl\n" ":set l2lsp\r:effect [* | a:any] -> [* | b:any]\r" "16x80" lev
    lsp-log "query effect:[* | a:any] -> [* | b:any]\n" assert-contains
    0 __lev_init!
end

# What the fuzzer's key sequences are made of (^X: Ctrl-X): motions,
# operators, modes, windows, folds, registers, a few : commands; none
# that quits or runs a program.
[*] -> [* | list:ptr]
word fuzz-pieces
    "j k h l w b e W B E 0 $ ^^ gg G x X dd dw cw cc yy p P u ^R o O i a A I ^[ ^[ abc ^M v V ^V > < J ~ . n N * # % fa tb ; , /a^M ?b^M zf zo zc za zR zM zd ^Wv ^Ws ^Ww ^Wc ^Wo ^W> ^W+ ^W= gt gT ma 'a `a qa q @a \"ay \"ap \"+p ^A ^X 2 3 ^I gv gi ge ^E ^Y ^O ^D ^U ^F ^B R r s S C D Y ^C ^N ^? ^H ^W ^U ^K ^^ :sp^M :vs^M :tabnew^M :tabc^M :s/a/b/g^M :g/a/d^M :sort^M :%norm_Ax^M :3,4fold^M :e!^M :bn^M :ls^M :copen^M :help^M :set_nu!^M :undo^M :redo^M"
    # (a copy: the pieces are changed in place)
    str_copy 32 split_char
    # (_ a space inside a piece)
    dup strlist_len for j in
        j over swap strlist_get
        let a n in n for k in k a swap + dup u8@ 95 == if 32 u8! else drop end end end
    end
end

# The next number from the seed (an LCG; n from 0 to 2^31).
[* | seed:int] -> [*, seed:int | n:int]
word fuzz-next 1103515245 * 12345 + 2147483647 band dup end

test "the keys fuzzed: no crash, no hang (a fixed seed; LEV_FUZZ_RUNS and LEV_FUZZ_SEED for more)"
    "e.txt" "abc\nbab\n\tcab ab\nlast line a\n\nb b b\n" write-scratch 2drop
    fuzz-pieces
    "LEV_FUZZ_SEED" getenv if parse_int drop else 2drop 7 end
    "LEV_FUZZ_RUNS" getenv if parse_int drop else 2drop 200 end
    0
    let ps seed_ runs bad_ in
        runs for
            # (1 to 40 pieces, a screen from 3x10 to 32x109)
            256 strbuf_new
            seed_ fuzz-next 40 % 1 + swap seed_!
            for seed_ fuzz-next ps strlist_len % swap seed_! ps swap strlist_get strbuf_append end
            strbuf_detach ctl-keys
            seed_ fuzz-next 30 % 3 + swap fuzz-next 100 % 10 + swap seed_!
            let ka kn rows cols in
                lev-cmd
                "--screen" cmd_arg rows int>str str_copy 2dup >r >r "x" str_cat cols int>str str_cat r> r> str_free
                let sa sn in sa sn cmd_arg sa sn str_free end
                "--keys" cmd_arg ka kn cmd_arg "-u" cmd_arg "NONE" cmd_arg "e.txt" cmd_arg
                "--compiler" cmd_arg compiler-path cmd_arg "L2_ROOT" root cmd_env
                "LEV_CLIPBOARD" "internal" cmd_env "XDG_STATE_HOME" "state" scratch-path cmd_env
                scratch cmd_cwd
                dup cmd_capture
                let cmd oa on ea en code in
                    code 0 != if
                        "lev failed (" ewrite_buf code int>str ewrite_buf ") on the keys " ewrite_buf ka kn ewrite_buf
                        " at " ewrite_buf rows int>str ewrite_buf "x" ewrite_buf cols int>str eputs
                        ea en eputs
                        1 bad_+!
                    end
                    cmd cmd_free oa on str_free ea en str_free
                end
                ka kn str_free
                # (the file as it was: a :w of a fuzzed run kept out of the next)
                "e.txt" "abc\nbab\n\tcab ab\nlast line a\n\nb b b\n" write-scratch 2drop
            end
            bad_ 5 >= if break end
        end
        bad_ 0 assert=
        ps strlist_free
    end
end
