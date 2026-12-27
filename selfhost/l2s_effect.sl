# Stack effects written above a word: `[dst:ptr src:ptr int -> ptr int]`.
#
#   EFFECT  [ SIDE -> SIDE || SIDE ... ]  R:[ SIDE -> SIDE ]   (or R:?)
#   ITEM    TYPE, NAME:TYPE, and for :asm words a register behind it;
#           `own` or `tmp` before it; a letter is any type, the same letter the
#           same one; (SIDE -> SIDE) is code with that effect, ptr(SIDE -> SIDE)
#           a word's address with it; TYPE|OTHER the value or OTHER in one cell;
#           `...` any number of cells, `n...` as many as the input n says
#
# The last item of a side is the top of the stack.  The effect is kept with the
# word defined next (Def.effect).  What reads an effect (fx-line-from, kf-side,
# asm-decl-read) reads its form as a comment has it, which is made here once:
# `[*, dst:ptr, src:ptr, p1:int] -> [*, :ptr, :int]`.

global ef-pend                  # the effect read for the next definition (0: none)
global ef-now                   # the one being read
global ef-p                     # where, and the text's end
global ef-e
global ef-names                 # an item without a name gets one (p and its number)
global ef-soft                  # 1: an error is not told, 2: there was one
global ef-codes                 # the code in the effect ef-form read
global ef-count                 # the items read, which name those without a name

#ef-more [*] -> [* | flag]
word ef-more ef-p @ ef-e @ < if ef-p @ c@ 0 != else 0 end end

#ef-c [*] -> [* | c]
# The byte there (0 at the end).
word ef-c ef-more if ef-p @ c@ else 0 end end

#ef-skip [*] -> [*]
# Past blanks and comments.
word ef-skip
    while ef-c dup c-space? swap '#' == or do
        ef-c '#' == if while ef-c dup 0 != swap '\n' != and do 1 ef-p+! end
        else 1 ef-p+! end
    end
end

#ef-fail [*, at:ptr, n:int, msg:ptr | msg-len:int] -> [*]
# An error at the text at `at`.
word ef-fail
    ef-soft @ if 2drop 2drop 2 ef-soft! ret end
    let at n m mn in
        cur @ at min
        let from in
            tok-line @
            let line in
                tok @
                while dup at < do dup c@ '\n' == if line 1 + line! end 1 + end drop
                tok-line line !
            end
        end
        tok at ! tok-len n !
        m mn tok-fail
    end
end

#ef-word [*] -> [*, addr:ptr | n:int]
# A word of the effect: up to a blank, a bracket or a comment.
word ef-word
    ef-p @
    while ef-c dup 32 > swap "()[]#," rot byte-in? not and do 1 ef-p+! end
    ef-p @ over -
end

#ef-ends? [*, addr:ptr, n:int, end:ptr | end-n:int] -> [* | flag]
word ef-ends?
    let a n t tn in n tn < if 0 ret end a n + tn - tn t tn s= end
end

#ef-digits? [*, addr:ptr | n:int] -> [* | flag]
word ef-digits?
    let a n in
        n for i in a i + c@ dup '0' < swap '9' > or if 0 ret end end
        n 0 >
    end
end

#ef-letter? [*, addr:ptr | n:int] -> [* | flag]
# One lowercase letter: any type, the same for the same letter.
word ef-letter? 1 == if c@ dup 'a' >= swap 'z' <= and else drop 0 end end

#ef-type-text [*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
# TYPE|OTHER without the `|OTHER`.
word ef-type-text
    2dup '|' index_of_byte
    let i in i 0 > if drop i end end
end

#ef-code [*, mark, mark-n, name | name-n] -> [*]
# `( SIDE -> SIDE )`, read from the bracket on: an item of kind Quot, its
# effect kept with it.
word ef-code
    let m mn na nn in
        ct-tb-n @ 0
        let s from in
            ef-p @ from!
            1 ef-p+!
            ')' ef-sides
            ct-tb s + ct-tb-n @ s - c-copy-n
            let t tn in
                ct-tb-n s !
                GivenCode.size halloc
                let g:GivenCode in
                    m mn ef-mark-out
                    s g.item! t g.text! tn g.text_len!
                    from ef-p @ 1 + from - ef-one-line g.src_len! g.src!
                    ef-now @ Effect.codes@ g.next! ef-now @ g Effect.codes!
                end
            end
        end
        na nn ef-name-out ":" tb-append
    end
end

#ef-one-line [*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
# A copy of the text without its comments, one blank for each run of blanks, none
# inside a bracket but beside an arrow.
word ef-one-line
    ct-tb-n @
    let a n s in
        0
        let i in
            while i n < do
                a i + c@ '#' == if while i n < if a i + c@ '\n' != else 0 end do i 1 + i! end end
                i n < if a i + c@ else 32 end
                dup c-space? if
                    drop ct-tb ct-tb-n @ + 1 - c@
                    let before in
                        before ' ' == before '(' == or if 0
                        else before '[' != a i + n i - fx-trim 2 min "->" s= or end
                        if ' ' tb-byte end
                    end
                else
                    dup ']' == over ')' == or ct-tb-n @ s 2 + >= and if
                        ct-tb ct-tb-n @ + 2 - let end_ in
                            end_ 1 + c@ ' ' == end_ c@ '>' != and if ct-tb-n ct-tb-n @ 1 - ! end
                        end
                    end
                    tb-byte
                end
                i 1 + i!
            end
        end
        ct-tb s + ct-tb-n @ s - c-copy-n
        ct-tb-n s !
    end
end

#ef-mark-out [*, mark | n] -> [*]
word ef-mark-out dup if tb-append ' ' tb-byte else 2drop end end

#ef-name-out [*, name | n] -> [*]
# The item's name, or p and its number (code is found by its name).
word ef-name-out
    dup if tb-append else 2drop '_' tb-byte ef-count @ tb-dec end
end

global ef-lettered      # the letters items with a register have had (a bit each)

#ef-letter-reg [*, letter:int, reg:ptr | n:int] -> [*]
# An item of a letter's type in a register (`:REG`): its name is the letter, for
# an output that is this input left where it is; the letter's next ones have
# others.
word ef-letter-reg
    let l r n in
        1 l 'a' - shl
        let bit in
            ef-lettered @ bit band if 0 0 ef-name-out else l tb-byte end
            ef-lettered ef-lettered @ bit bor !
        end
        r n tb-append
    end
end

#ef-item [*] -> [*]
# An item, written to ct-tb in the comments' form.
word ef-item
    1 ef-count+!
    0 0 0 0 0
    let m mn na nn start in
        ef-p @ start!
        ef-word
        let a n in
            # (own ptr)
            a n "own" s= a n "tmp" s= or if
                a m! n mn! ef-skip ef-p @ start! ef-word n! a!
            end
            n 0 == if
                ef-c '(' == not if
                    ef-p @ 1 "[effect-invalid] expected a type" ef-fail ret
                end
            end
            ef-c '(' == if
                n 0 == a n "ptr" s= or not if
                    a n ":" ef-ends? if
                        a na! n 1 - nn!
                    elif a n ":ptr" ef-ends? if
                        a na! n 4 - nn!
                    else
                        start n "[effect-invalid] an effect in brackets stands behind nothing, NAME: or ptr" ef-fail ret
                    end
                end
                a n "ptr" s= a n ":ptr" ef-ends? or
                m mn na nn ef-code
                if "WordAddr" else "Quot" end tb-append
                ef-c ')' == if 1 ef-p+! end
                ret
            end
            # (`...` and `n...`)
            a n "..." ef-ends? if
                n 3 > if a n 3 - tb-append ' ' tb-byte end "..." tb-append ret
            end
            m mn ef-mark-out
            a n ef-digits? if a n tb-append ret end
            a n ':' index_of_byte
            let c in
                c 0 < if
                    a n ef-type-text ef-letter? if a tb-byte-at ret end
                    ef-names @ if 0 0 ef-name-out end ':' tb-byte a n ef-type-text tb-append ret
                end
                c 0 == c 1 + n == or if start n "[effect-invalid] a name and a type: NAME:TYPE" ef-fail ret end
                a c + 1 + n c - 1 -
                let t tn in
                    t tn ':' index_of_byte
                    let c2 in
                        c2 0 >= if
                            # (NAME:TYPE:REG)
                            ef-now @ 1 Effect.regs!
                            t c2 ef-letter? if t c@ t c2 + tn c2 - ef-letter-reg
                            else a c 1 + tb-append t c2 ef-type-text tb-append t c2 + tn c2 - tb-append end ret
                        end
                        t tn ad-reg -1 != if
                            # (TYPE:REG)
                            ef-now @ 1 Effect.regs!
                            a c ef-letter? if a c@ a c + n c - ef-letter-reg 
                            else 0 0 ef-name-out ':' tb-byte a c ef-type-text tb-append a c + n c - tb-append end ret
                        end
                    end
                    t tn ef-type-text ef-letter? if t tb-byte-at ret end
                    a c tb-append ':' tb-byte t tn ef-type-text tb-append
                end
            end
        end
    end
end

#tb-byte-at [* | addr] -> [*]
word tb-byte-at c@ tb-byte end

#ef-side [* | close:int] -> [* | end]
# Items up to what ends the side: 1 the `->`, 2 a `||`, 3 the closing bracket.
word ef-side
    let close in
        "[*" tb-append
        begin
            ef-skip
            ef-c
            let c in
                c 0 == if
                    ef-p @ 1 - 1 "[effect-invalid] the effect has no closing bracket" ef-fail 3 ret
                end
                c close == if ']' tb-byte 3 ret end
                ef-p @ ef-e @ 1 - < if
                    ef-p @ 2 "->" s= if 2 ef-p+! ']' tb-byte 1 ret end
                    ef-p @ 2 "||" s= if 2 ef-p+! ']' tb-byte 2 ret end
                end
                c '*' == c '|' == or c ',' == or if
                    ef-p @ 1 "[effect-invalid] an effect above a word has only types, a blank between them: [int int -> int]" ef-fail 3 ret
                end
                c ']' == c ')' == or c '[' == or if
                    ef-p @ 1 "[effect-invalid] an unexpected bracket in the effect" ef-fail 3 ret
                end
            end
            ", " tb-append ef-item
        again
    end
end

#ef-sides [* | close:int] -> [*]
# SIDE -> SIDE || SIDE ..., up to the bracket that closes them.
word ef-sides
    let close in
        close ef-side 1 != if
            ef-p @ 1 "[effect-invalid] expected -> between what the word takes and what it leaves" ef-fail ret
        end
        " -> " tb-append
        while close ef-side dup 2 == do drop " || " tb-append end
        1 == if ef-p @ 2 - 2 "[effect-invalid] a second -> in the effect" ef-fail end
    end
end

#ef-starts? [*] -> [* | flag]
# The `[` at the token is an effect's and not a list's (`[ 1 2 3 ] arr_sum` in
# the REPL and in eval): there is a `->` in it, or a comment's `*`.
word ef-starts?
    tok @ 1 + src-end @ 0
    let p stop depth in
        p stop < if p c@ '*' == if 1 ret end end
        while p stop < do
            p c@
            let c in
                c '#' == if while p stop < if p c@ '\n' != else 0 end do p 1 + p! end end
                c '"' == if 0 ret end
                c '(' == c '[' == or if depth 1 + depth! end
                c ')' == c ']' == or if depth 1 - depth! end
                depth 0 < if 0 ret end
                c '-' == p 1 + c@ '>' == and if 1 ret end
                p 1 + p!
            end
        end
        0
    end
end

#ef-token? [*] -> [* | flag]
# The token is an effect as a whole: compile-time code gave it, for a
# definition whose tokens follow.
word ef-token? tok-len @ 2 > if tok @ c@ '[' == tok @ tok-len @ + 1 - c@ ']' == and else 0 end end

#ef-no-code? [*, from:ptr | to:ptr] -> [* | flag]
# `{ }` is next.
word ef-no-code?
    let p to in
        while p to < if p c@ c-space? else 0 end do p 1 + p! end
        p to < if p c@ '{' == else 0 end not if 0 ret end
        p 1 + p!
        while p to < if p c@ c-space? else 0 end do p 1 + p! end
        p to < if p c@ '}' == else 0 end
    end
end

#ef-bare-asm? [*] -> [* | flag]
# After the effect stands an :asm word with nothing in its body, whose operands
# are then the effect's cells.
word ef-bare-asm?
    ef-p @
    let back in
        8 for
            ef-skip ef-word
            let a n in
                n 0 == if back ef-p! 0 ret end
                a n ":asm" s= if
                    ef-skip ef-word 2drop
                    ef-p @ ef-e @ ef-no-code? back ef-p! ret
                end
            end
        end
        back ef-p!
        0
    end
end

#ef-cells-kept? [* | effect:Effect] -> [* | flag]
# Each output has the name of an input: with no code they are its operands. (Another
# name says only what the cells are now.)
word ef-cells-kept?
    let e:Effect in
        fx-clear e.form@ e.form_len@ 0 fx-line-from drop
        fx-out @ 0 max 60 min for j in
            fx-outa @ fx-outn @ j mz-item-name let a n in
                0
                fx-in @ 0 max 60 min for i in fx-ina @ fx-inn @ i mz-item-name a n s= bor end
                n 0 > and not if fx-clear 0 ret end
            end
        end
        fx-clear
        1
    end
end

#compile-effect [*] -> [*]
# The effect that starts at the token `[`, or is the token, for the definition after it.
word compile-effect
    0 ef-names! effect-read
    # (operands of an :asm word have names)
    ef-pend @ if
        ef-pend @ Effect.regs@
        let regs in
            regs ef-bare-asm? or if
                1 ef-names! 0 ef-pend! effect-read
                ef-pend @ if ef-pend @ regs if 1 else ef-pend @ ef-cells-kept? end Effect.regs! end
            end
        end
    end
end

#ef-no-word? [*, keyword:ptr | n:int] -> [* | flag]
# What the keyword starts is no word that an effect can stand above.
word ef-no-word?
    match
        ["import" | "const" | "kind" | "type" | "extern" | "flags" | "callback" | "cimport" | "struct" | "cstruct" | "cunion" | "embed" | "macro" | "["] => 1
        [_] => 0
    end
end

#ef-alone [*] -> [*]
# An error when an effect is followed by something else than a word.
word ef-alone
    ef-pend @
    let e:Effect in
        e 0 == if ret end
        0 ef-pend!
        "error" "effect-invalid" "the effect stands above no word: the next line starts its definition" e ef-place dg-render
        dg-errs dg-errs @ 1 + !
    end
end

#ef-form [*, text:ptr | n:int] -> [*, form:ptr | n:int]
# The form of an effect in a text (0 0: it is none).
word ef-form
    ef-now @ Effect.size ct-alloc dup Effect.size 0 fill-bytes ef-now!
    ct-tb-n @
    let a n now s in
        a ef-p! a n + ef-e! 0 ef-count! 0 ef-names! 1 ef-soft!
        ef-skip
        ef-c '[' == if
            1 ef-p+! ']' ef-sides
            ef-c ']' == if 1 ef-p+! else 2 ef-soft! end
            ef-p @ ef-skip
            ef-p @ ef-e @ 2 - <= if ef-p @ 2 "R:" s= else 0 end if
                drop
                2 ef-p+! ef-skip
                "  R: " tb-append
                ef-c '?' == if '?' tb-byte 1 ef-p+! elif ef-c '[' == if 1 ef-p+! ']' ef-sides 1 ef-p+! else 2 ef-soft! end
            else ef-p! end
        else 2 ef-soft! end
        ef-soft @ 0 ef-soft!
        ef-now @ Effect.codes@
        let codes:GivenCode in
            now ef-now!
            # (their items by where they are in the form)
            codes ef-codes!
            while codes do codes.item@ s - codes.item! codes.next@ codes! end
        end
        1 == if ct-tb s + ct-tb-n @ s - c-copy-n else 0 0 end
        ct-tb-n s !
    end
end

#rp-past-effect [*, text:ptr | n:int] -> [*, text:ptr | n:int]
# An input of the REPL without the effect above its word (and the comments between).
word rp-past-effect
    2dup rp-trim
    let a n t m in
        m if t c@ '[' == else 0 end if
            t m ef-form nip if
                ef-p @ a n + over -
                let p left in
                    begin
                        p left rp-trim m! t!
                        m if t c@ '#' == else 0 end not if p left ret end
                        t m '\n' index_of_byte
                        dup 0 < if drop "" ret end
                        1 + t + p! a n + p - left!
                    again
                end
            end
        end
        a n
    end
end

#rp-open-bracket? [*, text:ptr | n:int] -> [* | flag]
# An input of the REPL starts with a `[` that is not closed yet.
word rp-open-bracket?
    rp-trim 0 0
    let a n i depth in
        n if a c@ '[' == else 0 end not if 0 ret end
        while i n < do
            a i + c@
            let c in
                c '#' == if while i n < if a i + c@ '\n' != else 0 end do i 1 + i! end end
                c '"' == if 0 ret end
                c '[' == if depth 1 + depth! end
                c ']' == if depth 1 - depth! depth 0 == if 0 ret end end
            end
            i 1 + i!
        end
        1
    end
end

#ef-above [*, file:File | at:ptr] -> [* | start:ptr]
# Where the effect above the definition on the line of `at` starts (0: there is
# none); lines of modifiers may be between them.
word ef-above
    let f:File at in
        f.start@ at cm-line-start 0 0
        let ls last tries in
            while ls f.start@ > tries 80 < and do
                ls 1 - f.start@ over cm-line-start tries 1 + tries!
                let e s in
                    s ls!
                    s e s - 2dup '#' index_of_byte dup 0 < if drop else nip end trim
                    let a n in
                        n if
                            last 0 == if
                                a n + 1 - c@ dup ']' == swap '?' == or if a n + last!
                                elif a n fx-modifiers? not if 0 ret end
                            end
                            last a c@ '[' == and if
                                # (one that ends where that line does)
                                a last over - ef-form nip if a else 0 end ret
                            end
                        end
                    end
                end
            end
        end
        0
    end
end

#ef-operands [* | entry:Entry] -> [*]
# The registers in the effect above an :asm word: its operands' declaration.
word ef-operands
    lw-rec Def.effect@
    let e:Effect in
        e if e.regs@ else 0 end not if ret end
        cur @ src-end @ lineno @
        let c s l in
            cur e.form@ 1 + ! src-end e.form@ e.form_len@ + ! lineno e.line@ !
            asm-decl-read
            cur c ! src-end s ! lineno l !
        end
    end
end

#effect-read [*] -> [*]
word effect-read
    ef-pend @ if "[effect-invalid] two effects above one word" tok-fail ret end
    Effect.size halloc dup Effect.size 0 fill-bytes ef-now!
    tok @ 1 + ef-p! ef-token? if tok @ tok-len @ + else src-end @ end ef-e! 0 ef-count! 0 ef-lettered!
    tok @ ct-tb-n @ lineno @
    let from s line in
        ']' ef-sides
        ef-c ']' == not if ct-tb-n s ! ret end
        1 ef-p+!
        ef-p @
        ef-skip
        let q in
            ef-p @ 2 + ef-e @ <= if ef-p @ 2 "R:" s= else 0 end if
                2 ef-p+! ef-skip
                "  R: " tb-append
                ef-c '?' == if 1 ef-p+! '?' tb-byte
                elif ef-c '[' == if
                    1 ef-p+! ']' ef-sides 1 ef-p+!
                else
                    ef-p @ 1 "[effect-invalid] R: is followed by the return stack's effect in brackets, or by ?" ef-fail ret
                end
            else q ef-p! end
        end
        ef-now @
        let e:Effect in
            ct-tb s + ct-tb-n @ s - c-copy-n e.form_len! e.form!
            e.codes@
            let g:GivenCode in while g do g.item@ s - g.item! g.next@ g! end end
            from e.text! ef-p @ from - e.text_len! tok-line @ e.line! file @ e.file!
            ct-tb-n s !
            fx-clear e.form@ e.form_len@ 0 fx-line-from drop fx-in @ 0 max e.needs! fx-clear
            e.regs@ 0 == ef-names @ or if ef-token? not else 0 end if
                from while dup ef-p @ < do dup c@ '\n' == if lineno lineno @ 1 + ! end 1 + end drop
                cur ef-p @ !
            end
            e ef-pend!
        end
    end
end

#ef-read [* | entry:Entry] -> [*]
# fx-read for a word with an effect above it.
word ef-read
    lw-rec dup Def.file@
    let r:Def f in
        fx-clear
        kd-file f !
        r.effect@ let e:Effect in
            e.form@ e.form_len@ 0 fx-line-from drop
        end
    end
end

#ef-code-of [*, entry:Entry | item:ptr] -> [* | code:GivenCode]
# The effect of the code that is the entry's item at that place of its
# effect's form (0: none is given).
word ef-code-of
    let e:Entry at in
        # (what compile-time code gave the word goes before what it wrote above it)
        e.name@ e.name_len@ ks-find
        dup if dup GivenEffect.text@ swap GivenEffect.codes@ else
            drop e lw-rec Def.effect@
            dup if dup Effect.form@ swap Effect.codes@ else 0 end
        end
        let form g:GivenCode in
            while g do
                form g.item@ + dup at <= swap 64 + at > and if
                    # (the item starts there, its mark before its name)
                    g ret
                end
                g.next@ g!
            end
        end
        0
    end
end

#ef-coded? [* | entry:Entry] -> [* | flag]
# The code in the word's effect says what it takes and leaves there, not in a
# comment.
word ef-coded?
    let e:Entry in
        e lw-rec Def.effect@ if 1 ret end
        e.name@ e.name_len@ ks-find dup if GivenEffect.codes@ 0 != end
    end
end

#ef-tb-unknown [*, name | n] -> [*]
# "'value' is no type ...", for a type of an effect there is none of.
word ef-tb-unknown
    let a n in
        # (what a `(int -> int)` is, a struct of the library)
        a n "Quot" s= if "code in an effect, (int -> int), is a quotation: import quot.sl" tb-append ret end
        '\'' tb-byte a n tb-append "' is no type" tb-append
        a n kd-tb-near
        a n for i in a i + c@ ':' == if drop ret end end drop
        " (a name needs one: " tb-append a n tb-append ":int)" tb-append
    end
end

# The files with `no-effects`.
struct QuietFile
    field file File*
    field next QuietFile*
end

global ef-quiets

#ef-quiet-add [* | file:File] -> [*]
word ef-quiet-add
    QuietFile.size halloc
    let f q:QuietFile in f q.file! ef-quiets @ q.next! q ef-quiets! end
end

#ef-quiet? [* | file:File] -> [* | flag]
word ef-quiet?
    ef-quiets @
    let f q:QuietFile in
        while q do q.file@ f == if 1 ret end q.next@ q! end
        0
    end
end

global ef-miss                  # -W effect-missing (1), --no-effects (2)

#ef-types-known [*] -> [*]
# The types in the effects of the program's own words that no check has read (an
# :asm word that nobody calls): one that there is not is an error too.
word ef-types-known
    kd-off @ kf-tab @ 0 == or if ret end
    kf-tabn @ nwords @ min for i in
        kf-tab @ i 8 * + @ 0 == if
            dict i Entry.[] let e:Entry in
                e lw-rec let r:Def in
                    r.effect@ if r.file@ own-file? else 0 end if e kf-of drop end
                end
            end
        end
    end
end

#ef-missing [*] -> [*]
# The words of the program's own files without an effect: a warning a file.
word ef-missing
    ef-miss @ 1 != if ret end
    nfiles @ for i in
        i files entry
        let f:File in
            f own-file? if f ef-quiet? not else 0 end if f ef-missing-in end
        end
    end
end

#ef-missing-in [* | file:File] -> [*]
word ef-missing-in
    0 0
    let f n first:Entry in
        nwords @ for i in
            dict i Entry.[]
            let e:Entry in
                e lw-rec
                let r:Def in
                    r.file@ f == r.intext@ and e.kind@ dup 0 == swap dup 1 == swap 2 == or or and
                    if e.name@ e.name_len@ "main" s= not else 0 end if
                        e fx-read
                        fx-ok @ not if
                            first 0 == if e first! end
                            n 1 + n!
                        end
                    end
                end
            end
        end
        n if
            lint-s ct-tb-n @ !
            n 1 == if
                "'" tb-append first.name@ first.name_len@ tb-append "' has no effect above it" tb-append
            else
                n tb-dec " words have no effect above them, the first is '" tb-append first.name@ first.name_len@ tb-append "'" tb-append
            end
            "effect-missing" lint-s @ tb-take str-text
            first lw-rec let r:Def in r.file@ r.line@ r lw-col end 4 lint-report
        end
    end
end

#ef-place [* | effect:Effect] -> [*, path, path-n, line:int, column:int | length:int]
word ef-place
    let e:Effect in
        e.file@ dup if file-abs-path str-text else 0 end
        e.line@ e.text@ col-of
        e.text@ e.text_len@ '\n' index_of_byte dup 0 < if drop e.text_len@ end
    end
end

#ef-wrong [*, entry:Entry, message | n] -> [*]
# An error at the effect above the word: its code does something else.  In the
# standard library a warning: the program gave a word it calls another effect.
word ef-wrong
    let e:Entry m mn in
        e lw-rec
        let r:Def in
            r.file@ quiet-file? if ret end
            r.file@ own-file? opt-werror @ or let own in
                own if "error" else "warning" end "effect-wrong" m mn r.effect@ ef-place dg-render
                # (as a warning of --Werror: a program.checked handler may still change the body)
                own if chk-errs else dg-warns end dup @ 1 + !
            end
        end
    end
end

#ef-tb-cells [* | n:int] -> [*]
# "2 cells".
word ef-tb-cells dup tb-dec 1 == if " cell" else " cells" end tb-append end
