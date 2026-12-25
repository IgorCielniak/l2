import stdlib.sl
import gvars.sl
import except.sl
import gen.sl
import async.sl

# -O3: frame cells shared by values that do not live at once, in words that a
# throw leaves, that defers run in, that are suspended half way (generators,
# tasks), that C calls back, and that have locals with an address: each program
# part keeps more values than there are registers over the point where it stops,
# and others before and after it.

extern void qsort(void* base, long n, long size, void* cmp)

#busy [* | s] -> [* | h]
word busy
    let s in
        s 1 + s 2 * s 3 bxor s 4 + s 5 * s 6 bxor s 7 + s 8 * s 9 bxor s 10 + s 11 * s 12 bxor
        let a b c d e f g h i j k l in
            2 for
                a l + b bxor a!  b k * c + b!  c j bxor d + c!  d i + e bxor d!
                e h * f + e!  f g bxor a + f!  g b + h bxor g!  h c * i + h!
                i d bxor j + i!  j e + k bxor j!  k f * l + k!  l g bxor a + l!
            end
            a b + c + d + e + f + g + h + i + j + k + l +
        end
    end
end
wrapping
inline

#over_call [*, s | fn] -> [* | h]
# Twelve values and a busy's result kept over a call of fn, another after it.
word over_call
    let s fn in
        s busy
        s 1 * s 2 * s 3 * s 4 * s 5 * s 6 * s 7 * s 8 * s 9 * s 10 * s 11 * s 12 *
        let z a b c d e f g h i j k l in
            a b bxor c + fn call
            a 2 * b + 3 * c + 5 * d + 7 * e + 11 * f + 13 * g + 17 * h + 19 * i + 23 * j + 29 * k + 31 * l +
            z bxor d busy + a bxor
        end
    end
end noinline wrapping

word nothing drop end noinline
word thrower dup 100 > if throw end drop end noinline
word yielder gen_yield end noinline
word yields drop yield end noinline

#caught [* | s] -> [* | r]
# The values made in the try's body are over at its catch part.
word caught
    try dup busy over &thrower over_call bxor nip busy catch nip busy 1 + end
    dup try dup busy over 7 + &thrower over_call + nip busy catch + busy end bxor busy
end noinline wrapping

global total
#deferred [*, s | t] -> [* | r]
# The defers read what was live at their scope's start, after a throw as well.
word deferred
    let s t in
        s busy t busy
        let x y in
            defer total total @ 3 * x + y bxor s + ! end
            s &nothing over_call t &nothing over_call
            let p q in
                defer total total @ 5 * p + q bxor t + x - ! end
                x y + p + q + s 30 < if &nothing else &thrower end over_call
                p q bxor +
            end
        end
    end
end noinline wrapping

word set_at ! end noinline

#addressed [* | s] -> [* | r]
# Cells of locals with an address, written by the words given them.
word addressed
    0 0 0 with s m n o in
        m s @ busy set_at
        n m @ 3 * set_at
        s @ m @ + &nothing over_call
        o n @ m @ + set_at
        s @ busy m @ busy + bxor
        m m @ 1 + set_at
        o @ + m @ n @ bxor + s @ -
    end
end noinline wrapping

word gen_body
    let s in 4 for r@ s + &yielder over_call gen_yield end end
end wrapping

word task_body
    let s in 3 for r@ s + &yields over_call total @ bxor 7 * total swap ! end end
end wrapping

#order [*, a:ptr | b:ptr] -> [* | c:int]
word order
    let a b in
        a @ busy b @ busy bxor total @ + total swap !
        a @ &nothing over_call b @ &nothing over_call bxor total @ + total swap !
        a @ b @ -
    end
end noinline wrapping
callback int order(const void* a, const void* b)

word main
    1 caught puti cr  12 caught puti cr  500 caught puti cr
    total 1 !
    1 2 deferred puti cr total @ puti cr
    try 40 90 deferred drop catch 255 band puti cr end total @ puti cr
    3 addressed puti cr -77 addressed puti cr
    &gen_body 1 gen_new_arg &gen_body 1000 gen_new_arg
    let g h in
        6 for g gen_next puti 32 putc puti cr h gen_next puti 32 putc puti cr end
        g gen_free h gen_free
    end
    4 sched_new
    &task_body 1 sched_spawn_arg &task_body 50 sched_spawn_arg &task_body 900 sched_spawn_arg
    dup sched_run sched_free
    total @ puti cr
    48 alloc
    let m in
        6 for m r@ 1 - 8 * + r@ 5 * 7 % ! end
        m 6 8 order.cb qsort
        6 for m r@ 1 - 8 * + @ puti 32 putc end cr total @ puti cr
        m 48 free
    end
    0
end
