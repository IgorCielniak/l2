# One way to fail: what is told of an error that is lost, and of a word that has no place
# for the one it hands on; `?ret` in scripts and in the REPL; the cells a call of an
# address takes and leaves.  (What the words do: tests/general/fail_ret.sl.)
#
#   selfhost/l2s tools/l2tests/test_err.sl -o build/l2tests/test_err
#   build/l2tests/test_err

import ./support.sl
import ./repl_support.sl
import arr.sl

const ER_LIB "import stdlib.sl
import fs.sl
import errno.sl
[*] -> [*, n:int | err:Err]
word get 7 0 as Err end
[*] -> [* | err:Err]
word act 0 as Err end
[* | n:int] -> [*]
word use drop end
struct Hook field run ptr(int -> int) field stop ptr( -> ) end
"

# What the compiler says of the text after ER_LIB, the headlines alone.
[*, text:ptr | text_len:int] -> [*, addr:ptr | len:int]
word told
    let text:str in ER_LIB text str_cat "\n[*] -> [* | int]\nword main 0 end\n" str_cat let t:str in "err.sl" t write-scratch 2drop end end
    scratch l2s-in "err.sl --no-cache --check" args run
    "" err lines foreach let line:str in
        line "error[" starts_with? line "warning[" starts_with? or if line str_cat "\n" str_cat end
    end end
end

# The same of a word without inputs and outputs.
[*, text:ptr | text_len:int] -> [*, addr:ptr | len:int]
word told-in let text:str in "[*] -> [*]\nword w " text str_cat " end" str_cat told end end

test "an error that is dropped, or given a name and not looked at"
    "act drop" told-in "the result of 'act' is dropped: handle it, or drop it with `ignore`" assert-contains
    "get 2drop" told-in "the result of 'get' is dropped" assert-contains
    "act ignore get ignore drop" told-in "" assert-str=
    "get let n e in n use end" told-in "the error of 'get' is given a name and never looked at" assert-contains
    "get let n e in n use e ignore end" told-in "" assert-str=
    "get let n e in n use e if 1 use end end" told-in "" assert-str=
    # (set only, or hidden by another)
    "get let n e in n use 0 as Err e! end" told-in "never looked at" assert-contains
    "get let n e in 5 let e in n e + use end end" told-in "never looked at" assert-contains
    # (looked at in a let of its own, in and after a loop)
    "get let n e in 5 let k in n k + use e ignore end end" told-in "" assert-str=
    "get let n e in while n do n let k in k use end end e ignore end" told-in "" assert-str=
    "get let n e in while n do n let k in k 3 == if break end end end e ignore end" told-in "" assert-str=
    "get let n e in begin n let k in k 3 == if continue end k 4 == if ret end end again end" told-in "never looked at" assert-contains
end

test "a word that hands an error on and has no place for it"
    "act ?ret" told-in "returns with an error here, but its effect says it leaves nothing" assert-contains
    "[*] -> [* | n:int]\nword w get ?ret end" told "returns with an error here, but leaves n:int last" assert-contains
    "[* | n:int] -> [*]\nword w 0 < if ENOENT fail-ret end end" told "its effect says it leaves nothing" assert-contains
    "[*] -> [*, n:int | err:Err]\nword w get ?ret 1 + 0 end" told "" assert-str=
    "[*] -> [* | err:Err]\nword w defer act ?ret end 0 end" told "'?ret' in a defer's body" assert-contains
    # (how deep the stack is there is not known)
    "[* | p:ptr] -> [* | err:Err]\nword w call ENOENT fail-ret end" told "how many cells lie under it is not known" assert-contains
end

test "the cells a call of an address takes and leaves"
    "[*, h:Hook | n:int] -> [* | int]\nword w let h n in n h.run@ call n h.run@ call + end end" told "" assert-str=
    "[*, h:Hook | n:int] -> [*]\nword w let h n in n h.run@ call end end" told "leaves 1 cell, but its effect says 0" assert-contains
    "[* | what:ptr( -> )] -> [*]\nword w call 4 end" told "leaves 1 cell, [* | int], but its effect says 0" assert-contains
    "[* | h:Hook] -> [*]\nword w Hook.run@ call end" told "takes 2 cells, but its effect says 1" assert-contains
    "[*, k:int | what:ptr( -> )] -> [*]\nword w swap let what k in begin what call k if break end again end end" told "" assert-str=
    "[*, k:int | what:ptr(int -> int int)] -> [* | int]\nword w let k what in k what call end end" told "leaves 2 cells, but its effect says 1" assert-contains
end

test "in a script"
    "s.sl" "import stdlib.sl\nimport fs.sl\n[*] -> [*, n:int | err:Err]\nword size \"nosuch\" O_RDONLY 0 open_file ?ret as int 0 end\n[*] -> [* | int]\nword main size let n e in n puti \" \" write_buf e as int puti cr end 0 end\n" write-scratch 2drop
    scratch l2s-in "--script s.sl" args run
    out "0 -2\n" assert-str=
end

test "in the REPL"
    "import fs.sl\n[*] -> [*, n:int | err:Err]\nword size \"nosuch\" O_RDONLY 0 open_file ?ret as int 0 end\nsize puti cr puti cr\n\"nosuch\" file_read ?ret\n1 puti cr\n" piped
    out "-2\n0\n" assert-contains
end
