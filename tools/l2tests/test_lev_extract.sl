# test_lev_extract - the code selected made a word of its own in lev
# (tools/lev_extract.sl: gx, :extract), without a terminal: the file the
# keys leave and the screen.  What can be extracted, and how, is
# test_extract.sl's.

import ./tools_support.sl

global g_lev_tool           # the editor this test built (a path), or 0

const SUMS "import stdlib.sl

[*, p:ptr | n:int] -> [* | s:int]
word sum_sq
    let p n in
        0
        n for i in
            p i 8 * + @    # the cell
            dup *
            +
        end
    end
end

[*, p:ptr | n:int] -> [* | s:int]
word more
    let p n in 1 n for i in p i 8 * + @ dup * + end end
end

word main 0 end
"

# The editor run on e.sl with the text and the keys; `out` is the screen.
[*, text:ptr, text_len:int, keys:ptr | keys_len:int] -> [*]
word lev-on
    let ta tn ka kn in
        "e.sl" ta tn write-scratch 2drop
        g_lev_tool "lev" _sup_tool dup strlen cmd_new 120000 cmd_timeout cmd_tied
        "--screen" cmd_arg "14x110" cmd_arg "-u" cmd_arg "NONE" cmd_arg "--keys" cmd_arg ka kn cmd_arg
        "e.sl" cmd_arg "--compiler" cmd_arg compiler-path cmd_arg
        "L2_ROOT" root cmd_env "LEV_CLIPBOARD" "internal" cmd_env "XDG_STATE_HOME" "state" scratch-path cmd_env
        scratch cmd_cwd run ok
    end
end

# The file the keys, then :w, leave.
[*, text:ptr, text_len:int, keys:ptr, keys_len:int, expected:ptr | expected_len:int] -> [*]
word leaves
    let ta tn ka kn ea en in
        ta tn ka kn "\n:w\r" str_cat lev-on
        "e.sl" read-scratch ea en assert-str=
    end
end

# SUMS with the first OLD replaced.
[*, old:ptr, old_len:int, new:ptr | new_len:int] -> [*, addr:ptr | len:int]
word swapped
    let oa on na nn in
        SUMS oa on index_of
        let i in
            i 0 < if "not in SUMS" fail-test end
            SUMS let a n in a i na nn str_cat a i + on + n i - on - str_cat end
        end
    end
end

# SUMS after the first place alone.
[*] -> [*, addr:ptr | len:int]
word extracted-one
    "p i 8 * + @    # the cell
            dup *" "p i cell-sq" swapped
    let a n in
        a n "[*, p:ptr | n:int]" index_of
        let i in
            a i "[*, p:ptr | i:int] -> [* | any]
word cell-sq
    8 * + @    # the cell
    dup *
end

" str_cat a i + n i - str_cat
        end
    end
end

test "gx asks for the name; one undo takes all of it back"
    SUMS "8G^vj$gxcell-sq\rn" extracted-one leaves
    SUMS "8G^vj$gxcell-sq\rnu" SUMS leaves
    # (the whole lines, a selection within the words)
    SUMS "8GVjgxcell-sq\rn" extracted-one leaves
    SUMS "8GVj:extract cell-sq\rn" extracted-one leaves
    SUMS ":8,9extract cell-sq\rn" extracted-one leaves
    # the cursor is on the name: typing goes on there
    SUMS "8GVjgxcell-sq\rnix\e" lev-on
    out "p i xcell-sq" assert-contains
end

test "the other places: asked for, with their lines"
    SUMS "8GVjgxcell-sq\r" lev-on
    out "the same code is in 1 other place (line 17): replace it too? (y/n, Esc: change nothing)" assert-contains
    SUMS "8GVjgxcell-sq\ry" lev-on
    out "new word cell-sq, used in 2 places" assert-contains
    out "p i cell-sq" assert-contains
    SUMS "8GVjgxcell-sq\ryu" SUMS leaves
    SUMS "8GVjgxcell-sq\r\e" SUMS leaves
    # (a place with a comment in it is left alone: its comment would be lost)
    SUMS "17Gf8Fpv2f*gxcell-sq\r" lev-on
    out "new word cell-sq" assert-contains
    out "used in" assert-not-contains
end

test "a place before the word the selection is in"
    "import stdlib.sl\nword a 2 3 * 1 + end\nword b 2 3 * 5 + end\nword main a b + end\n" "3Gf2vf*gxsix\ry"
    "import stdlib.sl\nword a six 1 + end\n[*] -> [* | int]\nword six 2 3 * end\n\nword b six 5 + end\nword main a b + end\n" leaves
end

test "why not, and nothing changed"
    SUMS "7GVgx" lev-on
    out "extract: the selection has 'for', but not all of its block (line 7)" assert-contains
    SUMS "8GVjgxdup\r" lev-on
    out "extract: there is a word 'dup' already, in core.sl" assert-contains
    SUMS "8GVjgxdup\r" SUMS leaves
    SUMS ":extract part\r" lev-on
    out "extract: select the code first (v)" assert-contains
    # a block of columns, another kind of file
    SUMS 16 strbuf_new "8G^" strbuf_append 22 strbuf_append_char "jgx" strbuf_append strbuf_detach lev-on
    out "extract: a block of columns is no piece of code" assert-contains
    SUMS "8GVj\e:e t.txt\r:extract x\r" lev-on
    out "extract: not an L2 file" assert-contains
end

test "its help"
    SUMS ":help extract\r" lev-on
    out "A PART OF A WORD AS A WORD OF ITS OWN" assert-contains
end
