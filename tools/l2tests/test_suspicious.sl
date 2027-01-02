# -W suspicious: what has the right types and yet cannot be meant, and the code that looks
# like it and is fine.
#
#   selfhost/l2s tools/l2tests/test_suspicious.sl -o build/l2tests/test_suspicious
#   build/l2tests/test_suspicious

import ./support.sl

const SU_LIB "import stdlib.sl
import str.sl
import hma.sl
import except.sl
import lang/on_failure.sl
import lang/is.sl
import lang/short_circuit.sl
struct Three
    field first int
    field second int
    field third int
end
[*, start:int, stop:int | step:int] -> [* | n:int]
word steps let start stop step in stop start - step / end end
"

# What the compiler says of the words with -W OPTION: "LINE:COLUMN MESSAGE" each.
[*, option:ptr, option_len:int, text:ptr | text_len:int] -> [*, addr:ptr | len:int]
word told
    let o on a n in
        "lib.sl" SU_LIB write-scratch 2drop
        "import lib.sl\n" a n str_cat "\nword main 0 end\n" str_cat let t tn in
            "suspicious.sl" t tn write-scratch 2drop
        end
        scratch l2s-in "suspicious.sl --no-cache --check -W " o on str_cat args run
    end
    256 strbuf_new err lines let sb sl in
        sl strlist_len for i in
            sl i strlist_get let a n in
                a n "[warning-suspicious]: " index_of let k in
                    k 0 >= if
                        sl i 1 + strlist_get ':' split_char let at in
                            sb at 1 strlist_get strbuf_append ":" strbuf_append at 2 strlist_get strbuf_append
                            " " strbuf_append a k 22 + + n k 22 + - strbuf_append "\n" strbuf_append drop
                        end
                    end
                end
            end
        end
        sb strbuf_detach
    end
end

[*, text:ptr | text_len:int] -> [*]
word silent "suspicious" 2swap told "" assert-str= code 0 assert= end

test "a store whose address and value are swapped"
    "suspicious" "import lang/gvars.sl
global hits
[*] -> [*]
word t hits @ 1 + hits ! end
[*] -> [*]
word u hits @ hits ! end
[* | p:ptr] -> [*]
word v let p in p @ 1 + p ! end end
[* | n:int] -> [*]
word w 2 * hits @ bor hits ! end"
    told "5:24 address and value look swapped: `!` takes [addr value], and this stores the address of `hits`: put `hits` before the value, or write `hits!`
7:20 address and value look swapped: `!` takes [addr value], and this stores the address of `hits`: put `hits` before the value, or write `hits!`
9:27 address and value look swapped: `!` takes [addr value], and this stores the address at a place made of what is read there
11:28 address and value look swapped: `!` takes [addr value], and this stores the address of `hits`: put `hits` before the value, or write `hits!`
" assert-str=
    # a ring of nodes, a table of addresses, and the right order
    "import lang/gvars.sl
global hits
global other
[*] -> [*]
word t hits hits @ 1 + ! hits @ other ! other @ hits ! hits @ 1 + hits! end
[* | p:ptr] -> [*]
word v let p in p @ 8 + p ! p @ p ! end end" silent
end

test "a test that is always true or always false"
    "suspicious" "[* | p:ptr] -> [* | r:bool]
word t u8@ 256 == end"
    told "3:16 this is always false: what is read there is from 0 to 255
" assert-str=
    "suspicious" "[* | p:ptr] -> [* | r:bool]
word t u8@ 0 < end"
    told "3:14 this is always false: what is read there is from 0 to 255
" assert-str=
    "suspicious" "[* | n:int] -> [* | r:bool]
word t 4 band 1 == end"
    told "3:17 never equal: `band` with 4 leaves none of the other bits of 1
" assert-str=
    "suspicious" "[* | n:int] -> [* | r:bool]
word t let n in n 1 != n 2 != or end end"
    told "3:31 `or` of these two is always true: a value is one or the other
" assert-str=
    "suspicious" "[* | n:int] -> [* | r:bool]
word t let n in n 1 == n 2 == and end end"
    told "3:31 `and` of these two is never true: one value cannot be both
" assert-str=
    "[* | p:ptr] -> [* | r:bool]
word t u8@ 255 == end" silent
    "[* | n:int] -> [* | r:bool]
word t 4 band 4 == end" silent
    "[* | n:int] -> [* | r:bool]
word t let n in n 1 == n 2 == or end end" silent
    "[* | n:int] -> [* | r:bool]
word t let n in n 1 > n 9 < and end end" silent
    "const DEBUG 1
[*] -> [* | n:int]
word t DEBUG 1 == if 1 else 2 end end" silent
    "suspicious" "[* | n:int] -> [* | r:bool]
word t let n in n 0 u< end end"
    told "3:21 this is always false: `u<` takes both as numbers without a sign, and none is below 0
" assert-str=
    "suspicious" "[*, a:ptr | n:int] -> [* | r:bool]
word t drop strlen 0 < end"
    told "3:22 this is always false: what is read there is from 0 to 9223372036854775807
" assert-str=
end

test "a test that one before it has settled"
    "suspicious" "[* | n:int] -> [* | n:int]
word t let a in a 3 == if 1 elif a 4 == if 2 elif a 3 == if 3 else 0 end end end"
    told "3:58 this test is always false here: the one on this line has settled it
" assert-str=
    "[* | n:int] -> [* | n:int]
word t let a in a 3 == if 1 elif a 4 == if 2 elif a 5 == if 3 else 0 end end end" silent
    "[* | n:int] -> [* | n:int]
word t let a in a 3 == if 5 a! end a 3 == if 1 else 0 end end end" silent
    "[* | p:ptr] -> [* | n:int]
word t let p in p @ 3 == if p puti_it end p @ 3 == if 1 else 0 end end end
[* | p:ptr] -> [*]
word puti_it 0 ! end" silent
end

test "the same on both sides"
    "suspicious" "[*, a:int | b:int] -> [* | r:bool]
word t let a b in a a == b 0 > and end end"
    told "3:23 both sides of `==` are the same value
" assert-str=
    "suspicious" "[*, a:int | b:int] -> [* | r:bool]
word t let a b in a 3 == a 3 == or b 0 > and end end"
    told "3:33 both sides of `or` are the same
" assert-str=
    "suspicious" "[* | n:int] -> [* | n:int]
word t let a in a 3 == if a 1 + else a 1 + end end end"
    told "3:24 both sides of this `if` do the same
" assert-str=
    "[*, a:int | b:int] -> [* | r:bool]
word t let a b in a b == b a == and a 3 == or end end" silent
    "[* | n:int] -> [* | n:int]
word t let a in a 3 == if a 1 + else a 2 + end end end" silent
    "[* | n:int] -> [*, a:ptr | n:int]
word t if \"  \" else \"   \" end end" silent
end

test "`and` with a number, and a number that does not fit"
    "suspicious" "const A 4
[* | n:int] -> [* | r:bool]
word t A and end"
    told "4:10 `and` takes yes or no, and 4 is always yes: the bits are `band`
" assert-str=
    "suspicious" "global g
[*] -> [*]
word t g 300 u8! end"
    told "4:14 300 does not fit in 1 byte: the rest of it is lost
" assert-str=
    "suspicious" "[* | n:int] -> [* | n:int]
word t 64 shl end"
    told "3:11 a shift by 64: only 0 to 63 are meant (the machine takes the lowest 6 bits)
" assert-str=
    "const A 4
[* | n:int] -> [* | r:bool]
word t A band end" silent
    "global g
[*] -> [*]
word t g 255 u8! g -1 u8! end" silent
    "[* | n:int] -> [* | n:int]
word t 63 shl end" silent
end

test "work for nothing"
    "suspicious" "[*, a:int | b:int] -> [*]
word t + drop end"
    told "3:10 the result of `+` is thrown away
" assert-str=
    "suspicious" "[* | n:int] -> [* | n:int]
word t 0 let n m in n 2 * m! n end end"
    told "3:27 'm' is set here, and nothing reads it
" assert-str=
    "suspicious" "[* | n:int] -> [* | n:int]
word t let n in n n! n end end"
    told "3:19 a local stored in itself
" assert-str=
    "suspicious" "[* | n:int] -> [* | n:int]
word t 1 let n m in n 2 * m! n 3 * m! m end end"
    told "3:36 'm' is set again here, and nothing has read what it got on this line
" assert-str=
    "[* | n:int] -> [* | n:int]
word t 0 let n m in n 2 * m! m end end" silent
    "[* | n:int] -> [* | n:int]
word t 0 let n m in n if n 2 * m! end m end end" silent
    "[* | n:int] -> [* | n:int]
word t 0 let n m in 0 m! n 3 * m! m end end" silent
    "[* | n:int] -> [* | n:int]
word t let n in n 1 + n! n end end" silent
end

test "what an error thrown in between leaves is not known"
    "[*] -> [* | n:int]
word t 1 let r in try 5 r! 3 throw catch drop r 1 == if 7 r! end end r end end" silent
    "[*] -> [*]
word t 1 let waiting in defer on-failure waiting if 5 puti end end 3 puti 0 waiting! end end" silent
end

test "a small block of alloc's made and freed in each round"
    "suspicious" "[*] -> [*]
word t 3 for 32 alloc let b in b 1 ! b 32 free end end end
[*] -> [*]
word u 0 let n in while n 3 < do 8 alloc dup n ! 8 free 1 n+! end end end"
    told "3:17 `alloc` and `free` ask the system for a page each time, here in each round of a loop: for a small block `halloc` and `hfree` (`import hma.sl`) take a hundredth of the time
5:36 `alloc` and `free` ask the system for a page each time, here in each round of a loop: for a small block `halloc` and `hfree` (`import hma.sl`) take a hundredth of the time, and for one cell a local does: `0 let x in ... &x`
" assert-str=
    "[*] -> [*]
word once 64 alloc dup 1 ! 64 free end
[*] -> [*]
word large 3 for 1000000 alloc dup 1 ! 1000000 free end end
[*] -> [*]
word after 3 for 1 drop end 64 alloc dup 1 ! 64 free end" silent
    "suspicious=all" "[*] -> [*]
word once 64 alloc dup 1 ! 64 free end" told "for a page each time: for a small block" assert-contains
end

test "a loop that cannot end"
    "suspicious" "[* | n:int] -> [* | n:int]
word t 0 let n i in while i n < do i puti end i end end"
    told "3:33 this loop ends by its test alone, and nothing in it changes what the test looks at
" assert-str=
    "[* | n:int] -> [* | n:int]
word t 0 let n i in while i n < do i puti 1 i+! end i end end" silent
    "[* | n:int] -> [* | n:int]
word t 0 let n i in while i n < do i 5 > if break end i puti 1 i+! end i end end" silent
    "[* | p:ptr] -> [*]
word t let p in while p @ do end end end" silent
end

test "memory"
    "suspicious" "[*] -> [*]
word t 16 halloc let p in p 16 + 5 ! p hfree end end"
    told "3:36 8 bytes written at 16 of a block of 16 bytes on this line
" assert-str=
    "suspicious" "[*] -> [*]
word t 16 halloc as Three let p:Three in 1 p.third! p hfree end end"
    told "3:44 8 bytes written at 16 of a block of 16 bytes on this line
" assert-str=
    "suspicious" "[*] -> [* | n:int]
word t 16 halloc let p in p @ p hfree end end"
    told "3:29 read before anything was written there: `halloc` on this line gives memory with what was in it before
" assert-str=
    "suspicious" "[*] -> [*]
word t 4096 alloc let p in p 0 ! p 8 free end end"
    told "3:38 freed as 8 bytes, and `alloc` on this line made it of 4096
" assert-str=
    "[*] -> [*]
word t 16 halloc let p in p 8 + 5 ! p hfree end end" silent
    "[*] -> [*]
word t 24 halloc as Three let p:Three in 1 p.third! p hfree end end" silent
    "[*] -> [* | n:int]
word t 144 halloc let st in \"/tmp\" drop st syscall.stat 0 == if st 8 + @ else 0 end st hfree end end" silent
    "[*] -> [*]
word t 4096 alloc let p in p 0 ! p 4096 free end end" silent
end

test "a name that is read as a number or a text"
    "suspicious" "import lang/gvars.sl
global 5
[*] -> [* | n:int]
word 0x1f 31 end
macro -1.5 1 ;
[*] -> [* | n:int]
word 'a' 97 end"
    told "3:8 '5' is read as a number wherever it stands: nothing can use what is named so
5:1 '0x1f' is read as a number wherever it stands: nothing can use what is named so
6:1 '-1.5' is read as a number wherever it stands: nothing can use what is named so
8:1 ''a'' is read as a character wherever it stands: nothing can use what is named so
" assert-str=
    "[* | n:int] -> [* | n:int]
word 2more 2 + end
[* | n:int] -> [* | n:int]
word -1? -1 == if 1 else 0 end end
struct Pair
    field 1 int
    field 2 int
end" silent
end

test "code that is never reached"
    "suspicious" "[* | n:int] -> [* | r:int]
word t 2 == if 7 ret 8 puti end 1 end"
    told "3:22 this is never reached: `ret` stands right before it
" assert-str=
    "suspicious" "[*] -> [*]
word t 3 for break 9 puti end end"
    told "3:20 this is never reached: `break` stands right before it
" assert-str=
    "suspicious" "[*] -> [*]
word t begin 1 puti again 5 puti end"
    told "3:27 this is never reached: `again` stands right before it
" assert-str=
    # (what a `defer` does at each way out, a loop that is left, the end after a last `ret`)
    "[*] -> [*]
word t 8 halloc let p in defer p hfree end p 1 ! ret end end" silent
    "[*] -> [*]
word t 0 let i in begin i 9 > if break end 1 i+! again 5 puti end end" silent
    "[* | n:int] -> [* | r:int]
word t 2 == if 7 ret else 8 ret end end" silent
end

test "memory along a loop"
    "suspicious" "[*] -> [*]
word t 24 halloc let p in 4 for i in p i 8 * + i ! end p hfree end end"
    told "3:50 8 bytes written at 24 in the loop's last round, of a block of 24 bytes on this line
" assert-str=
    "suspicious" "[*] -> [*]
word t 24 halloc let p in 3 for i in p i + i ! end p hfree end end"
    told "3:46 8 bytes written every byte: each round writes over the one before (`i 8 *` is meant?)
" assert-str=
    # (the last round is fine; another loop's index; left before the end; only in some rounds)
    "[*] -> [*]
word t 24 halloc let p in 3 for i in p i 8 * + i ! end p hfree end end" silent
    "[*] -> [*]
word t 24 halloc let p in 9 for i in 3 for i in p i 8 * + i ! end i puti end p hfree end end" silent
    "[*] -> [*]
word t 24 halloc let p in 4 for i in i 3 == if break end p i 8 * + i ! end p hfree end end" silent
    "[*] -> [*]
word t 24 halloc let p in 4 for i in i 3 < if p i 8 * + i ! end end p hfree end end" silent
    "[*, p:ptr | n:int] -> [*]
word t let p n in n for i in p i 8 * + i ! end end end" silent
end

test "an `if` with nothing in it"
    "suspicious" "[* | n:int] -> [*]
word t 1 > if end end"
    told "3:12 nothing between this `if` and its `end`
" assert-str=
    "[* | n:int] -> [*]
word t 1 > if
    # (that is fine)
end end" silent
    "[* | n:int] -> [*]
word t 1 > if else 5 puti end end" silent
end

test "two arguments in each other's places"
    "suspicious" "[*, start:int | stop:int] -> [* | n:int]
word t let start stop in stop start 2 steps end end"
    told "3:39 'start' and 'stop' are in each other's places: 'steps' takes start stop step
" assert-str=
    "[*, start:int | stop:int] -> [* | n:int]
word t let start stop in start stop 2 steps end end" silent
    "[*, a:int | b:int] -> [* | n:int]
word t let a b in b a 2 steps end end" silent
    "[*, start:int | stop:int] -> [* | n:int]
word t let start stop in start stop 2 steps stop start 2 steps + end end" silent
end

test-each "what main leaves under its exit code"
    ( "word main 1 2 3 drop 4 puti 0 end" "left.sl:3:11" "'main' ends with 2 values under its exit code, and nothing takes them: the first is on the stack from here on" )
    ( "word main\n    \"12\" parse_int puti\n    0\nend" "left.sl:4:5" "'main' ends with 1 value under its exit code, and nothing takes it: it is on the stack from here on" )
    ( "word main 5 for i in i end 0 end" "left.sl:3:19" "each round of this loop leaves 1 value on the stack, and nothing takes it" )
    ( "import lang/foreach.sl\nimport arr.sl\nword main [ 1 2 ] foreach x in x puti end 0 end" "left.sl:5:19" "`foreach let x in ... end end` names the element" )
    ( "word main 5 let n in n for i in i end n for puti end end 0 end" "" "" ) ( "word main 5 for i in i end 5 for puti end 0 end" "" "" )
    ( "word main 1 2 drop drop 0 end" "" "" ) ( "word main 5 end" "" "" ) ( "word main 1 puti end" "" "" )
    ( "word main 5 begin dup 0 == if break end 1 - again drop 0 end" "" "" )
    ( "[*] -> [*, int | int]\nword main 1 0 end" "" "" )
    ( "word main 1 begin 2 puti again end" "" "" )
    let text:str at:str told:str in
        "left.sl" "import stdlib.sl\nimport str.sl\n" text str_cat "\n" str_cat write-scratch 2drop
        scratch l2s-in "left.sl --no-cache --check" args run
        told.len if err told assert-contains err at assert-contains else err "warning-suspicious" contains? 0 assert= err "error[" contains? 0 assert= end
    end
end

test "-W no-suspicious tells nothing"
    "no-suspicious" "[*, a:int | b:int] -> [*]
word t + drop end" told "" assert-str=
end
