# test_lev_fix - the fixes that the compiler's messages know, in lev
# (tools/lev/fix.sl): g., :fix and :fixall in L2 files without a language
# server.  Those of a server are in test_lev.sl, with its fake one.

import ./lev_screen.sl

const TWO "import stdlib.sl\nword main\n    3 putti cr\n    3 halloc free\n    0\nend\n"
const FIXED "import stdlib.sl\nimport hma.sl\nword main\n    3 puti cr\n    3 halloc free\n    0\nend\n"
const SEVERAL "import stdlib.sl\nword main\n    1 wait_fd ignore\n    0\nend\n"

# The editor run on f.sl (the text in it) with the keys; `out` is the screen.
[*, text:ptr, text_len:int, keys:ptr | keys_len:int] -> [*]
word lev-on
    let ta tn ka kn in
        "f.sl" ta tn write-scratch 2drop
        g_lev_tool "lev" _sup_tool dup strlen cmd_new 120000 cmd_timeout cmd_tied
        "--screen" cmd_arg "14x70" cmd_arg "-u" cmd_arg "NONE" cmd_arg "--keys" cmd_arg ka kn cmd_arg "f.sl" cmd_arg
        "L2_ROOT" root cmd_env "LEV_CLIPBOARD" "internal" cmd_env "XDG_STATE_HOME" "state" scratch-path cmd_env
        scratch cmd_cwd run ok
    end
end

[*, text:ptr | text_len:int] -> [*]
word file= "f.sl" read-scratch 2swap assert-str= end

test "g.: the line's fix, the text checked first; the message says that there is one"
    TWO ":check\r3G" lev-on out "unknown word 'putti'  g. fixes it\n" assert-contains
    TWO "3G$g.:w\r" lev-on "import stdlib.sl\nword main\n    3 puti cr\n    3 halloc free\n    0\nend\n" file=
    TWO "3G$g.u:w\r" lev-on TWO file=
    # (no check, no message, no L2 file)
    TWO "2Gg." lev-on out "fix: no message on this line" assert-contains
    TWO ":e a.txt\rg." lev-on out "fix: no language server that has fixes" assert-contains
end

test "g.: a menu when there are several"
    SEVERAL "3Gg." lev-on out "fixes 2/2" assert-contains out "add import poll.sl" assert-contains
    SEVERAL "3Gg.poll\r:w\r" lev-on "import stdlib.sl\nimport poll.sl\nword main\n    1 wait_fd ignore\n    0\nend\n" file=
    # (left: nothing is changed)
    SEVERAL "3Gg.\e:w\r" lev-on SEVERAL file=
end

test "g.: words of Forth and C, a variable with its import"
    "import stdlib.sl\nword main\n    3 4 = if 5 . then 0\nend\n" "3Gg.:fixall\r" lev-on out "2 fixes made" assert-contains
    "import stdlib.sl\nword main\n    3 4 = if 5 . then 0\nend\n" "3Gg.:fixall\r:w\r" lev-on
    "import stdlib.sl\nword main\n    3 4 == if 5 puti end 0\nend\n" file=
    "import stdlib.sl\nvariable x\nword main\n    3 for i x +! end 0\nend\n" "2Gg.5Gg.:w\r" lev-on
    "import stdlib.sl\nimport lang/gvars.sl\nglobal x\nword main\n    3 for i in i x +! end 0\nend\n" file=
end

test ":fixall: checked again until nothing certain is left, one change for u"
    TWO ":fixall\r:w\r" lev-on FIXED file=
    TWO ":fixall\r" lev-on out "2 fixes made\n" assert-contains
    TWO "4GA # x\e:fixall\ru:w\r" lev-on "import stdlib.sl\nword main\n    3 putti cr\n    3 halloc free # x\n    0\nend\n" file=
    TWO ":fixall\ru:redo\r:w\r" lev-on FIXED file=
    SEVERAL ":fixall\r" lev-on out "fixall: no certain fix, others to choose" assert-contains
    FIXED ":fixall\r" lev-on out "fixall: no certain fix\n" assert-contains
end

test "on a terminal: the same while the compiler runs beside it; typing ends it"
    "f.sl" TWO write-scratch 2drop
    "f.sl" 14 70 lev-start
    " 1 import" wait-screen ":fixall\r" keys "2 fixes made" wait-screen
    "import hma.sl" wait-screen "u" keys "3 putti cr" wait-screen
    ":fixall\rox" keys "x" wait-screen "\e" keys
    settle lev-quit
end

test "on a terminal, a language server: the mark, a menu, :fixall by rounds as its messages come"
    l2s "tools/l2tests/lev_fake_lsp.sl" root-path cmd_arg "--no-cache" cmd_arg
    "--temp-dir" cmd_arg "fake-build" scratch-path cmd_arg "-o" cmd_arg "fake_lsp" scratch-path cmd_arg
    target-env 300000 cmd_timeout run ok
    "fake.root" "" write-scratch 2drop
    "init.sl" "\"fake\" \".fk\" \"" "fake_lsp" scratch-path str_cat "\" lsp-server\n\"fake\" \"fake.root\" lsp-root\n" str_cat write-scratch 2drop
    "a.fk" "x\nteh teh teh lzy\nhuh teh\n" write-scratch 2drop
    "none.txt" 14 70 lev-start
    "none.txt" wait-screen ":source init.sl\r:e a.fk\r" keys "teh teh teh" wait-screen
    # (the message, then the mark when the cursor has rested)
    "j" keys "teh word" wait-screen "g. fixes it" wait-screen
    # (the certain one of the line first, then the choice)
    "j0g." keys "huh the" wait-screen "g." keys "write `hah`" wait-screen "hah\r" keys "hah the" wait-screen
    ":fixall\r" keys "4 fixes made" wait-screen "the the the lazy" wait-screen "hah the" wait-screen
    "u" keys "teh teh teh lzy" wait-screen "hah the" wait-screen
    settle lev-quit
end
