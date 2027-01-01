# parallel - a loop over all cores
#
#   import parallel.sl
#
#   files parallel foreach let f:File in f check end end
#   0 height parallel range y in y draw_line end
#   sizes parallel foreach i in let n in out i 8 * + n square ! end end
#
# `parallel` before a `foreach` or a `range` runs its rounds on as many threads as there
# are cores.  The loop is left when all rounds are done.  Which round comes before which
# nobody knows: each must do its work without the others.
#
# What it can go over has a length and elements by their number: a List, an Arr, a range, or a
# type of yours with `each-with TYPE LEN GET`.  What gives one value after the other (a
# reader, a map) cannot be shared out.
#
# The body sees the locals around the loop as they are when it starts.  What is at an address
# all rounds share, so:
#
#   - to write, give each round a place of its own, as `out` above: no lock is needed;
#   - to count or add up, `&total n atomic_add drop`, total a local of the word;
#   - anything else shared goes under a mutex (threads.sl).
#
# A store that all rounds make in the same place is an error (a local) or the warning
# `parallel-shared` (a global, a field of a struct around the loop), also in the program's own
# words the body calls.  What a word does through an address nobody sees here:
# --check-threads finds it when the program runs.
#
# `continue` goes on with the next round.  `break` and `ret` cannot stop what runs on other
# cores, and are errors.  An error that a round throws stops the loop: rounds that have
# started end, and it is thrown after the loop (the first one, when there are more).
#
# What it costs: about 100 us for starting the threads, so it is for loops that take longer.
# A parallel loop in the body of another runs its rounds one after the other, as does one that
# starts while another thread is in one.  Printing and the library's objects follow the rules
# at the top of threads.sl.

import stdlib.sl
import threads.sl
import except.sl
import lang/quot.sl
import lang/foreach.sl
import lang/ct_store.sl
import lang/gvars.sl
import lang/meta.sl
import math.sl

# ---- Running it

struct ParallelRun
    field body (int int -> ) # ( lo:int hi:int -> ): runs these rounds
    field next int          # the first round nobody has taken
    field hi int
    field chunk int         # so many are taken at once
    field err int           # the first error thrown (0: none)
end

global __par_busy           # a loop is running
const __PAR_STACK 1048576   # each stack of a thread (only what is used takes memory)

# Takes rounds and runs them until there are no more.
[* | r:ParallelRun] -> [*]
word __par_work
    let r:ParallelRun in
        try
            begin
                r.next.addr r.chunk@ atomic_add let lo in
                    lo r.hi@ >= if break end
                    depth let before in
                        lo lo r.chunk@ + r.hi@ min r.body@ qcall
                        depth before != if "parallel: a round leaves values on the stack, or takes some" throw_msg end
                    end
                end
            again
        catch
            let e in
                r.err.addr 0 e atomic_cas drop
                r.next.addr r.hi@ atomic_store
            end
        end
    end
end

# The rounds lo to hi of the body on all cores (what `parallel` puts there); the
# quotation is freed.
[*, lo:int, hi:int | body:(int int -> )] -> [*]
word _par_run
    0 0 0
    let lo hi body threads started hs:ptr in
        defer body as Quot qfree end
        hi lo <= if ret end
        cpu_count hi lo - min 1 - threads!
        threads 0 == or-if __par_busy 0 1 atomic_cas not end if lo hi body qcall ret end
        ParallelRun.size halloc let r:ParallelRun in
            body r.body! lo r.next! hi r.hi! 0 r.err!
            # (small enough that no core waits long for the last one's rounds)
            hi lo - threads 1 + 8 * / 1 max r.chunk!
            threads 8 * halloc hs!
            threads for
                &__par_work r __PAR_STACK __PAR_STACK __PAR_STACK thread_spawn_sized let h:ptr e in
                    # (no thread more: those there are do it all)
                    e if break end
                    hs started 8 * + h !
                    1 started+!
                end
            end
            r __par_work
            started for i in hs i 8 * + @ as ptr dup thread_join drop thread_free end
            hs hfree
            __par_busy 0 atomic_store
            r.err@ r hfree let e in e if e throw end end
        end
    end
end

# ---- Reading it

# A message at a token.
[*, severity:any, code:any, text:any | at:any] -> [*]
word __par-tell
    let severity code text at in
        severity code severity "error" string-equal? if "parser_error" else "ct_diagnostic" end nil text at token-origin list-new diagnostic-new
        severity "error" string-equal? if ct-diagnostic-raise else ct-diagnostic-warning end
    end
end
compile-only

# The text without that end (nil: it has none, or nothing before it).
[*, text:any | mark:any] -> [* | text:any]
word __par-before
    let t mark in
        t mark string-ends-with? t string-length mark string-length > and if t 0 t string-length mark string-length - string-slice else nil end
    end
end
compile-only

# The name a token stores in, `total` of `total!`, `total+!` and `total-!`, and `p.x` of
# `p.x!` (nil: it is no store).
[* | text:any] -> [* | name:any]
word __par-stored
    let t in
        t "\"" string-starts-with? t "!=" string-equal? or if nil ret end
        t "+!" __par-before dup nil? if drop t "-!" __par-before end
        dup nil? if drop t "!" __par-before end
    end
end
compile-only

# The local around the loop that a token is about: `total`, `&total`, `total!`, `p.x@`
# (nil: none).
[* | text:any] -> [* | name:any]
word __par-local
    let t in
        t "\"" string-starts-with? t "'" string-starts-with? or if nil ret end
        t "&" string-starts-with? t string-length 1 > and if t 1 t string-length string-slice t! end
        t ct-parser-local-kind nil? not if t ret end
        t __par-stored dup nil? if drop else t! end
        t ct-parser-local-kind nil? not if t ret end
        t "." string-split 0 list-get let n in n "" string-equal? n ct-parser-local-kind nil? or if nil else n end end
    end
end
compile-only

# A `break` that would leave the parallel loop, and a `ret`: errors at their token.
[* | body:any] -> [*]
word __par-check-ways
    list-new nil let body open bad in
        body list-length for i in
            body i list-get token-lexeme let t in
                " ret ?ret fail-ret exit " " " t string-append " " string-append string-contains? if
                    "error" "parallel-exit" "'" t string-append "' cannot leave a parallel loop: other rounds run at the same time. `continue` ends this round" string-append body i list-get __par-tell
                end
                " while for foreach range begin " " " t string-append " " string-append string-contains? if open "loop" list-append drop
                elif " let match try defer during and-if or-if arena-scope on-failure " " " t string-append " " string-append string-contains? if open "block" list-append drop
                elif t "elif" string-equal? if open "elif" list-append drop
                elif t "if" string-equal? if
                    # (the `if` of an elif goes on with the one before)
                    open list-empty? not and-if open open list-length 1 - list-get "elif" string-equal? end if open list-pop drop drop drop
                    else open "block" list-append drop end
                elif t "end" string-equal? t "again" string-equal? or if
                    # (a block this does not know: no telling what a break leaves)
                    open list-empty? if ret end
                    open list-pop drop drop drop
                elif t "break" string-equal? open "loop" list-contains? not and bad nil? and if body i list-get bad! end
            end
        end
        open list-empty? bad nil? not and if
            "error" "parallel-exit" "'break' cannot leave a parallel loop: other rounds run at the same time. `continue` ends this round" bad __par-tell
        end
    end
end
compile-only

# The name is a global's (gvars.sl makes `NAME!` with it).
[* | name:any] -> [* | bool]
word __par-global? let n in n "." string-contains? not n "!" string-append ct-def-exists? and end end
compile-only

# Something in the body takes a lock: what it guards nobody sees here.
[* | body:any] -> [* | bool]
word __par-locks?
    let body in body list-length for i in body i list-get token-lexeme "lock" string-contains? if 1 ret end end 0 end
end
compile-only

# The global that a word of the program, or one it calls, sets without a lock (nil: none);
# seen: the names looked at.
[*, def:any | seen:any] -> [* | name:any]
word __par-sets
    let d seen in
        seen d ct-def-name map-has? d ct-def-own? not or if nil ret end
        seen d ct-def-name 1 map-set drop
        d ct-def-callees dup nil? if ret end
        let callees in
            callees list-length for i in callees i list-get ct-def-name "lock" string-contains? if nil ret end end
            callees list-length for i in
                callees i list-get let c in
                    c ct-def-name __par-stored let n in n nil? not and-if n __par-global? end if n ret end end
                    c seen __par-sets dup nil? if drop else ret end
                end
            end
        end
        nil
    end
end
compile-only

# program.checked: the words the parallel loops call that set a global.
[* | event:any] -> [*]
word _par-checked
    "round" event-payload-get drop 1 != if ret end
    "parallel.calls" list-new ct-store-get-or let calls in
        calls list-length for i in
            calls i list-get let tok in
                tok token-lexeme ct-def-find let d in
                    d nil? if continue end
                    d map-new __par-sets let g in
                        g nil? if continue end
                        "warning" "parallel-shared" "'" tok token-lexeme string-append "' sets the global '" string-append g string-append "', here in every round, on all cores at once: use atomic_add, or a mutex" string-append tok __par-tell
                    end
                end
            end
        end
    end
end
compile-only

# The body's words, kept for that.
[* | body:any] -> [*]
word __par-note-calls
    let body in
        "parallel.calls" ct-store-has? not and-if ct-program-events? end if "program.checked" "_par-checked" nil ct-event-subscribe drop end
        "parallel.calls" list-new ct-store-get-or let calls in
            body list-length for i in
                body i list-get let tok in tok token-lexeme __par-local nil? if calls tok list-append drop end end
            end
            "parallel.calls" calls ct-store-set
        end
    end
end
compile-only

# The stores in the body that all rounds make in one place: an error for a local around the
# loop, a warning for a global and for a field of a struct around it.
[* | body:any] -> [*]
word __par-check-stores
    dup __par-locks? let body locks in
        locks not if body __par-note-calls end
        body list-length for i in
            body i list-get let tok in
                tok token-lexeme __par-stored let n in
                    n nil? if continue end
                    n ct-parser-local-kind nil? not if
                        body n _q-rebinds? if continue end
                        "error" "parallel-shared" "'" n string-append "' is outside of the parallel loop, and all rounds would change it at once. To add up: `&" string-append n string-append " VALUE atomic_add drop`" string-append tok __par-tell
                    end
                    locks if continue end
                    n "." string-split 0 list-get let base in
                        base n string-equal? not and-if base ct-parser-local-kind nil? not end and-if body base _q-rebinds? not end if
                            "warning" "parallel-shared" "'" tok token-lexeme string-append "' changes the same place in every round, on all cores at once: give each round a place of its own, use atomic_add, or a mutex" string-append tok __par-tell
                            continue
                        end
                    end
                    n ct-def-exists? tok token-lexeme ct-def-exists? and and-if n __par-global? end if
                        "warning" "parallel-shared" "'" n string-append "' is a global, and all rounds change it at once: use atomic_add, or a mutex" string-append tok __par-tell
                    end
                end
            end
        end
    end
end
compile-only

# The locals around the loop that the body names, as q( ... ) takes them: `n`, or `&n`
# where the body asks for its address.
[* | body:any] -> [* | tokens:any]
word __par-captured
    list-new map-new let body out seen in
        body list-length for i in
            body i list-get let tok in
                tok token-lexeme __par-local let n in
                    n nil? if continue end
                    seen n map-has? if continue end
                    seen n 1 map-set drop
                    0 body list-length for k in body k list-get token-lexeme "&" n string-append string-equal? if drop 1 break end end
                    if "&" n string-append else n end
                    out swap tok swap token-with-lexeme list-append drop
                end
            end
        end
        out
    end
end
compile-only

# `( NAMES | range INDEX in GET BODY end ) _par_run`, GET the words that leave the element.
[*, tpl:any, names:any, index:any, get_:any | body:any] -> [* | tokens:any]
word __par-loop
    let tpl names index get_ body in
        list-new tpl "_q-open (" _fw-append-words
        names list-empty? not if names list-extend tpl "|" _fw-append-words end
        tpl "range" _fw-append-words index list-append tpl "in " get_ string-append _fw-append-words
        body list-extend
        tpl "end ) _par_run" _fw-append-words
    end
end
compile-only

# `parallel` before `foreach` or `range`.
[*] -> [*]
word parallel
    0 ct-kind-top ct-parser-current
    0 ct-parser-peek dup nil? if drop "" else token-lexeme end
    let type tpl what in
        what "foreach" string-equal? what "range" string-equal? or not if "'parallel' stands before a loop: `xs parallel foreach ... end` or `lo hi parallel range i in ... end`" ct-parser-error end
        ct-parser-consume drop
        what "range" string-equal? if
            _fw-named dup nil? if "'range' needs a name for its index: `lo hi parallel range NAME in ... end`" ct-parser-error end
            _fw-collect-body let name body in
                body __par-check-ways body __par-check-stores
                tpl body __par-captured name "" body __par-loop ct-parser-inject
            end
            exit
        end
        type _fe-way let way in
            way nil? if "foreach does not know the type of what it goes over: say it, `xs as List parallel foreach` or `let xs:List in`" ct-parser-error end
            way list-length 2 != or-if " through by " " " way 0 list-get string-append " " string-append string-contains? end if
                "a '" type string-append "' gives one value after the other, so no other core can go on from the middle: `parallel foreach` needs a type with a length and elements by their number (a List)" string-append ct-parser-error
            end
            _fw-named _fw-collect-body let name body in
                body __par-check-ways body __par-check-stores
                "__par_xs" gensym let xs in
                    name nil? if tpl "__par_i" gensym token-with-lexeme name! end
                    list-new tpl "let " xs ":" type string-append string-append string-append " in 0 " string-append xs string-append " " string-append way 0 list-get string-append _fw-append-words
                    tpl
                    list-new tpl xs token-with-lexeme list-append body __par-captured list-extend
                    name xs " " string-append name token-lexeme string-append " " string-append way 1 list-get string-append body __par-loop
                    list-extend
                    tpl "end" _fw-append-words
                    ct-parser-inject
                end
            end
        end
    end
end
immediate
compile-only
throws
