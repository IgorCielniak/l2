# foreach over maps, sets, queues, lists of texts and types of one's own
# (lang/foreach.sl, each-with).
import stdlib.sl
import arr.sl
import bufio.sl
import deque.sl
import except.sl
import hashmap.sl
import hma.sl
import pq.sl
import set.sl
import smap.sl
import sortedmap.sl
import lang/short_circuit.sl

# ---- a type gone over by its places: a linked list

struct Link field value int field next Link* end
type Chain Link

[*, c:Chain | value:int] -> [* | c:Chain]
word chain let c:Chain value in Link.size halloc as Link dup value Link.value! dup c Link.next! as Chain end end

[* | c:Chain] -> [*]
word unchain as Link let at:Link in while at do at at.next@ at! hfree end end end

# (0: the first one, 1: there is none)
[*, c:Chain | at:any] -> [*, value:int, at:any | more:bool] || [* | more:bool]
word chain-step
    let c at in
        at 1 == if 0 ret end
        at 0 == if c at! end
        at 0 == if 0 ret end
        at as Link let l:Link in l.value@ l.next@ dup 0 == if drop 1 end 1 end
    end
end

each-with Chain by chain-step

# ---- a type gone over through something made for it: the digits of a number

type Number int
struct Digits field left int field unit int end

[* | n:Number] -> [* | d:Digits]
word digits
    as int let n in
        Digits.size halloc as Digits let d:Digits in
            n d.left! 1 d.unit!
            while d.unit@ 10 * n <= do d.unit@ 10 * d.unit! end
            d
        end
    end
end

[* | d:Digits] -> [*, digit:int | more:bool] || [* | more:bool]
word digit
    let d:Digits in
        d.unit@ 0 == if 0 ret end
        d.left@ d.unit@ / d.left@ d.unit@ % d.left! d.unit@ 10 / d.unit! 1
    end
end

[* | d:Digits] -> [*]
word digits-free "(given back)" write_buf hfree end

each-with Digits digit
each-with Number through digits digits-free

[* | n:Number] -> [* | first:int]
word first-big foreach let d in d 5 > if d ret end end end 0 end

[* | n:Number] -> [*]
word throws foreach let d in d 0 == if "a zero" err_msg throw end end end end

[*, xs:Map(str int) | most:int] -> [* | sum:int]
word under 0 let xs most sum in xs foreach let name:str n in n most >= if continue end n sum+! end end sum end end

[*] -> [* | int]
word main
    0 as Chain 3 chain 2 chain 1 chain let c:Chain in
        c foreach let x in x puti end end " " write_buf
        # (one in the other)
        c foreach let x in c foreach let y in x y * puti " " write_buf end end end end cr
        c unchain
    end
    0 as Chain foreach let x in x puti end end

    9053 as Number foreach let d in d puti " " write_buf end end cr
    9053 as Number foreach let d in d 0 == if break end d puti end end cr
    3781 as Number first-big puti cr
    try 50 as Number throws catch drop "caught" puts end

    8 hm_new let m:Map(int int) in
        10 for i in m i i i * hm_set drop end
        0 0 m foreach let k v in v + swap k + swap end end swap puti " " write_buf puti cr
        # (the body may take out what it is given)
        m foreach let k v in k 2 % if m k hm_remove 2drop end end end
        m hm_len puti cr
        m hm_free
    end
    8 smap_new let m:Map(str int) in
        m "one" 1 smap_set "two" 2 smap_set "ten" 10 smap_set drop
        m 10 under puti cr
        m smap_free
    end
    8 iset_new 3 iset_add drop 4 iset_add drop dup 0 swap foreach + end puti cr iset_free
    8 sset_new "aa" sset_add drop let s in s foreach let x:str in x puts end end s sset_free end
    4 dq_new 2 dq_push_back 3 dq_push_back 1 dq_push_front let q in
        q foreach let x in x puti end end q foreach i in i puti drop end cr
        q dq_free
    end
    pq_new 5 50 pq_push 1 10 pq_push let q in q foreach let p v in p puti ":" write_buf v puti " " write_buf end end cr q pq_free end
    sm_new 3 30 sm_set 1 10 sm_set 2 20 sm_set let m in
        m foreach let k v in k puti ":" write_buf v puti " " write_buf k 2 == if m k sm_remove 2drop end end end
        m sm_len puti cr
        m sm_free
    end
    ["one" "two"] let words in
        words foreach let t:str in t puts end end
        words foreach i in i puti puts end
        words arr_free
    end
    open_pipe ?fail "no pipe" let from to in
        to "a line\nanother\nno end" write_all ignore to close ignore
        from 16 br_new let br in br foreach let line:str in line puts end end br br_free end
        from close ignore
    end
    0
end
