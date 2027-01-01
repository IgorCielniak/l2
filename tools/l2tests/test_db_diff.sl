# `l2 db --diff OLD NEW` (tools/l2diff.sl): two versions of a program and the
# first call where they do something different.  Run it with
# tools/l2tests/run.sh.

import ./tools_support.sl

# `l2 ARGS` in the scratch directory.
[*, args:ptr | args_len:int] -> [*]
word l2-here
    let a an in
        "l2" root-path cmd_new a an args "." scratch-path cmd_cwd "NO_COLOR" "1" cmd_env
        "XDG_CACHE_HOME" ".cache" scratch-path cmd_env "L2_COMPILER" "l2s" cmd_env
        run
    end
end

const SHOP "import stdlib.sl
import str.sl
struct Item field price int field count int end
[*, p:int | c:int] -> [* | it:Item]
word item Item.size alloc as Item let p c it:Item in p it.price! c it.count! it end end
[* | it:Item] -> [* | total:int]
word cost let it:Item in it.price@ it.count@ * end end
[*, name:str | it:Item] -> [* | total:int]
word pay let name:str it:Item in it cost name \"tea\" streq if 2 / end end end
word main \"tea\" 10 5 item pay puti cr \"a) -> b\" 7 1 item pay puti cr 0 end
"

# The two files, the second with a part of the text replaced.
[*, from:str | to:str] -> [*]
word versions
    let from:str to:str in
        "selfhost/l2s" root-path "the l2 entry point's compiler" require
        "old.sl" SHOP write-scratch 2drop
        "new.sl" SHOP from to replace write-scratch 2drop
        "db --diff old.sl new.sl" l2-here
    end
end

test "another result"
    "2 / end" "3 / end" versions
    code 1 assert=
    out "The same up to call 4, in:
  main()
    pay(name: \"tea\", it: Item(price: 10, count: 5))

old:
  pay -> total: 25
  item(p: 7, c: 1)
  item -> it: Item(price: 7, count: 1)
new:
  pay -> total: 16
  item(p: 7, c: 1)
  item -> it: Item(price: 7, count: 1)
" assert-str=
end

test "a helper word more, and other addresses"
    "count int end\n" "count int end\n[*] -> [*]\nword room 64 alloc ignore end\n" versions
    "new.sl" "new.sl" scratch-path file_read ignore "word item Item" "word item room Item" replace write-scratch 2drop
    "db --diff old.sl new.sl" l2-here
    err "" assert-str=
    out "Both do the same: 7 calls, the same output\n" assert-str=
    code 0 assert=
end

test "only what is printed differs, or the exit code"
    "puti cr 0 end" "puti cr \"!\" puts 0 end" versions
    out "The calls are the same, what is printed is not, from line 3:\n  old: (nothing more)\n  new: !\n" assert-str=
    code 1 assert=
    "puti cr 0 end" "puti cr 3 end" versions
    out "old:\n  main -> 0\nnew:\n  main -> 3\n" assert-contains
    code 1 assert=
end

test "input and arguments go to both"
    "selfhost/l2s" root-path "the l2 entry point's compiler" require
    "io.sl" "import stdlib.sl
import str.sl
import fs.sl
[*, a:ptr | n:int] -> [*, b:ptr | m:int]
word clean trim end
word main 0 fd_read_all ignore clean puts argc puti cr 0 end
" write-scratch 2drop
    "sh" cmd_new "-c" cmd_arg "printf ' hi \\n' | '" "l2" root-path str_cat "' db --diff io.sl io.sl x y" str_cat cmd_arg
    "." scratch-path cmd_cwd "L2_COMPILER" "l2s" cmd_env "XDG_CACHE_HOME" ".cache" scratch-path cmd_env run
    out "Both do the same: 2 calls, the same output\n" assert-str=
    code 0 assert=
end

test "what cannot be run"
    "word main" "word main nope" versions
    code 2 assert=
    out "" assert-str=
    err "unknown word 'nope'" assert-contains
    "db --diff old.sl gone.sl" l2-here
    code 2 assert=
    err "l2 db --diff: there is no file gone.sl\n" assert-str=
    "db --diff old.sl" l2-here
    code 2 assert=
end
