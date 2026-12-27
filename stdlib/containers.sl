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

# `_if-plain WORD .. | PLAIN OTHER`: the word PLAIN when each WORD is one of
# template.sl's for numbers and addresses, which are what hashmap.sl and pq.sl
# do themselves, else OTHER.
[*] -> [*]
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

# The word after it opens a block that ends with `end`.
[*] -> [*]
word _block-opener ct-parser-consume token-lexeme ct-parser-register-block-opener end
immediate
compile-only

[* | syntax:any] -> [* | text:any]
word _first-lexeme 0 syntax-get token-lexeme end
compile-only

# ---- Vec ----------------------------------------------------------------------

# A growing array of T. A word that can grow it gives the Vec back, which may
# have moved: use that one.
template Vec(T)
    type Vec ptr

    # An empty Vec with room for cap T (at least 1).
    [* | cap:int] -> [* | v:Vec]
    inline word Vec.new da_new as Vec end

    # Frees the Vec, not what its elements point to.
    [* | v:Vec] -> [*]
    inline word Vec.free da_free end

    [* | v:Vec] -> [* | n:int]
    inline word Vec.len da_len end

    [* | v:Vec] -> [* | bool]
    inline word Vec.empty? da_len 0 == end

    # The address of the elements, a cell each.
    [* | v:Vec] -> [* | a:ptr]
    inline word Vec.data da_data end

    # Adds x at the end.
    [*, v:Vec | x:T] -> [* | v:Vec]
    inline word Vec.push da_push as Vec end

    # Takes the last element off (0 when there is none).
    [* | v:Vec] -> [*, v:Vec | T]
    inline word Vec.pop da_pop as T end

    # Element i, from 0; i is not checked.
    [*, v:Vec | i:int] -> [* | T]
    inline word Vec.get da_get as T end

    # Element i, or default when the Vec has no such one.
    [*, v:Vec, i:int | default:T] -> [* | T]
    inline word Vec.get_or da_get_or as T end

    # Makes x element i.
    [*, v:Vec, i:int | x:T] -> [*]
    inline word Vec.set_at da_set_at end

ifndef L2_NO_OLD_NAMES
    # Vec.set_at, by its older name and with the value first.
    [*, v:Vec, T | i:int] -> [*]
    inline word Vec.set swap da_set_at end
endif

    # The last element (0 when there is none).
    [* | v:Vec] -> [* | T]
    inline word Vec.last da_last as T end

    # Puts x before element i.
    [*, v:Vec, i:int | x:T] -> [* | v:Vec]
    inline word Vec.insert da_insert as Vec end

    # Takes element i out, those after it moving down.
    [*, v:Vec | i:int] -> [*, v:Vec | T]
    inline word Vec.remove da_remove as T end

    # Takes element i out, the last one taking its place.
    [*, v:Vec | i:int] -> [*, v:Vec | T]
    inline word Vec.swap_remove da_swap_remove as T end

    # Adds the elements of another Vec.
    [*, v:Vec | from:Vec] -> [* | v:Vec]
    word Vec.extend dup da_data swap da_len da_extend as Vec end

    # Room for cap elements in all.
    [*, v:Vec | cap:int] -> [* | v:Vec]
    inline word Vec.reserve da_reserve as Vec end

    # Keeps the first n elements.
    [*, v:Vec | n:int] -> [* | v:Vec]
    inline word Vec.truncate da_truncate as Vec end

    # Removes every element, keeping the memory.
    [* | v:Vec] -> [* | v:Vec]
    inline word Vec.clear da_clear as Vec end

    [* | v:Vec] -> [* | v:Vec]
    inline word Vec.reverse da_reverse as Vec end

    # A Vec of the same elements, to free too.
    [* | v:Vec] -> [* | copy:Vec]
    inline word Vec.clone da_clone as Vec end

    # A new Vec of the elements from..to (to left out), to free too.
    [*, v:Vec, from:int | to:int] -> [* | part:Vec]
    inline word Vec.slice da_slice as Vec end

    # Sorts by the quotation cmp: two T, and a number below 0 when the first
    # comes first.
    [*, v:Vec | cmp:Quot] -> [* | v:Vec]
    inline word Vec.sort_by da_sort_by as Vec end

    # A new Vec of the elements the quotation f leaves a flag for.
    [*, v:Vec | f:Quot] -> [* | part:Vec]
    inline word Vec.filter da_filter as Vec end

    # Calls the quotation f with each T, first to last.
    [*, v:Vec | f:Quot] -> [*]
    inline word Vec.each da_each end

    # `v Vec.foreach ... end`: the loop, each T on top of the stack in turn;
    # with a name, `v Vec.foreach i in ... end`, i is its index (as da_foreach).
    [*] -> [*]
    word Vec.foreach `Vec.len` _first-lexeme `Vec.get` _first-lexeme _fw-each-block end
    immediate
    compile-only
    _block-opener Vec.foreach
end

# ---- Queue --------------------------------------------------------------------

# A queue of T that both ends can be used of.
template Queue(T)
    type Queue ptr

    # An empty Queue with room for cap T; it grows.
    [* | cap:int] -> [* | q:Queue]
    inline word Queue.new dq_new as Queue end

    # Frees the Queue, not what its elements point to.
    [* | q:Queue] -> [*]
    inline word Queue.free dq_free end

    [* | q:Queue] -> [* | n:int]
    inline word Queue.len dq_len end

    [* | q:Queue] -> [* | bool]
    inline word Queue.empty? dq_len 0 == end

    # Adds x at the back.
    [*, q:Queue | x:T] -> [* | q:Queue]
    inline word Queue.push dq_push_back as Queue end

    # Takes the one at the front (the one in it longest) off.
    [* | q:Queue] -> [*, q:Queue | T]
    inline word Queue.pop dq_pop_front as T end

    # Adds x at the front.
    [*, q:Queue | x:T] -> [* | q:Queue]
    inline word Queue.push_front dq_push_front as Queue end

    # Takes the one at the back off.
    [* | q:Queue] -> [*, q:Queue | T]
    inline word Queue.pop_back dq_pop_back as T end

    [* | q:Queue] -> [* | T]
    inline word Queue.front dq_front as T end

    [* | q:Queue] -> [* | T]
    inline word Queue.back dq_back as T end

    # Element i from the front.
    [*, q:Queue | i:int] -> [* | T]
    inline word Queue.get dq_get as T end

    # Makes x element i from the front.
    [*, q:Queue, i:int | x:T] -> [*]
    inline word Queue.set_at dq_set_at end

ifndef L2_NO_OLD_NAMES
    # Queue.set_at, by its older name.
    [*, q:Queue, i:int | T] -> [*]
    inline word Queue.set dq_set_at end
endif

    [* | q:Queue] -> [* | q:Queue]
    inline word Queue.clear dq_clear as Queue end

    # Calls the quotation f with each T, front to back.
    [*, q:Queue | f:Quot] -> [*]
    inline word Queue.each dq_each end
end

# ---- Map ----------------------------------------------------------------------

# A map from K to V. Keys are the same when K.eq says so, and K.hash of two
# such keys is the same number.
template Map(K V) needs K.hash K.eq
    type Map ptr

    # An empty Map with room for about cap keys; it grows.
    [* | cap:int] -> [* | m:Map]
    inline word Map.new hm_new as Map end

    # Frees the Map, not what its keys and values point to.
    [* | m:Map] -> [*]
    inline word Map.free hm_free end

    [* | m:Map] -> [* | n:int]
    inline word Map.len hm_len end

    [* | m:Map] -> [* | bool]
    inline word Map.empty? hm_len 0 == end

    # Makes v the value of k. (The key put in first stays the Map's.)
    [*, m:Map, k:K | v:V] -> [* | m:Map]
    inline word Map.set _if-plain K.hash K.eq | hm_set Map.__set as Map end

    # The value of k (0 when the Map has no such key, found 0).
    [*, m:Map | k:K] -> [*, v:V | found:bool]
    inline word Map.find _if-plain K.hash K.eq | hm_find Map.__value end

    # The value of k, or default when the Map has no such key.
    [*, m:Map, k:K | default:V] -> [* | v:V]
    word Map.get_or -rot Map.find if nip else drop end as V end

    [*, m:Map | k:K] -> [* | bool]
    inline word Map.contains? _if-plain K.hash K.eq | hm_contains? Map.__in? end

ifndef L2_NO_OLD_NAMES
    # Map.find, by its older name and with the Map left under its results.
    [*, m:Map | k:K] -> [*, m:Map, v:V | found:bool]
    word Map.get over swap Map.find end

    # Map.contains?, by its older name and with the Map left under its result.
    [*, m:Map | k:K] -> [*, m:Map | bool]
    word Map.has? over swap Map.contains? end
endif

    # Takes k out (removed 0: it was not in the Map).
    [*, m:Map | k:K] -> [*, m:Map | removed:bool]
    inline word Map.remove _if-plain K.hash K.eq | hm_remove Map.__remove end

    [* | m:Map] -> [* | m:Map]
    inline word Map.clear hm_clear as Map end

    # Calls the quotation f with each key and its value, in no order. f may
    # remove keys, and may not add any.
    [*, m:Map | f:Quot] -> [*]
    inline word Map.each hm_each end

    # The slot of k, or the free one to put it in.
    [*, m:Map | k:K] -> [*, slot:int | found:bool]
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

    # Rebuilds the table when it has no room for one more key.
    [* | m:Map] -> [*]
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

    [*, m:Map, k:K | v:V] -> [* | m:Map]
    word Map.__set
        let m:Map k:K v in m Map.__room m k v m k Map.__find _hm_put m end
    end

    [*, m:Map | k:K] -> [*, v:V | found:bool]
    word Map.__value
        over swap Map.__find
        if swap hm_vals swap 8 * + @ 1 else 2drop 0 0 end
    end

    [*, m:Map | k:K] -> [* | bool]
    word Map.__in? Map.__find nip end

    [*, m:Map | k:K] -> [*, m:Map | removed:bool]
    word Map.__remove
        over -rot Map.__find
        if over swap _hm_take 1 else drop 0 end
    end
end

# ---- StrMap -------------------------------------------------------------------

# A map from strings to V. The Map keeps copies of the keys.
template StrMap(V)
    type StrMap ptr

    # An empty StrMap with room for about cap keys; it grows.
    [* | cap:int] -> [* | m:StrMap]
    inline word StrMap.new smap_new as StrMap end

    # Frees the StrMap and its keys, not what its values point to.
    [* | m:StrMap] -> [*]
    inline word StrMap.free smap_free end

    [* | m:StrMap] -> [* | n:int]
    inline word StrMap.len smap_len end

    [* | m:StrMap] -> [* | bool]
    inline word StrMap.empty? smap_len 0 == end

    # Makes v the value of the key.
    [*, m:StrMap, key:str | v:V] -> [* | m:StrMap]
    inline word StrMap.set smap_set as StrMap end

    # The value of the key (0 when the StrMap has no such key, found 0).
    [*, m:StrMap | key:str] -> [*, v:V | found:bool]
    inline word StrMap.find smap_find end

    # The value of the key, or default when the StrMap has no such key.
    [*, m:StrMap, key:str | default:V] -> [* | v:V]
    word StrMap.get_or let m a n default in m a n smap_find not if drop default end end as V end

    [*, m:StrMap | key:str] -> [* | bool]
    inline word StrMap.contains? smap_contains? end

ifndef L2_NO_OLD_NAMES
    # StrMap.find, by its older name and with the StrMap left under its results.
    [*, m:StrMap | key:str] -> [*, m:StrMap, v:V | found:bool]
    word StrMap.get 2 pick -rot StrMap.find end

    # StrMap.contains?, by its older name and with the StrMap left under its result.
    [*, m:StrMap | key:str] -> [*, m:StrMap | bool]
    word StrMap.has? 2 pick -rot StrMap.contains? end
endif

    # Takes the key out (removed 0: it was not in the StrMap).
    [*, m:StrMap | key:str] -> [*, m:StrMap | removed:bool]
    inline word StrMap.remove smap_remove end

    [* | m:StrMap] -> [* | m:StrMap]
    inline word StrMap.clear smap_clear as StrMap end

    # Calls the quotation f with each key and its value, in no order. f may
    # not add keys.
    [*, m:StrMap | f:Quot] -> [*]
    inline word StrMap.each smap_each end
end

# ---- Set ----------------------------------------------------------------------

# A set of T. Two are the same when T.eq says so, and T.hash of two such is
# the same number.
template Set(T) needs T.hash T.eq
    make Set.__M Map(T int)
    type Set ptr

    # An empty Set with room for about cap members; it grows.
    [* | cap:int] -> [* | s:Set]
    inline word Set.new iset_new as Set end

    # Frees the Set, not what its members point to.
    [* | s:Set] -> [*]
    inline word Set.free iset_free end

    [* | s:Set] -> [* | n:int]
    inline word Set.len iset_len end

    [* | s:Set] -> [* | bool]
    inline word Set.empty? iset_len 0 == end

    # Adds x (added 0: it was a member already, and stays the one it was).
    [*, s:Set | x:T] -> [*, s:Set | added:bool]
    inline word Set.add _if-plain T.hash T.eq | iset_add Set.__add end

    [*, s:Set | T] -> [* | bool]
    inline word Set.contains? _if-plain T.hash T.eq | iset_contains? Set.__in? end

ifndef L2_NO_OLD_NAMES
    # Set.contains?, by its older name and with the Set left under its result.
    [*, s:Set | T] -> [*, s:Set | bool]
    word Set.has? over swap Set.contains? end
endif

    # Takes x out (removed 0: it was no member).
    [*, s:Set | x:T] -> [*, s:Set | removed:bool]
    inline word Set.remove _if-plain T.hash T.eq | iset_remove Set.__remove end

    [* | s:Set] -> [* | s:Set]
    inline word Set.clear iset_clear as Set end

    # Calls the quotation f with each member, in no order. f may remove
    # members, and may not add any.
    [*, s:Set | f:Quot] -> [*]
    inline word Set.each iset_each end

    [*, s:Set | T] -> [*, s:Set | added:bool]
    word Set.__add
        let s:Set x:T in
            s as Set.__M Set.__M.__room
            s as Set.__M x Set.__M.__find let at found in
                s
                found if 0 else s x 1 at 0 _hm_put 1 end
            end
        end
    end

    [*, s:Set | T] -> [* | bool]
    word Set.__in? swap as Set.__M swap Set.__M.__find nip end

    [*, s:Set | T] -> [*, s:Set | removed:bool]
    word Set.__remove over as Set.__M swap Set.__M.__remove nip end
end

# ---- PriorityQueue ------------------------------------------------------------

# A queue the least T comes out of first, by T.less; of two neither of which is
# less, the one put in first.
template PriorityQueue(T) needs T.less
    type PriorityQueue ptr

    # An empty PriorityQueue; it grows.
    [*] -> [* | pq:PriorityQueue]
    inline word PriorityQueue.new pq_new as PriorityQueue end

    # Frees the PriorityQueue, not what its elements point to.
    [* | pq:PriorityQueue] -> [*]
    inline word PriorityQueue.free pq_free end

    [* | pq:PriorityQueue] -> [* | n:int]
    inline word PriorityQueue.len pq_len end

    [* | pq:PriorityQueue] -> [* | bool]
    inline word PriorityQueue.empty? pq_empty? end

    # Puts x in.
    [*, pq:PriorityQueue | x:T] -> [* | pq:PriorityQueue]
    inline word PriorityQueue.push _if-plain T.less | _pq_push_same PriorityQueue.__push as PriorityQueue end

    # The one that comes out next, left in. The queue must not be empty.
    [* | pq:PriorityQueue] -> [* | T]
    inline word PriorityQueue.peek pq_peek nip as T end

    # Takes the least one out. The queue must not be empty.
    [* | pq:PriorityQueue] -> [*, pq:PriorityQueue | T]
    inline word PriorityQueue.pop _if-plain T.less | _pq_pop_value PriorityQueue.__pop as T end

    [* | pq:PriorityQueue] -> [* | pq:PriorityQueue]
    inline word PriorityQueue.clear pq_clear as PriorityQueue end

    # Calls the quotation f with each T, in no order.
    [*, pq:PriorityQueue | f:Quot] -> [*]
    word PriorityQueue.each
        let pq f in pq pq_len for i in pq @ i 24 * + 16 + @ f qcall end end
    end

    # x (put in as number seq) comes out before the entry at the address.
    [*, x:T, seq:int | at:ptr] -> [* | bool]
    word PriorityQueue.__before
        dup @ as T let x:T seq at y:T in
            x y T.less if 1 ret end
            y x T.less if 0 ret end
            seq at 8 + @ <
        end
    end

    [*, pq:PriorityQueue | T] -> [* | pq:PriorityQueue]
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

    [* | pq:PriorityQueue] -> [*, pq:PriorityQueue | T]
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

# x with itself as its priority.
[*, pq:ptr | x:any] -> [* | pq:ptr]
word _pq_push_same dup pq_push end

[* | pq:ptr] -> [*, pq:ptr | any]
word _pq_pop_value pq_pop nip end

# An entry of the queue whose priority and value are x.
[*, at:ptr, x:any | seq:int] -> [*]
word _pq_entry! let at x seq in at x ! at 8 + seq ! at 16 + x ! end end
