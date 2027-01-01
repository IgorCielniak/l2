# lock_guards.sl: lock-guards, needs-lock and trust; what is told of a use of
# guarded data without its lock, what is not, the errors of wrong use, and that
# the declarations leave the program as it is.
#
#   tools/l2tests/run.sh tools/l2tests/test_lock_data.sl

import ./support.sl
import lang/short_circuit.sl

const HEAD "import stdlib.sl
import threads.sl
import lang/quot.sl
import hma.sl
import except.sl
import lang/gvars.sl
import lang/match_name.sl
import lang/lock_guards.sl
struct Queue
    field lock i64
    field first ptr
    field count i64
    field slots i64 4
end
struct Table
    field name ptr
    field q Queue
    field rw ptr
    field rows i64
end
global m
global m2
global total
global rw
global rows
global the_q
sized_global tab 80
lock-guards m total tab
lock-guards rw rows
lock-guards Queue.lock Queue.first Queue.count Queue.slots
lock-guards Table.rw Table.rows
"

# Checks HEAD, the source, a word that threads run (`run`, which calls `w`) and a main.
[*, src:ptr | src_len:int] -> [*]
word check-src
    let s sn in
        "p.sl" HEAD s sn str_cat "
[* | x:any] -> [*]
word run drop w end
[*] -> [* | int]
word main &run 0 thread_spawn ignore thread_free 0 end
" str_cat write-scratch 2drop
        scratch l2s-in "p.sl" cmd_arg "--check --no-cache -W no-suspicious" args run
        code if "does not compile:\n" out+err str_cat fail-test end
    end
end

# How often the part is in the text.
[*, text:ptr, text_len:int, part:ptr | part_len:int] -> [* | n:int]
word times-in split strlist_len 1 - end

# One warning, with that text.
[*, src:ptr, src_len:int, message:ptr | message_len:int] -> [*]
word told
    let s sn m mn in
        s sn check-src
        err m mn assert-contains
        err "warning[" times-in 1 assert=
    end
end

[*, src:ptr | src_len:int] -> [*]
word silent check-src err "" assert-str= end

test-each "a use without the lock"
    ( "word w total @ drop end" "`total` is read without its lock `m`" )
    ( "word w total@ drop end" "`total` is read without its lock `m`" )
    ( "word w 5 total! end" "`total` is changed without its lock `m`" )
    ( "word w 1 total+! end" "`total` is changed without its lock `m`" )
    ( "word w 1 total-! end" "`total` is changed without its lock `m`" )
    ( "word w total 1 +! end" "`total` is changed without its lock `m`" )
    ( "word w 3 8 * tab + 1 ! end" "`tab` is changed without its lock `m`" )
    ( "word w tab 3 cell@ drop end" "`tab` is read without its lock `m`" )
    ( "word w tab 80 memzero end" "`tab` is changed without its lock `m`" )
    ( "word w m2 mutex_lock 1 total+! m2 mutex_unlock end" "`total` is changed without its lock `m`" )
    ( "word w m mutex_lock 1 total! m mutex_unlock total @ drop end" "`total` is read without its lock `m`" )
    ( "word w m mutex_lock m mutex_unlock total @ total @ + drop end" "(and 1 more in this word)" )
    ( "word w q( 1 total+! ) qcall end" "`total` is changed without its lock `m`" )
    let s sn t tn in s sn t tn told end
end

test-each "ways through a word"
    # (a return, a break, a branch that gives it back or never took it)
    ( "word w m mutex_lock argc 3 > if m mutex_unlock 1 total! ret end m mutex_unlock end" "`total` is changed without its lock `m`" )
    ( "word w argc 3 > if m mutex_lock end 1 total! m mutex_unlock end" "without its lock `m`, which is not held on every way here" )
    ( "word w m mutex_lock 5 for i in i 3 == if m mutex_unlock break end end total @ drop end" "which is not held on every way here" )
    ( "word w 1 2 3 3 for drop end total @ drop end" "`total` is read without its lock `m`" )
    ( "word w &cpu_pause call m mutex_lock 1 total+! m mutex_unlock total @ drop end" "`total` is read without its lock `m`" )
    ( "word w 5 for i in 3 for k in i k == if ret end end end total @ drop end" "`total` is read without its lock `m`" )
    ( "word w m mutex_lock begin total @ if break end m mutex_unlock again m mutex_unlock end" "which is not held on every way here" )
    ( "word w m mutex_trylock drop total @ drop m mutex_unlock end" "`total` is read without its lock `m`" )
    ( "word w m mutex_trylock if m mutex_unlock else total @ drop end end" "`total` is read without its lock `m`" )
    ( "word w argc match [1] => m mutex_lock total @ drop m mutex_unlock [_] => total @ drop end end" "`total` is read without its lock `m`" )
    let s sn t tn in s sn t tn told end
end

test-each "the lock is held"
    ( "word w m mutex_lock total @ 1 + total! 1 total+! tab 8 + @ drop m mutex_unlock end" )
    ( "word w m mutex_lock defer m mutex_unlock end argc 3 > if ret end total @ 7 == if 3 throw end 5 total! end" )
    ( "word w m mutex_lock argc 3 > if 1 total! m mutex_unlock ret end 2 total! m mutex_unlock end" )
    ( "word w m mutex_trylock if 1 total! m mutex_unlock end end" )
    ( "word w m mutex_trylock not if ret end 1 total! m mutex_unlock end" )
    ( "word w m mutex_trylock 0 == if ret end 1 total! m mutex_unlock end" )
    ( "word w m mutex_trylock let ok in ok if 1 total! end ok if m mutex_unlock end end end" )
    ( "word w 5 for i in m mutex_lock i total+! m mutex_unlock end end" )
    ( "word w m 5 6 2 for drop end mutex_lock 1 total+! m mutex_unlock end" )
    ( "word w m mutex_lock 5 for i in i total@ == if m mutex_unlock ret end end m mutex_unlock end" )
    ( "word w m mutex_lock 5 for i in 3 for k in i k == if 1 total+! m mutex_unlock ret end end end m mutex_unlock end" )
    ( "word w 5 for i in m mutex_lock i 3 == if m mutex_unlock break end i total+! m mutex_unlock end end" )
    ( "word w begin m mutex_lock total @ 5 > if m mutex_unlock break end 1 total+! m mutex_unlock again end" )
    ( "word w m mutex_lock while total @ 0 == do m2 m cond_wait end m mutex_unlock end" )
    ( "word w m mutex_lock argc match [1] => 1 total! [2 | 3] => 2 total! [_] => 3 total! end m mutex_unlock end" )
    ( "word w m mutex_lock [ 1 total @ 2 ] drop m mutex_unlock end" )
    ( "word w m mutex_lock try 1 total! 3 throw catch drop 2 total! end m mutex_unlock end" )
    # (the lock given to words of the program that take it and give it back)
    ( "word grab m mutex_lock end\nword give m mutex_unlock end\nword w grab 1 total! give end" )
    ( "[* | l:ptr] -> [*]\nword grab argc 5 > if mutex_lock else mutex_lock end end\nword w m grab 1 total! m mutex_unlock end" )
    ( "[*] -> [* | ptr]\nword the-lock m end\nword w the-lock mutex_lock 1 total! the-lock mutex_unlock end" )
    ( "word w heap_lock m mutex_lock 1 total! m mutex_unlock heap_unlock end" )
    # (code run while it is held)
    ( "word w m mutex_lock q( 1 total+! ) qcall m mutex_unlock end" )
    ( "[* | q:Quot] -> [*]\nword locked m mutex_lock qcall m mutex_unlock end\nword w q( 1 total+! ) locked end" )
    let s sn in s sn silent end
end

test-each "a lock whose address is in the global"
    ( "word w m @ mutex_lock 1 total! m @ mutex_unlock end" )
    ( "word w m@ let l in l mutex_lock 1 total! l mutex_unlock end end" )
    let s sn in s sn silent end
end

test-each "a lock beside the data"
    ( "[* | q:Queue] -> [*]\nword add let q:Queue in q.lock.addr mutex_lock 1 q.count+! q.first@ q.first! 1 5 q.slots![] q.lock.addr mutex_unlock end end\nword w the_q @ as Queue add end" "" )
    ( "[* | q:Queue] -> [*]\nword add dup mutex_lock dup Queue.count@ drop mutex_unlock end\nword w the_q @ as Queue add end" "" )
    ( "[* | q:Queue] -> [*]\nword add let q:Queue in q.lock@ as ptr mutex_lock q.count.addr 1 +! q.lock@ as ptr mutex_unlock end end\nword w the_q @ as Queue add end" "" )
    ( "[* | q:Queue] -> [*]\nword add let q:Queue in q.count.addr 1 +! end end\nword w the_q @ as Queue add end" "`Queue.count` is changed without its lock `Queue.lock`" )
    ( "[* | q:Queue] -> [*]\nword add let q:Queue in 2 q.slots@[] drop end end\nword w the_q @ as Queue add end" "`Queue.slots` is read without its lock `Queue.lock`" )
    ( "[*, a:Queue | b:Queue] -> [*]\nword move let a:Queue b:Queue in a.lock.addr mutex_lock a.count@ b.count! a.lock.addr mutex_unlock end end\nword w the_q @ as Queue dup move end"
      "`Queue.count` is changed while the lock `Queue.lock` that is held is another one's" )
    ( "[*, a:Queue | b:Queue] -> [*]\nword move let a:Queue b:Queue in a.lock.addr mutex_lock b.lock.addr mutex_lock a.count@ b.count! b.lock.addr mutex_unlock a.lock.addr mutex_unlock end end\nword w the_q @ as Queue dup move end" "" )
    # (in a struct of another)
    ( "[* | t:Table] -> [*]\nword add let t:Table in t.q.lock.addr mutex_lock 1 t.q.count+! t.q.lock.addr mutex_unlock end end\nword w the_q @ as Table add end" "" )
    ( "[* | t:Table] -> [*]\nword add let t:Table in 1 t.q.count+! end end\nword w the_q @ as Table add end" "`Queue.count` is changed without its lock `Queue.lock`" )
    let s sn t tn in
        tn if s sn t tn told else s sn silent end
    end
end

test-each "read-write locks"
    ( "word w rw rw_read_lock rows @ drop rw rw_read_unlock end" "" )
    ( "word w rw rw_write_lock rows @ 1 + rows! rw rw_write_unlock end" "" )
    ( "word w rw rw_read_lock 1 rows! rw rw_read_unlock end" "`rows` is changed while its lock `rw` is held for reading only" )
    ( "word w argc if rw rw_read_lock else rw rw_write_lock end 1 rows! end" "held for reading only" )
    ( "[* | t:Table] -> [*]\nword add let t:Table in t.rw@ rw_read_lock 1 t.rows+! t.rw@ rw_read_unlock end end\nword w the_q @ as Table add end" "`Table.rows` is changed while its lock `Table.rw` is held for reading only" )
    ( "word look rows @ drop end needs-lock rw\nword w rw rw_read_lock look rw rw_read_unlock end" "" )
    ( "word put 1 rows! end needs-lock rw\nword w rw rw_read_lock put rw rw_read_unlock end" "`put` needs the lock `rw` for writing, which is held for reading only" )
    ( "word put 1 rows! end needs-lock rw\nword deep put end needs-lock rw\nword w rw rw_read_lock deep rw rw_read_unlock end" "`deep` needs the lock `rw` for writing" )
    let s sn t tn in tn if s sn t tn told else s sn silent end end
end

test-each "a word whose caller holds the lock"
    ( "word bump 1 total+! end needs-lock m\nword w m mutex_lock bump m mutex_unlock end" "" )
    ( "needs-lock m word bump 1 total+! end\nword w m mutex_lock bump m mutex_unlock end" "" )
    ( "word bump 1 total+! end needs-lock m\nword w bump end" "`bump` needs the lock `m`, which is not held here" )
    ( "word bump 1 total+! end needs-lock m\nword two bump bump end needs-lock m\nword w m mutex_lock two m mutex_unlock end" "" )
    ( "word bump 1 total+! end needs-lock m\nword w argc if m mutex_lock end bump end" "`bump` needs the lock `m`, which is not held on every way here" )
    ( "word bump m mutex_unlock 1 total+! m mutex_lock end needs-lock m\nword w m mutex_lock bump m mutex_unlock end" "`total` is changed without its lock `m`" )
    ( "word give m mutex_unlock end needs-lock m\nword w m mutex_lock give 1 total! end" "`total` is changed without its lock `m`" )
    ( "[* | q:Queue] -> [*]\nword bump let q:Queue in 1 q.count+! end end needs-lock Queue.lock\nword w the_q @ as Queue let q:Queue in q.lock.addr mutex_lock q bump q.lock.addr mutex_unlock end end" "" )
    ( "[* | q:Queue] -> [*]\nword bump let q:Queue in 1 q.count+! end end needs-lock Queue.lock\nword w the_q @ as Queue bump end" "`bump` needs the lock `Queue.lock`, which is not held here" )
    let s sn t tn in tn if s sn t tn told else s sn silent end end
end

test-each "a word all of whose callers hold it says nothing"
    ( "word bump 1 total+! end\nword w m mutex_lock bump m mutex_unlock end" "" )
    ( "word bump 1 total+! end\nword two bump bump end\nword w m mutex_lock two m mutex_unlock end" "" )
    ( "word bump 1 total+! end\nword two bump bump end\nword w m mutex_lock two m mutex_unlock two end" "`total` is changed without its lock `m`" )
    ( "word bump 1 total+! end\nword two bump end\nword w m mutex_lock bump m mutex_unlock two end" "`total` is changed without its lock `m` (`w` calls `two` without it)" )
    ( "word bump m mutex_unlock 1 total+! m mutex_lock end\nword w m mutex_lock bump m mutex_unlock end" "`total` is changed without its lock `m`" )
    ( "[* | n:int] -> [*]\nword down dup if 1 total+! 1 - down else drop end end\nword w m mutex_lock 5 down m mutex_unlock end" "" )
    ( "word bump 1 total+! end\nword w m mutex_lock q( bump ) qcall m mutex_unlock end" "" )
    ( "word bump 1 rows! end\nword w rw rw_read_lock bump rw rw_read_unlock end" "`rows` is changed without its lock `rw` (`w` calls `bump` without it)" )
    ( "[* | q:Queue] -> [*]\nword bump let q:Queue in 1 q.count+! end end\nword w the_q @ as Queue let q:Queue in q.lock.addr mutex_lock q bump q.lock.addr mutex_unlock end end" "" )
    let s sn t tn in tn if s sn t tn told else s sn silent end end
end

test-each "no other thread can be there"
    # (new memory, here and in the word it is given to; a word that frees it; my word)
    ( "[*] -> [* | q:Queue]\nword queue_new Queue.size halloc as Queue let q:Queue in 0 q.count! 0 q.first! q end end\nword w queue_new the_q! end" "" )
    ( "[* | q:Queue] -> [*]\nword queue_init let q:Queue in 0 q.count! 0 q.first! end end\nword w Queue.size halloc as Queue dup queue_init the_q! end" "" )
    ( "[* | q:Queue] -> [*]\nword queue_init let q:Queue in 0 q.count! end end\nword w Queue.size halloc as Queue dup queue_init the_q! the_q @ as Queue queue_init end" "`Queue.count` is changed without its lock `Queue.lock`" )
    ( "word w Queue.size halloc as Queue let q:Queue in 0 q.count! q the_q! 1 q.count! end end" "`Queue.count` is changed without its lock `Queue.lock`" )
    ( "[* | q:Queue] -> [*]\nword queue_free let q:Queue in q.first@ if q.first@ hfree end q hfree end end\nword w the_q @ as Queue queue_free end" "" )
    ( "word reset 0 total! end\ntrust reset lock-guards\nword w reset end" "" )
    ( "word w total 1 atomic_add drop total atomic_load drop end" "" )
    ( "word w _threads_on? if m mutex_lock 1 total+! m mutex_unlock else 1 total+! end end" "" )
    let s sn t tn in tn if s sn t tn told else s sn silent end end
end

# The whole program (after HEAD).
[*, src:ptr, src_len:int, message:ptr | message_len:int] -> [*]
word program-tells
    let s sn m mn in
        "p.sl" HEAD s sn str_cat write-scratch 2drop
        scratch l2s-in "p.sl" cmd_arg "--check --no-cache" args run
        code if "does not compile:\n" out+err str_cat fail-test end
        mn if err m mn assert-contains err "warning[" times-in 1 assert= else err "" assert-str= end
    end
end

const WORKER "[* | x:any] -> [*]\nword work drop m mutex_lock 1 total+! m mutex_unlock end\n"

test-each "before the first thread and after the last"
    ( "word main 5 total! &work 0 thread_spawn ignore dup thread_join drop thread_free total @ puti 0 end" "" )
    ( "word setup 5 total! end\nword main setup &work 0 thread_spawn ignore thread_free setup 0 end" "" )
    ( "word setup 5 total! end\nword main setup 3 for &work 0 thread_spawn ignore drop end setup 0 end" "`total` is changed without its lock `m`" )
    ( "word main &work 0 thread_spawn ignore total @ puti thread_free 0 end" "`total` is read without its lock `m`" )
    ( "global ts\nword main 3 for &work 0 thread_spawn ignore drop end 3 for i in ts @ thread_join drop end total @ puti 0 end" "" )
    ( "word main 5 total! total @ puti 0 end" "" )
    let s sn t tn in WORKER s sn str_cat "\n" str_cat t tn program-tells end
end

test-each "wrong use"
    ( "lock-guards m" "lock-guards needs the lock and what it protects" )
    ( "lock-guards m nothing" "lock-guards: there is no global `nothing`" )
    ( "lock-guards nothing total" "lock-guards: there is no global `nothing`" )
    ( "lock-guards m Queue.nothing" "lock-guards: there is no field `Queue.nothing`" )
    ( "lock-guards Queue.nothing total" "lock-guards: there is no field `Queue.nothing`" )
    ( "word a end needs-lock" "needs-lock needs the lock: needs-lock jobs_lock" )
    ( "word a end needs-lock m2" "needs-lock: no lock-guards line names the lock `m2`" )
    ( "trust nothing lock-guards" "trust: there is no word `nothing`" )
    let s sn t tn in
        "p.sl" HEAD s sn str_cat "\n" str_cat WORKER str_cat "word main &work 0 thread_spawn ignore thread_free 0 end\n" str_cat write-scratch 2drop
        scratch l2s-in "p.sl" cmd_arg "--check --no-cache" args run
        code 1 assert=
        err "error[lock-guards-invalid]: " assert-contains
        err t tn assert-contains
    end
end

test "-W no-lock-guards, --Werror"
    "word w 1 total! end" check-src
    err "warning-lock-guards" assert-contains
    scratch l2s-in "p.sl" cmd_arg "--check --no-cache --Werror" args run
    code 1 assert=
end

# The program built, its bytes.
[*, name:ptr, name_len:int, src:ptr | src_len:int] -> [*, addr:ptr | len:int]
word bytes-of
    let n nn s sn in
        "same.sl" s sn write-scratch 2drop
        scratch l2s-in "same.sl" cmd_arg "--no-cache -o" args n nn cmd_arg run
        code 0 assert=
        err "" assert-str=
        n nn read-scratch
    end
end

test "the program is the same with them and without"
    "without" "import stdlib.sl\nimport threads.sl\nimport lang/gvars.sl\nglobal m\nglobal n\nword add 1 n+! end
word w drop m mutex_lock add m mutex_unlock end\nword main &w 0 thread_spawn ignore thread_free n @ puti 0 end\n" bytes-of
    "with" "import stdlib.sl\nimport threads.sl\nimport lang/gvars.sl\nimport lang/lock_guards.sl\nglobal m\nglobal n\nlock-guards m n\nword add 1 n+! end needs-lock m
word w drop m mutex_lock add m mutex_unlock end\nword main &w 0 thread_spawn ignore thread_free n @ puti 0 end\n" bytes-of
    assert-str=
end

test-each "a word that takes the lock on some ways only and tells which"
    ( "[*] -> [* | int]\nword enter total2 @ if 0 ret end m mutex_lock 1 end\nword w enter if 1 total+! m mutex_unlock end end" )
    ( "[*] -> [* | int]\nword enter total2 @ if 0 ret end m mutex_lock 1 end\n[*, a:int | b:int] -> [* | int]\nword enter2 + drop enter end\nword w 1 2 enter2 if 1 total+! m mutex_unlock end end" )
    let src sn in
        "global total2\n" src sn str_cat silent
    end
end

const LIB "import stdlib.sl
import threads.sl
import lang/gvars.sl
import lang/lock_guards.sl
struct __Box
    field lock i64
    field n i64
end
global __lock
global __sum
global __box
lock-guards __lock __sum
lock-guards __Box.lock __Box.n
[*] -> [*]
word add1 __lock mutex_lock 1 __sum+! __lock mutex_unlock __box @ as __Box let b:__Box in b.lock.addr mutex_lock 1 b.n+! b.lock.addr mutex_unlock end end
[*] -> [*]
word add2 1 __sum+! end
[*] -> [*]
word add3 __box @ as __Box let b:__Box in 1 b.n+! end end
"

test "names of the file's own"
    "lib.sl" LIB write-scratch 2drop
    "p.sl" "import lib.sl
[* | x:any] -> [*]
word run drop add1 add2 add3 end
[*] -> [* | int]
word main &run 0 thread_spawn ignore thread_free 0 end
" write-scratch 2drop
    scratch l2s-in "p.sl" cmd_arg "--check --no-cache" args run
    code 0 assert=
    err "`__sum` is changed without its lock `__lock`" assert-contains
    err "`__Box.n` is changed without its lock `__Box.lock`" assert-contains
    err "warning[" times-in 2 assert=
    err "lib.sl:17:" assert-contains
end
