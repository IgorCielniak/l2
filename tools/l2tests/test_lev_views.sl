# test_lev_views - what lev shows that is no file (a binary file's bytes, the
# help, lists, diffs, ...) is never written over a file, without a terminal:
# the files after the keys, and after lev ended.

import ./lev_screen.sl

const PROG "import stdlib.sl
macro twice2 (x) `$x $x +` emit ;
word main
    twice2 3 twice2 4 + puti cr
    0
end
"

#lev-keys [*, keys | keys_len] -> [*]
# The editor run in the scratch directory on p.sl: `out` is the screen.
word lev-keys
    let ka kn in
        g_lev_tool "lev" _sup_tool dup strlen cmd_new 120000 cmd_timeout cmd_tied
        "--screen" cmd_arg "24x110" cmd_arg "-u" cmd_arg "NONE" cmd_arg "--keys" cmd_arg ka kn cmd_arg
        "p.sl" cmd_arg "--compiler" cmd_arg compiler-path cmd_arg
        "L2_ROOT" root cmd_env "LEV_CLIPBOARD" "internal" cmd_env "XDG_STATE_HOME" "state" scratch-path cmd_env
        scratch cmd_cwd run ok
    end
end

#files [*] -> [*]
# p.sl, and a.bin of 5000 bytes with links to it.
word files
    "p.sl" PROG write-scratch 2drop
    "rm -rf a.bin link.bin hard.bin new.txt a.copy sub; mkdir -p sub state; i=0; while [ $i -lt 1000 ]; do printf '\\000\\n\\r\\377%d' $((i%10)); i=$((i+1)); done > a.bin
cp a.bin a.copy; chmod 640 a.bin; ln -s a.bin link.bin; ln a.bin hard.bin" sh
end

#same [*] -> [*]
# Every file is what files left, and no other is there.
word same
    "cmp a.bin a.copy && stat -c %a a.bin && ls | grep -v '^build$'" sh
    err "" assert-str= out "640\na.bin\na.copy\nhard.bin\nlink.bin\np.sl\nstate\nsub\n" assert-str=
    "p.sl" read-scratch PROG assert-str=
end

const ONLY_SHOWN "a binary file is only shown"

test-each "a hex view is not written" (
    ":w\r" ) ( ":w!\r" ) ( ":w a.bin\r" ) ( ":w! a.bin\r" ) ( ":w! ./sub/../a.bin\r" ) ( ":w! link.bin\r" ) ( ":w! hard.bin\r"
    ) ( ":w new.txt\r" ) ( ":w >> a.bin\r" ) ( ":1,2w! a.bin\r" ) ( ":1w! >> a.bin\r" ) ( ":w !cat > a.bin\r" ) ( ":1,2w !cat > a.bin\r"
    ) ( ":wq\r" ) ( ":wq!\r" ) ( ":wq! a.bin\r" ) ( ":windo w! a.bin\r" ) ( ":g/0/w! a.bin\r" ) ( ":l2 ex-write drop\r"
)
    let k kn in
        files
        # (the bytes; with a format, and from its listing)
        ":hex a.bin\r" k kn str_cat lev-keys out ONLY_SHOWN assert-contains same
        ":hex a.bin GzipHead\r" k kn str_cat lev-keys out ONLY_SHOWN assert-contains same
        ":hex a.bin GzipHead\r" k kn str_cat ":only\r:qa!\r" str_cat lev-keys same
        # (changed first, as far as that goes)
        ":hex a.bin\rix\e:%d\r:%s/0/1/g\r" k kn str_cat ":qa!\r" str_cat lev-keys same
    end
end

test-each "nor by these, which do nothing to it" (
    ":x\r" ) ( "ZZ" ) ( ":up\r" ) ( ":wa\r" ) ( ":wa!\r" ) ( ":wqa!\r" ) ( ":xa!\r" ) ( ":sav a.bin\r" ) ( ":sav! a.bin\r" ) ( ":sav! new.txt\r:w!\r"
    ) ( ":f a.bin\r:w!\r" ) ( ":f new.txt\r:w!\r" ) ( ":bufdo w!\r" ) ( ":l2 cbuf buf-write drop\r" ) ( ":e!\r:w!\r" ) ( ":recover\r:w!\r"
    ) ( ":mksession! state/s\r" ) ( ":w new.txt\r:w!\r:wa!\r" ) ( ":sp\r:wq!\r:x\r" ) ( ":q!\r" )
    let k kn in
        files
        ":hex a.bin\r" k kn str_cat lev-keys same
        ":hex a.bin\r" k kn str_cat ":wa!\r:qa!\r" str_cat lev-keys same
        ":hex a.bin GzipHead\r" k kn str_cat ":wqa!\r" str_cat lev-keys same
    end
end

test-each "a view's text goes to another file, never to one open here" (
    "the help" ":help\r" )
    ( "the quickfix list" ":grep twice2 p.sl\r:copen\r^Wj" )
    ( "a directory" ":e .\r" )
    ( "an expansion" "4G:expand\r" )
    ( "a word's comment" ":doc puts\r" )
    ( "the machine code" ":asm main\r^Wl" )
    ( "a terminal" ":term echo a\r" )
    ( "a script's" ":l2 \"[notes]\" \"a\\nb\\n\" pane\r"
)
    let what whatn k kn in
        files
        k kn ctl let o on in
            o on ":w\r" str_cat lev-keys out "not a file's buffer" assert-contains same
            o on ":w! p.sl\r" str_cat lev-keys out "p.sl is open here" assert-contains same
            o on ":w! sub/../p.sl\r" str_cat lev-keys out "is open here" assert-contains same
            o on ":w! >> p.sl\r" str_cat lev-keys out "p.sl is open here" assert-contains same
            o on ":1w! p.sl\r" str_cat lev-keys out "p.sl is open here" assert-contains same
            o on ":sav! p.sl\r" str_cat lev-keys out "not a file's buffer" assert-contains same
            o on ":f p.sl\r" str_cat lev-keys out "not a file's buffer" assert-contains same
            o on ":wq!\r:wa!\r:x!\r:qa!\r" str_cat lev-keys same
            # (a copy, and the view stays one)
            o on ":w new.txt\r" str_cat lev-keys out "\"new.txt\" " assert-contains out "written" assert-contains
            "wc -c < new.txt; rm new.txt" sh out "0\n" assert-str!= same
            o on ":w new.txt\r:w\r" str_cat lev-keys out "not a file's buffer" assert-contains "rm new.txt" sh same
        end
    end
end
