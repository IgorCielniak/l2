# parallel.sl in the compiler under test: each round runs once, on whichever core; what
# all rounds would change at once is told.
#
#   tools/l2tests/run.sh tools/l2tests/test_parallel.sl

import ./support.sl

const HEAD "import stdlib.sl
import parallel.sl
import dyn_arr.sl
import hashmap.sl
import lang/gvars.sl
struct P field x int end
global hits
global guard
[* | n:int] -> [* | n:int]
word work 0 let n s in 300 for i in s i bxor n + s! end s end end
"

# The program prints out, with each of the options.
[*, text:str | out:str] -> [*]
word prints
    let t tn o on in
        "p.sl" HEAD t tn str_cat write-scratch 2drop
        "" "-O3" "-O0" "--check-threads" "--check-memory --check-overflow" 5 for
            let a an in
                scratch l2s-in a an args "p.sl" cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "p" cmd_arg run
                code 0 assert= err "warning" assert-not-contains
                "p" scratch-path cmd_new 60000 cmd_timeout run
                code 0 assert= out o on assert-str=
            end
        end
    end
end

# A word with that body, compiled, gives the message.
[*, body:str | message:str] -> [*]
word says
    let b bn m mn in
        "p.sl" HEAD "[*] -> [*]\nword w 0 P.size alloc let total p:P in\n" str_cat b bn str_cat "\np P.size free end end\nword main w 0 end\n" str_cat write-scratch 2drop
        scratch l2s-in "--check" cmd_arg "p.sl" cmd_arg run
        m mn "" streq if out+err "error" assert-not-contains out+err "parallel" assert-not-contains
        else out+err m mn assert-contains end
    end
end

suite "parallel"

test "every round runs once"
    "word main
    0 1000 8 * alloc let total out in
        0 1000 parallel range i in out i 8 * + i work ! &total i atomic_add drop end
        total puti
        0 1000 for i in out i 8 * + @ i work == if inc end end puti
        7 3 parallel range i in out i ! end 5 6 parallel range i in out i ! end out @ puti cr
        out 1000 8 * free
    end 0 end
" "49950010005\n" prints
end

test "foreach over a list, with and without the index, and a loop in a loop"
    "word main
    0 4 da_new let total xs:List(int) in
        100 for i in xs i da_push xs! end
        xs parallel foreach let n in n 50 == if continue end &total n atomic_add drop end end total puti cr
        xs parallel foreach i in let n in &total n i - 1 + atomic_add drop end end total puti cr
        xs parallel foreach let a in xs parallel foreach let b in &total a b * atomic_add drop end end end end total puti cr
        xs da_free
    end 0 end
" "4900\n5000\n24507500\n" prints
end

test "a text of the word around the loop, a global under a mutex"
    "word main
    \"abc\" let s:str in
        0 500 parallel range i in
            guard mutex_lock hits @ s nip + hits! guard mutex_unlock
        end
    end
    hits @ puti cr 0 end
" "1500\n" prints
end

test "an error that a round throws comes out of the loop"
    "word main
    0 let done in
        try 0 1000 parallel range i in i 300 == if \"no 300\" throw_msg end &done 1 atomic_add drop end \"on\" puts
        catch dup err_msg puts err_free end
        done 1000 < puti
        0 10 parallel range i in &done 0 atomic_store end done puti cr
    end 0 end
" "no 300\n10\n" prints
end

test "what all rounds would change at once"
    "0 9 parallel range i in i total+! end" "error[parallel-shared]: 'total' is outside of the parallel loop" says
    "0 9 parallel range i in i total! end" "error[parallel-shared]: 'total'" says
    "0 9 parallel range i in i hits+! end" "warning[parallel-shared]: 'hits' is a global" says
    "0 9 parallel range i in p i p.x! end" "warning[parallel-shared]: 'p.x!' changes the same place" says
    "0 9 parallel range i in i let total in total 1 + total! total drop end end" "" says
    "0 9 parallel range i in guard mutex_lock i hits+! guard mutex_unlock end" "" says
end

test "a word the body calls that sets a global"
    "p.sl" HEAD "[*] -> [*]
word one 1 hits+! end
[*] -> [*]
word two one end
[*] -> [*]
word held guard mutex_lock one guard mutex_unlock end
word main 0 9 parallel range i in i drop two end 0 9 parallel range i in i drop held end 0 end
" str_cat write-scratch 2drop
    scratch l2s-in "--check" cmd_arg "p.sl" cmd_arg run
    out+err "warning[parallel-shared]: 'two' sets the global 'hits'" assert-contains
    out+err "parallel-shared" count_of 1 assert=
end

test "ways out, and what has no middle"
    "0 9 parallel range i in i 3 == if break end end" "error[parallel-exit]: 'break' cannot leave" says
    "0 9 parallel range i in i 3 == if ret end end" "error[parallel-exit]: 'ret' cannot leave" says
    "0 9 parallel range i in 5 for k in k i == if break end end end" "" says
    "hm_new let m in m parallel foreach let k v in k drop v drop end end m hm_free end" "gives one value after the other" says
    "0 9 parallel for i in i drop end" "'parallel' stands before a loop" says
    "5 parallel foreach let a in a drop end end" "foreach does not know the type" says
end
