# Of l2s.sl, the compiler: where in the source a mistake in an :asm body is that
# the assembler (nasm) tells by the line of the assembly written from it.

# The n-th line (from 1) of the text, without the spaces around it.
[*, a:ptr, n:int | line:int] -> [*, addr:ptr | len:int]
word nasm-line
    let a n ln in
        while ln 1 > n 0 > and do
            a n '\n' index_of_byte dup 0 < if drop n 1 - end 1 + let k in k a+! k n-! end
            1 ln-!
        end
        a n '\n' index_of_byte dup 0 < if drop n end n!
        a n trim
    end
end

# The word whose code that line of the assembly is in: the last label w_NAME above it, a text
# of no bytes when there is none.
[*, a:ptr, n:int | line:int] -> [*, addr:ptr | len:int]
word nasm-label
    0 0 let a n ln la lk in
        while ln 0 > n 0 > and do
            a n '\n' index_of_byte dup 0 < if drop n end let k in
                k 3 > and-if a k "w_" starts_with? a k + 1 - u8@ ':' == and end if a la! k 1 - lk! end
                k 1 + n min a+! k 1 + n min n-!
            end
            1 ln-!
        end
        la lk
    end
end

# Where sa sn is in the text, no part of a longer name (-1: nowhere).
[*, a:ptr, n:int, sa:ptr | sn:int] -> [* | i:int]
word nasm-whole
    0 let a n sa sn from in
        while from n < do
            a from + n from - sa sn index_of let i in
                i 0 < sn 0 == or if -1 ret end
                i from+!
                from sn + let to in
                    from 0 == or-if a from + 1 - u8@ nasm-name? not sa u8@ '.' == or end
                    to n == or-if a to + u8@ nasm-name? not end and if from ret end
                end
                1 from+!
            end
        end
    end
    -1
end

[* | c:int] -> [* | bool]
word nasm-name? let c in c is_alnum? c is? ['_' | '.'] or end end

# Where the text is in the :asm body the entry has in the source (0 0: nowhere there).
[*, e:Entry, a:ptr | n:int] -> [*, line:int | column:int]
word nasm-body-place
    let e:Entry a n in
        e lw-rec let d:Def in
            d.intext@ 0 == d.at@ 0 == or n 0 == or if 0 0 ret end
            d.at@ d.line@ let p ln in
                while p u8@ 0 != do
                    0 let k in
                        while p k + u8@ dup 0 != swap '\n' != and do 1 k+! end
                        p k a n nasm-whole let i in
                            i 0 >= if ln p i + col-of ret end
                        end
                        # (the line that closes the body)
                        p k '}' index_of_byte 0 >= if 0 0 ret end
                        k p+!
                        p u8@ if 1 p+! end
                        1 ln+!
                    end
                end
            end
        end
    end
    0 0
end

# The :asm word with that text in its body, and where: one whose label it is, else one of the
# program's own, else one of a library.
[*, a:ptr, n:int, label:ptr | label-n:int] -> [*, entry:Entry|0, line:int | column:int]
word nasm-find
    0 0 0 let a n la lk e0 l0 c0 in
        nwords @ for i in
            dict i Entry.[] let e:Entry in
                e.flags@ 16 band if
                    ct-tb-n @ let s in
                        e.name@ e.name_len@ tb-label
                        ct-tb s + ct-tb-n @ s - la lk s=
                        ct-tb-n s !
                    end let own in
                        e a n nasm-body-place let l c in
                            l if
                                own if e l c ret end
                                e0 0 == or-if e0 lw-rec Def.file@ file-abs-path str-text l2-stdlib? end if
                                    e e0! l l0! c c0!
                                end
                            end
                        end
                    end
                end
            end
        end
        e0 l0 c0
    end
end

# The number the text ends in.
[*, a:ptr | n:int] -> [* | line:int]
word nasm-line-no
    0 let a n from in
        n from!
        while from 0 > and-if a from + 1 - u8@ is_digit? end do 1 from-! end
        a from + n from - parse_int drop
    end
end

# A label of a word without the word, .part of w_NAME.part.
[*, a:ptr | n:int] -> [*, addr:ptr | len:int]
word nasm-local
    let a n in
        n 2 > and-if a n "w_" starts_with? end if
            a n '.' index_of_byte let d in d 0 > if d a+! d n-! end end
        end
        a n
    end
end

# What nasm's message names between ` and ' (a symbol), no bytes when it names nothing.
[*, m:ptr | n:int] -> [*, addr:ptr | len:int]
word nasm-symbol
    let m n in
        m n '`' index_of_byte 1 + let i in
            i 0 == if m 0 ret end
            m i + n i - 2dup '\'' index_of_byte nip 0 max nasm-local
        end
    end
end

# The message (at the end of ct-tb) for what nasm says of an instruction, sa sn the symbol it
# names; how many bytes the mark covers.
[*, a:ptr, n:int, msg:ptr, msg-n:int, sa:ptr | sn:int] -> [* | len:int]
word nasm-message
    let a n ma mn sa sn in
        "'" ma mn "instruction expected" has-text? if
            # (its name)
            a n ' ' index_of_byte dup 0 > if n! else drop end
            tb-append a n tb-append "' is no instruction" tb-append
        elif ma mn "label alone" starts_with? if
            tb-append a n tb-append "' is no instruction and was taken for a label (one is written `" tb-append
            a n tb-append ":`)" tb-append
        elif sn 0 > and-if ma mn "not defined" has-text? end if
            tb-append sa sn tb-append "' is no label, register or symbol" tb-append
        else
            2drop ma mn tb-append
        end
        sn if sn else n end
    end
end

# One line of nasm's, FILE:LINE: error: MESSAGE or FILE:LINE: warning: MESSAGE [-w+KIND], told
# at its place in the source.
[*, asm:ptr, asm-n:int, a:ptr | n:int] -> [* | bool]
word nasm-tell
    let t tn a n in
        "error" a n ": error: " index_of 9 let la ln i k in
            i 0 < if "warning" ln! la! a n ": warning: " index_of i! 11 k! end
            i 0 <= if 0 ret end
            a i + k + n i - k - t tn a i nasm-line-no nasm-line let ma mn xa xn in
                ma mn " [-w" index_of let w in w 0 > if w mn! end end
                xa xn t tn a i nasm-line-no nasm-label nasm-find ma mn nasm-symbol let e:Entry l c sa sn in
                    e 0 == or-if e lw-rec Def.file@ 0 == end if 0 ret end
                    # (the mark under the symbol, else under the whole instruction)
                    xa xn sa sn nasm-whole let w in sn 0 > w 0 > and if w c+! end end
                    ct-tb-n @ let s in
                        xa xn ma mn sa sn nasm-message let len in
                            la ln "parser-asm-invalid" ct-tb s + ct-tb-n @ s -
                            e lw-rec Def.file@ file-abs-path str-text l c len dg-render
                        end
                        ct-tb-n s !
                    end
                end
            end
            k 11 == if dg-warns else dg-errs end dup @ 1 + !
        end
    end
    1
end

# What nasm said (in the file) told, each error and warning at its place in the source when that is
# known, else as nasm wrote it; a compile with an error ends here.
[*, asm-path:ptr, said-path:ptr | failed:bool] -> [*]
word nasm-said
    let ap sp failed in
        sp bc-read sp syscall.unlink drop let m mn in
            mn 0 > if
                ap bc-read let t tn in
                    while mn 0 > do
                        m mn '\n' index_of_byte dup 0 < if drop mn end let k in
                            k if
                                t tn m k nasm-tell not if 2 m k write-all 2 "\n" write-all end
                            end
                            k 1 + mn min m+! k 1 + mn min mn-!
                        end
                    end
                    # (an error ends the compile)
                    dg-errs @ dg-warns @ or if dg-finish end
                end
            end
        end
        failed if 2 "[error] command failed\n" write-all 1 exit end
    end
end

# Why the own assembler cannot build the program, where there is no nasm to do it: told at the
# place of the instruction, and the compile ends; when no place is known, nothing is told.
[*, why:ptr | n:int] -> [*]
word own-asm-said
    let m n in
        m n "unknown label " starts_with? let label in
            label if m 14 + n 14 - nasm-local else oa-ia @ oa-in @ trim end let xa xn in
                # (the instruction last read is the one only when the reason has it)
                label not and-if m n xa xn has-text? not end if ret end
                xa xn 0 0 nasm-find let e:Entry l c in
                    e 0 == or-if e lw-rec Def.file@ 0 == end if ret end
                    ct-tb-n @ let s in
                        label if "'" tb-append xa xn tb-append "' is no label, register or symbol" tb-append
                        else m n tb-append "; nasm, which would build it instead, is not on PATH" tb-append end
                        "error" "parser-asm-invalid" ct-tb s + ct-tb-n @ s -
                        e lw-rec Def.file@ file-abs-path str-text l c xn dg-render
                        ct-tb-n s !
                    end
                    dg-errs dup @ 1 + !
                    dg-finish
                end
            end
        end
    end
end
