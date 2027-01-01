# tools/lev/folds - lines shown as one (a part of tools/lev/main.sl).

[*, buf:Buf | fold:Fold] -> [*, first:any | last:any]
word fold-lines
    let b:Buf f:Fold in
        b.tb@ f.m1@ tb_mark_pos tb_line_of
        b.tb@ f.m2@ tb_mark_pos tb_line_of
    end
end

[*, buf:Buf | fold:Fold] -> [*]
word fold-free
    let b:Buf f:Fold in b.tb@ dup f.m1@ tb_mark_free f.m2@ tb_mark_free f hfree end
end

# Every fold of the buffer deleted.
[* | buf:Buf] -> [*]
word folds-clear
    let b:Buf in
        b.folds@ 0 == if ret end
        b.folds@ da_len for j in j b swap b.folds@ swap da_get fold-free end
        b.folds@ da_clear drop
    end
end

# The folds whose lines went (a change took the first past the last, or
# left one line) deleted.
[* | buf:Buf] -> [*]
word folds-fix
    let b:Buf in
        b.folds@ 0 == if ret end
        b.folds@ da_len
        while dup 0 > do
            1 -
            b.folds@ over da_get
            let f in
                b f fold-lines >= if
                    b f fold-free
                    b.folds@ over da_remove 2drop
                end
            end
        end
        drop
    end
end

# A fold of the current buffer over the lines (two at least), closed.
[*, first:any | last:any] -> [*]
word fold-create
    let l1 l2 in
        clarge? if "no folds in a large file" say-err ret end
        l1 l2 min l1 l2 max l2! l1!
        l2 nlines 1 - min l2!
        l1 l2 >= if "a fold needs two lines" say-err ret end
        l1 l2 fold-add
        l1 first-nonblank cpos! set-want
    end
end

# A closed fold of the current buffer over the lines (the one there is,
# closed).
[*, first:int | last:int] -> [*]
word fold-add cbuf -rot 1 fold-add-to end

# fold-add on the buffer, the fold closed or open.
[*, buf:Buf, first:int, last:int | closed:int] -> [*]
word fold-add-to
    let b:Buf l1 l2 cl in
        b.folds@ 0 == if b 4 da_new Buf.folds! end
        # (one over the same lines already: closed, not made twice)
        b.folds@ da_len for j in
            j b.folds@ swap da_get
            let f:Fold in
                b f fold-lines l2 == swap l1 == and if cl f.closed! ret end
            end
        end
        Fold.size halloc
        b.tb@
        let f:Fold tb in
            # (both pushed on by text put at them: lines put above the fold
            # stay out of it, lines put above its last line in it)
            f tb tb l1 tb_line_start 1 tb_mark_new Fold.m1!
            f tb tb l2 tb_line_start 1 tb_mark_new Fold.m2!
            cl f.closed!
            b.folds@ f da_push b swap Buf.folds!
        end
    end
end

# The outermost closed fold that has the line: its lines.
[*, buf:Buf | line:int] -> [*, first:any, last:any | found:bool]
word fold-closed-at
    let b:Buf l in
        b.folds@ 0 == if 0 0 0 ret end
        -1 -1
        let r1 r2 in
            b.folds@ da_len for j in
                j b.folds@ swap da_get
                let f:Fold in
                    f.closed@ if
                        b f fold-lines
                        let a z in
                            a l <= z l >= and a z < and if
                                r1 0 < a r1 < or z r2 > or if a r1! z r2! end
                            end
                        end
                    end
                end
            end
            r1 r2 r1 0 >=
        end
    end
end

# The innermost fold that has the line (closed 1: only closed ones; 0:
# only open ones; -1: any), 0 for none.
[*, buf:Buf, line:int | closed:int] -> [* | fold:Fold|0]
word fold-inner
    let b:Buf l want in
        b.folds@ 0 == if 0 ret end
        0 1000000000
        let best size in
            b.folds@ da_len for j in
                j b.folds@ swap da_get
                let f:Fold in
                    want 0 < f.closed@ want == or if
                        b f fold-lines
                        let a z in
                            a l <= z l >= and z a - size < and if f best! z a - size! end
                        end
                    end
                end
            end
            best
        end
    end
end

# The outermost fold that has the line (closed as fold-inner's), 0 for
# none.
[*, buf:Buf, line:int | closed:int] -> [* | fold:Fold|0]
word fold-outer
    let b:Buf l want in
        b.folds@ 0 == if 0 ret end
        0 -1
        let best size in
            b.folds@ da_len for j in
                j b.folds@ swap da_get
                let f:Fold in
                    want 0 < f.closed@ want == or if
                        b f fold-lines
                        let a z in
                            a l <= z l >= and z a - size > and if f best! z a - size! end
                        end
                    end
                end
            end
            best
        end
    end
end

[* | buf:Buf] -> [* | bool]
word any-closed?
    let b:Buf in
        b.folds@ 0 == if 0 ret end
        b.folds@ da_len for j in j b.folds@ swap da_get Fold.closed@ if 1 ret end end
        0
    end
end

# The line a display line starts on: a closed fold's first, else the line.
[*, buf:Buf | line:int] -> [* | line:int]
word disp-start
    let b l in b l fold-closed-at if drop else 2drop b Buf.tb@ l norm-in end end
end

# The line the next display line starts on.
[*, buf:Buf | line:int] -> [* | line:int]
word disp-next
    let b l in b l fold-closed-at if nip 1 + else 2drop b Buf.tb@ l 1 + norm-in end end
end

# The display lines from the line's to the other's, both counted.
[*, buf:Buf, from:int | to:int] -> [* | n:int]
word disp-rows
    let b a z in
        b any-closed? not if z a - 1 + ret end
        0 b a disp-start
        while dup z <= do swap 1 + swap b swap disp-next end
        drop
    end
end

# The line n display lines above the line's starts on (0 at most).
[*, buf:Buf, line:int | n:int] -> [* | line:int]
word disp-back
    let b l n in
        b l disp-start
        n for dup 0 > if 1 - b swap disp-start end end
    end
end

# The folds that have the line opened.
[*, buf:Buf | line:int] -> [*]
word folds-open-at
    let b:Buf l in
        b.folds@ 0 == if ret end
        b.folds@ da_len for j in
            j b.folds@ swap da_get
            let f:Fold in b f fold-lines l >= swap l <= and if 0 f.closed! end end
        end
    end
end

# zo (0) zc (1) za (2) zd (3) zO (4) zC (5) zA (6) at the cursor's line.
[* | how:int] -> [*]
word c-fold
    let h in
        cbuf folds-fix
        cbuf Buf.folds@ 0 == if "no fold here" say-err ret end
        cbuf cline
        let b:Buf l in
            b l -1 fold-inner 0 == if "no fold here" say-err ret end
            h 0 == if b l 1 fold-outer dup if 0 Fold.closed! else drop end ret end
            h 1 == if b l 0 fold-inner dup if 1 Fold.closed! b l disp-start lstart cpos! else drop end ret end
            h 2 == if
                b l 1 fold-outer dup if 0 Fold.closed! ret end drop
                1 c-fold ret
            end
            h 3 == if
                b l -1 fold-inner
                let f in f if b f fold-free b.folds@ dup f da_find da_remove 2drop end end
                ret
            end
            h 4 == if b l folds-open-at ret end
            h 5 == if b l 1 folds-set-at l b swap disp-start lstart cpos! ret end
            h 6 == if b l 1 fold-outer if 4 else 5 end c-fold ret end
        end
    end
end

# The folds that have the line closed (1) or opened (0).
[*, buf:Buf, line:int | closed:int] -> [*]
word folds-set-at
    let b:Buf l c in
        b.folds@ da_len for j in
            j b.folds@ swap da_get
            let f:Fold in b f fold-lines l >= swap l <= and if c f.closed! end end
        end
    end
end

# zR (0) zM (1): every fold of the buffer opened, closed.
[* | closed:int] -> [*]
word folds-all
    let c in
        cbuf Buf.folds@ 0 == if ret end
        cbuf Buf.folds@ da_len for j in j cbuf Buf.folds@ swap da_get c Fold.closed! end
        c if cbuf cline disp-start lstart cpos! end
    end
end

# zj (1): to the start of the next fold below; zk (-1): to the end of the
# one above.  -1 for none.
[* | dir:int] -> [* | pos:any]
word fold-jump
    let d in
        cbuf folds-fix
        cbuf Buf.folds@ 0 == if -1 ret end
        cline -1
        let l best in
            cbuf Buf.folds@ da_len for j in
                j cbuf swap cbuf Buf.folds@ swap da_get fold-lines
                let a z in
                    d 0 > a l > and if best 0 < a best < or if a best! end end
                    d 0 < z l < and if z best > if z best! end end
                end
            end
            best 0 < if -1 ret end
            g_mkind MK_LINE !
            best first-nonblank
        end
    end
end

# :[range]fold: a fold over the lines.
[*] -> [*]
word ex-fold ex-range fold-create end command "fold"

# Whether an L2 line starts a definition that goes on past it: word,
# inline word, macro, :asm, struct, enum, bits, variant, template (at its start, not
# ended on it).
[*, addr:ptr | len:int] -> [* | bool]
word def-head?
    rtrim
    let a n in
        a n "word " starts_with? a n "inline word " starts_with? or
        a n "macro " starts_with? or a n "struct " starts_with? or
        a n ":asm " starts_with? or
        a n "enum " starts_with? or a n "bits " starts_with? or a n "variant " starts_with? or
        a n "template " starts_with? or
        not if 0 ret end
        a n " end" ends_with? if 0 ret end
        a n ":asm " starts_with? a n "}" ends_with? and if 0 ret end
        1
    end
end

# Whether the line ends a definition: `}` for an :asm (closer 125), else
# `end` at its start.
[*, addr:ptr, len:int | closer:int] -> [* | bool]
word def-end?
    let a n c in
        c 125 == if n 0 > and-if a u8@ 125 == end ret end
        a n "end" starts_with? not if 0 ret end
        n 3 == if 1 ret end
        a 3 + u8@ byte-class 0 ==
    end
end

# The line of the current buffer, in its text at addr (a part of it).
[*, addr:ptr | line:int] -> [*, addr:ptr | len:int]
word line-text-in
    let a l in a l lstart + l lend l lstart - end
end

# :folddefs: in an L2 file, each definition (word, macro, :asm, struct ...
# at the start of a line) that takes more than its line folded, closed.
[*] -> [*]
word c-folddefs
    cbuf l2-file? not if "folddefs: not an L2 file" say-err ret end
    ctb tb_text
    0 0
    let a n l count_ in
        while l nlines < do
            a l line-text-in def-head? if
                a l line-text-in drop u8@ 58 == if 125 else 0 end
                l 1 +
                let closer k in
                    while k nlines < and-if a k line-text-in closer def-end? not end do 1 k+! end
                    k nlines < if
                        l k fold-add
                        1 count_+!
                        k l!
                    end
                end
            end
            1 l+!
        end
        a n str_free
        count_ 0 == if "folddefs: no definition over more than its line" say ret end
        "folded " count_ int>str str_cat " definitions" str_cat say-str
        cbuf cline disp-start first-nonblank cpos! set-want
    end
end command "folddefs"
