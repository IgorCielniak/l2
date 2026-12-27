# containers - vectors, maps, sets and queues of one type
#
#   import containers.sl
#
#   make Points Vec(Point)          # Points.push, Points.get, ... and the kind Points
#   make Ages   Map(int int)
#   make Names  StrMap(Point)
#   make Seen   Set(Point)          # needs Point.hash and Point.eq: derive eq hash
#   make Jobs   PriorityQueue(Job)  # needs Job.less
#
#   4 Points.new p Points.push let ps in ps 0 Points.get Point.x@ puti end
#
# The templates (template.sl) over dyn_arr.sl, hashmap.sl, set.sl, smap.sl,
# deque.sl and pq.sl: the values are those modules' own (a Points is a dynamic
# array and da_sort takes it), the words take what theirs take, in the same
# order, and are compiled to a call of them; only the kinds are new, so
# that a Color pushed on a Points is a warning.
#
# An element, key or value is one cell: of a struct it is the address, and
# what it points to stays the caller's (to keep while it is in the container,
# and to free).
#
#   Vec(T)              a growing array, on da_
#   Queue(T)            a double-ended queue, on dq_
#   Map(K V)            needs K.hash K.eq; on hm_
#   StrMap(V)           string keys (copied), on smap_
#   Set(T)              needs T.hash T.eq; on iset_
#   PriorityQueue(T)    needs T.less; on pq_
#
# int, kinds of numbers and enums, and ptr have hash, eq and less from
# template.sl; with those Map, Set and PriorityQueue are the words of hm_, iset_
# and pq_ (which take cells for keys).  With words of the program's own the
# same tables are searched by them.
#
# Every container has new, len, empty?, clear, each (calls a quotation with
# each element) and free; Vec has foreach too, a loop.

import stdlib.sl
import dyn_arr.sl
import deque.sl
import hashmap.sl
import set.sl
import smap.sl
import pq.sl
import template.sl
import short_circuit.sl

#_if-plain [*] -> [*]
# `_if-plain WORD .. | PLAIN OTHER`: the word PLAIN when each WORD is one of
# template.sl's for numbers and addresses, which are what hashmap.sl and pq.sl
# do themselves, else OTHER.
word _if-plain
    1 let plain in
        begin
            ct-parser-consume token-lexeme let w in
                "int.hash int.eq int.less ptr.hash ptr.eq" " " string-split w list-contains? not if 0 plain! end
            end
            0 ct-parser-peek token-lexeme "|" string-equal? if ct-parser-consume drop break end
        again
        ct-parser-consume ct-parser-consume let a b in
            list-new plain if a else b end list-append ct-parser-inject
        end
    end
end
immediate
compile-only

#_block-opener [*] -> [*]
# The word after it opens a block that ends with `end`.
word _block-opener ct-parser-consume token-lexeme ct-parser-register-block-opener end
immediate
compile-only

#_first-lexeme [* | syntax] -> [* | text]
word _first-lexeme 0 syntax-get token-lexeme end
compile-only

# ---- Vec ----------------------------------------------------------------------

# A growing array of T. A word that can grow it gives the Vec back, which may
# have moved: use that one.
template Vec(T)
    kind Vec ptr

    #Vec.new [* | cap:int] -> [* | v:Vec]
    # An empty Vec with room for cap T (at least 1).
    inline word Vec.new da_new as Vec end

    #Vec.free [* | v:Vec] -> [*]
    # Frees the Vec, not what its elements point to.
    inline word Vec.free da_free end

    #Vec.len [* | v:Vec] -> [* | n:int]
    inline word Vec.len da_len end

    #Vec.empty? [* | v:Vec] -> [* | flag:flag]
    inline word Vec.empty? da_len 0 == end

    #Vec.data [* | v:Vec] -> [* | a:ptr]
    # The address of the elements, a cell each.
    inline word Vec.data da_data end

    #Vec.push [*, v:Vec | x:T] -> [* | v:Vec]
    # Adds x at the end.
    inline word Vec.push da_push as Vec end

    #Vec.pop [* | v:Vec] -> [*, v:Vec | x:T]
    # Takes the last element off (0 when there is none).
    inline word Vec.pop da_pop as T end

    #Vec.get [*, v:Vec | i:int] -> [* | x:T]
    # Element i, from 0; i is not checked.
    inline word Vec.get da_get as T end

    #Vec.get_or [*, v:Vec, i:int | default:T] -> [* | x:T]
    # Element i, or default when the Vec has no such one.
    inline word Vec.get_or da_get_or as T end

    #Vec.set_at [*, v:Vec, i:int | x:T] -> [*]
    # Makes x element i.
    inline word Vec.set_at da_set_at end

ifndef L2_NO_OLD_NAMES
    #Vec.set [*, v:Vec, x:T | i:int] -> [*]
    # Vec.set_at, by its older name and with the value first.
    inline word Vec.set swap da_set_at end
endif

    #Vec.last [* | v:Vec] -> [* | x:T]
    # The last element (0 when there is none).
    inline word Vec.last da_last as T end

    #Vec.insert [*, v:Vec, i:int | x:T] -> [* | v:Vec]
    # Puts x before element i.
    inline word Vec.insert da_insert as Vec end

    #Vec.remove [*, v:Vec | i:int] -> [*, v:Vec | x:T]
    # Takes element i out, those after it moving down.
    inline word Vec.remove da_remove as T end

    #Vec.swap_remove [*, v:Vec | i:int] -> [*, v:Vec | x:T]
    # Takes element i out, the last one taking its place.
    inline word Vec.swap_remove da_swap_remove as T end

    #Vec.extend [*, v:Vec | from:Vec] -> [* | v:Vec]
    # Adds the elements of another Vec.
    word Vec.extend dup da_data swap da_len da_extend as Vec end

    #Vec.reserve [*, v:Vec | cap:int] -> [* | v:Vec]
    # Room for cap elements in all.
    inline word Vec.reserve da_reserve as Vec end

    #Vec.truncate [*, v:Vec | n:int] -> [* | v:Vec]
    # Keeps the first n elements.
    inline word Vec.truncate da_truncate as Vec end

    #Vec.clear [* | v:Vec] -> [* | v:Vec]
    # Removes every element, keeping the memory.
    inline word Vec.clear da_clear as Vec end

    #Vec.reverse [* | v:Vec] -> [* | v:Vec]
    inline word Vec.reverse da_reverse as Vec end

    #Vec.clone [* | v:Vec] -> [* | copy:Vec]
    # A Vec of the same elements, to free too.
    inline word Vec.clone da_clone as Vec end

    #Vec.slice [*, v:Vec, from:int | to:int] -> [* | part:Vec]
    # A new Vec of the elements from..to (to left out), to free too.
    inline word Vec.slice da_slice as Vec end

    #Vec.sort_by [*, v:Vec | cmp:Quot] -> [* | v:Vec]
    # Sorts by the quotation cmp: two T, and a number below 0 when the first
    # comes first.
    inline word Vec.sort_by da_sort_by as Vec end

    #Vec.filter [*, v:Vec | f:Quot] -> [* | part:Vec]
    # A new Vec of the elements the quotation f leaves a flag for.
    inline word Vec.filter da_filter as Vec end

    #Vec.each [*, v:Vec | f:Quot] -> [*]
    # Calls the quotation f with each T, first to last.
    inline word Vec.each da_each end

    #Vec.foreach [*] -> [*]
    # `v Vec.foreach ... end`: the loop, each T on top of the stack in turn;
    # with a name, `v Vec.foreach i in ... end`, i is its index (as da_foreach).
    word Vec.foreach `Vec.len` _first-lexeme `Vec.get` _first-lexeme _fw-each-block end
    immediate
    compile-only
    _block-opener Vec.foreach
end

# ---- Queue --------------------------------------------------------------------

# A queue of T that both ends can be used of.
template Queue(T)
    kind Queue ptr

    #Queue.new [* | cap:int] -> [* | q:Queue]
    # An empty Queue with room for cap T; it grows.
    inline word Queue.new dq_new as Queue end

    #Queue.free [* | q:Queue] -> [*]
    # Frees the Queue, not what its elements point to.
    inline word Queue.free dq_free end

    #Queue.len [* | q:Queue] -> [* | n:int]
    inline word Queue.len dq_len end

    #Queue.empty? [* | q:Queue] -> [* | flag:flag]
    inline word Queue.empty? dq_len 0 == end

    #Queue.push [*, q:Queue | x:T] -> [* | q:Queue]
    # Adds x at the back.
    inline word Queue.push dq_push_back as Queue end

    #Queue.pop [* | q:Queue] -> [*, q:Queue | x:T]
    # Takes the one at the front (the one in it longest) off.
    inline word Queue.pop dq_pop_front as T end

    #Queue.push_front [*, q:Queue | x:T] -> [* | q:Queue]
    # Adds x at the front.
    inline word Queue.push_front dq_push_front as Queue end

    #Queue.pop_back [* | q:Queue] -> [*, q:Queue | x:T]
    # Takes the one at the back off.
    inline word Queue.pop_back dq_pop_back as T end

    #Queue.front [* | q:Queue] -> [* | x:T]
    inline word Queue.front dq_front as T end

    #Queue.back [* | q:Queue] -> [* | x:T]
    inline word Queue.back dq_back as T end

    #Queue.get [*, q:Queue | i:int] -> [* | x:T]
    # Element i from the front.
    inline word Queue.get dq_get as T end

    #Queue.set_at [*, q:Queue, i:int | x:T] -> [*]
    # Makes x element i from the front.
    inline word Queue.set_at dq_set_at end

ifndef L2_NO_OLD_NAMES
    #Queue.set [*, q:Queue, i:int | x:T] -> [*]
    # Queue.set_at, by its older name.
    inline word Queue.set dq_set_at end
endif

    #Queue.clear [* | q:Queue] -> [* | q:Queue]
    inline word Queue.clear dq_clear as Queue end

    #Queue.each [*, q:Queue | f:Quot] -> [*]
    # Calls the quotation f with each T, front to back.
    inline word Queue.each dq_each end
end

# ---- Map ----------------------------------------------------------------------

# A map from K to V. Keys are the same when K.eq says so, and K.hash of two
# such keys is the same number.
template Map(K V) needs K.hash K.eq
    kind Map ptr

    #Map.new [* | cap:int] -> [* | m:Map]
    # An empty Map with room for about cap keys; it grows.
    inline word Map.new hm_new as Map end

    #Map.free [* | m:Map] -> [*]
    # Frees the Map, not what its keys and values point to.
    inline word Map.free hm_free end

    #Map.len [* | m:Map] -> [* | n:int]
    inline word Map.len hm_len end

    #Map.empty? [* | m:Map] -> [* | flag:flag]
    inline word Map.empty? hm_len 0 == end

    #Map.set [*, m:Map, k:K | v:V] -> [* | m:Map]
    # Makes v the value of k. (The key put in first stays the Map's.)
    inline word Map.set _if-plain K.hash K.eq | hm_set Map.__set as Map end

    #Map.find [*, m:Map | k:K] -> [*, v:V | found:flag]
    # The value of k (0 when the Map has no such key, found 0).
    inline word Map.find _if-plain K.hash K.eq | hm_find Map.__value end

    #Map.get_or [*, m:Map, k:K | default:V] -> [* | v:V]
    # The value of k, or default when the Map has no such key.
    word Map.get_or -rot Map.find if nip else drop end as V end

    #Map.contains? [*, m:Map | k:K] -> [* | flag:flag]
    inline word Map.contains? _if-plain K.hash K.eq | hm_contains? Map.__in? end

ifndef L2_NO_OLD_NAMES
    #Map.get [*, m:Map | k:K] -> [*, m:Map, v:V | found:flag]
    # Map.find, by its older name and with the Map left under its results.
    word Map.get over swap Map.find end

    #Map.has? [*, m:Map | k:K] -> [*, m:Map | flag:flag]
    # Map.contains?, by its older name and with the Map left under its result.
    word Map.has? over swap Map.contains? end
endif

    #Map.remove [*, m:Map | k:K] -> [*, m:Map | removed:flag]
    # Takes k out (removed 0: it was not in the Map).
    inline word Map.remove _if-plain K.hash K.eq | hm_remove Map.__remove end

    #Map.clear [* | m:Map] -> [* | m:Map]
    inline word Map.clear hm_clear as Map end

    #Map.each [*, m:Map | f:Quot] -> [*]
    # Calls the quotation f with each key and its value, in no order. f may
    # remove keys, and may not add any.
    inline word Map.each hm_each end

    #Map.__find [*, m:Map | k:K] -> [*, slot:int | found:flag]
    # The slot of k, or the free one to put it in.
    word Map.__find
        let m k:K in
            m hm_cap 1 - m hm_keys m hm_flags k K.hash -1
            let mask keys flags i tomb in
                begin
                    i mask band i!
                    flags i + u8@ let f in
                        f 0 == if tomb 0 < if i else tomb end 0 ret end
                        f 2 == if
                            tomb 0 < if i tomb! end
                        elif keys i 8 * + @ as K k K.eq if i 1 ret end
                    end
                    1 i+!
                again
            end
        end
    end

    #Map.__room [* | m:Map] -> [*]
    # Rebuilds the table when it has no room for one more key.
    word Map.__room
        let m in
            m _hm_want let cap in
                cap 0 == if ret end
                m hm_keys m hm_cap let keys had in
                    m cap _hm_renew
                    m hm_flags let flags in
                        had for i in
                            keys had 16 * + i + u8@ 1 == if
                                keys i 8 * + @ as K let k in
                                    k K.hash let at in
                                        while flags at cap 1 - band + u8@ do 1 at+! end
                                        m k keys had i + 8 * + @ at cap 1 - band 0 _hm_put
                                    end
                                end
                            end
                        end
                    end
                    m keys had _hm_drop
                end
            end
        end
    end

    #Map.__set [*, m:Map, k:K | v:V] -> [* | m:Map]
    word Map.__set
        let m:Map k:K v in m Map.__room m k v m k Map.__find _hm_put m end
    end

    #Map.__value [*, m:Map | k:K] -> [*, v:V | found:flag]
    word Map.__value
        over swap Map.__find
        if swap hm_vals swap 8 * + @ 1 else 2drop 0 0 end
    end

    #Map.__in? [*, m:Map | k:K] -> [* | flag:flag]
    word Map.__in? Map.__find nip end

    #Map.__remove [*, m:Map | k:K] -> [*, m:Map | removed:flag]
    word Map.__remove
        over -rot Map.__find
        if over swap _hm_take 1 else drop 0 end
    end
end

# ---- StrMap -------------------------------------------------------------------

# A map from strings to V. The Map keeps copies of the keys.
template StrMap(V)
    kind StrMap ptr

    #StrMap.new [* | cap:int] -> [* | m:StrMap]
    # An empty StrMap with room for about cap keys; it grows.
    inline word StrMap.new smap_new as StrMap end

    #StrMap.free [* | m:StrMap] -> [*]
    # Frees the StrMap and its keys, not what its values point to.
    inline word StrMap.free smap_free end

    #StrMap.len [* | m:StrMap] -> [* | n:int]
    inline word StrMap.len smap_len end

    #StrMap.empty? [* | m:StrMap] -> [* | flag:flag]
    inline word StrMap.empty? smap_len 0 == end

    #StrMap.set [*, m:StrMap, key:str | v:V] -> [* | m:StrMap]
    # Makes v the value of the key.
    inline word StrMap.set smap_set as StrMap end

    #StrMap.find [*, m:StrMap | key:str] -> [*, v:V | found:flag]
    # The value of the key (0 when the StrMap has no such key, found 0).
    inline word StrMap.find smap_find end

    #StrMap.get_or [*, m:StrMap, key:str | default:V] -> [* | v:V]
    # The value of the key, or default when the StrMap has no such key.
    word StrMap.get_or let m a n default in m a n smap_find not if drop default end end as V end

    #StrMap.contains? [*, m:StrMap | key:str] -> [* | flag:flag]
    inline word StrMap.contains? smap_contains? end

ifndef L2_NO_OLD_NAMES
    #StrMap.get [*, m:StrMap | key:str] -> [*, m:StrMap, v:V | found:flag]
    # StrMap.find, by its older name and with the StrMap left under its results.
    word StrMap.get 2 pick -rot StrMap.find end

    #StrMap.has? [*, m:StrMap | key:str] -> [*, m:StrMap | flag:flag]
    # StrMap.contains?, by its older name and with the StrMap left under its result.
    word StrMap.has? 2 pick -rot StrMap.contains? end
endif

    #StrMap.remove [*, m:StrMap | key:str] -> [*, m:StrMap | removed:flag]
    # Takes the key out (removed 0: it was not in the StrMap).
    inline word StrMap.remove smap_remove end

    #StrMap.clear [* | m:StrMap] -> [* | m:StrMap]
    inline word StrMap.clear smap_clear as StrMap end

    #StrMap.each [*, m:StrMap | f:Quot] -> [*]
    # Calls the quotation f with each key and its value, in no order. f may
    # not add keys.
    inline word StrMap.each smap_each end
end

# ---- Set ----------------------------------------------------------------------

# A set of T. Two are the same when T.eq says so, and T.hash of two such is
# the same number.
template Set(T) needs T.hash T.eq
    make Set.__M Map(T int)
    kind Set ptr

    #Set.new [* | cap:int] -> [* | s:Set]
    # An empty Set with room for about cap members; it grows.
    inline word Set.new iset_new as Set end

    #Set.free [* | s:Set] -> [*]
    # Frees the Set, not what its members point to.
    inline word Set.free iset_free end

    #Set.len [* | s:Set] -> [* | n:int]
    inline word Set.len iset_len end

    #Set.empty? [* | s:Set] -> [* | flag:flag]
    inline word Set.empty? iset_len 0 == end

    #Set.add [*, s:Set | x:T] -> [*, s:Set | added:flag]
    # Adds x (added 0: it was a member already, and stays the one it was).
    inline word Set.add _if-plain T.hash T.eq | iset_add Set.__add end

    #Set.contains? [*, s:Set | x:T] -> [* | flag:flag]
    inline word Set.contains? _if-plain T.hash T.eq | iset_contains? Set.__in? end

ifndef L2_NO_OLD_NAMES
    #Set.has? [*, s:Set | x:T] -> [*, s:Set | flag:flag]
    # Set.contains?, by its older name and with the Set left under its result.
    word Set.has? over swap Set.contains? end
endif

    #Set.remove [*, s:Set | x:T] -> [*, s:Set | removed:flag]
    # Takes x out (removed 0: it was no member).
    inline word Set.remove _if-plain T.hash T.eq | iset_remove Set.__remove end

    #Set.clear [* | s:Set] -> [* | s:Set]
    inline word Set.clear iset_clear as Set end

    #Set.each [*, s:Set | f:Quot] -> [*]
    # Calls the quotation f with each member, in no order. f may remove
    # members, and may not add any.
    inline word Set.each iset_each end

    #Set.__add [*, s:Set | x:T] -> [*, s:Set | added:flag]
    word Set.__add
        let s:Set x:T in
            s as Set.__M Set.__M.__room
            s as Set.__M x Set.__M.__find let at found in
                s
                found if 0 else s x 1 at 0 _hm_put 1 end
            end
        end
    end

    #Set.__in? [*, s:Set | x:T] -> [* | flag:flag]
    word Set.__in? swap as Set.__M swap Set.__M.__find nip end

    #Set.__remove [*, s:Set | x:T] -> [*, s:Set | removed:flag]
    word Set.__remove over as Set.__M swap Set.__M.__remove nip end
end

# ---- PriorityQueue ------------------------------------------------------------

# A queue the least T comes out of first, by T.less; of two neither of which is
# less, the one put in first.
template PriorityQueue(T) needs T.less
    kind PriorityQueue ptr

    #PriorityQueue.new [*] -> [* | pq:PriorityQueue]
    # An empty PriorityQueue; it grows.
    inline word PriorityQueue.new pq_new as PriorityQueue end

    #PriorityQueue.free [* | pq:PriorityQueue] -> [*]
    # Frees the PriorityQueue, not what its elements point to.
    inline word PriorityQueue.free pq_free end

    #PriorityQueue.len [* | pq:PriorityQueue] -> [* | n:int]
    inline word PriorityQueue.len pq_len end

    #PriorityQueue.empty? [* | pq:PriorityQueue] -> [* | flag:flag]
    inline word PriorityQueue.empty? pq_empty? end

    #PriorityQueue.push [*, pq:PriorityQueue | x:T] -> [* | pq:PriorityQueue]
    # Puts x in.
    inline word PriorityQueue.push _if-plain T.less | _pq_push_same PriorityQueue.__push as PriorityQueue end

    #PriorityQueue.peek [* | pq:PriorityQueue] -> [* | x:T]
    # The one that comes out next, left in. The queue must not be empty.
    inline word PriorityQueue.peek pq_peek nip as T end

    #PriorityQueue.pop [* | pq:PriorityQueue] -> [*, pq:PriorityQueue | x:T]
    # Takes the least one out. The queue must not be empty.
    inline word PriorityQueue.pop _if-plain T.less | _pq_pop_value PriorityQueue.__pop as T end

    #PriorityQueue.clear [* | pq:PriorityQueue] -> [* | pq:PriorityQueue]
    inline word PriorityQueue.clear pq_clear as PriorityQueue end

    #PriorityQueue.each [*, pq:PriorityQueue | f:Quot] -> [*]
    # Calls the quotation f with each T, in no order.
    word PriorityQueue.each
        let pq f in pq pq_len for i in pq @ i 24 * + 16 + @ f qcall end end
    end

    #PriorityQueue.__before [*, x:T, seq:int | at:ptr] -> [* | flag:flag]
    # x (put in as number seq) comes out before the entry at the address.
    word PriorityQueue.__before
        dup @ as T let x:T seq at y:T in
            x y T.less if 1 ret end
            y x T.less if 0 ret end
            seq at 8 + @ <
        end
    end

    #PriorityQueue.__push [*, pq:PriorityQueue | x:T] -> [* | pq:PriorityQueue]
    word PriorityQueue.__push
        let pq:PriorityQueue x:T in
            pq _pq_room
            pq @ pq pq_len pq 24 + @ let e i seq in
                # (up while it comes out before its parent)
                while i 0 > and-if x seq e i 1 - 2 / 24 * + PriorityQueue.__before end do
                    e i 24 * + e i 1 - 2 / 24 * + 24 memcpy 2drop
                    i 1 - 2 / i!
                end
                e i 24 * + x seq _pq_entry!
            end
            pq 24 + 1 +! pq 8 + 1 +!
            pq
        end
    end

    #PriorityQueue.__pop [* | pq:PriorityQueue] -> [*, pq:PriorityQueue | x:T]
    word PriorityQueue.__pop
        let pq:PriorityQueue in
            pq pq pq_peek nip
            pq 8 + -1 +!
            pq @ pq pq_len let e n in
                n 0 == if ret end
                # (the last one from the root down while a child comes out before it)
                e n 24 * + @ e n 24 * + 8 + @ 0 let x:T seq i in
                    begin
                        i 2 * 1 + let c in
                            c n >= if break end
                            c 1 + n < if
                                e c 1 + 24 * + let r in r @ as T r 8 + @ e c 24 * + PriorityQueue.__before if 1 c+! end end
                            end
                            x seq e c 24 * + PriorityQueue.__before if break end
                            e i 24 * + e c 24 * + 24 memcpy 2drop
                            c i!
                        end
                    again
                    e i 24 * + x seq _pq_entry!
                end
            end
        end
    end
end

#_pq_push_same [*, pq:ptr | x] -> [* | pq:ptr]
# x with itself as its priority.
word _pq_push_same dup pq_push end

#_pq_pop_value [* | pq:ptr] -> [*, pq:ptr | x]
word _pq_pop_value pq_pop nip end

#_pq_entry! [*, at:ptr, x | seq:int] -> [*]
# An entry of the queue whose priority and value are x.
word _pq_entry! let at x seq in at x ! at 8 + seq ! at 16 + x ! end end
