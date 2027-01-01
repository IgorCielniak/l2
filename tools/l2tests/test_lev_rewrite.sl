# test_lev_rewrite - search and replace by structure in lev
# (tools/lev/rewrite.sl: :rewrite), without a terminal: the files the keys
# leave and the screen.  What patterns match is test_rewrite.sl's.

import ./tools_support.sl

global g_lev_tool           # the editor this test built (a path), or 0

const ONE "import stdlib.sl

word a
    dup 0 ==    # nothing
    if drop end
end

word b
    dup
    0 == if drop end
end
"

const TWO "word c dup 0 == if 1 end end
word d \"dup 0 ==\" puts end
"

# The editor run in the scratch directory on one.sl, beside it sub/two.sl;
# `out` is the screen.
[*, keys:ptr | keys_len:int] -> [*]
word lev-on
    let ka kn in
        "sub" scratch-path mkdir_p ignore
        "one.sl" ONE write-scratch 2drop "sub/two.sl" TWO write-scratch 2drop
        g_lev_tool "lev" _sup_tool dup strlen cmd_new 120000 cmd_timeout cmd_tied
        "--screen" cmd_arg "24x110" cmd_arg "-u" cmd_arg "NONE" cmd_arg "--keys" cmd_arg ka kn cmd_arg
        "one.sl" cmd_arg "--compiler" cmd_arg compiler-path cmd_arg
        "L2_ROOT" root cmd_env "LEV_CLIPBOARD" "internal" cmd_env "XDG_STATE_HOME" "state" scratch-path cmd_env
        scratch cmd_cwd run ok
    end
end

# The files the keys, then :wa, leave.
[*, keys:ptr, keys_len:int, one:ptr, one_len:int, two:ptr | two_len:int] -> [*]
word leaves
    let ka kn oa on ta tn in
        ka kn "\n:wa\r" str_cat lev-on
        "one.sl" read-scratch oa on assert-str=
        "sub/two.sl" read-scratch ta tn assert-str=
    end
end

const ONE_NEW "import stdlib.sl

word a
    0=?    # nothing
    if drop end
end

word b
    0=? if drop end
end
"

const TWO_NEW "word c 0=? if 1 end end
word d \"dup 0 ==\" puts end
"

const CMD ":rewrite 'dup 0 ==' '0=?'"

test "the places are listed with what would be there, and one question asked"
    CMD "\r" str_cat lev-on
    out "one.sl:4:5: dup 0 == -> 0=?" assert-contains
    out "one.sl:9:5: dup 0 == -> 0=?" assert-contains
    out "sub/two.sl:1:8: dup 0 == -> 0=?" assert-contains
    out "3 places in 2 files: replace all of them? (y, n, c: ask for each)" assert-contains
    CMD "\ry" str_cat lev-on
    out "3 places replaced in 2 files (:wa saves them)" assert-contains
end

test "y changes every file, n and Esc none"
    CMD "\ry" str_cat ONE_NEW TWO_NEW leaves
    CMD "\rn" str_cat ONE TWO leaves
    CMD "\r^[" str_cat ONE TWO leaves
end

test "one undo takes a file's change back"
    CMD "\ryu" str_cat ONE TWO_NEW leaves
end

test "c asks for each place"
    CMD "\rcyny" str_cat
    "import stdlib.sl

word a
    0=?    # nothing
    if drop end
end

word b
    dup
    0 == if drop end
end
" TWO_NEW leaves
    CMD "\rcnq" str_cat ONE TWO leaves
    CMD "\rcna" str_cat ONE "    dup 0 ==    # nothing" "    dup 0 ==    # nothing" replace
    "    dup\n    0 == if" "    0=? if" replace TWO_NEW leaves
    CMD "\rcyy^[" str_cat ONE TWO leaves
    CMD "\rc" str_cat lev-on out "(1 of 3) dup 0 == -> 0=? (y/n/a/q, Esc: change nothing)" assert-contains
end

test "a file, the lines of a range, a word"
    CMD " sub\ry" str_cat ONE TWO_NEW leaves
    CMD " %\ry" str_cat ONE_NEW TWO leaves
    ":1,6rewrite 'dup 0 ==' '0=?'\ry" ONE "dup 0 ==    #" "0=?    #" replace TWO leaves
    ":rewrite --in c 'dup 0 ==' \"0=?\"\ry" ONE TWO_NEW leaves
end

test "without a replacement it only finds; what is wrong is said"
    ":rewrite 'dup 0 =='\r" lev-on
    out "sub/two.sl:1:8: dup 0 ==" assert-contains out "(1 of 3) dup 0 ==" assert-contains
    ":rewrite '$x:foo' 1\r" lev-on out "rewrite: '$x:foo': there is no kind 'foo'" assert-contains
    ":rewrite 'swap' 'over'\r" lev-on out "nothing found: rewrite 'swap' 'over'" assert-contains
    ":rewrite 'swap\r" lev-on out "rewrite: a quote without its end" assert-contains
    ":rewrite a b none.sl\r" lev-on out "rewrite: there is no none.sl" assert-contains
    ":help rewrite\r" lev-on out "SEARCH AND REPLACE BY STRUCTURE" assert-contains
end
