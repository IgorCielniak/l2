# The data and bss lines of the output that nothing of the program names, left
# out: a library's globals and tables when it is imported and not used, the
# cells of a q( ... ) in a word that is dropped.
#
# What one run of compile-time code appends (ct-output-append-data and
# ct-output-append-bss) is a piece: its labels may be read from one to the
# next, so it stays or goes as a whole.  Lines without a label belong to the
# piece before them.  So do all the pieces a file makes at its top level (its
# globals, its tables): `global xs global xs-len global xs-cap` may be read as three
# cells by the first one's name.  A piece stays when kept code or a kept piece names
# one of its labels (an extern line's names count as its labels), when it
# has a `global` line, and when the file compiled itself makes it at the top
# level: the program's own globals are not touched.  So does what a plugin adds
# once the program is read (program.checked and later: a table of its types).
#
# drop-unused keeps the words that kept pieces name, and data-units, data-scan
# and du-next are its part here.  Not for a library, --word-table, --no-dce,
# --live and --check-threads (whose tables name every global): then all of it
# is written, as it is when a line is none of those read here.

# A run's lines in the output: where they start, the run, whether they stay.
struct DataPiece
    field at int
    field run int
    field file ptr          # whose top level makes them (0: none's)
end

# A piece as it is written: its text, its last align line.
struct DataUnit
    field start ptr
    field end ptr
    field align ptr         # (0: none)
    field align_len int
    field aligned int       # 1: an align line is its first
    field labels int
    field bss int
    field file ptr          # (0: a piece by itself)
    field keep int          # 1: stays whatever names it
    field kept int
end

inline :asm data-run [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x4b10] } ;       # the run of compile-time code
inline :asm dp-tab [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x4b18] } ;         # the data's pieces and the bss's (DataPiece),
inline :asm dp-n [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x4b28] } ;           # how many: two cells each
inline :asm du-tab [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x4b38] } ;         # the units (DataUnit; 0: all is written)
inline :asm du-n [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x4b40] } ;
inline :asm du-map [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x4b48] } ;         # a bit for a hash of a label's first 4 bytes
inline :asm du-left [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x4b68] } ;        # how many units are not kept yet
inline :asm du-old [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x4b70] } ;         # 1: du-map has names of units kept since
inline :asm du-plain [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x4b78] } ;       # 1: the words' code names units by [rel NAME alone
inline :asm du-len [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x4b80] } ;         # the text the units have, of the data and the bss
inline :asm du-names [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x4b50] } ;       # the labels: their units (a smap)
inline :asm du-work [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x4b58] } ;        # the units kept whose text is not read yet,
inline :asm du-wn [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x4b60] } ;          # how many

# ---- The pieces -------------------------------------------------------------

#data-file [*] -> [* | file:File]
# The file whose top level makes the line, by a token written there (0: none).
# (The file compiled for what is made once the program is read.)
word data-file
    pg-phase @ 2 >= if main-file @ ret end
    file @ 0 == if 0 ret end
    tok @ file @ File.start@ < tok @ file @ File.end@ >= or if 0 ret end
    cur-def @
    let d:Entry in
        d 0 == d top-entry @ == or if 1 else d.name@ d.name_len@ "__l2s_top_" starts? end
    end
    if file @ else 0 end
end

#data-piece [*, bss:int | at:int] -> [*]
# A line is appended there.
word data-piece
    let b at in
        dp-tab b 8 * + dp-n b 8 * +
        let t n in
            t @ 0 == if "compile-time data" grow-table t swap ! end
            # (lines taken back since, a failed eval's or replaced ones)
            while n @ 0 > if t @ as DataPiece n @ 1 - DataPiece.[] DataPiece.at@ at >= else 0 end do n -1 +! end
            n @ if
                t @ as DataPiece n @ 1 - DataPiece.[]
                let p:DataPiece in p.run@ data-run @ == p.file@ data-file == and if ret end end
            end
            t @ as DataPiece n @ DataPiece.[]
            let p:DataPiece in at p.at! data-run @ p.run! data-file p.file! end
            n 1 +!
        end
    end
end

# ---- The units --------------------------------------------------------------

#du-label [*, unit:DataUnit, addr:ptr | n:int] -> [*]
# A label of the unit.
word du-label
    let u:DataUnit a n in
        u.labels@ 1 + u.labels!
        # (too short to look for; named twice)
        n 4 < if 1 u.keep! ret end
        du-names @ a n smap_get rot drop if as DataUnit DataUnit.keep.addr 1 ! 1 u.keep! ret end drop
        du-names @ a n u smap_set drop
        a du-map-add
    end
end

#du-map-add [* | label:ptr] -> [*]
word du-map-add
    @ 0xffffffff band 0x9e3779b1 * 0xffffffff band 16 shr
    let h in du-map @ h 3 shr + dup u8@ 1 h 7 band shl bor u8! end
end wrapping

#du-map-new [*] -> [*]
# du-map with the labels of the units not kept alone: a label all of the code
# names is looked up once.
word du-map-new
    du-old 0 !
    du-map @ 8192 0 memset_bytes
    du-names @ q( as DataUnit DataUnit.kept@ if 2drop else drop du-map-add end ) smap_each
end

#du-token [*, addr:ptr | n:int] -> [* | k:int]
# How many bytes of a label the text starts with.
word du-token
    0 let a n k in
        while k n < if dce-cls @ a k + u8@ + u8@ else 0 end do k 1 + k! end
        k
    end
end

#du-directive? [*, addr:ptr | n:int] -> [* | flag:flag]
# A line that puts data starts so.
word du-directive?
    match
        ["db"] => 1 ["dw"] => 1 ["dd"] => 1 ["dq"] => 1 ["dt"] => 1 ["do"] => 1 ["dy"] => 1 ["dz"] => 1
        ["resb"] => 1 ["resw"] => 1 ["resd"] => 1 ["resq"] => 1 ["rest"] => 1 ["reso"] => 1
        ["times"] => 1 ["align"] => 1 ["alignb"] => 1 ["incbin"] => 1
        [_] => 0
    end
end

#du-line [*, unit:DataUnit, addr:ptr, n:int | first:flag] -> [* | ok:flag]
# A line read, blanks around it left out: ok 0 when it is none known here.
word du-line
    let u:DataUnit a n first in
        a n du-token
        let k in
            k 0 == if 0 ret end
            a k + n k - trim-blanks
            let r rn in
                rn 0 > if r u8@ ':' == else 0 end if
                    # (.name is a label of the one before it, ..@name is not)
                    a u8@ '.' == k 1 > if a 1 + u8@ '.' != else 0 end and not if u a k du-label end
                    1 ret
                end
                a k "align" s= a k "alignb" s= or if
                    a u.align! n u.align_len!
                    first if 1 u.aligned! end
                    1 ret
                end
                a k du-directive? if 1 ret end
                a k "global" s= if 1 u.keep! 1 ret end
                a k "extern" s= if
                    while rn 0 > do
                        r rn du-token let j in
                            j 0 == if 0 ret end
                            u r j du-label
                            r j + rn j - trim-blanks rn! r!
                            # (its type: `:weak`)
                            rn 0 > if r u8@ ':' == else 0 end if
                                r 1 + rn 1 - trim-blanks rn! r!
                                r rn du-token j! r j + rn j - trim-blanks rn! r!
                            end
                            rn 0 > if r u8@ ',' == else 0 end if r 1 + rn 1 - trim-blanks rn! r! end
                        end
                    end
                    1 ret
                end
                # (a label without a colon)
                r rn du-token let j in
                    r j du-directive? r j "equ" s= or if u a k du-label 1 ret end
                end
                0
            end
        end
    end
end

#du-lines [* | unit:DataUnit] -> [* | ok:flag]
# The labels of the unit's lines.
word du-lines
    let u:DataUnit in
        u.start@ 1 0
        let p first more in
            while p u.end@ < do
                p u.end@ p - bss-line-len
                let k in
                    # (a line that goes on from the one before it)
                    more not if
                        p k trim-blanks let a n in
                            n 0 > if a u8@ ';' != else 0 end if
                                u a n first du-line not if 0 ret end
                                0 first!
                            end
                        end
                    end
                    k 0 > if p k + 1 - u8@ '\\' == else 0 end more!
                    p k + 1 + p!
                end
            end
        end
        1
    end
end

#du-buffer [*, base:ptr, len:int | bss:int] -> [* | ok:flag]
# The units of the data or the bss.
word du-buffer
    let base len b in
        dp-n b 8 * + @ dp-tab b 8 * + @ as DataPiece
        let n t:DataPiece in
            # (text before the first piece, or none known: as it was)
            len 0 > if n 0 == if 1 else t.at@ 0 > end else 0 end if 0 ret end
            0 let i in
                while i n < do
                    t i DataPiece.[]
                    let p:DataPiece in
                        p.at@ len >= if 1 ret end
                        du-tab @ as DataUnit du-n @ DataUnit.[]
                        let u:DataUnit in
                            base p.at@ + u.start!
                            base i 1 + n < if t i 1 + DataPiece.[] DataPiece.at@ len min else len end + u.end!
                            0 u.align! 0 u.align_len! 0 u.aligned! 0 u.labels! 0 u.kept!
                            b u.bss! p.file@ u.file! p.file@ dup 0 != swap main-file @ == and u.keep!
                            u du-lines not if 0 ret end
                            u.labels@ 0 == i 0 > and if
                                # (the lines of the one before it)
                                du-tab @ as DataUnit du-n @ 1 - DataUnit.[]
                                let o:DataUnit in u.end@ o.end! o.keep@ u.keep@ bor o.keep! end
                            else
                                u.labels@ 0 == if 1 u.keep! end
                                du-n 1 +!
                            end
                        end
                    end
                    i 1 + i!
                end
            end
            1
        end
    end
end

#data-free [*] -> [*]
word data-free
    du-tab @ if
        du-tab @ hfree du-map @ hfree du-work @ hfree du-names @ smap_free
        du-tab 0 ! du-map 0 ! du-work 0 ! du-names 0 !
    end
    du-n 0 ! du-wn 0 !
end

#data-units [*] -> [*]
# The units made, those that stay marked (du-tab 0: all stays).
word data-units
    dce-cls-init
    dce-on? not opt-lib @ or opt-live @ or tc-checks? or if ret end
    dp-n @ dp-n 8 + @ + let n in
        n 0 == if ret end
        du-len ct-data-n @ ! du-len 8 + ct-bss-n @ !
        du-tab n DataUnit.size * halloc !
        du-work n 8 * halloc !
        du-map 8192 halloc ! du-map @ 8192 0 memset_bytes
        du-names 64 smap_new !
    end
    ct-data ct-data-n @ 0 du-buffer
    # (a bss that replaced the runtime's is kept as it is)
    if bss-set @ if 1 else ct-bss ct-bss-n @ 1 du-buffer end else 0 end
    not if data-free ret end
    du-left du-n @ ! du-old 0 !
    0 let i in
        while i du-n @ < do
            du-tab @ as DataUnit i DataUnit.[] dup DataUnit.keep@ if data-keep else drop end
            i 1 + i!
        end
    end
    du-map-new
    data-plain
end

#du-mark [* | unit:DataUnit] -> [*]
# It stays; its text is to be read.
word du-mark
    let u:DataUnit in
        1 u.kept! du-left -1 +! du-old 1 !
        du-work @ du-wn @ 8 * + u !
        du-wn 1 +!
    end
end

#data-keep [* | unit:DataUnit] -> [*]
# It stays, and what its file's top level makes besides it.
word data-keep
    let u:DataUnit in
        u.kept@ if ret end
        u du-mark
        u.file@ not if ret end
        du-n @ for i in
            du-tab @ as DataUnit i DataUnit.[]
            let o:DataUnit in o.file@ u.file@ == o.kept@ not and if o du-mark end end
        end
    end
end

#du-next [*] -> [*, addr:ptr | n:int]
# The text of a unit that stays and was not read yet (0 0: none).
word du-next
    du-wn @ 0 == if 0 0 ret end
    du-wn -1 +!
    du-work @ du-wn @ 8 * + @ as DataUnit
    dup DataUnit.start@ swap DataUnit.end@ over -
end

#data-name-at [*, addr:ptr, n:int, i:int, strip:flag, cls:ptr | map:ptr] -> [*, s:int | len:int]
# The next name in the text from i on whose first 4 bytes the map has (a ; to the
# end of its line skipped when strip); s = n at the end.
:asm data-name-at {
    mov r9, [r12]
    mov r11, [r12 + 8]
    mov r10, [r12 + 16]
    mov rcx, [r12 + 24]
    mov rdx, [r12 + 32]
    mov rsi, [r12 + 40]
    add r12, 32
    ; (4 bytes are read at each name)
    lea r8, [rdx - 3]
.next:
    cmp rcx, r8
    jge .none
    movzx eax, byte [rsi + rcx]
    cmp byte [r11 + rax], 0
    jne .start
    inc rcx
    cmp eax, 59
    jne .next
    test r10, r10
    jz .next
.comment:
    cmp rcx, rdx
    jae .none
    cmp byte [rsi + rcx], 10
    je .next
    inc rcx
    jmp .comment
.start:
    cmp eax, 36
    jne .hash
    ; ($name is name)
    inc rcx
    jmp .next
.hash:
    mov eax, [rsi + rcx]
    imul eax, eax, 0x9e3779b1
    shr eax, 16
    mov edi, eax
    shr edi, 3
    movzx edi, byte [r9 + rdi]
    and eax, 7
    bt edi, eax
    jc .may
.skip:
    inc rcx
    cmp rcx, rdx
    jae .none
    movzx eax, byte [rsi + rcx]
    cmp byte [r11 + rax], 0
    jne .skip
    jmp .next
.may:
    mov rdi, rcx
.in:
    inc rcx
    cmp rcx, rdx
    jae .end
    movzx eax, byte [rsi + rcx]
    cmp byte [r11 + rax], 0
    jne .in
.end:
    sub rcx, rdi
    mov [r12 + 8], rdi
    mov [r12], rcx
    jmp .out
.none:
    mov [r12 + 8], rdx
    mov qword [r12], 0
.out:
}
;

#data-rel-at [*, addr:ptr, n:int | i:int] -> [* | i:int]
# Where the next `[rel ` from i on ends (n: there is none).
:asm data-rel-at [*, addr:ptr:rsi, n:int:rdx | i:int:rcx] -> [* | i:int:rcx] {
    mov eax, 0x5b5b5b5b
    movd xmm1, eax
    pshufd xmm1, xmm1, 0
    mov eax, 0x65656565
    movd xmm2, eax
    pshufd xmm2, xmm2, 0
    ; (18 bytes are read)
    lea r9, [rdx - 18]
.block:
    cmp rcx, r9
    jg .tail
    movdqu xmm0, [rsi + rcx]
    movdqu xmm3, [rsi + rcx + 2]
    pcmpeqb xmm0, xmm1
    pcmpeqb xmm3, xmm2
    pand xmm0, xmm3
    pmovmskb eax, xmm0
    test eax, eax
    jnz .some
    add rcx, 16
    jmp .block
.some:
    bsf eax, eax
    add rcx, rax
    cmp dword [rsi + rcx + 1], 0x206c6572
    je .found
    inc rcx
    jmp .block
.tail:
    lea rax, [rcx + 5]
    cmp rax, rdx
    jge .none
    cmp byte [rsi + rcx], 91
    jne .next
    cmp dword [rsi + rcx + 1], 0x206c6572
    je .found
.next:
    inc rcx
    jmp .tail
.found:
    add rcx, 5
    jmp .out
.none:
    mov rcx, rdx
.out:
}
;

#data-plain [*] -> [*]
# du-plain: no :asm body names a label of a unit not kept otherwise.  (A plugin's code for the
# program's points is not looked through: then the code is read name by name.)
word data-plain
    du-plain 0 !
    opt-cov @ if ret end
    nwords @ for i in
        # (a macro's asmtext is its metadata)
        dict i Entry.[] dup Entry.flags@ 16 band over Entry.kind@ 0 == and if Entry.asmtext@ else drop 0 end
        dup if str-text else 0 end
        let a n in
            0 let at in
                begin
                    a n at 1 dce-cls @ du-map @ data-name-at
                    let s k in
                        k 0 == if break end
                        s 5 >= if a s + 5 - 5 "[rel " s= else 0 end not if
                            du-names @ a s + k smap_get rot drop if as DataUnit DataUnit.kept@ not if ret end else drop end
                            # (label.part)
                            a s + k '.' data-has? if ret end
                        end
                        s k + at!
                    end
                again
            end
        end
    end
    du-plain 1 !
end

#data-has? [*, addr:ptr, n:int | c:int] -> [* | flag:flag]
word data-has?
    let a n c in n for i in a i + u8@ c == if 1 ret end end 0 end
end

#data-code-scan [*, addr:ptr | n:int] -> [*]
# data-scan of the code of a word.
word data-code-scan
    du-plain @ not if 1 data-scan ret end
    du-tab @ 0 == du-left @ 0 == or if 2drop ret end
    0 let a n i in
        begin
            a n i data-rel-at i!
            i n >= if ret end
            a i + n i - du-token let k in
                k if a i + k 0 data-scan end
                i k + i!
            end
        again
    end
end

#data-scan [*, addr:ptr, n:int | strip:flag] -> [*]
# The units the text names stay.
word data-scan
    du-tab @ 0 == du-left @ 0 == or if drop 2drop ret end
    0 let a n strip i in
        begin
            du-old @ if du-left @ 0 == if ret end du-map-new end
            a n i strip dce-cls @ du-map @ data-name-at
            let s k in
                k 0 == if ret end
                s k + i!
                du-names @ a s + k smap_get rot drop if data-keep else
                    drop
                    # (label.part)
                    1 let d in
                        while d k < if a s + d + u8@ '.' != d 1 == or else 0 end do d 1 + d! end
                        d k < if du-names @ a s + d smap_get rot drop if data-keep else drop end end
                    end
                end
            end
        again
    end
end

# ---- What is written --------------------------------------------------------

#put-data [*, addr:ptr, n:int | bss:int] -> [*]
# The output's data or bss: the units that stay.  A unit whose first line does not
# align it keeps the align of one left out before it.
word put-data
    let a n b in
        du-tab @ 0 == b bss-set @ 0 != and or if a n type ret end
        0 0 0 let i al:ptr aln in
            while i du-n @ < do
                du-tab @ as DataUnit i DataUnit.[]
                let u:DataUnit in
                    u.bss@ b == if
                        u.kept@ if
                            al if u.aligned@ not if al aln type nl end end
                            0 al!
                            u.start@ u.end@ over - type
                        elif u.align@ if
                            u.align@ al! u.align_len@ aln!
                        end
                    end
                end
                i 1 + i!
            end
        end
        # (what was added since)
        du-len b 8 * + @ let k in a k + n k - 0 max type end
    end
end
