# tools/lev/motions - the motions (a part of tools/lev/main.sl).

# Whether the line has only spaces and tabs before pos.
[* | pos:int] -> [* | bool]
word in-indent? dup line-of first-nonblank <= end

# Whether the line has only spaces and tabs from pos on.
[* | pos:int] -> [* | bool]
word blank-after?
    dup line-of lend over - slice
    let a n in a n trim nip 0 == a n str_free end
end

# The operator waiting on the text from the cursor to pos.  As in vim, a
# motion that is not inclusive and ends at a line's start ends at the line
# before, and is lines when it began in an indentation; d of parts of
# several lines that leaves only spaces of them is lines too.
[* | pos:int] -> [*]
word op-over
    g_mkind @ over cpos min 2 pick cpos max
    let to kind s e in
        kind MK_LINE == s line-of e line-of == or if cpos to kind apply-op ret end
        kind MK_EXCL == and-if e line-of lstart e == end if
            e 1 - e!
            s in-indent? if s e MK_LINE apply-op ret end
            # (an empty line at the end: there is no character to be taken with it)
            e line-of lstart e == if MK_EXCL else e line-of last-char e! MK_INCL end kind!
        end
        g_op @ 100 == and-if s in-indent? and-if kind MK_INCL == if e next-char else e end blank-after? end end if MK_LINE kind! end
        # (nothing: only c has something to do)
        s e == kind MK_EXCL == and g_op @ 99 != and if reset-op 0 g_jump! ret end
        s e kind apply-op
    end
end

# Where a motion went: the operator waiting acts up to there, or the
# cursor moves there.  -1: nowhere (the command is cancelled); -2: the
# motion waits for more (a character, the command line).
[* | pos:int] -> [*]
word motion-finish
    dup -2 == if drop ret end
    dup 0 < if drop reset-op -1 g_tstart! 0 g_jump! 1 g_failed! ret end
    g_tstart @ 0 >= if g_tstart @ -1 g_tstart! 0 g_jump! tobj-finish ret end
    g_op @ if 0 g_jump! op-over ret end
    g_jump @ if jump-push 0 g_jump! end
    cpos!
    g_mode @ M_NORMAL == if clamp-normal end
    g_keepwant @ not if set-want end
    0 g_count!
end

# A motion that moves by a step (h j k l w b e): where it went, a failure
# (a macro stops) when that is where the cursor is.
[* | pos:int] -> [* | pos:int]
word mfail?
    dup cpos == g_op @ 0 == and if 1 g_failed! end
end

# Runs a motion's quotation (the operator's count and the motion's
# multiplied).
[* | q:Quot] -> [*]
word run-motion
    g_op @ if g_opcount @ g_count @ or if g_count g_opcount @ 1 max g_count @ 1 max * ! end end
    g_mkind MK_EXCL ! 0 g_keepwant! 0 g_want_end! -1 g_tstart!
    qcall
    motion-finish
end

# A text object from start to pos: the operator's range, or visual mode's
# selection.
[*, pos:int | start:int] -> [*]
word tobj-finish
    let p st in
        g_op @ if st p g_mkind @ apply-op ret end
        visual? not if reset-op ret end
        g_mkind @ MK_LINE == if g_mode M_VLINE ! end
        g_vanchor @ st tb_mark_set
        g_mkind @ MK_EXCL == p st > and if
            # (the last byte of the last character)
            p 1 -
            while dup st > and-if dup ctb swap tb_byte 192 band 128 == end do 1 - end
            cpos!
        else
            p cpos!
        end
        0 g_count!
    end
end

# The end of the run of one class at p (a word, or the spaces between two).
[*, addr:ptr, len:int | p:int] -> [* | e:int]
word run-end
    dup let a n e p in
        while e n < and-if a e cls-at a p cls-at == a e brk-at? not and end do 1 e+! end
        e
    end
end

# iw (0) and aw (1): the word at the cursor (a run of spaces is one too),
# with the spaces after it (or before it, when none follow; those at the
# cursor with the word after them).  With a count so many of them, to the
# line's end at most.
[* | around:int] -> [* | pos:int]
word tobj-word
    near-text
    let ar a n p in
        p n >= if a n str_free 0 g_big! -1 ret end
        a p cls-at p a n p run-end 0
        let c st e spaced in
            while st 0 > and-if a st 1 - cls-at c == a st 1 - brk-at? not and end do -1 st+! end
            count1 for i in
                i if a n e run-end e! end
                ar if
                    a n e run-end
                    let e2 in
                        c 0 == if e2 e!
                        else e n < and-if a e + u8@ is? [32 | 9] end spaced! spaced if e2 e! end end
                    end
                end
            end
            ar c 0 != and spaced not and if
                while st 0 > and-if a st 1 - + u8@ is? [32 | 9] end do -1 st+! end
            end
            a n str_free
            0 g_big!
            g_tstart st g_near @ + ! g_mkind MK_EXCL !
            e g_near @ +
        end
    end
end

# The open bracket at or before from that is not closed before from, -1
# for none.
[*, addr:ptr, from:int, open:int | close:int] -> [* | i:int]
word find-open
    0 let a i o c depth in
        while i 0 >= do
            a i + u8@ o == if depth 0 == if i ret end -1 depth+! end
            a i + u8@ c == if 1 depth+! end
            -1 i+!
        end
        -1
    end
end

# The close bracket that closes an open one just before from, -1 for none.
[*, addr:ptr, len:int, from:int, open:int | close:int] -> [* | i:int]
word find-close
    0 let a n i o c depth in
        while i n < do
            a i + u8@ c == if depth 0 == if i ret end -1 depth+! end
            a i + u8@ o == if 1 depth+! end
            1 i+!
        end
        -1
    end
end

# i( a( and the other brackets: inside the pair around the cursor, or with
# the brackets.
[*, open:int, close:int | around:int] -> [* | pos:any]
word tobj-pair
    near-text
    let o c ar a n p in
        p n < and-if a p + u8@ c == end if p 1 - else p end
        a swap o c find-open
        let st in
            # (in none: the next pair that begins on the line)
            st 0 < if
                p st!
                while st n < and-if a st + u8@ dup o != swap 10 != and end do 1 st+! end
                st n < and-if a st + u8@ o == end not if a n str_free -1 ret end
            end
            a n st 1 + o c find-close
            let e in
                a n str_free
                e 0 < if -1 ret end
                g_near @ st+! g_near @ e+!
                g_mkind MK_EXCL !
                ar if g_tstart st ! e 1 + ret end
                # (the lines between when the pair's open ends its line and
                # its close starts one, after the indentation: linewise)
                ctb st 1 + tb_byte 10 == e line-of first-nonblank e == and
                st line-of 1 + e line-of 1 - <= and if
                    g_mkind MK_LINE !
                    g_tstart st line-of 1 + lstart ! e line-of 1 - lstart ret
                end
                g_tstart st 1 + ! e
            end
        end
    end
end

# i" a" i' a' i` a`: inside the quotes around the cursor on its line (the
# quotes pair up from the line's start; the first pair after the cursor
# when it is in none), or with them.
[*, quote:int | around:int] -> [* | pos:any]
word tobj-quote
    cline dup ltext rot lstart cpos
    let qc ar a n ls p in
        p ls - -1 -1 0
        let off st e i in
            while i n < e 0 < and do
                a i + u8@ qc == and-if i 0 > if a i + 1 - u8@ 92 != else 1 end end if
                    st 0 < if i st! elif i off >= if i e! else -1 st! end
                end
                1 i+!
            end
            a n str_free
            e 0 < if -1 ret end
            g_mkind MK_EXCL !
            ar if g_tstart ls st + ! ls e + 1 + ret end
            g_tstart ls st + 1 + ! ls e +
        end
    end
end

# ip (0) and ap (1): the paragraph's lines (the empty lines after it too).
[* | around:int] -> [* | pos:any]
word tobj-para
    cline dup
    let ar l1 l2 in
        l1 blank-line?
        let b in
            while l1 0 > and-if l1 1 - blank-line? b == end do l1 1 - norm-line l1! l1 too-far? if -1 ret end end
            while l2 1 + nlines < and-if l2 1 + blank-line? b == end do l2 1 + norm-line l2! l2 too-far? if -1 ret end end
            ar if
                while l2 1 + nlines < and-if l2 1 + blank-line? b != end do l2 1 + norm-line l2! l2 too-far? if -1 ret end end
            end
        end
        g_mkind MK_LINE !
        g_tstart l1 lstart !
        l2 lstart
    end
end

[*] -> [* | pos:int]
word m-left
    cpos cline lstart
    let p ls in
        count1 p ls - min for p ls > if p prev-char p! end end
        p
    end
end

# Right, to the line's last character (to its end after an operator).
[*] -> [* | pos:int]
word m-right
    cpos cline
    let p l in
        l lend
        g_op @ 0 == g_mode @ M_NORMAL == and if drop l last-char end
        let lim in
            count1 lim p - 0 max min for p lim < if p next-char p! end end
            p lim min
        end
    end
end

[*] -> [* | pos:any]
word m-down
    g_mkind MK_LINE ! 1 g_keepwant!
    cbuf any-closed? not if
        cline count1 +
        dup nlines >= if g_op @ if drop -1 ret end drop nlines 1 - end
        g_win @ Win.want@ goto-col ret
    end
    # (a closed fold is one line)
    cline count1 for cbuf swap disp-next end
    dup nlines >= if g_op @ if drop -1 ret end drop nlines 1 - cbuf swap disp-start end
    g_op @ if cbuf over fold-closed-at if nip nip else 2drop end end
    g_win @ Win.want@ goto-col
end

[*] -> [* | pos:any]
word m-up
    g_mkind MK_LINE ! 1 g_keepwant!
    cbuf any-closed? not if
        cline count1 -
        dup 0 < if g_op @ if drop -1 ret end drop 0 end
        g_win @ Win.want@ goto-col ret
    end
    cbuf cline disp-start
    dup count1 < if g_op @ if drop -1 ret end end
    count1 for dup 0 > if 1 - cbuf swap disp-start end end
    g_win @ Win.want@ goto-col
end

[*] -> [* | pos:any]
word m-bol cline lstart end

[*] -> [* | pos:any]
word m-first cline first-nonblank end

# The line's end: its last character (count - 1 lines down).
[*] -> [* | pos:any]
word m-eol
    g_mkind MK_INCL ! 1 g_want_end!
    cline count1 1 - + nlines 1 - min
    dup lend over lstart == if lstart g_mkind MK_EXCL ! ret end
    g_mode @ M_INSERT == if lend ret end
    last-char
end

# Line count (G), the last for none.
[*] -> [* | pos:any]
word m-line
    g_mkind MK_LINE !
    g_count @ if g_count @ 1 - true-line else nlines 1 - end
    0 max nlines 1 - min first-nonblank
end

# Line count (gg), the first for none.
[*] -> [* | pos:any]
word m-top
    g_mkind MK_LINE !
    g_count @ if g_count @ 1 - true-line else 0 end
    0 max nlines 1 - min first-nonblank
end

# For w, b and e: 0 a space, 1 a letter, digit, _ or a byte of a
# character past ASCII, 2 other punctuation.
[* | byte:int] -> [* | class:int]
word byte-class
    let c in
        c is? [32 | 9 | 10 | 13] if 0 ret end
        c 128 >= if 1 ret end
        c is? [48..57] if 1 ret end
        c is? [65..90] if 1 ret end
        c is? [97..122] if 1 ret end
        c 95 == if 1 ret end
        2
    end
end

global g_big                    # 1 for W B E: only spaces part words

[*, addr:ptr | i:int] -> [* | class:int]
word cls-at + u8@ byte-class dup 0 != g_big @ and if drop 1 end end

# The start of the next word (w): past the word at p, then past spaces,
# stopping at an empty line.
[*, addr:ptr, len:int | p:int] -> [* | p:int]
word word-fwd
    let a n p in
        p n >= if n ret end
        a p cls-at
        let c in
            c 0 != if
                while p n < and-if a p cls-at c == end do 1 p+! end
            end
            while p n < and-if a p cls-at 0 == end do
                a p + u8@ 10 == p 1 + n < and if
                    a p 1 + brk-at? if p 1 + ret end
                end
                1 p+!
            end
            p
        end
    end
end

# The end of the word (e): the last character of the next word's run (its
# first byte).
[*, addr:ptr, len:int | p:int] -> [* | p:int]
word word-end
    let a n p in
        1 p+!
        while p n < and-if a p + u8@ 192 band 128 == end do 1 p+! end
        while p n < and-if a p cls-at 0 == end do 1 p+! end
        p n >= if a n 1 - 0 max char-start-at ret end
        a p cls-at
        let c in
            while p 1 + n < and-if a p 1 + cls-at c == end do 1 p+! end
        end
        a p char-start-at
    end
end

# The start of the word before (b).
[*, addr:ptr, len:int | p:int] -> [* | p:int]
word word-back
    let a n p in
        p 0 <= if 0 ret end
        -1 p+!
        while p 0 > and-if a p cls-at 0 == end do -1 p+! end
        a p cls-at
        let c in
            while p 0 > and-if a p 1 - cls-at c == end do -1 p+! end
        end
        p
    end
end

# m-words's work on the text from lo to hi.
[*, lo:int, hi:int | how:int] -> [* | pos:any]
word words-in
    let lo hi how in
        lo hi lo - slice cpos lo - dup
        let a n p q in
            count1 for i in
                p q!
                how 0 == if a n p word-fwd p! end
                how 1 == if
                    # (cw on a word's last character: that character)
                    i 0 == g_op @ 99 == and if a n p 1 - word-end else a n p word-end end
                    p!
                end
                how 2 == if a n p word-back p! end
                # (nowhere further: the count's rest is the same)
                p q == i 0 > g_op @ 99 != or how 1 != or and if break end
            end
            a n str_free
            # (an operator with w: when the last word moved over ends its line,
            # the end of that line, not the next line's first word; an empty
            # line is taken whole)
            how 0 == g_op @ and and-if q lo + line-of dup lstart swap lend != end if
                p lo + line-of q lo + line-of > if q lo + line-of lend lo - p! end
            end
            p lo +
        end
    end
end

# w (0), e (1) or b (2), count times, over the whole text.
[* | how:int] -> [* | pos:any]
word m-words
    # (the lines around the cursor, as far as the count could go; the
    # whole text when the words run off them)
    cline count1 2 + - 0 max lstart
    cline count1 2 + + nlines 1 - min lend
    let how lo hi in
        lo hi how words-in
        dup lo <= lo 0 > and over hi >= hi tlen < and or if
            drop near-ends how words-in
        end
        0 g_big!
        how 1 == if g_mkind MK_INCL ! end
        # (no word before: no motion for an operator)
        how 2 == g_op @ and and-if dup cpos == end if drop -1 end
    end
end

# w; cw is ce on a word.
[*] -> [* | pos:any]
word m-w
    g_op @ 99 == if
        cpos ctb swap tb_byte byte-class 0 != if g_big @ 1 m-words-big ret end
    end
    0 m-words
end

[*, big:any | how:int] -> [* | pos:any]
word m-words-big swap g_big! m-words end

# The start of the UTF-8 character whose byte p is.
[*, addr:ptr | p:int] -> [* | p:int]
word char-start-at
    let a p in
        while p 0 > and-if a p + u8@ 192 band 128 == end do -1 p+! end
        p
    end
end

# On the line: the count'th char after the cursor (f: 0), before it (F:
# 1), before that one (t: 2), after the one before (T: 3); -1 for none.
# Characters, not bytes: f finds a non-ASCII one too.
[*, how:any | char:int] -> [* | pos:any]
word find-char
    let how ch in
        g_last_f how ! g_last_fc ch !
        cline dup ltext rot lstart
        let a n ls in
            cpos ls - count1
            let q k in
                how is? [0 | 2] if
                    while k 0 > do
                        q n < if a q + n q - utf8_decode nip q+! end
                        q n >= if a n str_free -1 ret end
                        a q + n q - utf8_decode drop ch == if -1 k+! end
                    end
                    how 2 == if a q 1 - char-start-at q! end
                    a n str_free
                    g_mkind MK_INCL !
                    q ls + ret
                end
                while k 0 > do
                    q 0 <= if a n str_free -1 ret end
                    a q 1 - char-start-at q!
                    a q + n q - utf8_decode drop ch == if -1 k+! end
                end
                how 3 == if a q + n q - utf8_decode nip q+! end
                a n str_free
                q ls +
            end
        end
    end
end

# The character after f F t T: the motion goes on with it.
[* | key:int] -> [*]
word f-char g_charq_arg @ swap find-char motion-finish end

# f F t T: wait for the character.
[* | how:int] -> [* | pos:int]
word m-fchar g_charq_arg! g_charq &f-char ! -2 end

# ; (0) and , (1): the last f F t T again (the other way for ,).
[* | reverse:int] -> [* | pos:any]
word m-repeat-f
    g_last_fc @ 0 == if drop -1 ret end
    if g_last_f @ 1 bxor else g_last_f @ end
    g_last_f @ g_last_fc @
    let how lf lc in
        how lc find-char
        g_last_f lf !
    end
end

# %: the bracket matching the one at the cursor or after it on the line.
[*] -> [* | pos:int]
word m-match
    g_mkind MK_INCL !
    near-text cline lend g_near @ -
    let a n p le in
        while p le < and-if a p + u8@ "()[]{}" rot index_of_byte 0 < end do 1 p+! end
        p le >= if a n str_free -1 ret end
        a p + u8@
        let c in
            "([{)]}" c index_of_byte
            let k in
                "([{)]}" drop k 3 + 6 % + u8@
                let mate in
                    k 3 < if 1 else -1 end 1
                    let dir depth in
                        while depth 0 > do
                            dir p+!
                            p 0 < p n >= or if a n str_free -1 ret end
                            a p + u8@ c == if 1 depth+! end
                            a p + u8@ mate == if -1 depth+! end
                        end
                    end
                end
            end
        end
        a n str_free
        p g_near @ +
    end
end

# } (1) and { (-1): the next or previous empty line.
[* | dir:int] -> [* | pos:any]
word m-para
    cline
    let d l in
        count1 for
            # (past empty lines, then to the next one)
            while l d + 0 >= l d + nlines < and and-if l blank-line? end do l d + norm-line l! l too-far? if -1 ret end end
            while l d + 0 >= l d + nlines < and and-if l d + blank-line? not end do l d + norm-line l! l too-far? if -1 ret end end
            l d + 0 max nlines 1 - min l!
        end
        d 0 > l nlines 1 - == and l blank-line? not and if l lend ret end
        l lstart
    end
end

# H (0), M (1), L (2): a line of the window.
[* | where:int] -> [* | pos:any]
word m-screen
    g_mkind MK_LINE !
    g_win @ Win.top@ g_win @ Win.h@ nlines g_win @ Win.top@ - min
    let w top h in
        w 0 == if top count1 1 - + else top h + count1 - end
        w 1 == if drop top h 1 - 2 / + end
        top max top h + 1 - min first-nonblank
    end
end
