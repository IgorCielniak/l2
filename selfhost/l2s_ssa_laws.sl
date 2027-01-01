# A program's own laws (lang/law.sl) on values: where a word makes a law's left
# side, whatever stood between its words in the source (a `let`, a word put in
# place, a loop), its right side is made.
#
# A law's two sides are words of the program.  Each is built as any word is, up
# to where the laws are looked for, so both the law and the program are in the
# same form.  A value of the left side that is made of nothing but sums and the
# like (no memory, no call) is a rule: that value is the right side's one.

struct LawRule
    field law ValueLaw*     # (l2s_meta.sl)
    field left i32          # a value of law.lb, one of law.rb
    field right i32
end

const VL_INPUTS 16

global vl-rules             # the rules found in them
global vl-rules-n
global vl-rules-cap
global vl-build             # a law's side is being built: nothing after its values
global vl-exact             # an input matches the same input only
var vl-bind 128             # the values the inputs stand for (-1: none yet)
var vl-trail 128            # the inputs that stand for one, in the order they were given it
global vl-bound-n
global vl-turns             # the sums and the like met in this try, and which of them, as bits,
global vl-turned            # are read with their operands the other way round
global vl-block             # where the right side is made: the block, and the place in it
global vl-at
var vl-told-tab StrMap      # the places told: a word is built more than once
global vl-new               # the right side's values made: their numbers, by its own

# Values that depend on their operands alone.
[* | kind:int] -> [* | bool]
word vl-plain?
    let k in k 1 <= or-if k 3 >= k 16 <= and end or-if k 21 >= k 26 <= and end or-if k 35 == end or-if k 39 == end end
end

[* | k:int] -> [* | at:ptr]
inline word vl-bound 8 * vl-bind + end

# The inputs given a value since then have none again.
[* | mark:int] -> [*]
word vl-unbind
    let mark in
        while vl-bound-n @ mark > do
            vl-bound-n vl-bound-n @ 1 - !
            vl-trail vl-bound-n @ 8 * + @ vl-bound -1 !
        end
    end
end

[*, lb:IrBuilder, l:int, b:IrBuilder | v:int] -> [* | bool]
word vl-operands?
    let lb:IrBuilder l b:IrBuilder v in
        lb.values.data@ l IrValue.[] b.values.data@ v IrValue.[] let p:IrValue q:IrValue in
            lb p.a@ b q.a@ vl-match? not if 0 ret end
            lb p.b@ b q.b@ vl-match? not if 0 ret end
            lb p.c@ b q.c@ vl-match? not if 0 ret end
            p.nargs@ for i in lb i p.args@[] b i q.args@[] vl-match? not if 0 ret end end
            1
        end
    end
end

# The value v of b is the left side's value l, its inputs bound.
[*, lb:IrBuilder, l:int, b:IrBuilder | v:int] -> [* | bool]
word vl-match?
    let lb:IrBuilder l b:IrBuilder v in
        l 0 < v 0 < or if l 0 < v 0 < and ret end
        lb.values.data@ l IrValue.[] b.values.data@ v IrValue.[] let p:IrValue q:IrValue in
            p.kind@ 1 == if
                vl-exact @ if q.kind@ 1 == p.k@ q.k@ == and ret end
                p.k@ vl-bound @ let was in
                    was 0 < if
                        p.k@ vl-bound v !
                        vl-trail vl-bound-n @ 8 * + p.k@ !
                        vl-bound-n vl-bound-n @ 1 + !
                        1 ret
                    end
                    was v == if 1 ret end
                    b.values.data@ was IrValue.[] let w:IrValue in
                        w.kind@ 0 == q.kind@ 0 == and w.k@ q.k@ == and ret
                    end
                end
            end
            p.kind@ q.kind@ != p.nargs@ q.nargs@ != or p.label@ q.label@ != or p.scale@ q.scale@ != or
            p.disp@ q.disp@ != or p.vec@ q.vec@ != or if 0 ret end
            # (operands that may change places: which way, this try's bits say)
            p.kind@ 3 == p.kind@ 5 >= p.kind@ 8 <= and or p.kind@ 22 >= p.kind@ 25 <= and or
            p.kind@ 16 == p.k@ 0 >= and p.k@ 9 <= and or if
                1 vl-turns @ shl vl-turns vl-turns @ 1 + ! vl-turned @ band if
                    p.kind@ 16 == if ir_mirror p.k@ 8 * + @ else p.k@ end q.k@ != if 0 ret end
                    lb p.a@ b q.b@ vl-match? and-if lb p.b@ b q.a@ vl-match? end ret
                end
            end
            p.k@ q.k@ == and-if lb l b v vl-operands? end
        end
    end
end

# The value v of b is the left side's value l: the operands that may change
# places are tried each way.
[*, lb:IrBuilder, l:int, b:IrBuilder | v:int] -> [* | bool]
word vl-found?
    0 0
    let lb:IrBuilder l b:IrBuilder v way turns in
        begin
            0 vl-unbind
            vl-turns 0 !
            vl-turned way !
            lb l b v vl-match? if 1 ret end
            # (a try that fails early meets fewer of them)
            vl-turns @ 6 min turns max turns!
            1 way+!
            way 1 turns shl >= if 0 ret end
        again
    end
end

# The right side's value r made in the block t, before its instruction number vl-at.
[*, b:IrBuilder, t:IrBlock, rb:IrBuilder | r:int] -> [* | v:int]
word vl-make
    0 0
    let b:IrBuilder t:IrBlock rb:IrBuilder r v i in
        r 0 < if r ret end
        rb.values.data@ r IrValue.[] IrValue.kind@ 1 == if rb.values.data@ r IrValue.[] IrValue.k@ vl-bound @ ret end
        vl-new @ r 8 * + @ v!
        v if v 1 - ret end
        rb.values.data@ r IrValue.[] let p:IrValue in
            b t rb p.a@ vl-make b t rb p.b@ vl-make b t rb p.c@ vl-make let x y z in
                b p.kind@ x y p.k@ ir_value v!
                b.values.data@ v IrValue.[] let q:IrValue in
                    vl-block @ q.block!
                    p.label@ q.label! p.scale@ q.scale! p.disp@ q.disp! p.vec@ q.vec! p.nargs@ q.nargs!
                end
                b.values.data@ v IrValue.[] z IrValue.c!
                while i p.nargs@ < do
                    b t rb i p.args@[] vl-make let w in b.values.data@ v IrValue.[] let q:IrValue in i w q.args![] end end
                    1 i+!
                end
                p.kind@ 0 != if t vl-at @ v ir_insert_insn vl-at vl-at @ 1 + ! end
            end
        end
        vl-new @ r 8 * + v 1 + !
        v
    end
end

# Whether the value's left and right sides are the same one already.
[*, r:ValueLaw, l:int | v:int] -> [* | bool]
word vl-same?
    let w:ValueLaw l v in
        vl-exact 1 !
        w.lb@ l w.rb@ v vl-found?
        vl-exact 0 !
    end
end

# The inputs a side's value is made of, as bits; -1 when it is not made of
# values alone.
[*, b:IrBuilder | v:int] -> [* | inputs:int]
word vl-inputs
    let b:IrBuilder v in
        v 0 < if 0 ret end
        b.values.data@ v IrValue.[] let p:IrValue in
            p.kind@ vl-plain? not if -1 ret end
            p.kind@ 1 == if p.k@ VL_INPUTS < if 1 p.k@ shl else -1 end ret end
            b p.a@ vl-inputs b p.b@ vl-inputs bor b p.c@ vl-inputs bor
            p.nargs@ for i in b i p.args@[] vl-inputs bor end
        end
    end
end

# What a side leaves at that depth (0: the top), with what it does not touch.
[*, b:IrBuilder | depth:int] -> [* | v:int]
word vl-output
    let b:IrBuilder depth in
        b.blocks@ b.order.data@ @ IrBlock.[] let t:IrBlock in
            depth t.ret_vals.len@ < if t.ret_vals.data@ t.ret_vals.len@ 1 - depth - 8 * + @ ret end
            b t.ret_base@ depth t.ret_vals.len@ - + ir_entry
        end
    end
end

# The side is one block that returns values.
[* | b:IrBuilder] -> [* | bool]
word vl-straight?
    let b:IrBuilder in
        b.order.len@ 1 != if 0 ret end
        b.blocks@ b.order.data@ @ IrBlock.[] let t:IrBlock in t.term@ 3 == t.ret_mem@ 0 == and end
    end
end

# The form of a law's side (0: it takes none).
[* | entry:Entry] -> [* | IrBuilder]
word vl-side
    IrBuilder.size c-zalloc 24 c-zalloc
    let e b ops in
        ssa-dict @ e ssa-name c-dictionary_lookup Word.definition@ let d:Definition in
            d 0 == or-if d.l2s_refused@ end if b c-free ops c-free 0 ret end
            g_ir_pure_keep 0 !
            vl-build 1 !
            ssa-ctx @ d b ops ir_build_word_once
            vl-build 0 !
            not or-if b vl-straight? not end if 0 ret end
            b
        end
    end
end

# The rules in a law: each value it leaves that its left side makes.
[* | law:ValueLaw] -> [*]
word vl-read-law
    let w:ValueLaw in
        w.left@ vl-side dup w.lb! 0 == if ret end
        w.right@ vl-side dup w.rb! 0 == if ret end
        w.lb@ w.rb@ let lb:IrBuilder rb:IrBuilder in
            lb.blocks@ lb.order.data@ @ IrBlock.[] rb.blocks@ rb.order.data@ @ IrBlock.[] let t:IrBlock u:IrBlock in
                # (both leave as many as they take, or as many less)
                t.ret_vals.len@ t.ret_base@ - u.ret_vals.len@ u.ret_base@ - != if ret end
                t.ret_vals.len@ u.ret_vals.len@ max for i in
                    lb i vl-output rb i vl-output let l r in
                        lb.values.data@ l IrValue.[] IrValue.kind@ 1 <= if continue end
                        lb l vl-inputs rb r vl-inputs let ins outs in
                            ins 0 < outs 0 < or outs ins bnot band 0 != or if continue end
                        end
                        w l r vl-same? if continue end
                        vl-rules vl-rules-n vl-rules-cap LawRule.size sr-room
                        vl-rules @ vl-rules-n @ LawRule.[] let n:LawRule in w n.law! l n.left! r n.right! end
                        vl-rules-n vl-rules-n @ 1 + !
                    end
                end
            end
        end
    end
end

# All of them, before the first word is built.
[*] -> [*]
word vl-read
    vl-laws-n @ for i in vl-laws @ i ValueLaw.[] vl-read-law end
end

# The value v of the block is a rule's left side: its right one is made and
# read in its place.
[*, b:IrBuilder, t:IrBlock, v:int | rule:LawRule] -> [* | bool]
word vl-use?
    let b:IrBuilder t:IrBlock v n:LawRule in
        n.law@ let w:ValueLaw in
            w.lb@ n.left@ b v vl-found? not if 0 ret end
            w.rb@ let rb:IrBuilder in
                rb.values.len@ 1 + 8 ir_calloc vl-new swap !
                b t rb n.right@ vl-make
                vl-new @ c-free
                let to in
                    to v == if 0 ret end
                    nt-on @ if b v w.text@ str-text nt-law end
                    b v to ir_substitute
                    b v ir_kill
                end
            end
            1 w.uses+!
            1
        end
    end
end

# The program's laws used in the word's values: until none fits, or the word
# has grown much (a law may make its own left side again).
[*, b:IrBuilder | def:Definition] -> [*]
word ir_laws
    0 0 0
    let b:IrBuilder def:Definition round used oi in
        def.l2s_entry@ lw-rec Def.file@ own-file? not if ret end
        # (a law's own sides stay as they are)
        def.name@ "_law_" drop c-strstr if ret end
        vl-laws-n @ for i in vl-laws @ i ValueLaw.[] 0 ValueLaw.uses! end
        vl-bind 128 255 fill-bytes
        vl-bound-n 0 !
        b.values.len@ 2 * 256 + let most in
            while round 8 < do
                0 used!
                0 oi!
                while oi b.order.len@ < do
                    vl-block b.order.data@ oi 8 * + @ !
                    vl-at 0 !
                    b.blocks@ vl-block @ IrBlock.[] let t:IrBlock in
                        while vl-at @ t.insns.len@ < do
                            t.insns.data@ vl-at @ 8 * + @ let v in
                                vl-rules-n @ for i in
                                    b.values.len@ most > if break end
                                    vl-rules @ i LawRule.[] let n:LawRule in
                                        n.law@ ValueLaw.lb@ IrBuilder.values.data@ n.left@ IrValue.[] IrValue.kind@
                                        b.values.data@ v IrValue.[] IrValue.kind@ == and-if b t v n vl-use? end if
                                            1 used! break
                                        end
                                    end
                                end
                            end
                            vl-at vl-at @ 1 + !
                        end
                    end
                    1 oi+!
                end
                used not if break end
                b ir_changed
                b ir_drop_unused
                b ir_fold_known
                b ir_gvn
                1 round+!
            end
        end
        round if def.name@ vl-tell end
    end
end

# Whether it was told that the law is used in the word (now it is).
[*, name:ptr | law:int] -> [* | bool]
word vl-told?
    let name law in
        vl-told-tab name strmap_get let was in
            was 1 law 63 band shl band if 1 ret end
            vl-told-tab name str_dup was 1 law 63 band shl bor strmap_set
            0
        end
    end
end

# Where a law was used: with --ir-report, and for one that asks for it.
[* | name:ptr] -> [*]
word vl-tell
    let name in
        vl-laws-n @ for i in
            vl-laws @ i ValueLaw.[] let w:ValueLaw in
                w.uses@ 0 == or-if w.show@ g_ir_report @ or not end if continue end
                name i vl-told? if continue end
                tx-begin "note[law-used]: in the values of `" tx-append name tx-cstr "`, " tx-append w.uses@ tx-int
                w.uses@ 1 == if " time: law " else " times: law " end tx-append w.text@ str-text tx-append "\n" tx-append 2 tx-write drop
            end
        end
    end
end
