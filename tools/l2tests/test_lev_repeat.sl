# test_lev_repeat - repeated code made a word in lev, and the words compared
# with what they were (tools/lev_repeat.sl: :repeated, gX, gR, :same),
# without a terminal: the file the keys leave and the screen.  What is found
# is test_lints.sl's, what the comparison says test_l2extract.sl's.

import ./tools_support.sl

global g_lev_tool           # the editor this test built (a path), or 0

const PRICES "import stdlib.sl

#area [*, x:int | y:int] -> [* | n:int]
word area
    let x y in
        x y > if x 3 * y 5 * + dup 9 < if drop 9 end dup 100 > if drop 100 end else 0 end
    end
end

#price [*, x:int | y:int] -> [* | n:int]
word price
    let x y in
        x 3 * y 5 * + dup 9 < if drop 9 end dup 100 > if drop 100 end 7 +
    end
end

#limit [* | n:int] -> [* | n:int]
word limit 0 max 50 min dup 25 == if drop 0 end dup 13 == if drop 1 end end

#third [*, x:int | y:int] -> [* | n:int]
word third
    let x y in
        x y + 0 max 50 min dup 25 == if drop 0 end dup 13 == if drop 1 end
        x 3 * y 5 * + dup 9 < if drop 9 end dup 100 > if drop 100 end *
    end
end

word main 5 3 area puti 1 2 price puti 4 5 third puti cr 0 end
"

#lev-on [*, text, text_len, keys | keys_len] -> [*]
# The editor run on e.sl with the text and the keys; `out` is the screen.
word lev-on
    let ta tn ka kn in
        "e.sl" ta tn write-scratch 2drop
        g_lev_tool "lev" _sup_tool dup strlen cmd_new 120000 cmd_timeout cmd_tied
        "--screen" cmd_arg "30x150" cmd_arg "-u" cmd_arg "NONE" cmd_arg "--keys" cmd_arg ka kn cmd_arg
        "e.sl" cmd_arg "--compiler" cmd_arg compiler-path cmd_arg
        "L2_ROOT" root cmd_env "LEV_CLIPBOARD" "internal" cmd_env "XDG_STATE_HOME" "state" scratch-path cmd_env
        scratch cmd_cwd run ok
        scratch listdir
        let d in
            d dl_len for i in d i dl_name ".l" starts_with? if "a copy was left there" fail-test end end
            d dl_free
        end
    end
end

@timeout 300000
test ":repeated: the findings on the quickfix list, from one to the next, and all places of one"
    PRICES ":repeated\r" lev-on
    out "e.sl:6:18: 21 tokens that are here 3 times" assert-contains
    out "e.sl:23:15: 18 tokens that are the body of 'limit'" assert-contains
    out "(1 of 2) 21 tokens that are here 3 times" assert-contains
    PRICES ":repeated\r\n:cn\r" lev-on
    out "(2 of 2) 18 tokens that are the body of 'limit'" assert-contains
    PRICES ":repeated\r\ngR\n:cn\r:cn\r" lev-on
    out "(3 of 3) place 3 of 3: 21 tokens" assert-contains
    out "e.sl:24:9: place 3 of 3" assert-contains
    "import stdlib.sl\nword main 0 end\n" ":repeated\r" lev-on out "no repeated code" assert-contains
end

@timeout 300000
test "gX: the name asked for, all places replaced, one undo, and the words compared"
    PRICES ":repeated\r\ngXcost\r\n:w\r\n:same\r" lev-on
    "e.sl" read-scratch "#cost [*, x:int | y:int] -> [* | x2:int]\nword cost\n    let x y in\n" assert-contains
    "e.sl" read-scratch "x y > if x y cost else 0 end\n" assert-contains
    "e.sl" read-scratch "        x y cost 7 +\n" assert-contains
    "e.sl" read-scratch "        x y cost *\n" assert-contains
    out "same code: area, price, third compile to what they were, with cost inlined" assert-contains
    # (without a list first, at a place's line; one undo)
    PRICES "13Gdd13G:u\r13G:repeated! cost\r\n:w\r" lev-on
    "e.sl" read-scratch "inline word cost\n" assert-contains
    PRICES "13G:repeated cost\r\nu:w\r" lev-on
    "e.sl" read-scratch PRICES assert-str=
end

@timeout 300000
test "gX on the body of a word there is calls it"
    PRICES "23GgX\n:w\r:same\r" lev-on
    "e.sl" read-scratch "        x y + limit\n" assert-contains
    "e.sl" read-scratch "word limit 0 max 50 min dup" assert-contains
    out "same code: third compiles to what it was, with limit inlined" assert-contains
end

@timeout 300000
test ":same after :extract, and what is refused"
    PRICES "13G:13extract part\r:same\r" lev-on
    out "same code: " assert-contains
    PRICES ":same\r" lev-on out "same: no word was made yet" assert-contains
    PRICES "13G:repeated dup\r" lev-on out "repeated: there is a word 'dup' already" assert-contains
    PRICES "23G:repeated other\r" lev-on out "repeated: this is the body of 'limit': gX calls that" assert-contains
    PRICES "1G:repeated part\r" lev-on out "no repeated code at the cursor" assert-contains
    "word main nothing 0 end\n" ":repeated\r" lev-on out "repeated: the file does not compile: unknown word 'nothing'" assert-contains
    PRICES ":e t.txt\r:repeated\r" lev-on out "repeated: not an L2 file" assert-contains
    PRICES ":help repeated\r" lev-on out "REPEATED CODE" assert-contains
end
