# --opt-notes: what -O3 did at each line of the program's own files, and what it did not and
# why.  A line of stderr each:
#
#   FILE:LINE: KIND: TEXT
#
# The kinds are copied, called, vectors, unrolled, once, same, law, memory and slower.  A word is built
# more than once (its loops' kinds are found on the way, its arguments go in registers when
# they can): only what was said of the build that was written counts.

struct OptNote
    field place int         # the file's record and its line (ir_loc_index)
    field kind str
    field text ptr          # a C string
end

var nt-on                   # --opt-notes given
var nt-tab StrMap           # a word's name -> its notes (an IntVec of OptNotes)
var nt-word                 # the notes of the word being built (0: none are taken)
var nt-why                  # why the loop looked at is not one of vectors (a C string; 0: no note of it)
var nt-why-at               # where that is (a value's place)

[* | n:OptNote] -> [*]
word nt-free dup OptNote.text@ c-free c-free end

# The word's notes start: what an earlier build of it said is forgotten.
[* | name:ptr] -> [*]
word nt-begin
    nt-on @ 0 == if drop ret end
    let name in
        nt-tab name strmap_get let v:IntVec in
            v 0 == if
                IntVec.size c-zalloc v!
                nt-tab name str_dup v strmap_set
            end
            v.len@ for i in v.data@ i 8 * + @ as OptNote nt-free end
            0 v.len!
            nt-word v !
        end
    end
end

# The place is in a file of the program's own.
[* | place:int] -> [* | bool]
word nt-own?
    dup 7 band dup 1 == swap 4 == or if drop 0 ret end
    dup 47 shr 0 == if drop 0 ret end
    1 47 shl 1 - band -8 band as File own-file?
end

# A note: the text started with tx-begin is its.
[*, place:int | kind:str] -> [*]
word nt-note
    tx-string
    let place k kn text in
        nt-word @ 0 == or-if place nt-own? not end if ret end
        OptNote.size c-xmalloc let n:OptNote in
            place -8 band n.place! k kn n.kind! text str_dup n.text!
            nt-word @ n vec-push
        end
    end
end

# The place of a value.
[*, b:IrBuilder | v:int] -> [* | place:int]
word nt-of
    swap IrBuilder.values.data@ swap IrValue.[] IrValue.loc@
    dup if 1 - 8 * g_ir_vloc @ + @ end
end

# Whether op i of the body is in a loop of it.
[*, body:OpVec | i:int] -> [* | bool]
word nt-in-loop?
    0
    let body:OpVec i k in
        i for j in body.data@ j Op.[] Op.kind@ dup 5 == if 1 k+! end 6 == if -1 k+! end end
        k 0 > if 1 ret end
        body.len@ i - for j in
            body.data@ i j + Op.[]
            let o:Op in
                o.kind@ 2 == o.kind@ 3 == or and-if o.data@ 0 != end if
                    i for l in
                        body.data@ l Op.[]
                        dup Op.kind@ 4 == if Op.data@ dup if o.data@ c-strcmp 0 == else drop 0 end if 1 ret end else drop end
                    end
                end
            end
        end
        0
    end
end

# The word is one of the program's own files'.
[* | word_:Word] -> [* | bool]
word nt-own-word?
    Word.definition@ dup if Definition.l2s_entry@ dup if lw-rec Def.file@ own-file? end end
end

# A call of a word of the program was copied in.
[*, place:int | word_:Word] -> [*]
word nt-copied
    nt-word @ 0 == if 2drop ret end
    let place w:Word in
        # (`inline` says so itself)
        w.inline_def@ w nt-own-word? not or if ret end
        tx-begin "`" tx-append w.name@ tx-cstr "` is copied in here" tx-append
        place "copied" nt-note
    end
end

# A call in a loop that stays one, and why; limit: the most operations of a word copied here.
[*, b:IrBuilder, body:OpVec, i:int, word_:Word | copies:int] -> [*]
word nt-called
    nt-word @ 0 == if 2drop 2drop drop ret end
    let b:IrBuilder body:OpVec i w:Word copies in
        w.definition@ let d:Definition in
            w nt-own-word? not if ret end
            body i nt-in-loop? not if ret end
            body.data@ i Op.[] Op.loc@ let place in
                tx-begin "`" tx-append w.name@ tx-cstr "` is called in each round: " tx-append
                w ir_pure_word? if "it is pure, but what it is given changes" tx-append
                elif copies if "it calls itself" tx-append
                elif w.noinline@ if "it is marked `noinline`" tx-append
                elif d ir_body_facts 2 band if "it jumps (`jmp`)" tx-append
                elif d.body.len@ sx32 place d ir_inline_limit > if
                    d.body.len@ sx32 tx-int " operations, and up to " tx-append place d ir_inline_limit tx-int " are copied in (`inline` asks for it)" tx-append
                else "this word has had as much copied in as it may" tx-append end
                place "called" nt-note
            end
        end
    end
end

# The word a call's value calls.
[*, b:IrBuilder | v:int] -> [*, name:ptr | n:int]
word nt-callee swap IrBuilder.values.data@ swap IrValue.[] IrValue.ext@ as Word Word.name@ dup c-strlen end

# A call was said to stay at the place, and is not there any more.
[* | place:int] -> [*]
word nt-not-called
    -8 band nt-word @ as IntVec 0
    let place v:IntVec k in
        v 0 == if ret end
        v.len@ for i in
            v.data@ i 8 * + @ as OptNote let n:OptNote in
                n.place@ place == and-if n.kind@ "called" streq end if n nt-free continue end
                v.data@ k 8 * + n ! 1 k+!
            end
        end
        k v.len!
    end
end

# The call v makes what the call was made already.
[*, b:IrBuilder, v:int | was:int] -> [*]
word nt-same
    let b v was in
        b v nt-of nt-not-called
        tx-begin "`" tx-append b v nt-callee tx-append "` is not called here: " tx-append
        b was nt-of 47 shr b v nt-of 47 shr over == if drop "the same call before it" tx-append else "line " tx-append tx-int end
        " has the result" tx-append
        b v nt-of "same" nt-note
    end
end

# The call v goes before its loop.
[*, b:IrBuilder | v:int] -> [*]
word nt-once
    let b v in
        b v nt-of nt-not-called
        tx-begin "`" tx-append b v nt-callee tx-append "` is called once, before the loop" tx-append
        b v nt-of "once" nt-note
    end
end

# A law of the program was used at v.
[*, b:IrBuilder, v:int, text:ptr | n:int] -> [*]
word nt-law
    let b v a n in tx-begin a n tx-append b v nt-of "law" nt-note end
end

var nt-memory               # the values of the word written that have no register

# A word was written: what there is to say of all of it; why: it is as at -O2 (0: it is not).
[*, e:Entry | why:ptr] -> [*]
word nt-word-made
    nt-on @ 0 == if 2drop ret end
    let e why in
        why nt-memory @ or 0 == if ret end
        # (what has no register matters in a loop)
        why 0 == if
            ssa-dict @ e ssa-name c-dictionary_lookup Word.definition@
            dup if ir_body_loops? end not if ret end
        end
        # (nothing said of a build that was not used)
        why if e ssa-name nt-begin end
        e def-place drop let f ln in
            tx-begin
            why if
                why "l2s: " drop 5 c-strncmp 0 == if 5 why+! end
                "the word is compiled as at -O2: " tx-append why tx-cstr
            else nt-memory @ tx-int nt-memory @ 1 == if " value has" else " values have" end tx-append " no register, and a place in memory" tx-append end
            ln 47 shl f as int bor why if "slower" else "memory" end nt-note
        end
    end
end

# ---- Loops ---------------------------------------------------------------------

# Why the loop stays as it is: the first reason found.
[*, b:IrBuilder, v:int | why:str] -> [*]
word nt-stays
    nt-word @ 0 == nt-why @ 0 != or if 2drop 2drop ret end
    let b v w wn in
        tx-begin w wn tx-append nt-why tx-string !
        nt-why-at b v nt-of !
    end
end

# What vectors cannot do in the instruction v, which the loop has; w: the size of its elements.
[*, b:IrBuilder, v:int | w:int] -> [*]
word nt-stays-at
    nt-word @ 0 == if 2drop drop ret end
    let b:IrBuilder v w in
        b v
        b.values.data@ v IrValue.[] IrValue.kind@
        let k in
            k 17 >= k 20 <= and if "what it reads or writes here does not lie one element after the other"
            elif k 5 == if "there is no instruction for vectors that multiplies numbers of this size (only 2 bytes)"
            elif k 14 == k 15 == or if "a division"
            elif k 39 == b.values.data@ v IrValue.[] IrValue.k@ 2 <= and if "doubles are added up, and another order of adding gives another result"
            elif k 16 == k 35 == or k 22 >= k 26 <= and or if "a comparison that vectors do not have"
            else "an operation that vectors do not have" end
        end
        nt-stays
    end
end

# Where the loop starts: what it changes was made there (or its test's place).
[*, b:IrBuilder | bi:int] -> [* | place:int]
word nt-loop-at
    let b:IrBuilder bi in
        b.blocks@ bi IrBlock.[] let t:IrBlock in
            b t.cond@ nt-of let end_ in
                t.params.len@ for i in
                    b t.params.data@ i 8 * + @ nt-of let at in
                        at 1 47 shl 1 - band end_ 1 47 shl 1 - band == at end_ < and if at ret end
                    end
                end
                end_
            end
        end
    end
end

# The loop's note, where it starts: done as vectors (rounds at once), or not.
[*, b:IrBuilder, bi:int | rounds:int] -> [*]
word nt-loop
    nt-word @ 0 == if 2drop drop ret end
    let b:IrBuilder bi rounds in
        b bi nt-loop-at let place in
            rounds if
                tx-begin rounds tx-int " rounds at once, in vectors" tx-append
                place "vectors" nt-note
            elif nt-why @ if
                tx-begin "one round after the other: " tx-append nt-why @ tx-cstr
                # (in code copied in, or another line of the loop)
                nt-why-at @ -8 band place -8 band != and-if nt-why-at @ nt-own? end if " (line " tx-append nt-why-at @ 47 shr tx-int ")" tx-append end
                place "vectors" nt-note
            end
        end
        nt-why 0 !
    end
end

# --profile-use: the loop was unrolled.
[*, b:IrBuilder, bi:int | rounds:int] -> [*]
word nt-unrolled
    let b:IrBuilder bi rounds in
        tx-begin rounds tx-int " rounds between two tests of its end: the profile found the program here" tx-append
        b bi nt-loop-at "unrolled" nt-note
    end
end

# The place in the order of the block that bi goes back to (-1: to none).
[*, b:IrBuilder | bi:int] -> [* | at:int]
word ir_back_to
    let b:IrBuilder bi in
        b.blocks@ bi IrBlock.[] let t:IrBlock in
            b.order.len@ for i in
                b.order.data@ i 8 * + @ let to in
                    t.term@ 1 == t.term@ 2 == or t.then_e.target@ to == and if i ret end
                    t.term@ 2 == t.else_e.target@ to == and if i ret end
                    to bi == if -1 ret end
                end
            end
        end
    end
    -1
end

# The inner loops of more than one block, or with a call in them: why they stay.
[* | b:IrBuilder] -> [*]
word nt-loops
    nt-word @ 0 == if drop ret end
    let b:IrBuilder in
        b.order.len@ for i in
            b b.order.data@ i 8 * + @ ir_back_to let from in
                from 0 < if continue end
                # (from here back to there; the latest start before it is the inner loop's)
                0 0 0 0 0 let call branch inner bad mem in
                    i 1 + from - for j in
                        b.order.data@ from j + 8 * + @ let bi in
                            j 0 > if 1 branch! end
                            from j + i < and-if b bi ir_back_to 0 >= end if 1 inner! end
                            b.blocks@ bi IrBlock.[] let t:IrBlock in
                                t.insns.len@ for k in
                                    b.values.data@ t.insns.data@ k 8 * + @ IrValue.[] IrValue.kind@
                                    dup 17 >= over 20 <= and if 1 mem! end
                                    dup 14 == over 15 == or over 22 >= or over 28 <= and bad 0 == and if t.insns.data@ k 8 * + @ 1 + bad! end
                                    dup 30 == over 34 == or swap 36 == or call 0 == and if t.insns.data@ k 8 * + @ 1 + call! end
                                end
                            end
                        end
                    end
                    inner if continue end
                    # (one of a block that is looked at as vectors has its own note)
                    call branch or 0 == and-if bad 0 == mem 0 == or end if continue end
                    nt-why 0 !
                    call if b call 1 - "a call in it" nt-stays
                    elif branch if b b.blocks@ b.order.data@ i 8 * + @ IrBlock.[] IrBlock.cond@ "a branch in it" nt-stays
                    else b bad 1 - 8 nt-stays-at end
                    b b.order.data@ i 8 * + @ 0 nt-loop
                end
            end
        end
    end
end

# ---- Told ----------------------------------------------------------------------

# The two notes' order: by file, line, kind and text.
[*, a:OptNote | b:OptNote] -> [* | order:int]
word nt-order
    let a:OptNote b:OptNote in
        a.place@ b.place@ == if
            a.kind@ b.kind@ strcmp dup if ret end drop
            a.text@ b.text@ c-strcmp ret
        end
        a.place@ 1 47 shl 1 - band b.place@ 1 47 shl 1 - band
        let fa fb in fa fb != if fa fb cmp ret end end
        a.place@ 47 shr b.place@ 47 shr cmp
    end
end

# The note in the list, which is in order, unless it is there.
[*, all:IntVec | n:OptNote] -> [*]
word nt-into
    let all:IntVec n:OptNote in
        0 all.len@ let lo hi in
            while lo hi < do
                lo hi + 2 / let mid in
                    all.data@ mid 8 * + @ as OptNote n nt-order let o in
                        o 0 == if ret end
                        o 0 < if mid 1 + lo! else mid hi! end
                    end
                end
            end
            all n vec-push
            all.data@ lo 8 * + let at in
                at 8 + at all.len@ 1 - lo - 8 * memmove
                at n !
            end
        end
    end
end

# All of them, on stderr, each once.
[*] -> [*]
word nt-tell
    nt-on @ 0 == if ret end
    nt-word 0 !
    IntVec.size c-zalloc let all:IntVec in
        nt-tab StrMap.cap@ for i in
            nt-tab StrMap.keys@ i 8 * + @ if
                nt-tab StrMap.values@ i 8 * + @ as IntVec let v:IntVec in
                    v.len@ for j in all v.data@ j 8 * + @ as OptNote nt-into end
                end
            end
        end
        all.len@ for i in
            all.data@ i 8 * + @ as OptNote let n:OptNote in
                tx-begin n.place@ 1 47 shl 1 - band as File tx-path
                ':' tx-char n.place@ 47 shr tx-int ": " tx-append
                n.kind@ tx-append ": " tx-append n.text@ tx-cstr "\n" tx-append 2 tx-write drop
            end
        end
        all.data@ c-free all c-free
    end
end
