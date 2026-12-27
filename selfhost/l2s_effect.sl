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
word ef-more ef-p @ ef-e @ < if ef-p @ u8@ 0 != else 0 end end

#ef-c [*] -> [* | c]
# The byte there (0 at the end).
word ef-c ef-more if ef-p @ u8@ else 0 end end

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
                while dup at < do dup u8@ '\n' == if line 1 + line! end 1 + end drop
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
        n for i in a i + u8@ dup '0' < swap '9' > or if 0 ret end end
        n 0 >
    end
end

#ef-letter? [*, addr:ptr | n:int] -> [* | flag]
# One lowercase letter: any type, the same for the same letter.
word ef-letter? 1 == if u8@ dup 'a' >= swap 'z' <= and else drop 0 end end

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
                a i + u8@ '#' == if while i n < if a i + u8@ '\n' != else 0 end do i 1 + i! end end
                i n < if a i + u8@ else 32 end
                dup c-space? if
                    drop ct-tb ct-tb-n @ + 1 - u8@
                    let before in
                        before ' ' == before '(' == or if 0
                        else before '[' != a i + n i - fx-trim 2 min "->" s= or end
                        if ' ' tb-byte end
                    end
                else
                    dup ']' == over ')' == or ct-tb-n @ s 2 + >= and if
                        ct-tb ct-tb-n @ + 2 - let end_ in
                            end_ 1 + u8@ ' ' == end_ u8@ '>' != and if ct-tb-n ct-tb-n @ 1 - ! end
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
# others with the letter at the end (`_2a`; see kf-letter).
word ef-letter-reg
    let l r n in
        1 l 'a' - shl
        let bit in
            ef-lettered @ bit band if 0 0 ef-name-out end l tb-byte
            ef-lettered ef-lettered @ bit bor !
        end
        r n tb-append
    end
end

#ef-held [*] -> [* | end:ptr]
# Where the bracket at ef-p ends when it holds types and no `->`: `(float)` of
# `ptr(float)` (0: it holds an effect, or does not end).
word ef-held
    ef-p @ 0
    let p open in
        while p ef-e @ < do
            p u8@
            match
                ['('] => open 1 + open!
                [')'] => open 1 - open! open 0 == if p 1 + ret end
                ['-'] => open 1 == p 1 + u8@ '>' == and if 0 ret end
                ['['] => 0 ret
                [']'] => 0 ret
                [_] =>
            end
            p 1 + p!
        end
        0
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
                n if a n + 1 - u8@ ':' != else 0 end if
                    ef-held dup if
                        dup start - start swap
                        "[effect-invalid] the type of what a ptr or a container holds cannot be written yet: leave out the brackets" ef-fail
                        ef-p! ret
                    end drop
                end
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
                            t c2 ef-letter? if t u8@ t c2 + tn c2 - ef-letter-reg
                            else a c 1 + tb-append t c2 ef-type-text tb-append t c2 + tn c2 - tb-append end ret
                        end
                        t tn ad-reg -1 != if
                            # (TYPE:REG)
                            ef-now @ 1 Effect.regs!
                            a c ef-letter? if a u8@ a c + n c - ef-letter-reg 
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
word tb-byte-at u8@ tb-byte end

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
        p stop < if p u8@ '*' == if 1 ret end end
        while p stop < do
            p u8@
            let c in
                c '#' == if while p stop < if p u8@ '\n' != else 0 end do p 1 + p! end end
                c '"' == if 0 ret end
                c '(' == c '[' == or if depth 1 + depth! end
                c ')' == c ']' == or if depth 1 - depth! end
                depth 0 < if 0 ret end
                c '-' == p 1 + u8@ '>' == and if 1 ret end
                p 1 + p!
            end
        end
        0
    end
end

#ef-token? [*] -> [* | flag]
# The token is an effect as a whole: compile-time code gave it, for a
# definition whose tokens follow.
word ef-token? tok-len @ 2 > if tok @ u8@ '[' == tok @ tok-len @ + 1 - u8@ ']' == and else 0 end end

#ef-no-code? [*, from:ptr | to:ptr] -> [* | flag]
# `{ }` is next.
word ef-no-code?
    let p to in
        while p to < if p u8@ c-space? else 0 end do p 1 + p! end
        p to < if p u8@ '{' == else 0 end not if 0 ret end
        p 1 + p!
        while p to < if p u8@ c-space? else 0 end do p 1 + p! end
        p to < if p u8@ '}' == else 0 end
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
        m if t u8@ '[' == else 0 end if
            t m ef-form nip if
                ef-p @ a n + over -
                let p left in
                    begin
                        p left rp-trim m! t!
                        m if t u8@ '#' == else 0 end not if p left ret end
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
        n if a u8@ '[' == else 0 end not if 0 ret end
        while i n < do
            a i + u8@
            let c in
                c '#' == if while i n < if a i + u8@ '\n' != else 0 end do i 1 + i! end end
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
                                a n + 1 - u8@ dup ']' == swap '?' == or if a n + last!
                                elif a n fx-modifiers? not if 0 ret end
                            end
                            last a u8@ '[' == and if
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
                from while dup ef-p @ < do dup u8@ '\n' == if lineno lineno @ 1 + ! end 1 + end drop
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
        a n for i in a i + u8@ ':' == if drop ret end end drop
        # (NAME:TYPE: it has a name)
        a 1 - while dup 1 - 1 ef-digits? do 1 - end 1 - u8@ dup '_' == swap ' ' == or not if ret end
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

#ef-written? [* | entry:Entry] -> [* | flag]
# The definition is written there with `word` or `:asm`: not one that a const,
# a make or a copy of another word gives.
word ef-written?
    let e:Entry in
        e lw-rec Def.at@
        let p in
            p 0 == if 0 ret end
            p 4 "word" s= p 4 ":asm" s= or p 4 + u8@ c-space? and not if 0 ret end
            p 4 + p!
            while p u8@ c-space? do p 1 + p! end
            # (in the text read a private name has its file's prefix)
            e.name@ e.name_len@
            let a n in p n a n s= p n + u8@ dup c-space? swap 0 == or and end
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
                    if e.name@ e.name_len@ "main" s= not else 0 end if e ef-written? else 0 end if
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
                "'" tb-append first.name@ first.name_len@ fx-source-name tb-append "' has no effect above it" tb-append
            else
                n tb-dec " words have no effect above them, the first is '" tb-append first.name@ first.name_len@ fx-source-name tb-append "'" tb-append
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

# An error of an effect, kept until all are known: they are told in the order of
# the definitions.
struct EffectError
    field entry Entry*
    field msg ptr
    field msg_len int
    field side int
    field next EffectError*
end

global ef-later             # 1: ef-wrong keeps them
global ef-errors

#ef-wrong [*, entry:Entry, message, n | side:int] -> [*]
# An error at the effect above the word: its code does something else (side: 1
# in what it takes, 2 in what it leaves, 0 in either).
word ef-wrong
    ef-later @ not if ef-tell ret end
    EffectError.size halloc
    let e:Entry m mn side r:EffectError in
        e r.entry! m r.msg! mn r.msg_len! side r.side! ef-errors @ r.next! r ef-errors!
    end
end

#ef-errors-after [* | entry:Entry] -> [* | next:Entry]
# The first definition after that one with errors kept (0: none).
word ef-errors-after
    0 ef-errors @
    let last best r:EffectError in
        while r do
            r.entry@ last > best 0 == r.entry@ best < or and if r.entry@ best! end
            r.next@ r!
        end
        best
    end
end

#ef-tell-of [* | entry:Entry] -> [*]
# The errors kept of the definition.
word ef-tell-of
    ef-errors @
    let e r:EffectError in
        while r do
            r.entry@ e == if e r.msg@ r.msg_len@ r.side@ ef-tell end
            r.next@ r!
        end
    end
end

#ef-tell [*, entry:Entry, message, n | side:int] -> [*]
# In the standard library a warning: the program gave a word it calls another
# effect.
word ef-tell
    let e:Entry m mn side in
        e lw-rec
        let r:Def in
            r.file@ quiet-file? if ret end
            r.file@ own-file? opt-werror @ or let own in
                own if "error" else "warning" end "effect-wrong" m mn
                r.effect@ dup side if side ef-side-text else ef-first-line end ef-place-at
                let f l c n in f file-abs-path str-text l c n end dg-render
                # (as a warning of --Werror: a program.checked handler may still change the body)
                own if chk-errs else dg-warns end dup @ 1 + !
            end
        end
    end
end

#ef-first-line [* | effect:Effect] -> [*, at:ptr | n:int]
word ef-first-line
    let e:Effect in e.text@ dup e.text_len@ '\n' index_of_byte dup 0 < if drop e.text_len@ end end
end

#ef-place-at [*, effect:Effect, at:ptr | n:int] -> [*, file:File, line:int, column:int | length:int]
# The place of a part of the effect's text.
word ef-place-at
    let e:Effect at n in
        e.file@ e.line@ e.text@ while dup at < do dup u8@ '\n' == if swap 1 + swap end 1 + end drop
        at col-of n
    end
end

#ef-next-item [*, p:ptr | stop:ptr] -> [*, start:ptr, end:ptr | kind:int]
# The next part of an effect's text: 1 an item, 2 a `->` or a `||`, 3 its end.
word ef-next-item
    let p stop in
        begin
            while p stop < if p u8@ c-space? else 0 end do p 1 + p! end
            p stop < if p u8@ '#' == else 0 end not if break end
            while p stop < if p u8@ '\n' != else 0 end do p 1 + p! end
        again
        p stop >= if p p 3 ret end
        p u8@ ']' == if p p 3 ret end
        stop p - 1 > if p 2 "->" s= p 2 "||" s= or else 0 end if p dup 2 + 2 ret end
        p 0
        let q depth in
            while q stop < do
                q u8@ let c in
                    c '(' == if depth 1 + depth! end
                    c ')' == if depth 1 - depth! end
                    depth 0 <= c c-space? c ']' == or and if break end
                end
                q 1 + q!
            end
            # (own ptr)
            p q p - 2dup "own" s= -rot "tmp" s= or if q stop ef-next-item 1 == if 1 ret end 2drop end
            p q 1
        end
    end
end

#ef-side-text [*, effect:Effect | side:int] -> [*, at:ptr | n:int]
# What the effect's text has before its `->` (1) or after it (2); the arrow
# itself when that is nothing.
word ef-side-text
    let e:Effect side in
        e.text@ 1 + e.text@ e.text_len@ + 0 0 0 1
        let p stop from to arrow now in
            begin
                p stop ef-next-item let a b k in
                    k 3 == if break end
                    k 2 == if
                        arrow not if a arrow! end
                        now 1 + now!
                    elif now side == side 2 == now 2 > and or if
                        from not if a from! end
                        b to!
                    end
                    b p!
                end
            again
            from if from to from - else arrow 2 end
        end
    end
end

#ef-item-text [*, effect:Effect | number:int] -> [*, at:ptr | n:int]
# The type of the item with that number in the effect's text, from 0.
word ef-item-text
    let e:Effect k in
        e.text@ 1 + e.text@ e.text_len@ +
        let p stop in
            begin
                p stop ef-next-item let a b what in
                    what 3 == if break end
                    what 1 == if
                        k 0 == if
                            a b a - 2dup ':' index_of_byte let c in
                                c 0 > if 2dup '(' index_of_byte dup 0 < swap c > or else 0 end if
                                    c 1 + - swap c 1 + + swap
                                    # (TYPE:REG)
                                    2dup ad-reg -1 != if 2drop a b a - end
                                end
                            end
                            ret
                        end
                        k 1 - k!
                    end
                    b p!
                end
            again
            e ef-first-line
        end
    end
end

#ef-word-in [*, a:ptr, n:int, word:ptr | word-n:int] -> [* | at:int]
# Where the word stands in the text, with no letter beside it (-1: nowhere).
word ef-word-in
    let a n w wn in
        wn 0 > if
            n wn - 1 + 0 max for i in
                a i + wn w wn s= if
                    i if a i + 1 - u8@ " :[(" rot byte-in? else 1 end
                    i wn + n < if a i + wn + u8@ dup 32 <= swap ":|])" rot byte-in? or else 1 end and if i ret end
                end
            end
        end
        -1
    end
end

#ef-type-place [*, entry:Entry, at:ptr | n:int] -> [*, file:File, line:int, column:int | length:int]
# The place in the effect above the word of a type its form has at `at`.
word ef-type-place
    let w:Entry at n in
        w lw-rec Def.effect@
        let e:Effect in
            at e.form@ < at e.form@ e.form_len@ + >= or if e e.text@ e.text_len@
            else e e -1 at e.form@ - for i in e.form@ i + u8@ ',' == if 1 + end end ef-item-text end
            let a an in
                # (the type alone, where it is written as it is)
                a an at n ef-word-in let k in
                    k 0 >= if a k + n elif a e.text@ == if e ef-first-line else a an end
                end
            end
            ef-place-at
        end
    end
end

# What a word whose effect says another number of cells leaves, by the walk of
# the kinds, which comes before the count is compared.
global ef-left-of           # the word
global ef-left-n            # how many cells
global ef-left-text         # their types (a string)

#ef-left-types [*, entry:Entry | cells:int] -> [*, types:ptr | n:int]
# The types of what it leaves (none: they are not known).
word ef-left-types
    ef-left-n @ == swap ef-left-of @ == and if ef-left-text @ str-text else "" end
end

#ef-tb-cells [* | n:int] -> [*]
# "2 cells".
word ef-tb-cells dup tb-dec 1 == if " cell" else " cells" end tb-append end
