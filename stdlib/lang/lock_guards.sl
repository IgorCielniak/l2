# lang/lock_guards - which lock protects which data, said once and checked when the
# program is compiled
#
#   import lock_guards.sl
#
#   global jobs_lock   global jobs   global jobs_n
#   lock-guards jobs_lock jobs jobs_n            # a line outside the words
#
#   struct Queue
#       field lock i64
#       field first ptr
#       field count i64
#   end
#   lock-guards Queue.lock Queue.first Queue.count
#
#   word push_job ... end needs-lock jobs_lock   # who calls it holds the lock
#   trust jobs_free lock-guards                  # no other thread is left: my word
#
# A use of the data where the lock is not held is a warning, and so is a call of
# a needs-lock word there.  A lock is held from mutex_lock, rw_read_lock or
# rw_write_lock (mutex_trylock: where its answer is not 0) to its unlock, on
# each way through the word.  Under rw_read_lock the data may be read, not
# changed.  The lock may be the cell itself (`jobs_lock mutex_lock`,
# `q.lock.addr mutex_lock`) or the cell may hold its address (`jobs_lock @
# mutex_lock`, `q.lock@ mutex_lock`).
#
# Not told: what atomic_load and its like do; memory made in the word (or given
# by every caller that just made it) and not stored yet; a word that frees what it
# is given; what main does before the first thread starts and after a
# thread_join; a program that starts no thread.
#
# What cannot be seen: a use by an address (`q 8 + @`, `buf jobs n memcpy` of
# an address that went through memory), or in :asm.  Where it is not known which
# lock is held, nothing is told.
#
# The program is the same with the declarations and without them.  See
# docs/reference/modifiers.md, "Data that belongs to a lock".

import ../core/core.sl
import ct_store.sl
import effect_items.sl
import never.sl
import short_circuit.sl

# ---- The words that are known ------------------------------------------------

# What the words that only move cells do: what they take | what they leave.
[*] -> [* | map:any]
word __lg-moves
    map-new "dup" "a|aa" map-set "drop" "a|" map-set "ignore" "a|" map-set "swap" "ab|ba" map-set
    "over" "ab|aba" map-set "rot" "abc|bca" map-set "-rot" "abc|cab" map-set "nip" "ab|b" map-set
    "tuck" "ab|bab" map-set "2dup" "ab|abab" map-set "2drop" "ab|" map-set "2swap" "abcd|cdab" map-set
    "2over" "abcd|abcdab" map-set "noop" "|" map-set
end
compile-only

# The locks' words: W and R take it (to write, to read), T tries to, - gives it back.
[*] -> [* | map:any]
word __lg-lock-words
    map-new "mutex_lock" "W" map-set "mutex_trylock" "T" map-set "mutex_unlock" "-" map-set
    "rw_read_lock" "R" map-set "rw_read_unlock" "-" map-set "rw_write_lock" "W" map-set "rw_write_unlock" "-" map-set
    "_tls_lock" "W" map-set "_tls_unlock" "-" map-set
    "thread_note_locked" "W" map-set "thread_note_unlock" "-" map-set
end
compile-only

[*, map:any, names:any | value:any] -> [* | map:any]
word __lg-each
    let m ns v in
        ns " " string-split let l in l list-length for i in m l i list-get v map-set drop end end
        m
    end
end
compile-only

# The words that read (r) or write (w) at their first input, or copy (c) from the
# second to the first.
[*] -> [* | map:any]
word __lg-uses
    map-new
    "@ u8@ i8@ u16@ i16@ u32@ i32@ f32@ be32@ be64@ w@ d@ b@ h@ cell@" "r" __lg-each
    "! +! u8! u16! u32! f32! be32! be64! w! d! b! h! cell! memzero memset memset_bytes" "w" __lg-each
    "memcpy memmove" "c" __lg-each
end
compile-only

# ---- Small helpers -----------------------------------------------------------

[*, map:any | key:any] -> [* | value:any]
word __lg-get map-get drop end
compile-only

[*, a:any | b:any] -> [* | bool]
word __lg-is? string-equal? end
compile-only

# The text from its character n on.
[*, text:any | n:int] -> [* | text:any]
word __lg-from let s n in s n s string-length string-slice end end
compile-only

[*, list:any | n:int] -> [* | value:any]
word __lg-at list-get end
compile-only

[*, map:any, key:any | value:any] -> [*]
word __lg-put map-set drop end
compile-only

[*, map:any | key:any] -> [*]
word __lg-drop map-delete 2drop end
compile-only

# The definition of the name (nil: none).
[* | name:any] -> [* | handle:any]
word __lg-handle ct-definition-get-by-name if "handle" __lg-get else drop nil end end
compile-only

# A name as its file has it.
[* | name:a] -> [* | name:a]
word __lg-shown dup ".sl:" string-contains? if ".sl:" string-split list-last end end
compile-only

# An error at the token.
[*, message:any | token:any] -> [*]
word __lg-fail
    let msg tok in
        "error" "lock-guards-invalid" "ct_diagnostic" nil msg tok token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

# ---- Values --------------------------------------------------------------------
#
# What a cell is, a text:
#   #5       a number                  g:NAME   the address of a global (what the
#   L2.0     local 0 of frame 2                 :asm word NAME always leaves)
#   i:0      the word's input 0        n:7.0    memory made by the op 7
#   ?:7.0    what the op 7 left        j:9.a0   one of several (ways met at 9)
#   &NAME    a word's address, or a quotation of it
#   8+V      8 bytes from V            x+V      somewhere from V
#   @V       what the cell at V holds
#   TV FV    not 0 when the lock V was taken by a trylock; 0 when it was
#   Z z      not 0 (0) when threads run

[* | v:any] -> [* | bool]
word __lg-offset? 0 1 string-slice "0123456789-x" swap string-contains? end
compile-only

# The offset and what it is from ("0" where there is none).
[* | v:any] -> [*, off:any | base:any]
word __lg-split
    let v in
        v __lg-offset? not if "0" v ret end
        v "+" string-split 0 __lg-at let o in o v o string-length 1 + __lg-from end
    end
end
compile-only

[* | v:any] -> [* | base:any]
word __lg-base __lg-split nip end
compile-only

# What it all starts from: i:0 of 8+@16+i:0.
[* | v:any] -> [* | root:any]
word __lg-root
    let v in
        begin
            v "@" string-starts-with? if v 1 __lg-from v!
            elif v __lg-offset? if v __lg-base v!
            else v ret end
        again
    end
end
compile-only

[* | v:any] -> [* | c:any]
word __lg-root-kind __lg-root 0 1 string-slice end
compile-only

[* | v:any] -> [*, n:int | number:any]
word __lg-number dup "#" string-starts-with? if 1 __lg-from try-string>int else drop 0 0 end end
compile-only

[*, base:any | off:any] -> [* | v:any]
word __lg-with-offset dup "0" __lg-is? if drop else "+" string-append swap string-append end end
compile-only

# The address, n bytes on (n nil: not known how many).
[*, v:any | n:any] -> [* | v:any]
word __lg-moved
    let v n in
        v __lg-split let o b in
            n nil? o "x" __lg-is? or if b "x" else b o try-string>int drop n + int>string end __lg-with-offset
        end
    end
end
compile-only

# A value of no known origin.
[*, w:any | k:any] -> [* | v:any]
word __lg-unknown
    let w k in "?:" w "pc" __lg-get int>string string-append "." string-append k string-append end
end
compile-only

[*, w:any, x:any | y:any] -> [* | v:any]
word __lg-plus
    let w x y in
        x __lg-number let a an in
            y __lg-number let b bn in
                an bn and if "#" a b + int>string string-append ret end
                bn if x b __lg-moved ret end
                an if y a __lg-moved ret end
            end
        end
        x "?" string-starts-with? not if x nil __lg-moved ret end
        y "?" string-starts-with? not if y nil __lg-moved ret end
        w "p" __lg-unknown
    end
end
compile-only

# ---- The state on a way through a word ------------------------------------------
#
# A map: "stk" and "rs", lists of values (what is below stk's first is not known); "fr", a list of frames, each a list of
# values; "held", the locks: value -> W, R, or M (held on some ways only);
# "mem", what cells are known to hold, and "!NAME" for other things known.  In
# held, "any" is a lock that is not known, "*LOCK" the lock LOCK (its text in the
# declaration) of whatever is asked for, "-V" the lock V given back that was not
# taken here, "~V" one that was.

[* | st:any] -> [* | st:any]
word __lg-copy
    let st in
        map-new "stk" st "stk" __lg-get list-clone map-set
        "rs" st "rs" __lg-get list-clone map-set
        "fr" list-new st "fr" __lg-get let to fr in fr list-length for i in to fr i __lg-at list-clone list-append drop end to end map-set
        "held" st "held" __lg-get map-clone map-set
        "mem" st "mem" __lg-get map-clone map-set
    end
end
compile-only

[* | w:any] -> [* | st:any]
word __lg-st "st" __lg-get end
compile-only

[*, w:any | v:any] -> [*]
word __lg-push swap __lg-st "stk" __lg-get swap list-append drop end
compile-only

# The word cannot be followed.
[*, w:any | why:any] -> [*]
word __lg-lost let w why in w "why" __lg-get nil? if w "why" why __lg-put end end end
compile-only

[* | w:any] -> [* | v:any]
word __lg-pop
    let w in
        w __lg-st "stk" __lg-get list-pop let l v found in
            found not if w "u" __lg-unknown ret end
            v
        end
    end
end
compile-only

# The n values on top, the deepest first.
[*, w:any | n:int] -> [* | list:any]
word __lg-pops
    list-new let w n l in
        n for l w __lg-pop list-append drop end
        l list-reverse
    end
end
compile-only

# The cell of the local's address: its frame and index (nil 0: none).
[*, w:any | v:any] -> [*, frame:any | i:int]
word __lg-local
    1 __lg-from "." string-split let w p in
        p 0 __lg-at try-string>int drop p 1 __lg-at try-string>int drop let f i in
            w __lg-st "fr" __lg-get let fr in
                f 0 < f fr list-length >= or if nil 0 ret end
                fr f __lg-at let c in i c list-length >= if nil 0 else c i end end
            end
        end
    end
end
compile-only

[*, w:any | v:any] -> [* | v:any]
word __lg-load
    let w v in
        v "L" string-starts-with? if
            w v __lg-local let f i in f nil? if w "l" __lg-unknown else f i __lg-at end end ret
        end
        v 0 1 string-slice "#?TFZz" swap string-contains? if w "l" __lg-unknown ret end
        w __lg-st "mem" __lg-get v map-get if ret end drop
        "@" v string-append
    end
end
compile-only

[*, w:any, v:any | x:any] -> [*]
word __lg-store
    let w v x in
        v "L" string-starts-with? if
            w v __lg-local let f i in f nil? not if f i x list-set drop end end ret
        end
        # (memory made here that is stored where others may find it)
        x __lg-root-kind "n" __lg-is? and-if v __lg-root-kind "n" __lg-is? not end if
            w __lg-st "mem" __lg-get "!out:" x __lg-root string-append "1" __lg-put
        end
        v __lg-root-kind "gin" swap string-contains? and-if v "x" string-starts-with? not end if
            w __lg-st "mem" __lg-get v x __lg-put
        end
    end
end
compile-only

# Two ways meet: what the cell is (at names it when they differ).
[*, a:any, b:any | at:any] -> [* | v:any]
word __lg-met let a b at in a b __lg-is? if a else "j:" at string-append end end end
compile-only

# The list a, with what b has instead; whether it changed.
[*, a:any, b:any | at:any] -> [* | changed:bool]
word __lg-met-list
    0 let a b at ch in
        a list-length for i in
            a i __lg-at let x in
                x b i __lg-at at a list-length i - int>string string-append __lg-met let v in
                    v x __lg-is? not if a i v list-set drop 1 ch! end
                end
            end
        end
        ch
    end
end
compile-only

[*, a:any | b:any] -> [* | changed:bool]
word __lg-met-held
    0 let a b ch in
        a map-keys let ks in
            ks list-length for i in
                ks i __lg-at let k in
                    a k __lg-get b k map-get not if drop "M" end let x y in
                        x y __lg-is? not if
                            x "M" __lg-is? not if
                                x "M" __lg-is? y "M" __lg-is? or if "M" else "R" end let v in
                                    v x __lg-is? not if a k v __lg-put 1 ch! end
                                end
                            end
                        end
                    end
                end
            end
        end
        b map-keys let ks in
            ks list-length for i in ks i __lg-at let k in a k map-has? not if a k "M" __lg-put 1 ch! end end end
        end
        ch
    end
end
compile-only

[*, a:any | b:any] -> [* | changed:bool]
word __lg-met-mem
    0 let a b ch in
        a map-keys let ks in
            ks list-length for i in
                ks i __lg-at let k in
                    b k map-get if a k __lg-get __lg-is? else drop 0 end not if a k __lg-drop 1 ch! end
                end
            end
        end
        ch
    end
end
compile-only

# The state st comes to the op pc, where `was` came before: whether that changed.
[*, w:any, was:any, st:any | pc:int] -> [* | changed:bool]
word __lg-meet
    int>string let w was st at in
        was "rs" __lg-get list-length st "rs" __lg-get list-length == not
        was "fr" __lg-get list-length st "fr" __lg-get list-length == not or if w "ways that leave the return stack different" __lg-lost 0 ret end
        # (a loop that takes cells or leaves some: what both ways have on top)
        was "stk" __lg-get st "stk" __lg-get let a b in
            a list-length b list-length min let n in
                n a list-length < let less in
                    less if a a list-length n - a list-length list-slice a! was "stk" a __lg-put end
                    n b list-length < if b b list-length n - b list-length list-slice b! end
                    a b at ".a" string-append __lg-met-list less or
                end
            end
        end
        was "rs" __lg-get st "rs" __lg-get at ".r" string-append __lg-met-list or
        was "fr" __lg-get st "fr" __lg-get let ch f g in
            f list-length for i in
                f i __lg-at g i __lg-at let x y in
                    x list-length y list-length == not if w "ways that leave the locals different" __lg-lost 0 ret end
                    x y at ".l" string-append i int>string string-append "." string-append __lg-met-list ch or ch!
                end
            end
            was "held" __lg-get st "held" __lg-get __lg-met-held ch or
            was "mem" __lg-get st "mem" __lg-get __lg-met-mem or
        end
    end
end
compile-only

# The way goes on at the op pc (past the last: the word returns).
[*, w:any | pc:int] -> [*]
word __lg-go
    let w pc in
        w "tell" __lg-get w "why" __lg-get nil? not or if ret end
        w "at" __lg-get pc map-get let was found in
            found if
                w was w __lg-st pc __lg-meet not if ret end
            else
                w "at" __lg-get pc w __lg-st __lg-copy __lg-put
            end
        end
        w "todo" __lg-get pc list-append drop
    end
end
compile-only

# ---- What a word called does -----------------------------------------------------
#
# g, a map, is what is known of the program:
#   data    a word that gets at guarded data -> [what mode lock field off]: its name for
#           the messages, r w or a (its address is left), the lock as declared, 1 when
#           data and lock are fields of one struct, then how far the lock is from the
#           input (nil: a global's data)
#   locks   a lock as declared -> 1 for a global, 2 for a field
#   needs   a needs-lock word -> the locks   trust   the trusted words
#   class   a word -> what a call of it does (see __lg-classify)
#   walks   a word -> its walk               fields  a struct -> its fields
#   lockers, may-lock, direct  see __lg-lockers and __lg-direct?
#   starts, ends  the words that start threads, that wait for one's end
#   so, why       see __lg-all-so?           told    a reason (__lg-reason) -> its first use

# S.pos.x taken apart (the struct's name with the file of a private one).
[* | name:any] -> [* | parts:any]
word __lg-parts
    let n in
        n __lg-shown "." string-split let p in
            p 0 n 0 n string-length n __lg-shown string-length - string-slice p 0 __lg-at string-append list-set
        end
    end
end
compile-only

# Where the field is, `S.pos.x` (nil: no field), from the program's types.
[*, g:any | name:any] -> [* | off:any]
word __lg-field-offset
    let g name in
        g "fields" __lg-get nil? if
            map-new ct-program-types let m ts in
                ts list-length for i in
                    ts i __lg-at let t in
                        t "fields" map-get not if drop else
                            map-new swap let f fs in
                                fs list-length for k in
                                    fs k __lg-at dup map-has-offset? if let x in f x "name" __lg-get x map-set drop end else drop end
                                end
                                m t "name" __lg-get f __lg-put
                            end
                        end
                    end
                end
                g "fields" m __lg-put
            end
        end
        name __lg-parts 0 let p off in
            p list-length 2 < if nil ret end
            p 0 __lg-at let t in
                p list-length 1 - for i in
                    g "fields" __lg-get t map-get not if drop nil ret end
                    p i 1 + __lg-at map-get not if drop nil ret end
                    let f in f "offset" __lg-get off + off! f "type" __lg-get t! end
                end
            end
            off
        end
    end
end
compile-only

[* | field:any] -> [* | bool]
word map-has-offset? "offset" map-has? end
compile-only

# The items of an effect's side: [name own?] for each cell ("" for one without a name).
[* | side:any] -> [* | items:any]
word __lg-items
    string-strip list-new let s out in
        s "..." string-contains? if nil ret end
        s 1 -1 string-slice "\n" " " string-replace "|" "," string-replace "," string-split let p in
            p list-length for i in
                p i __lg-at string-strip let x in
                    x "" string-equal? x "*" string-equal? or if continue end
                    x "own " string-starts-with? let own in
                        own if x 4 __lg-from string-strip x! end
                        x ":" string-split let q in
                            q list-length 1 > if q 0 __lg-at q 1 __lg-at else "" x end let n kind in
                                kind "str" string-equal? if 2 else 1 end for i in
                                    out list-new n i 0 > if "+" string-append end list-append own list-append list-append drop
                                end
                            end
                        end
                    end
                end
            end
        end
        out
    end
end
compile-only

# ["call" nin outs]: outs has, for each cell left, the number of the input it is
# again, "own" for new memory, else nil; nil when the effect is not known.
[*, name:any | handle:any] -> [* | class:any]
word __lg-effect-of
    ct-def-effect let n nin nout in
        nin nil? nout nil? or if nil ret end
        list-new let outs in
            nout for outs nil list-append drop end
            # (`(a -> b)` and `T|0` are of no use here)
            n ct-definition-kinds dup nil? if drop else
                _vals-sides dup nil? if drop else let sides in
                    sides 0 __lg-at __lg-plain __lg-items sides list-length 2 == if sides 1 __lg-at __lg-plain __lg-items else nil end
                    let a b in
                        a nil? b nil? or if list-new "call" list-append nin list-append outs list-append ret end
                        a list-length nin == b list-length nout == and if
                            nout for i in
                                b i __lg-at let x in
                                    x 1 __lg-at if outs i "own" list-set drop end
                                    x 0 __lg-at "" string-equal? not if
                                        nin for k in a k __lg-at 0 __lg-at x 0 __lg-at string-equal? if outs i k list-set drop end end
                                    end
                                end
                            end
                        end
                    end
                end end
            end
            list-new "call" list-append nin list-append outs list-append
        end
    end
end
compile-only

# A side whose only `|` is the one before the top item.
[* | side:any] -> [* | side:any]
word __lg-plain
    " | " "\x01" string-replace "|" "/" string-replace "\x01" " | " string-replace
end
compile-only

# A word whose code is short and has no branch, so that it can be followed where it is
# called: its ops, else nil.
[*, g:any, name:any, handle:any | depth:int] -> [* | ops:any]
word __lg-short
    let g n h depth in
        depth 3 > if nil ret end
        h ct-def-kind "word" string-equal? not if nil ret end
        h "noreturn" ct-def-flag? h "compile-only" ct-def-flag? or if nil ret end
        h ct-def-ops let ops in
            ops nil? if nil ret end
            ops list-length 16 > if nil ret end
            ops list-length for i in
                ops i __lg-at let o in
                    o "op" __lg-get let k in
                        k "word" string-equal? if
                            o "data" __lg-get let c in
                                c n string-equal? if nil ret end
                                g c depth 1 + __lg-classify nil? if nil ret end
                            end
                        else
                            k "literal" string-equal? k "int" string-equal? or k "word_ptr" string-equal? or not if nil ret end
                        end
                    end
                end
            end
            ops
        end
    end
end
compile-only

# What a call of the word does, a list (nil: not known):
#   move TAKES LEAVES   let KIND NUMBER   lock CODE   use MODE   data ...
#   global   store GLOBAL ADD   field MODE OFFSET   quote   not   plus SIGN   zero EQUAL
#   threads   short OPS   end   call NIN OUTS   push   rs CODE
[*, g:any, name:any | depth:int] -> [* | class:any]
word __lg-classify
    let g n depth in
        g "class" __lg-get n map-get if ret end drop
        g n depth __lg-classify-new let c in
            # (one too deep to look into may be followed from elsewhere)
            c nil? depth 0 > and not if g "class" __lg-get n c __lg-put end
            c
        end
    end
end
compile-only

[*, first:any | second:any] -> [* | list:any]
word __lg-pair let a b in list-new a list-append b list-append end end
compile-only

[*, g:any, name:any | depth:int] -> [* | class:any]
word __lg-classify-new
    let g n depth in
        g "data" __lg-get n map-get if "data" swap __lg-pair ret end drop
        n "__w" string-starts-with? if
            n "__with_enter_" string-starts-with? if "let" "enter" __lg-pair n 13 __lg-from try-string>int drop list-append ret end
            n "__with_leave" string-equal? if "let" "leave" __lg-pair 0 list-append ret end
            n "__wl_idx" string-starts-with? if list-new "push" list-append ret end
            n "__wl_" string-starts-with? if
                n 5 __lg-from "_" string-split let p in
                    "let" "local" __lg-pair p 0 __lg-at try-string>int drop list-append p 1 __lg-at try-string>int drop list-append ret
                end
            end
        end
        n "__loop_index" string-starts-with? if list-new "push" list-append ret end
        g "moves" __lg-get n map-get if "|" string-split let p in "move" p 0 __lg-at __lg-pair p 1 __lg-at list-append ret end end drop
        g "lock-words" __lg-get n map-get if "lock" swap __lg-pair ret end drop
        g "uses" __lg-get n map-get if "use" swap __lg-pair ret end drop
        n match-one? if ret end drop
        n __lg-handle let h in
            h nil? if
                # (NAME@ and NAME-! of a global: made when they are used)
                n __lg-global-word dup nil? not if ret end drop
                nil ret
            end
            h "noreturn" ct-def-flag? if list-new "end" list-append ret end
            n __lg-global-word dup nil? not if ret end drop
            n __lg-global? if "global" n __lg-pair ret end
            n "." string-contains? if
                g n __lg-field-word dup nil? not if ret end drop
            end
            n h __lg-effect-of let c in
                c nil? not if
                    h ct-def-kind ":asm" string-equal? if
                        c 1 __lg-at 0 == c 2 __lg-at list-length 1 == and if "global" n __lg-pair ret end
                        c ret
                    end
                    # (who makes memory is known by its effect)
                    c 2 __lg-at "own" list-contains? if c ret end
                end
                g "needs" __lg-get n map-has? not if
                    g n h depth __lg-short dup nil? not if "short" swap __lg-pair c nil? if 0 else c 1 __lg-at end list-append ret end drop
                end
                c
            end
        end
    end
end
compile-only

# A word the walk itself knows, and 1.
[* | name:any] -> [*, class:any | found:any]
word match-one?
    let n in
        n "+" string-equal? if "plus" 1 __lg-pair 1 ret end
        n "-" string-equal? if "plus" -1 __lg-pair 1 ret end
        n "not" string-equal? if "zero" 1 __lg-pair 0 list-append 1 ret end
        n "==" string-equal? if "zero" 1 __lg-pair 1 list-append 1 ret end
        n "!=" string-equal? if "zero" 0 __lg-pair 1 list-append 1 ret end
        n ">r" string-equal? n "r>" string-equal? or n "r@" string-equal? or n "rdrop" string-equal? or if "rs" n __lg-pair 1 ret end
        n "_threads_on?" string-equal? if list-new "threads" list-append 1 ret end
        n "_quot_static" string-equal? if list-new "quote" list-append 1 ret end
        nil 0
    end
end
compile-only

# A global: an :asm word NAME that takes nothing, with a word NAME! beside it.
[* | name:any] -> [* | bool]
word __lg-global?
    let n in
        n __lg-handle dup nil? if drop 0 ret end
        dup ct-def-kind ":asm" string-equal? not if drop 0 ret end
        ct-def-effect let a b in a nil? b nil? or a 0 == b 1 == and or not if 0 ret end end
        n "!" string-append __lg-handle nil? not
    end
end
compile-only

# NAME, NAME@, NAME!, NAME+! and NAME-! of a global (an :asm word NAME that takes
# nothing and leaves a cell); nil for another word.
[* | name:any] -> [* | class:any]
word __lg-global-word
    let n in
        n "+!" string-ends-with? n "-!" string-ends-with? or if 2
        elif n "!" string-ends-with? n "@" string-ends-with? or if 1
        else nil ret end
        let k in
            n string-length k <= if nil ret end
            n 0 n string-length k - string-slice let v in
                v __lg-global? not if nil ret end
                n "@" string-ends-with? if "load" v __lg-pair else "store" v __lg-pair k 2 == list-append end
            end
        end
    end
end
compile-only

# S.f@, S.f! and S.f.addr.
[*, g:any | name:any] -> [* | class:any]
word __lg-field-word
    let g n in
        n ".addr" string-ends-with? if 5 "a" elif n "@" string-ends-with? if 1 "r" elif n "!" string-ends-with? if 1 "w" else nil ret end
        let k mode in
            g n 0 n string-length k - string-slice let f in
                f __lg-field-offset let off in
                    off nil? if nil ret end
                    "field" mode __lg-pair off list-append f list-append
                end
            end
        end
    end
end
compile-only

# ---- Locks held ---------------------------------------------------------------------

[* | w:any] -> [* | held:any]
word __lg-held __lg-st "held" __lg-get end
compile-only

# The lock as declared that is at the address v, or whose address is there (nil: it is
# not known to be one).
[*, w:any | v:any] -> [* | lock:any]
word __lg-lock-of
    let w v in
        w "tags" __lg-get v map-get if ret end drop
        v "@" string-starts-with? if w "tags" __lg-get v 1 __lg-from __lg-get else nil end
    end
end
compile-only

# It is taken.
[*, w:any, v:any | mode:any] -> [*]
word __lg-take let w v mode in w __lg-held v mode __lg-put end end
compile-only

# It is given back.
[*, w:any | v:any] -> [*]
word __lg-give
    let w v in
        w __lg-held let held in
            held v map-has? if held v __lg-drop held "~" v string-append "W" __lg-put ret end
            w v __lg-lock-of dup nil? if drop else "*" swap string-append let any in
                held any map-has? if held any __lg-drop end
            end end
            held "-" v string-append "W" __lg-put
        end
    end
end
compile-only

# Whether what the value is from is not known here.
[* | v:any] -> [* | bool]
word __lg-vague? __lg-root-kind "?jn" swap string-contains? end
compile-only

# Where the lock of the declaration is (nil: in a struct, whose address is not known).
[*, g:any | lock:any] -> [* | addr:any]
word __lg-lock-place
    let g lock in g "locks" __lg-get lock __lg-get 2 == if nil else "g:" lock string-append end end
end
compile-only

# How the lock is held: W, R, M (on some ways only), O (that of another one is), - (not),
# or "" (who knows).  addr is where it is, nil for that of a struct whose
# pointer is not known here.
[*, w:any, lock:any | addr:any] -> [* | how:any]
word __lg-how
    let w lock addr in
        w __lg-st "mem" __lg-get "!single" map-has? if "" ret end
        w __lg-held let held in
            held "any" map-has? if "" ret end
            held "*" lock string-append map-get if ret end drop
            addr nil? not if
                held addr map-get if ret end drop
                held w addr __lg-load map-get if ret end drop
            end
            held map-keys "-" let ks how in
                ks list-length for i in
                    ks i __lg-at let k in
                        k 0 1 string-slice "-*~" swap string-contains? if continue end
                        w k __lg-lock-of let l in
                            l nil? if
                                # (a lock that came from somewhere may be this one)
                                k __lg-vague? if "" ret end
                            elif l lock string-equal? if
                                addr nil? if held k __lg-get ret end
                                k __lg-vague? addr __lg-vague? or if "" ret end
                                "O" how!
                            end
                        end
                    end
                end
                how
            end
        end
    end
end
compile-only

# Whether what is made here is still this word's alone.
[*, w:any | v:any] -> [* | bool]
word __lg-fresh?
    let w v in
        v __lg-root-kind "n" string-equal? not if 0 ret end
        w __lg-st "mem" __lg-get "!out:" v __lg-root string-append map-has? not
    end
end
compile-only

# ---- What is found on the way (once every way is known) ----------------------------

[*, w:any, key:any | value:any] -> [*]
word __lg-note let w k v in w k __lg-get v list-append drop end end
compile-only

# The guarded data d (see __lg-setup) of the struct at base (nil: a global) is read (r) or
# written (w).
[*, w:any, d:any, base:any | mode:any] -> [*]
word __lg-used
    let w d base mode in
        w "tell" __lg-get not w "depth" __lg-get 0 > or if ret end
        d "lock" __lg-get let lock in
            w lock
            d "same" __lg-get if base d "lockoff" __lg-get __lg-moved else w "g" __lg-get lock __lg-lock-place end
            __lg-how let how in
                base nil? if 0 else w base __lg-fresh? end if ret end
                how "W" string-equal? how "" string-equal? or if ret end
                how "R" string-equal? mode "r" string-equal? and if ret end
                w "found" map-new "data" d "name" __lg-get map-set "lock" lock map-set "how" how map-set "mode" mode map-set
                "op" w "op" __lg-get map-set "pc" w "pc" __lg-get map-set "base" base map-set "back" w __lg-held lock __lg-given-back? map-set __lg-note
            end
        end
    end
end
compile-only

# A write to the lock's data in a needs-lock word: it has to be held for writing.
[*, w:any, lock:any | mode:any] -> [*]
word __lg-asks
    let w lock mode in
        mode "w" string-equal? if w "writes" __lg-get lock 1 __lg-put end
    end
end
compile-only

# The address v, that of guarded data if its mark says so, is read or written.
[*, w:any, v:any | mode:any] -> [*]
word __lg-at-address
    let w v mode in
        w "g" __lg-get let g in
            v __lg-base let b in
                b "g:" string-starts-with? if
                    g "data" __lg-get b 2 __lg-from map-get if let d in
                        w d "lock" __lg-get mode __lg-asks
                        w d nil mode __lg-used
                    end else drop end
                    ret
                end
            end
            w "marks" __lg-get v map-get if let m in
                w m 0 __lg-at "lock" __lg-get mode __lg-asks
                w m 0 __lg-at m 1 __lg-at mode __lg-used
            end else drop end
        end
    end
end
compile-only

# ---- An op ------------------------------------------------------------------------------

[*, w:any | takes:any] -> [* | cells:any]
word __lg-take-cells string-length __lg-pops end
compile-only

# drop, swap, ...: what it takes and leaves as letters.
[*, w:any, takes:any | leaves:any] -> [*]
word __lg-move
    let w t l in
        w t __lg-take-cells let cells in
            l string-length for i in
                w cells t l i i 1 + string-slice string-split 0 __lg-at string-length __lg-at __lg-push
            end
        end
    end
end
compile-only

[*, w:any | c:any] -> [*]
word __lg-let
    let w c in
        w __lg-st "fr" __lg-get let fr in
            c 1 __lg-at "enter" string-equal? if
                list-new let f in
                    c 2 __lg-at for f "#0" list-append drop end
                    fr f list-append drop
                end
            elif c 1 __lg-at "leave" string-equal? if
                fr list-pop not if w "a let's frame" __lg-lost end 2drop
            else
                w "L" fr list-length 1 - c 2 __lg-at - int>string string-append "." string-append c 3 __lg-at int>string string-append __lg-push
            end
        end
    end
end
compile-only

[*, w:any | how:any] -> [*]
word __lg-lock
    let w how in
        w __lg-pop let v in
            v 0 1 string-slice "#" string-equal? if "?:none" v! end
            how "-" string-equal? if w v __lg-give
            elif how "T" string-equal? if w "T" v string-append __lg-push
            else w v how __lg-take end
        end
    end
end
compile-only

[*, w:any, name:any | mode:any] -> [*]
word __lg-use
    let w n mode in
        mode "c" string-equal? if
            w 3 __lg-pops let a in
                w a 0 __lg-at "w" __lg-at-address
                w a 1 __lg-at "r" __lg-at-address
                n "memcpy" string-equal? if w a 0 __lg-at __lg-push w a 2 __lg-at __lg-push end
            end ret
        end
        n "cell@" string-equal? if w 2 __lg-pops let a in w a 0 __lg-at "r" __lg-at-address w w "c" __lg-unknown __lg-push end ret end
        n "cell!" string-equal? if w 3 __lg-pops 0 __lg-at let a in w a "w" __lg-at-address end ret end
        n "memset" string-equal? n "memset_bytes" string-equal? or if w 3 __lg-pops 0 __lg-at let a in w a "w" __lg-at-address end ret end
        mode "r" string-equal? if
            w __lg-pop let v in w v "r" __lg-at-address w w v __lg-load __lg-push end ret
        end
        w 2 __lg-pops let a in
            w a 0 __lg-at "w" __lg-at-address
            w a 0 __lg-at n "!" string-equal? if a 1 __lg-at else w "s" __lg-unknown end __lg-store
        end
    end
end
compile-only

# A word that gets at guarded data by its name.
[*, w:any | d:any] -> [*]
word __lg-data
    let w d in
        d "mode" __lg-get w d "nin" __lg-get __lg-pops let mode a in
            d "global" __lg-get nil? not if
                w "g:" d "global" __lg-get string-append mode "a" string-equal? if __lg-push ret end
                let w2 v in
                    w2 v mode __lg-at-address
                    mode "r" string-equal? if w w v __lg-load __lg-push else w v w "s" __lg-unknown __lg-store end
                end
                ret
            end
            a 0 __lg-at let base in
                base d "elem" __lg-get if nil else d "off" __lg-get end __lg-moved let v in
                    mode "a" string-equal? if
                        w "marks" __lg-get v d base __lg-pair __lg-put w v __lg-push ret
                    end
                    w d "lock" __lg-get mode __lg-asks
                    w d base mode __lg-used
                    mode "r" string-equal? if w w v __lg-load __lg-push
                    else w v a list-last __lg-store end
                end
            end
        end
    end
end
compile-only

[*, w:any | c:any] -> [*]
word __lg-field
    let w c in
        c 1 __lg-at let mode in
            w mode "w" string-equal? if 2 else 1 end __lg-pops let a in
                a 0 __lg-at c 2 __lg-at __lg-moved let v in
                    w "g" __lg-get "locks" __lg-get c 3 __lg-at map-has? if w "tags" __lg-get v c 3 __lg-at __lg-put end
                    # (the same place by the way through an embedded struct)
                    mode "a" string-equal? if w v __lg-push
                    elif mode "r" string-equal? if w w v __lg-load __lg-push
                    else w v a 1 __lg-at __lg-store end
                end
            end
        end
    end
end
compile-only

# Where the walk is and what is known there of locks.
[* | w:any] -> [* | seen:any]
word __lg-seen
    let w in map-new "pc" w "pc" __lg-get map-set "held" w __lg-held map-clone map-set "mem" w __lg-st "mem" __lg-get map-clone map-set end
end
compile-only

# The call of a word followed where it is called: its n arguments noted.
[*, w:any, name:any | n:int] -> [*]
word __lg-note-call
    let w n nin in
        w __lg-st "stk" __lg-get let stk in
            nin stk list-length > w "tell" __lg-get not or w "depth" __lg-get 0 > or if ret end
            w n stk stk list-length nin - stk list-length list-slice __lg-noted-args
        end
    end
end
compile-only

[*, w:any, name:any | args:any] -> [*]
word __lg-noted-args
    list-new let w n a fresh in
        a list-length for i in fresh w a i __lg-at __lg-fresh? list-append drop end
        w "calls" w __lg-seen "name" n map-set "args" a map-set "fresh" fresh map-set __lg-note
    end
end
compile-only

# A call's arguments: noted, and what the word called may do with them.
[*, w:any, name:any | args:any] -> [*]
word __lg-args
    let w n a in
        w "g" __lg-get "starts" __lg-get n map-has? let starts in
            w "tell" __lg-get w "depth" __lg-get 0 == and if
                w n a __lg-noted-args
                a list-length for i in
                    a i __lg-at let v in
                        v "&" string-starts-with? if
                            w "given" __lg-get v 1 __lg-from
                            starts if "" elif w "g" __lg-get n __lg-direct? if "any" else "held" end __lg-put
                        end
                    end
                end
                # (who frees it has it for itself)
                n "free" string-ends-with? a list-length 0 > and if w "frees" __lg-get a 0 __lg-at __lg-base 1 __lg-put end
            end
            a list-length for i in
                a i __lg-at let v in
                    v "L" string-starts-with? if w v w "a" __lg-unknown __lg-store end
                    starts v __lg-root-kind "n" string-equal? and if w __lg-st "mem" __lg-get "!out:" v __lg-root string-append "1" __lg-put end
                end
            end
        end
    end
end
compile-only

# A call of a needs-lock word.
[*, w:any | name:any] -> [*]
word __lg-needs
    let w n in
        w "g" __lg-get "needs" __lg-get n map-get not if drop ret end
        let locks in
            locks list-length for i in
                locks i __lg-at let lock in
                    w "g" __lg-get n lock __lg-writes? if "w" else "r" end let mode in
                        w lock mode __lg-asks
                        w "tell" __lg-get w "depth" __lg-get 0 == and if
                            w lock w "g" __lg-get lock __lg-lock-place __lg-how let how in
                                how "W" string-equal? how "" string-equal? or how "R" string-equal? mode "r" string-equal? and or not if
                                    w "found" map-new "call" n map-set "lock" lock map-set "how" how map-set "mode" mode map-set
                                    "op" w "op" __lg-get map-set "pc" w "pc" __lg-get map-set "base" nil map-set "back" w __lg-held lock __lg-given-back? map-set __lg-note
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

# What a word leaves of the locks, for its caller: its return's state.
[*, w:any, name:any | args:any] -> [*]
word __lg-after-locks
    let w n a in
        w "g" __lg-get n __lg-walk let c in
            c nil? if w "any" "W" __lg-take ret end
            c "why" __lg-get nil? not if w "any" "W" __lg-take ret end
            c "at" __lg-get c "n" __lg-get map-get not if drop ret end
            "held" __lg-get let held in
                held map-keys let ks in
                    ks list-length for i in
                        ks i __lg-at let k in
                            held k __lg-get let mode in
                                k "*" string-starts-with? if continue end
                                # (a needs-lock word that gives back what its caller took)
                                k "~" string-starts-with? if
                                    held k 1 __lg-from map-has? w "g" __lg-get "needs" __lg-get n map-has? not or if continue end
                                end
                                k "-" string-starts-with? k "~" string-starts-with? or if
                                    w w a k 1 __lg-from __lg-as-callers dup nil? if 2drop else __lg-give end
                                else
                                    w a k __lg-as-callers let l in
                                        l nil? mode "M" string-equal? or if w "any" "W" __lg-take continue end
                                        c k __lg-lock-of let tag in tag nil? not if w "tags" __lg-get l tag __lg-put end end
                                        w l mode __lg-take
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

# A value of the word called as its caller has it (nil: it has none).
[*, w:any, args:any | v:any] -> [* | v:any]
word __lg-as-callers
    let w a v in
        v "@" string-starts-with? if w a v 1 __lg-from __lg-as-callers dup nil? if ret end w swap __lg-load ret end
        v __lg-offset? if
            v __lg-split let o b in
                w a b __lg-as-callers dup nil? if ret end
                o "x" string-equal? if nil else o try-string>int drop end __lg-moved
            end ret
        end
        v "g:" string-starts-with? if v ret end
        v "i:" string-starts-with? if
            v 2 __lg-from try-string>int drop let i in i a list-length < if a i __lg-at else nil end end ret
        end
        nil
    end
end
compile-only

[*, w:any, name:any | c:any] -> [*]
word __lg-call
    let w n c in
        w c 1 __lg-at __lg-pops let a in
            w n __lg-needs
            w n a __lg-args
            c 2 __lg-at let outs in
                outs list-length for i in
                    outs i __lg-at let x in
                        x nil? if
                            # (a quotation's block)
                            a list-length 0 > and-if a list-last "&" string-starts-with? n "quot" string-contains? n "curry" string-equal? or and end
                            if a list-last else w "r" __lg-unknown end
                        else
                            x repr "\"" string-starts-with? if "n" w i int>string __lg-unknown 1 __lg-from string-append else a x __lg-at end
                        end
                        w swap __lg-push
                    end
                end
            end
            w "g" __lg-get n __lg-direct? if w n a __lg-after-locks end
        end
    end
end
compile-only

# The word called is followed as if its code stood here.
[*, w:any | ops:any] -> [*]
word __lg-inside
    let w ops in
        w "depth" w "depth" __lg-get 1 + __lg-put
        w __lg-st "fr" __lg-get list-length let frames in
            ops list-length for i in
                w ops i __lg-at __lg-simple drop
            end
            w __lg-st "fr" __lg-get let fr in while fr list-length frames > do fr list-pop 2drop drop end end
        end
        w "depth" w "depth" __lg-get 1 - __lg-put
    end
end
compile-only

[*, w:any | code:any] -> [*]
word __lg-rs
    let w n in
        w __lg-st "rs" __lg-get let rs in
            n ">r" string-equal? if rs w __lg-pop list-append drop ret end
            n "r@" string-equal? if w rs list-empty? if w "r" __lg-unknown else rs list-last end __lg-push ret end
            rs list-pop let l v found in
                found not if w "the return stack's depth" __lg-lost ret end
                n "r>" string-equal? if w v __lg-push end
            end
        end
    end
end
compile-only

# not, 0 ==, 0 !=.
[*, w:any | c:any] -> [*]
word __lg-zero
    let w c in
        w __lg-pop let v in
            c 2 __lg-at if
                v "#0" string-equal? if w __lg-pop v! else
                    w __lg-pop drop w w "z" __lg-unknown __lg-push ret
                end
            end
            v 0 1 string-slice let k in
                "TFZz" k string-contains? not if w w "z" __lg-unknown __lg-push ret end
                c 1 __lg-at if "T" k string-equal? if "F" elif "F" k string-equal? if "T" elif "Z" k string-equal? if "z" else "Z" end else k end
                v 1 __lg-from dup "" string-equal? if drop else string-append end w swap __lg-push
            end
        end
    end
end
compile-only

# A word called there: 0 when the way ends.
[*, w:any | name:any] -> [* | goes-on:bool]
word __lg-word
    let w n in
        w "g" __lg-get n 0 __lg-classify let c in
            c nil? if
                w n __lg-needs
                w n 0 __lg-note-call
                # (qcall, syscall, printf: how much it takes is not known)
                w __lg-forget-cells
                w "g" __lg-get n __lg-direct? if w n list-new __lg-after-locks end
                1 ret
            end
            c 0 __lg-at let k in
                k "move" string-equal? if w c 1 __lg-at c 2 __lg-at __lg-move
                elif k "let" string-equal? if w c __lg-let
                elif k "use" string-equal? if w n c 1 __lg-at __lg-use
                elif k "field" string-equal? if w c __lg-field
                elif k "call" string-equal? if w n c __lg-call
                elif k "short" string-equal? if
                    w n c 2 __lg-at __lg-note-call
                    w c 1 __lg-at __lg-inside
                elif k "data" string-equal? if w c 1 __lg-at __lg-data
                elif k "global" string-equal? if
                    w "g:" c 1 __lg-at string-append
                    w "g" __lg-get "locks" __lg-get c 1 __lg-at map-has? if w "tags" __lg-get over c 1 __lg-at __lg-put end
                    __lg-push
                elif k "load" string-equal? if w w "g:" c 1 __lg-at string-append __lg-load __lg-push
                elif k "store" string-equal? if
                    w __lg-pop let v in w "g:" c 1 __lg-at string-append c 2 __lg-at if w "s" __lg-unknown else v end __lg-store end
                elif k "lock" string-equal? if w c 1 __lg-at __lg-lock
                elif k "plus" string-equal? if
                    w 2 __lg-pops let a in
                        c 1 __lg-at 0 > if w w a 0 __lg-at a 1 __lg-at __lg-plus
                        else
                            a 1 __lg-at __lg-number let m found in
                                w found if a 0 __lg-at "#" string-starts-with? if w a 0 __lg-at "#" 0 m - int>string string-append __lg-plus else a 0 __lg-at 0 m - __lg-moved end
                                else w "m" __lg-unknown end
                            end
                        end
                        let w2 v in
                            # (somewhere in guarded data)
                            w "marks" __lg-get a 0 __lg-at map-get if w "marks" __lg-get v 2 pick __lg-put end drop
                            w v __lg-push
                        end
                    end
                elif k "zero" string-equal? if w c __lg-zero
                elif k "threads" string-equal? if w "Z" __lg-push
                elif k "quote" string-equal? if w __lg-pop drop
                elif k "rs" string-equal? if w c 1 __lg-at __lg-rs
                elif k "push" string-equal? if w w "i" __lg-unknown __lg-push
                elif k "end" string-equal? if 0 ret end
            end
            1
        end
    end
end
compile-only

# No cell of the stack is known any more.
[* | w:any] -> [*]
word __lg-forget-cells __lg-st "stk" list-new __lg-put end
compile-only

# A literal, a word, a word's address: 0 when the way ends.
[*, w:any | op:any] -> [* | goes-on:bool]
word __lg-simple
    let w o in
        o "op" __lg-get o "data" __lg-get let k v in
            k "word" string-equal? if w v __lg-word ret end
            k "word_ptr" string-equal? if
                w "&" v string-append __lg-push
                w "tell" __lg-get w "depth" __lg-get 0 == and if
                    w "quots" __lg-get v w __lg-seen __lg-put
                end
                1 ret
            end
            v nil? if w w "n" __lg-unknown __lg-push 1 ret end
            v repr "\"" string-starts-with? if w w "t" __lg-unknown __lg-push w w "t" __lg-unknown __lg-push
            else v repr try-string>int if "#" swap int>string string-append else drop w "f" __lg-unknown end w swap __lg-push end
            1
        end
    end
end
compile-only

# ---- A word --------------------------------------------------------------------------

# A branch taken on 0 to the op pc: what the two ways know.
[*, w:any | pc:int] -> [* | goes-on:bool]
word __lg-branch
    let w pc in
        w __lg-pop let v in
            v "#0" string-equal? if w pc __lg-go 0 ret end
            v __lg-number nip if 1 ret end
            v 0 1 string-slice v 1 __lg-from w __lg-st let k lock st in
                "TFZz" k string-contains? not if w pc __lg-go 1 ret end
                w st __lg-copy "st" swap __lg-put
                k "F" string-equal? if w lock "W" __lg-take elif k "Z" string-equal? if w __lg-st "mem" __lg-get "!single" "1" __lg-put end
                w pc __lg-go
                w "st" st __lg-put
                k "T" string-equal? if w lock "W" __lg-take elif k "z" string-equal? if st "mem" __lg-get "!single" "1" __lg-put end
                1
            end
        end
    end
end
compile-only

# Where the clauses of the match at the op pc start, and its end.
[*, ops:any | pc:int] -> [* | places:any]
word __lg-clauses
    list-new 1 let ops i out open in
        begin
            1 i+!
            i ops list-length >= if out ret end
            ops i __lg-at let o in
                o "op" __lg-get "match_select" string-equal? if 1 open+!
                elif o "op" __lg-get "label" string-equal? if
                    o "data" __lg-get let l in
                        l "L_match_clause_" string-starts-with? open 1 == and if out i list-append drop end
                        l "L_match_end_" string-starts-with? if open 1 - open! open 0 == if out i list-append ret end end
                    end
                end
            end
        again
    end
end
compile-only

# The op at pc: 0 when the way ends (or a branch has put the state away).
[*, w:any | pc:int] -> [* | goes-on:bool]
word __lg-op
    let w pc in
        w "ops" __lg-get pc __lg-at let o in
            w "op" o __lg-put w "pc" pc __lg-put w "seq" 0 __lg-put
            o "op" __lg-get o "data" __lg-get let k v in
                k "word" string-equal? k "literal" string-equal? or k "word_ptr" string-equal? or k "int" string-equal? or if w o __lg-simple ret end
                k "label" string-equal? k "match_leave" string-equal? or if 1 ret end
                k "branch_zero" string-equal? if w w "labels" __lg-get v __lg-get __lg-branch ret end
                k "jump" string-equal? if w w "labels" __lg-get v __lg-get __lg-go 0 ret end
                # (the counters of the loops it is in are left with the word)
                k "ret" string-equal? if w __lg-st "rs" list-new __lg-put w w "n" __lg-get __lg-go 0 ret end
                k "for_begin" string-equal? if
                    w __lg-pop drop
                    w w "labels" __lg-get v "end" __lg-get __lg-get 1 + __lg-go
                    w __lg-st "rs" __lg-get w "i" __lg-unknown list-append drop 1 ret
                end
                k "for_end" string-equal? if
                    w w "labels" __lg-get v "loop" __lg-get __lg-get 1 + __lg-go
                    w __lg-st "rs" __lg-get list-pop 2drop drop 1 ret
                end
                k "for_drop" string-equal? if w __lg-st "rs" __lg-get list-pop 2drop drop 1 ret end
                k "list_begin" string-equal? if w __lg-st "rs" __lg-get w __lg-st "stk" __lg-get list-length int>string list-append drop 1 ret end
                k "list_end" string-equal? if
                    w __lg-st "stk" __lg-get w __lg-st "rs" __lg-get list-pop drop nip try-string>int drop let stk depth in
                        while stk list-length depth > do stk list-pop 2drop drop end
                    end
                    w w "l" __lg-unknown __lg-push 1 ret
                end
                k "match_select" string-equal? if
                    w o "cells" map-get not if drop 1 end __lg-pops drop
                    w "ops" __lg-get pc __lg-clauses let to in
                        to list-length 1 - 1 max for i in i to list-length < if w to i __lg-at __lg-go end end
                    end
                    0 ret
                end
                w k __lg-lost 0
            end
        end
    end
end
compile-only

# On from the op pc to where ways meet or end.
[*, w:any | pc:int] -> [*]
word __lg-run
    let w pc in
        w "st" w "at" __lg-get pc __lg-get __lg-copy __lg-put
        begin
            pc w "n" __lg-get >= if ret end
            w pc __lg-op not if ret end
            w "why" __lg-get nil? not if ret end
            1 pc+!
            pc w "n" __lg-get == or-if w "joins" __lg-get pc map-has? end if w pc __lg-go ret end
        again
    end
end
compile-only

# The ops ways come to, by label: a loop's two at its for_begin and for_end.
[* | w:any] -> [*]
word __lg-find-labels
    let w in
        w "ops" __lg-get w "labels" __lg-get w "joins" __lg-get let ops ls js in
            ops list-length for i in
                ops i __lg-at let o in
                    o "op" __lg-get let k in
                        k "label" string-equal? if ls o "data" __lg-get i __lg-put js i 1 __lg-put
                        elif k "for_begin" string-equal? if ls o "data" __lg-get "loop" __lg-get i __lg-put js i 1 + 1 __lg-put
                        elif k "for_end" string-equal? if ls o "data" __lg-get "end" __lg-get i __lg-put js i 1 + 1 __lg-put end
                    end
                end
            end
        end
    end
end
compile-only

# The locks held when the word starts: what it needs, and for a quotation those held
# where it is written.
[*, g:any | name:any] -> [* | held:any]
word __lg-entry
    map-new let g n held in
        g "needs" __lg-get n map-get if let ls in
            ls list-length for i in
                ls i __lg-at let l in held g l __lg-lock-place dup nil? if drop "*" l string-append end "W" __lg-put end
            end
        end else drop end
        n __lg-shown "quot_" string-starts-with? if
            n __lg-handle ct-def-callers let by in
                by list-length for i in
                    g by i __lg-at ct-def-name __lg-walk let c in
                        c nil? or-if c "why" __lg-get nil? not or-if c "quots" __lg-get n map-has? not end end if held "any" "W" __lg-put continue end
                        c "given" __lg-get n map-get not if drop "held" end let how in
                            how "any" string-equal? if held "any" "W" __lg-put
                            elif how "held" string-equal? if
                                c "quots" __lg-get n __lg-get "held" __lg-get let h in
                                    h map-keys let ks in
                                        ks list-length for k in
                                            ks k __lg-at let v in
                                                v "-" string-starts-with? v "~" string-starts-with? or h v __lg-get "M" string-equal? or if continue end
                                                held
                                                v "g:" string-starts-with? v "*" string-starts-with? or v "@g:" string-starts-with? or if v
                                                else c v __lg-lock-of dup nil? if drop "any" else "*" swap string-append end end
                                                h v __lg-get __lg-put
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        held
    end
end
compile-only

# The word followed on all its ways: its walk (nil: it has no code, or it is being followed).
#   why    nil, or why it can't be followed      at     the state before each op ways come to
#   found  uses without the lock                  calls  what each call was given
#   quots, given   the quotations written in it, and who gets them
#   frees  what it frees                          writes the locks whose data it writes
[*, g:any | name:any] -> [* | w:any]
word __lg-walk
    let g n in
        g "walks" __lg-get n map-get if ret end drop
        n __lg-handle let h in
            h nil? or-if h ct-def-kind "word" string-equal? not end if g "walks" __lg-get n nil __lg-put nil ret end
            h ct-def-ops h ct-def-effect drop let ops nin in
                ops nil? if g "walks" __lg-get n nil __lg-put nil ret end
                nin nil? if 0 nin! end
                map-new let w in
                    w "g" g __lg-put w "name" n __lg-put w "ops" ops __lg-put
                    w "n" ops list-length __lg-put w "why" nil __lg-put w "tell" 0 __lg-put w "depth" 0 __lg-put w "op" nil __lg-put w "pc" 0 __lg-put
                    w "seq" 0 __lg-put
                    "labels joins at tags marks quots given frees writes" " " string-split let ks in ks list-length for i in w ks i __lg-at map-new __lg-put end end
                    "todo found calls" " " string-split let ks in ks list-length for i in w ks i __lg-at list-new __lg-put end end
                    # (nil while it is followed: a word that calls itself)
                    g "walks" __lg-get n nil __lg-put
                    w __lg-find-labels
                    list-new nin for i in "i:" i int>string string-append list-append end let stk in
                        w "st" map-new "stk" stk map-set "rs" list-new map-set "fr" list-new map-set "held" g n __lg-entry map-set "mem" map-new map-set __lg-put
                    end
                    w 0 __lg-go
                    0 let steps in
                        while w "todo" __lg-get list-empty? not w "why" __lg-get nil? and do
                            w "todo" __lg-get list-pop drop nip let pc in w pc __lg-run end
                            1 steps+!
                            steps ops list-length 20 * 200 + > if w "its loops" __lg-lost end
                        end
                    end
                    w "why" __lg-get nil? if
                        w "tell" 1 __lg-put
                        w "at" __lg-get map-keys let ks in ks list-length for i in w ks i __lg-at __lg-run end end
                    end
                    g "walks" __lg-get n w __lg-put
                    w
                end
            end
        end
    end
end
compile-only

# Whether the needs-lock word writes what the lock protects.
[*, g:any, name:any | lock:any] -> [* | bool]
word __lg-writes?
    let g n lock in
        g n __lg-walk let w in
            w nil? if 0 ret end
            w "why" __lg-get nil? not if 0 ret end
            w "writes" __lg-get lock map-has?
        end
    end
end
compile-only

# ---- When a use without the lock is right ---------------------------------------------

# Whether other threads may run at the op pc of the word, when none did as it started:
# one was started on a way there, and none waited for since.
[*, g:any, ops:any | pc:int] -> [* | bool]
word __lg-threads-at?
    map-new let g ops pc ls in
        ops list-length for i in
            ops i __lg-at let o in
                o "op" __lg-get let k in
                    k "label" string-equal? if ls o "data" __lg-get i __lg-put
                    elif k "for_begin" string-equal? if ls o "data" __lg-get "loop" __lg-get i __lg-put
                    elif k "for_end" string-equal? if ls o "data" __lg-get "end" __lg-get i __lg-put end
                end
            end
        end
        0 0 let started joined in
            ops list-length for i in
                ops i __lg-at let o in
                    o "op" __lg-get "word" string-equal? if
                        o "data" __lg-get let c in
                            g "ends" __lg-get c map-has? if
                                g ops ls i pc __lg-reaches? if 1 joined! end
                            elif g "starts" __lg-get c map-has? if
                                g ops ls i pc __lg-reaches? if 1 started! end
                            end
                        end
                    end
                end
            end
            started joined not and
        end
    end
end
compile-only

# Whether a way leads from after the op `from` to the op `to` past no word that starts threads.
[*, g:any, ops:any, labels:any, from:int | to:int] -> [* | bool]
word __lg-reaches?
    map-new list-new let g ops ls from to seen todo in
        todo from 1 + list-append drop
        while todo list-empty? not do
            todo list-pop drop nip let i in
                begin
                    i to == if 1 ret end
                    i ops list-length >= or-if seen i map-has? end if break end
                    seen i 1 __lg-put
                    ops i __lg-at let o in
                        o "op" __lg-get o "data" __lg-get let k v in
                            k "word" string-equal? if g "starts" __lg-get v map-has? g "ends" __lg-get v map-has? not and if break end
                            elif k "ret" string-equal? if break
                            elif k "jump" string-equal? if ls v __lg-get i! continue
                            elif k "branch_zero" string-equal? if todo ls v __lg-get list-append drop
                            elif k "for_begin" string-equal? if todo ls v "end" __lg-get __lg-get 1 + list-append drop
                            elif k "for_end" string-equal? if todo ls v "loop" __lg-get __lg-get 1 + list-append drop
                            elif k "match_select" string-equal? if ops i __lg-clauses let to2 in todo to2 list-extend drop end break end
                        end
                    end
                    1 i+!
                again
            end
        end
        0
    end
end
compile-only

# Whether something is so of the word and of all that it depends on for that.  STEP looks
# at one word, [*, g, key, name | todo] -> [* | bool]: 0 when it is not so, else the names
# that it has to be so of too are added to todo.  What is found is kept under the key.
[*, g:any, key:any, name:any | step:any] -> [* | bool]
word __lg-all-so?
    map-new list-new let g key n step seen todo in
        g "so" __lg-get key map-get not if drop map-new g "so" __lg-get key 2 pick __lg-put end let known in
            # (each with the one that depends on it)
            todo n nil __lg-pair list-append drop
            while todo list-empty? not do
                todo list-pop drop nip dup 0 __lg-at swap 1 __lg-at todo list-length let c by k in
                    seen c map-has? if continue end
                    seen c by __lg-put
                    g "without" nil __lg-put
                    known c map-get if dup if drop continue end g "without" g "why" __lg-get key " " string-append c string-append __lg-get __lg-put else
                        drop g key c todo step "alone" string-equal? if __lg-alone-step else __lg-hold-step end
                    end
                    not if
                        # (why: one it is not so of, and the word that this one calls)
                        g "without" __lg-get dup nil? by nil? not and if drop by c __lg-pair end let why in
                            while c nil? not do
                                known c 0 __lg-put g "why" __lg-get key " " string-append c string-append why __lg-put
                                seen c __lg-get c!
                            end
                            g "without" why __lg-put
                        end
                        0 ret
                    end
                    while k todo list-length < do todo k todo k __lg-at c __lg-pair list-set drop 1 k+! end
                end
            end
            seen map-keys let ks in ks list-length for i in known ks i __lg-at 1 __lg-put end end
            1
        end
    end
end
compile-only

# Whether no other thread runs whenever the word starts: main, and a word only called
# where that is so.
[*, g:any | name:any] -> [* | bool]
word __lg-alone? "alone" swap "alone" __lg-all-so? end
compile-only

[*, g:any, key:any, name:any | todo:any] -> [* | bool]
word __lg-alone-step
    let g key n todo in
        n "main" string-equal? if 1 ret end
        n __lg-handle ct-def-callers let by in
            by list-length for i in
                by i __lg-at let c in
                    c "compile-only" ct-def-flag? if continue end
                    c ct-def-ops dup nil? if drop 0 ret end let ops in
                        ops list-length for k in
                            ops k __lg-at let o in
                                o "data" __lg-get repr n repr string-equal? if
                                    o "op" __lg-get "word_ptr" string-equal? n __lg-shown "quot_" string-starts-with? not and if 0 ret end
                                    g ops k __lg-threads-at? if 0 ret end
                                end
                            end
                        end
                    end
                    todo c ct-def-name list-append drop
                end
            end
            by list-length 0 >
        end
    end
end
compile-only

# Whether every caller gives the word memory of its own as the input k.
[*, g:any, name:any, k:int | depth:int] -> [* | bool]
word __lg-given-fresh?
    let g n k depth in
        depth 3 > if 0 ret end
        n __lg-handle ct-def-callers 0 let by any in
            by list-length for i in
                g by i __lg-at ct-def-name __lg-walk let c in
                    c nil? or-if c "why" __lg-get nil? not end if 0 ret end
                    c "calls" __lg-get let cs in
                        cs list-length for j in
                            cs j __lg-at let a in
                                a "name" __lg-get n string-equal? if
                                    k a "args" __lg-get list-length >= if 0 ret end
                                    a "fresh" __lg-get k __lg-at not if
                                        a "args" __lg-get k __lg-at __lg-base let b in
                                            b "i:" string-starts-with? not if 0 ret end
                                            g c "name" __lg-get b 2 __lg-from try-string>int drop depth 1 + __lg-given-fresh? not if 0 ret end
                                        end
                                    end
                                    1 any!
                                end
                            end
                        end
                    end
                end
            end
            any
        end
    end
end
compile-only

# Whether the lock is held (well enough for the mode) in the walk c where `seen` is
# (see __lg-seen), or no other thread is there; 2: if the callers of c hold it.
[*, g:any, c:any, seen:any, lock:any | mode:any] -> [* | how:int]
word __lg-held-there?
    let g c at lock mode in
        c "st" at __lg-put
        c lock g lock __lg-lock-place __lg-how let how in
            how "W" string-equal? how "" string-equal? or how "R" string-equal? mode "r" string-equal? and or if 1 ret end
            g c "name" __lg-get __lg-alone? and-if g c "ops" __lg-get at "pc" __lg-get __lg-threads-at? not end if 1 ret end
            how "-" string-equal? and-if at "held" __lg-get lock __lg-given-back? not end if 2 else 0 end
        end
    end
end
compile-only

# Whether a lock was given back on the way there that may be this one.
[*, held:any | lock:any] -> [* | bool]
word __lg-given-back?
    let held lock in
        held map-keys let ks in
            ks list-length for i in
                ks i __lg-at let k in
                    k "-" string-starts-with? k "~" string-starts-with? or if
                        k lock string-ends-with? k "." string-contains? k "i:" string-contains? or k "j:" string-contains? or or if 1 ret end
                    end
                end
            end
        end
        0
    end
end
compile-only

# Whether each caller of the word holds the lock where it calls it, or its own callers do;
# if not, "without" has a word called without it and who does so.
[*, g:any, name:any, lock:any | mode:any] -> [* | bool]
word __lg-callers-hold?
    let g n lock mode in g lock " " string-append mode string-append n "hold" __lg-all-so? end
end
compile-only

[*, g:any, key:any, name:any | todo:any] -> [* | bool]
word __lg-hold-step
    let g key n todo in
        key " " string-split dup 0 __lg-at swap 1 __lg-at n __lg-handle ct-def-callers 0 let lock mode by any in
            by list-length for i in
                by i __lg-at let h in
                    h "compile-only" ct-def-flag? if continue end
                    g h ct-def-name __lg-walk let c in
                        # (who cannot be followed is not known to be wrong)
                        g "trust" __lg-get h ct-def-name map-has? or-if c nil? or-if c "why" __lg-get nil? not end end if 1 any! continue end
                        list-new let ats in
                            c "calls" __lg-get let cs in
                                cs list-length for j in
                                    cs j __lg-at let a in a "name" __lg-get n string-equal? if ats a list-append drop end end
                                end
                            end
                            c "quots" __lg-get n map-get if
                                n __lg-shown "quot_" string-starts-with? not if drop 0 ret end
                                c "given" __lg-get n map-get not if drop "held" end let how in
                                    how "" string-equal? if drop 0 ret end
                                    how "any" string-equal? if drop 1 any! else ats swap list-append drop end
                                end
                            else drop end
                            ats list-length for j in
                                1 any!
                                g c ats j __lg-at lock mode __lg-held-there? let how in
                                    how 0 == if g "without" n h ct-def-name __lg-pair __lg-put 0 ret end
                                    how 2 == if todo h ct-def-name list-append drop end
                                end
                            end
                        end
                    end
                end
            end
            # (a file's own word that nothing calls does not run)
            any or-if by list-empty? n __lg-shown "__" string-starts-with? and end
        end
    end
end
compile-only

[*, g:any, w:any | use:any] -> [* | bool]
word __lg-excused?
    let g w u in
        u "how" __lg-get "-" string-equal? u "back" __lg-get not and if
            g "without" nil __lg-put
            g w "name" __lg-get u "lock" __lg-get u "mode" __lg-get __lg-callers-hold? if 1 ret end
            u "without" g "without" __lg-get __lg-put
        end
        u "base" __lg-get let base in
            base nil? not if
                w "frees" __lg-get base __lg-base map-has? if 1 ret end
                base __lg-root let r in
                    r "i:" string-starts-with? if g w "name" __lg-get r 2 __lg-from try-string>int drop 0 __lg-given-fresh? if 1 ret end end
                end
            end
        end
        g w "name" __lg-get __lg-alone? and-if g w "ops" __lg-get u "pc" __lg-get __lg-threads-at? not end
    end
end
compile-only

# ---- The warnings ----------------------------------------------------------------------

[* | name:any] -> [* | text:any]
word __lg-quoted __lg-shown "`" swap string-append "`" string-append end
compile-only

[* | u:any] -> [* | text:any]
word __lg-text
    dup "more" __lg-get let u more in
        u "lock" __lg-get __lg-quoted u "how" __lg-get let lock how in
            u "call" map-get if __lg-quoted " needs the lock " string-append lock string-append
            else
                drop u "data" __lg-get __lg-quoted u "mode" __lg-get "w" string-equal? if " is changed" else " is read" end string-append
                how "R" string-equal? how "O" string-equal? or if "" else " without its lock " lock string-append end string-append
            end
            how "M" string-equal? if ", which is not held on every way here"
            elif how "R" string-equal? if u "call" map-has? if " for writing, which is held for reading only" else " while its lock " lock string-append " is held for reading only" string-append end
            elif how "O" string-equal? if " while the lock " lock string-append " that is held is another one's" string-append
            elif u "call" map-has? if ", which is not held here"
            else "" end string-append
            u "without" map-get drop dup nil? if drop else let p in
                " (" string-append p 1 __lg-at __lg-quoted string-append " calls " string-append p 0 __lg-at __lg-quoted string-append " without it)" string-append
            end end
            more 0 > if " (and " string-append more int>string string-append u "words" map-has? if " more" else " more in this word" end string-append ")" string-append end
        end
    end
end
compile-only

# What a use without the lock comes from: the call of the word (or of one before it)
# without the lock, or this word itself.
[*, w:any | u:any] -> [* | reason:any]
word __lg-reason
    let w u in
        u "lock" __lg-get " " string-append
        u "without" map-get if dup nil? not if " " string-join string-append ret end end drop
        w "name" __lg-get string-append
    end
end
compile-only

# The word's uses without the lock: the first for each reason is told, the others counted.
[*, g:any | w:any] -> [*]
word __lg-sort-out
    map-new let g w places in
        w "found" __lg-get let us in
            us list-length for i in
                us i __lg-at let u in
                    # (V+! is a read and a write at one place)
                    u "op" __lg-get let o in o "line" __lg-get int>string ":" string-append o "column" __lg-get int>string string-append end let at in
                        places at map-get if u "mode" __lg-get "w" string-equal? if "mode" "w" map-set end drop continue end drop
                        g w u __lg-excused? if continue end
                        places at u __lg-put
                    end
                    w u __lg-reason let why in
                        g "told" __lg-get why map-get if let first in
                            first "more" first "more" __lg-get 1 + __lg-put
                            first "word" __lg-get w "name" __lg-get string-equal? not if first "words" 1 __lg-put end
                        end else
                            drop u "more" 0 __lg-put u "word" w "name" __lg-get __lg-put g "told" __lg-get why u __lg-put
                        end
                    end
                end
            end
        end
    end
end
compile-only

[* | g:any] -> [*]
word __lg-tell
    "told" __lg-get map-values let us in
        us list-length for i in us i __lg-at let u in "lock-guards" u __lg-text u "op" __lg-get ct-lint-warn end end
    end
end
compile-only

# ---- The program's declarations ----------------------------------------------------------

# A word that gets at the data, noted.
[*, g:any, word:any | entry:any] -> [*]
word __lg-data-word let g n d in g "data" __lg-get n d __lg-put end end
compile-only

[*, name:any, lock:any, mode:any | nin:int] -> [* | entry:any]
word __lg-entry-new
    let n lock mode nin in
        map-new "name" n map-set "lock" lock map-set "mode" mode map-set "nin" nin map-set
        "global" nil map-set "elem" 0 map-set "same" 0 map-set "lockoff" 0 map-set "off" 0 map-set
    end
end
compile-only

# The words of a global: NAME, NAME@, NAME!, NAME+! and NAME-!.
[*, g:any, name:any | lock:any] -> [*]
word __lg-guard-global
    let g n lock in
        g n n lock "a" 0 __lg-entry-new "global" n map-set __lg-data-word
        g n "@" string-append n lock "r" 0 __lg-entry-new "global" n map-set __lg-data-word
        "! +! -!" " " string-split let e in
            e list-length for i in g n e i __lg-at string-append n lock "w" 1 __lg-entry-new "global" n map-set __lg-data-word end
        end
    end
end
compile-only

# The words of the field that the program has, whose names start with the prefix: S.f@,
# S.f!, S.f.addr, S.f@[], S.f.x@, ...; the struct of the lock and the data is
# `inner` bytes from what they are given.
[*, g:any, prefix:any, name:any, lock:any | inner:int] -> [*]
word __lg-guard-field
    let g p n lock inner in
        p ct-definition-list-names-prefix let ns in
            ns list-length for i in
                ns i __lg-at let w in
                    w p string-length __lg-from let e in
                        "@!.[" e 0 1 string-slice string-contains? e "" string-equal? not and not if continue end
                        e "[]" string-ends-with? let elem in
                            elem if e 0 e string-length 2 - string-slice e! end
                            e "@" string-ends-with? if "r" elif e "!" string-ends-with? if "w"
                            elif elem e ".addr" string-ends-with? or if "a" else continue end let mode in
                                n lock mode mode "w" string-equal? if 2 else 1 end elem + __lg-entry-new
                                "elem" elem map-set
                                "off" g p e "@" "" string-replace "!" "" string-replace ".addr" "" string-replace string-append __lg-field-offset dup nil? if drop 0 end map-set
                                "same" lock __lg-parts 0 __lg-at n __lg-parts 0 __lg-at string-equal? map-set
                                "lockoff" g lock __lg-field-offset dup nil? if drop 0 else inner + end map-set
                                g w rot __lg-data-word
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

# The token names nothing.
[* | token:any] -> [*]
word __lg-none
    let t in
        "lock-guards: there is no " t token-lexeme __lg-shown "." string-contains? if "field " else "global " end string-append
        t token-lexeme __lg-quoted string-append t __lg-fail
    end
end
compile-only

# A `lock-guards LOCK DATA ...` line, its tokens.
[*, g:any | line:any] -> [*]
word __lg-guard-line
    let g ts in
        ts 0 __lg-at token-lexeme let lock in
            g lock __lg-field-offset nil? not let field in
                field not and-if lock __lg-handle nil? end if ts 0 __lg-at __lg-none end
                g "locks" __lg-get lock field if 2 else 1 end __lg-put
            end
            ts list-length 1 - for i in
                ts i 1 + __lg-at dup token-lexeme let t n in
                    g n __lg-field-offset nil? not if
                        g n n lock 0 __lg-guard-field
                        # (where a struct has one of these in it)
                        n __lg-parts 0 __lg-at let s in
                            g "fields" __lg-get dup map-keys let fs outs in
                                outs list-length for j in
                                    fs outs j __lg-at __lg-get dup map-values let f xs in
                                        xs list-length for k in
                                            xs k __lg-at let x in
                                                x "type" __lg-get s string-equal? and-if x "holds" __lg-get "struct" string-equal? end if
                                                    g outs j __lg-at "." string-append x "name" __lg-get string-append n s string-length __lg-from string-append
                                                    n lock x "offset" __lg-get __lg-guard-field
                                                end
                                            end
                                        end
                                        f drop
                                    end
                                end
                            end
                        end
                    else
                        n __lg-global? not if t __lg-none end
                        g n lock __lg-guard-global
                    end
                end
            end
        end
    end
end
compile-only

# The words and all that call one of them, at any depth.
[* | names:any] -> [* | words:any]
word __lg-callers-of
    map-new swap " " string-split let seen todo in
        while todo list-empty? not do
            todo list-pop drop nip let n in
                seen n map-has? if continue end
                n __lg-handle let h in
                    h nil? if continue end
                    seen n 1 __lg-put
                    h ct-def-callers let by in by list-length for i in todo by i __lg-at ct-def-name list-append drop end end
                end
            end
        end
        seen
    end
end
compile-only

# The words to look at: those that use guarded data or call a needs-lock word.
[* | g:any] -> [* | names:any]
word __lg-users
    map-new let g to in
        g "data" __lg-get map-keys g "needs" __lg-get map-keys list-extend let ns in
            ns list-length for i in
                ns i __lg-at __lg-handle dup nil? if drop continue end
                ct-def-callers let by in
                    by list-length for k in
                        by k __lg-at dup ct-def-name let h n in
                            g "data" __lg-get n map-has? g "trust" __lg-get n map-has? or h "compile-only" ct-def-flag? or if continue end
                            h ct-def-own? g "all" __lg-get or if to n 1 __lg-put end
                        end
                    end
                end
            end
        end
        to map-keys
    end
end
compile-only

# The words that could not be followed.
[* | g:any] -> [*]
word __lg-say-lost
    "walks" __lg-get dup map-keys let ws ns in
        ns list-length for i in
            ws ns i __lg-at __lg-get let w in
                w nil? if continue end
                w "why" __lg-get nil? not if "[note] lock-guards: " ns i __lg-at string-append " was not followed: " string-append w "why" __lg-get string-append puts end
            end
        end
        "[note] lock-guards: " ns list-length int>string string-append " words were looked at" string-append puts
    end
end
compile-only

ifdef LOCK_GUARDS_ALL
# -D LOCK_GUARDS_ALL: the library's words too, and a note for each word that is not followed.
[*] -> [* | bool]
word __lg-all? 1 end
compile-only
elsedef
[*] -> [* | bool]
word __lg-all? 0 end
compile-only
endif

# Whether each lock the word takes and gives back itself is a global no lock-guards line
# names.
[*, g:any | handle:any] -> [* | bool]
word __lg-other-locks?
    ct-def-ops let g ops in
        ops nil? if 1 ret end
        ops list-length for i in
            ops i __lg-at let o in
                o "op" __lg-get "word" string-equal? and-if g "lock-words" __lg-get o "data" __lg-get map-has? end not if continue end
                i 0 == if 0 ret end
                ops i 1 - __lg-at let p in
                    p "op" __lg-get "word" string-equal? not if 0 ret end
                    p "data" __lg-get let n in g "locks" __lg-get n map-has? or-if n __lg-global? not end if 0 ret end end
                end
            end
        end
        1
    end
end
compile-only

# "lockers": the words that call a lock's themselves; "may-lock": those and all their callers.
[* | g:any] -> [*]
word __lg-lockers
    "" let g names in
        g "lock-words" __lg-get map-keys let ns in
            ns list-length for i in
                ns i __lg-at __lg-handle dup nil? if drop continue end
                ct-def-callers let by in
                    by list-length for k in
                        by k __lg-at let c in
                            g c __lg-other-locks? if continue end
                            g "lockers" __lg-get c ct-def-name 1 __lg-put
                            names names string-length 0 > if " " string-append end c ct-def-name string-append names!
                        end
                    end
                end
            end
        end
        names string-length 0 > if g "may-lock" names __lg-callers-of __lg-put end
    end
end
compile-only

# Whether a call of the word may leave other locks held than before it: it calls a lock's
# word itself, or one that does leave others.
[*, g:any | name:any] -> [* | bool]
word __lg-direct?
    let g n in
        g "may-lock" __lg-get n map-has? not if 0 ret end
        g "direct" __lg-get n map-get if ret end drop
        g "lockers" __lg-get n map-has? if g "direct" __lg-get n 1 __lg-put 1 ret end
        # (0 for one that calls itself on the way)
        g "direct" __lg-get n 0 __lg-put
        n __lg-handle ct-def-callees let cs in
            cs list-length for i in
                cs i __lg-at ct-def-name let c in
                    g "lock-words" __lg-get c map-has? or-if g c __lg-direct? not end if continue end
                    g c __lg-walk __lg-leaves-other? if g "direct" __lg-get n 1 __lg-put 1 ret end
                end
            end
        end
        0
    end
end
compile-only

# Whether other locks are held at the end of the walk than at its start (or it is not known).
[* | walk:any] -> [* | bool]
word __lg-leaves-other?
    let c in
        c nil? or-if c "why" __lg-get nil? not end if 1 ret end
        c "at" __lg-get c "n" __lg-get map-get not if drop 0 ret end
        "held" __lg-get map-keys let ks in
            ks list-length for k in ks k __lg-at "~" string-starts-with? not if 1 ret end end
        end
        0
    end
end
compile-only

[* | event:any] -> [*]
word _lg-on-checked
    drop map-new let g in
        # (a program that starts no thread has no one to lock out)
        "_thread_spawn_flags pthread_create thrd_create" __lg-callers-of g "starts" 2 pick __lg-put
        "main" __lg-handle nil? if drop else "main" map-has? not if ret end end
        "data needs locks trust class walks so why told direct lockers may-lock" " " string-split let ks in ks list-length for i in g ks i __lg-at map-new __lg-put end end
        g "fields" nil __lg-put g "moves" __lg-moves __lg-put g "lock-words" __lg-lock-words __lg-put g "uses" __lg-uses __lg-put
        g "all" __lg-all? __lg-put
        g "ends" "thread_join thread_free wg_wait pthread_join thrd_join" __lg-callers-of __lg-put
        "lock-guards:lines" list-new ct-store-get-or let ls in ls list-length for i in g ls i __lg-at __lg-guard-line end end
        "lock-guards:needs" map-new ct-store-get-or map-keys let ls in
            ls list-length for i in
                ls i __lg-at let lock in
                    "lock-guards:needs:" lock string-append dup ct-defs-tagged let tag hs in
                        hs list-length for k in
                            hs k __lg-at let h in
                                g "locks" __lg-get lock map-has? not if "needs-lock: no lock-guards line names the lock " lock __lg-quoted string-append h ct-tags-of tag __lg-get __lg-fail end
                                g "needs" __lg-get h ct-def-name map-get not if drop list-new end lock list-append
                                g "needs" __lg-get h ct-def-name rot __lg-put
                            end
                        end
                    end
                end
            end
        end
        "lock-guards:trust" list-new ct-store-get-or let ts in
            ts list-length for i in
                ts i __lg-at let t in
                    t token-lexeme __lg-handle nil? if "trust: there is no word " t token-lexeme __lg-quoted string-append t __lg-fail end
                    g "trust" __lg-get t token-lexeme 1 __lg-put
                end
            end
        end
        g __lg-lockers
        g __lg-users let us in
            us list-length for i in
                g us i __lg-at __lg-walk let w in
                    w nil? if continue end
                    w "why" __lg-get nil? if g w __lg-sort-out end
                end
            end
        end
        g __lg-tell
        g "all" __lg-get if g __lg-say-lost end
    end
end
compile-only

# Nothing more is on the token's line.
[* | token:any] -> [* | bool]
word __lg-line-ends?
    ct-parser-eof? if drop 1 ret end
    token-line 0 ct-parser-peek token-line == not
end
compile-only

# lock-guards LOCK DATA ...
[*] -> [*]
word lock-guards
    ct-parser-current list-new let tok ts in
        ct-parser-definition nil? not if "lock-guards LOCK DATA ... stands outside the words" tok __lg-fail end
        while tok __lg-line-ends? not do ts ct-parser-consume list-append drop end
        ts list-length 2 < if "lock-guards needs the lock and what it protects: lock-guards jobs_lock jobs jobs_n" tok __lg-fail end
        "lock-guards:lines" list-new ct-store-get-or let ls in
            # (the handler comes with the first line: an import alone costs nothing)
            ls list-empty? and-if ct-event-enabled? and-if ct-program-events? end end if "program.checked" "_lg-on-checked" nil ct-event-subscribe drop end
            "lock-guards:lines" ls ts list-append ct-store-set
        end
    end
end
immediate compile-only

# needs-lock LOCK, at a word: who calls it holds the lock.
[* | h:any] -> [*]
word _lg-needs-lock
    ct-parser-current let h tok in
        tok __lg-line-ends? if "needs-lock needs the lock: needs-lock jobs_lock" tok __lg-fail end
        ct-parser-consume let t in
            h "lock-guards:needs:" t token-lexeme string-append t ct-def-tag
            "lock-guards:needs" "lock-guards:needs" map-new ct-store-get-or t token-lexeme 1 map-set ct-store-set
        end
    end
end
compile-only

# trust NAME lock-guards: NAME is not looked at.
[* | event:any] -> [*]
word _lg-trust
    event-payload "name" __lg-get let t in
        "lock-guards:trust" "lock-guards:trust" list-new ct-store-get-or t list-append ct-store-set
    end
end
compile-only

[*] -> [*]
word __lg-defs
    "needs-lock" "_lg-needs-lock" "both" list-new "word" list-append ct-modifier-define
    "lock-guards" "_lg-trust" trust-kind
end
compile-only
compile-time __lg-defs
