# Of l2s.sl, the compiler: --emit-ir, and the assembly around the words: the program's start,
# its globals, its end.

# ---- --emit-ir: the definitions' ops ---------------------------------------
#
# The definitions' ops are printed once the program is read, before the passes
# and the emission, and nothing is built.  They are the ops logged for
# --preview (with its names of labels and let frames' words).

# A string literal's text as --preview has it (\\, \" and \n
# escaped already), in double quotes, escaped.
[*, addr:ptr | n:int] -> [*]
word tb-ir-escaped
    let a n in
        '"' tb-byte
        0
        let i in
            while i n < do
                a i + u8@
                let c in
                    c '\\' == i 1 + n < and if
                        c tb-byte a i + 1 + u8@ tb-byte 1 i+!
                    elif c '\t' == if "\\t" tb-append else
                    c '\r' == if "\\r" tb-append else
                    c 0xff == if
                        # (a \0, tagged 1, or a 0xff byte, tagged 2)
                        i 1 + n < if a i + 1 + u8@ else 0 end
                        let g in
                            g 2 == if c tb-byte else "\\x00" tb-append end
                            g is? [1 | 2] if 1 i+! end
                        end
                    else
                    c 32 < c 127 == or if
                        "\\x" tb-append
                        c 4 shr "0123456789abcdef" drop + u8@ tb-byte
                        c 15 band "0123456789abcdef" drop + u8@ tb-byte
                    else
                        c tb-byte
                    end end end end
                end
                1 i+!
            end
        end
        '"' tb-byte
    end
end

# A string literal's text (as --preview has it: in double quotes),
# escaped.
[* | text:StrRec] -> [*]
word tb-ir-string
    dup if
        str-text
        let sa sn in
            sn 2 >= and-if sa u8@ '"' == end
            if sa 1 + sn 2 - tb-ir-escaped else sa sn tb-append end
        end
    else
        drop "\"\"" tb-append
    end
end

# A float literal's op, or a list's of the bss.
[* | text:StrRec] -> [*]
word tb-ir-literal
    dup if
        str-text
        over u8@ '{' == if 2drop "bss_list_literal" tb-append ret end
        "literal " tb-append tb-append
    else
        drop "literal" tb-append
    end
end

# The label number the list_begin before this list_end took (its definition's
# ops from start).
[*, rec:LogOp | start:LogOp] -> [* | l:int]
word ir-list-label
    let r start in
        0
        let depth in
            r LogOp.size -
            let p:LogOp in
                while p start >= do
                    p.kind@ 14 == if 1 depth+! end
                    p.kind@ 13 == if
                        depth 0 == if p.a@ ret end
                        -1 depth+!
                    end
                    p LogOp.size - p!
                end
            end
        end
        -1
    end
end

# An op logged, as --emit-ir writes it.
[*, rec:LogOp | start:LogOp] -> [*]
word tb-ir-op
    over lg-buf - LogOp.size /
    let r:LogOp start i in
        i pv-sidec @ < if pv-side @ i 8 * + @ else 0 end
        r.a@ r.n@
        let side a n in
            r @
            match
                [1] => "literal " tb-append a tb-dec
                [2] => "literal " tb-append side tb-ir-string
                [3] => a u8@ '`' == if
                           # (a quotation: its $( )s' code, then syntax)
                           side if
                               ct-tb-n ct-tb-n @ 2 - !
                               side tb-ir-ct-text
                               ct-tb-n ct-tb-n @ 1 - !
                           else
                               "syntax" tb-append
                           end
                       else
                           "word " tb-append side if side str-text else a n end tb-append
                       end
                [4] => "branch_zero " tb-append a n tb-pv-target
                [5] => "jump " tb-append a n tb-pv-target
                [6] => "label " tb-append a n tb-pv-target
                [7] => "for_begin " tb-append a n side tb-ir-loop-side
                [8] => "for_end " tb-append a n side tb-ir-loop-side
                [9] => "ret" tb-append
                [17] => "err_ret" tb-append
                [10] => "match_select" tb-append
                [11] => "match_leave" tb-append
                [12] => "word_ptr " tb-append a n tb-append
                [13] => "list_begin L_list_" tb-append a tb-dec
                [14] => "list_end L_list_" tb-append r start ir-list-label tb-dec
                [15] => "for_drop" tb-append
                [16] => side tb-ir-literal
                [_] => "other" tb-append
            end
        end
    end
end

# A for loop's labels as --emit-ir writes them; the end label in the op's text
# (side) when compile-time code gave it.
[*, addr:ptr, n:int | side:StrRec] -> [*]
word tb-ir-loop-side
    dup 0 == if drop tb-ir-loop ret end
    str-text
    let a n sa sn in
        0
        let i in
            while i 8 + sn <= and-if sa i + 8 "'end': '" s= not end do 1 i+! end
            i 8 + sn > if a n tb-ir-loop ret end
            a n tb-append ' ' tb-byte
            sa i + 8 +
            let p in
                while p u8@ '\'' != p sa sn + < and do p u8@ tb-byte 1 p+! end
            end
        end
    end
end

# A for loop's labels as --emit-ir writes them (its end label taken right
# after its loop label).
[*, addr:ptr | n:int] -> [*]
word tb-ir-loop
    let a n in
        n if
            a n tb-append ' ' tb-byte a n tb-append
        else
            a as int tb-pv-label ' ' tb-byte
            a as int 0 >= a as int pv-lmc @ < and if pv-lm @ a as int 8 * + @ else 0 end
            let v in
                v if "L_for_end_" tb-append v 0xffffffff band 1 + tb-dec else "L_?" tb-append end
            end
        end
    end
end

var ir-keys                     # each definition's place for --emit-ir's order (by its index)

# A definition's place (its line, then its column): where the text the
# compiler made it from is (a struct's fields' words: the struct's name), else
# its keyword; a cimport's declarations are on the cimport's line, at their
# columns in their own lines.  Lines, not places in the text: a file imported
# twice under a prefix is a text of its own, its names longer.
[* | rec:Def] -> [* | key:int]
word ir-key
    dup Def.shown@ over Def.at@ over if drop else nip end
    over Def.line@ rot Def.file@
    let a l f:File in
        a 0 == if 0 ret end
        a in-cimp? if
            a
            let q in
                while q cimp-a @ > and-if q 1 - u8@ '\n' != end do -1 q+! end
                l 0 == if cimp-f @ cimp-ls @ file-line-of l! end
                l 12 shl a q - 1 + 4095 min bor
            end
            ret
        end
        l 0 == f 0 != and if
            a f.start@ >= a f.end@ < and if f a file-line-of l! end
        end
        l 12 shl a col-of 4095 min bor
    end
end

var ir-cts                      # the text of the ops of each word run in the compiler (by index)

# The text starts with the prefix.
[*, addr:ptr, n:int, prefix-addr:ptr | prefix-n:int] -> [* | bool]
word ir-starts?
    let a n pa pn in
        n pn < if 0 ret end
        a pn pa pn s=
    end
end

# A number's text (an integer's or a float's), not a word's
# that starts with a digit (2dup).
[*, addr:ptr | n:int] -> [* | bool]
word ir-number-text?
    let a n in
        a u8@ c-digit? a u8@ '-' == n 1 > and and-if a 1 + u8@ c-digit? end or not if 0 ret end
        0
        let i in
            while i n < do
                a i + u8@
                let c in
                    c c-digit? c '.' == or c 'e' == or c 'E' == or c '-' == or c '+' == or
                    not if 0 ret end
                end
                1 i+!
            end
        end
        1
    end
end

# A line of the ops --preview took of a compile-time body, as
# --emit-ir writes the op.
[*, addr:ptr | n:int] -> [*]
word tb-ir-ct-line
    let a n in
        while n 0 > and-if a u8@ 32 == end do 1 a+! -1 n+! end
        n 0 == if ret end
        # (an internal marker: <name>)
        a u8@ 1 == if
            "  word <" tb-append a 1 + n 1 - tb-append ">\n" tb-append ret
        end
        a n ir-number-text? if
            "  literal " tb-append a n tb-append '\n' tb-byte ret
        end
        a u8@ '"' == if
            "  literal " tb-append a n ct-str tb-ir-string '\n' tb-byte ret
        end
        n 2 > and-if a 1 + u8@ 2 == end if
            a u8@ '[' == if "  list_begin " tb-append a 2 + n 2 - tb-append '\n' tb-byte ret end
            a u8@ ']' == if "  list_end " tb-append a 2 + n 2 - tb-append '\n' tb-byte ret end
        end
        a u8@ '&' == n 1 > and if
            "  word_ptr " tb-append a 1 + n 1 - tb-append '\n' tb-byte ret
        end
        a n "for_begin {'loop': '" ir-starts? a n "for_end {'loop': '" ir-starts? or if
            # (for_begin {'loop': 'A', 'end': 'B'}: for_begin A B)
            a u8@ 'f' == a 4 + u8@ 'b' == and if 20 else 18 end
            let k in
                "  " tb-append a k 11 - tb-append ' ' tb-byte
                a k +
                let p in
                    while p u8@ '\'' != do p u8@ tb-byte 1 p+! end
                    ' ' tb-byte
                    11 p+!
                    while p u8@ '\'' != do p u8@ tb-byte 1 p+! end
                end
            end
            '\n' tb-byte ret
        end
        a n "branch_zero " ir-starts? a n "jump " ir-starts? or a n "label " ir-starts? or
        a n "ret" s= or a n "match_select" s= or a n "match_leave" s= or a n "for_drop" s= or a n "err_ret" s= or
        a n "syntax" s= or a n "binding" s= or if
            "  " tb-append a n tb-append '\n' tb-byte ret
        end
        a n "binding" ir-starts? n 8 > and and-if a 7 + u8@ 2 == end if
            "  binding " tb-append a 8 + n 8 - tb-append '\n' tb-byte ret
        end
        a n "[" s= if "  list_begin\n" tb-append ret end
        a n "]" s= if "  list_end\n" tb-append ret end
        "  word " tb-append a n tb-append '\n' tb-byte
    end
end

# The ops --preview took of a compile-time body (its lines), as
# --emit-ir writes them.
[* | rec:StrRec] -> [*]
word tb-ir-ct-text
    str-text
    let a n in
        0 0
        let i st in
            while i n < do
                a i + u8@ '\n' == if
                    a st + i st - tb-ir-ct-line
                    i 1 + st!
                end
                1 i+!
            end
            a st + n st - tb-ir-ct-line
        end
    end
end

# A definition whose place is in the program's own files: one in a file's
# text, or made from a place in one; one compile-time code emitted or
# registered is placed at its keyword's origin (the stdlib's quotation that
# emitted it, or no file for a text ct-def-register-source read).
[* | entry:Entry] -> [* | bool]
word ir-own-def?
    dup lw-rec dup Def.intext@ swap Def.shown@ or if drop 1 ret end
    def-origin
    let k m in
        k 8 != if 1 ret end
        m "path" map-lookup
        let vk vp found in
            found not vk 0 == or if 1 ret end
            vp str-text
            let a n in
                n 0 > and-if a u8@ '<' == end if 0 ret end
                a n "/stdlib/" has-text? not
            end
        end
    end
end

# A definition's place (ir-key); one compile-time code emitted
# (not in a file's text, nor made from a place in one) at its keyword's
# origin.
[* | entry:Entry] -> [* | key:int]
word ir-def-key
    dup lw-rec dup Def.intext@ swap Def.shown@ or if lw-rec ir-key ret end
    dup def-origin
    let e k m in
        k 8 != if e lw-rec ir-key ret end
        m "start_line" map-lookup
        let lk lv lf in
            m "start_column" map-lookup
            let ck cv cf in
                lf cf and not if e lw-rec ir-key ret end
                lv 12 shl cv 4095 min bor
            end
        end
    end
end

# Its place (ir-keys).
[* | entry:Entry] -> [* | key:int]
word ir-place dict - Entry.size / 8 * ir-keys @ + @ end

# The two records' files have one path.
[*, r1:Def | r2:Def] -> [* | bool]
word ir-same-path?
    Def.file@ swap Def.file@
    let f2 f1 in
        f1 0 == f2 0 == or if 0 ret end
        f1 file-abs-path str-text f2 file-abs-path str-text s=
    end
end

# e1's definition comes before e2's (its file's path, then
# its place in the file, then its name).
[*, e1:Entry | e2:Entry] -> [* | bool]
word ir-before?
    over over ir-pe lw-rec swap ir-pe lw-rec
    let e1:Entry e2:Entry r2:Def r1:Def in
        # (one file, or one file's path imported twice)
        r1.file@ r2.file@ == r1 r2 ir-same-path? or if
            e1 ir-place e2 ir-place != if e1 ir-place e2 ir-place < ret end
            # (one place: by name)
            e1.name@ e1.name_len@ e2.name@ e2.name_len@
            let a1 n1 a2 n2 in
                0
                let i in
                    while i n1 < i n2 < and do
                        a1 i + u8@ a2 i + u8@ != if a1 i + u8@ a2 i + u8@ < ret end
                        1 i+!
                    end
                end
                n1 n2 < ret
            end
        end
        r1.file@ dup if file-abs-path str-text else drop 0 0 end
        r2.file@ dup if file-abs-path str-text else drop 0 0 end
        let a1 n1 a2 n2 in
            0
            let i in
                while i n1 < i n2 < and do
                    a1 i + u8@ a2 i + u8@ != if a1 i + u8@ a2 i + u8@ < ret end
                    1 i+!
                end
            end
            n1 n2 <
        end
    end
end

var ir-text 16                  # --emit-ir's text (address, length), printed once the
                                # program's emission checks pass

var ir-alt                      # each definition's entry its place is taken from (by its index)

# The entry whose place a definition is listed at: the C function that
# took over its name: the extern's place is kept, or its own.
[* | entry:Entry] -> [* | entry:Entry]
word ir-pe-of
    dup Entry.name@ over Entry.name_len@ find-name
    let e c in
        c 0 != c e != and and-if c Entry.kind@ 7 == end if c else e end
    end
end

# Its ir-pe-of, kept at ir-alt.
[* | entry:Entry] -> [* | entry:Entry]
word ir-pe dict - Entry.size / 8 * ir-alt @ + @ end

# The words of the program's own files (the definition of each name
# that is seen, its ops logged), in the order of their places, their ops as
# --emit-ir prints them, kept at ir-text.
[*] -> [*]
word ir-print
    nwords @ 8 * 8 + halloc ir-keys swap !
    nwords @ 8 * 8 + halloc ir-cts swap !
    nwords @ 8 * 8 + halloc ir-alt swap !
    pv-fmn @ 8 * 8 + halloc 0
    let es ne in
        0
        let i in
            while i pv-fmn @ < do
                pv-fm @ i ShownDef.[] ShownDef.entry@
                let e:Entry in
                    # (a word made compile-only by a compile-only word in it
                    # is a regular word in the list)
                    e.kind@ is? [0 | 2]
                    e.kind@ 6 == if
                        taints e dict - Entry.size / Taint.[] Taint.has@ 1 == or
                        e.flags@ 0x4000000 band 0 != or
                        pv-fm @ i ShownDef.[] ShownDef.kind@ 0 != or
                    end
                    e.flags@ 16 band 0 == and
                    and-if e ir-pe-of lw-rec Def.file@ own-file? e ir-pe-of ir-own-def? and end
                    # (the selected definition of its name; a C function
                    # that took over its name leaves it the name's)
                    and-if e.name@ e.name_len@ find-name dup e == swap dup if Entry.kind@ 7 == else drop 0 end or end
                    # (a word run in the compiler: the ops --preview took of
                    # its body as it was read)
                    and-if e lw-rec Def.logged@ e.kind@ 6 == pv-fm @ i ShownDef.[] ShownDef.kind@ 0 != and or end
                    if
                        e.kind@ 6 == if pv-fm @ i ShownDef.[] ShownDef.kind@ else 0 end
                        e dict - Entry.size / 8 * ir-cts @ + swap !
                        e ir-pe-of e dict - Entry.size / 8 * ir-alt @ + over !
                        ir-def-key e dict - Entry.size / 8 * ir-keys @ + swap !
                        # (in order: an insertion)
                        ne
                        let j in
                            while j 0 > and-if e es j 1 - 8 * + @ ir-before? end do
                                es j 8 * + es j 1 - 8 * + @ !
                                -1 j+!
                            end
                            es j 8 * + e !
                        end
                        1 ne+!
                    end
                end
                1 i+!
            end
        end
        ct-tb-n @
        let s in
            0
            let i in
                while i ne < do
                    es i 8 * + @
                    dup lw-rec
                    let e:Entry r:Def in
                        "word " tb-append e.name@ e.name_len@ tb-append '\n' tb-byte
                        e dict - Entry.size / 8 * ir-cts @ + @ dup if
                            tb-ir-ct-text
                        else
                            drop
                            r.ops@
                            let p in
                                while p r.ops_end@ < do
                                    "  " tb-append p r.ops@ tb-ir-op '\n' tb-byte
                                    LogOp.size p+!
                                end
                            end
                        end
                        "end\n" tb-append
                    end
                    1 i+!
                end
            end
            ct-tb-n @ s - dup 1 max halloc
            let n b in
                b ct-tb s + n memmove
                ir-text b ! ir-text 8 + n !
            end
            ct-tb-n s !
        end
        es hfree
        ir-keys @ hfree
        ir-cts @ hfree
        ir-alt @ hfree
    end
end

# ---- The program around its words -------------------------------------------

[*] -> [*]
word put-syscall
    "w_syscall:" say
    syscall-body say-asm-lines
    "    ret" say
end

# A program that declares callbacks runs with thread headers on from its
# start (l2_threads_init: the main thread's is before __tls_main, its C calls'
# record l2_c_stacks), so that a callback C calls on a thread the program
# did not start (pthread_create's, a C library's) finds whether it is one:
# the header's last cell is the thread pointer ([fs:0]) of the thread it
# belongs to.  Such a thread gets a header, a block of the stdlib's state,
# a capture block and stacks of its own at its first callback
# (put-cb-attach, kept until the program ends).  Without a C library (no
# thread pointer) there is no such thread and the headers stay off.  The
# header's cells are core.sl's TLS_HDR_.
[*] -> [*]
word put-threads-init
    "l2_threads_init:\n    lea rsi, [rel __tls_main - 128]\n    mov [rsi], rsi\n    lea rax, [rel __tls_main]\n" put
    "    mov [rsi + 8], rax\n    lea rax, [rel list_capture_sp]\n    mov [rsi + 16], rax\n" put
    "    lea rax, [rel dstack_top]\n    mov [rsi + 24], rax\n    lea rax, [rel dstack]\n    mov [rsi + 32], rax\n" put
    "    lea rax, [rel l2_c_stacks]\n    mov [rsi + 40], rax\n    mov edi, 0x1003\n    add rsi, 64\n" put
    "    mov eax, 158\n    syscall\n    sub rsi, 64\n    test rax, rax\n    jnz .off\n    mov rax, [rsi + 64]\n" put
    "    test rax, rax\n    jz .off\n    mov edi, 0x1001\n    mov eax, 158\n    syscall\n    test rax, rax\n" put
    "    jnz .off\n    mov qword [rel l2_tls_on], 1\n" put
    ".off:\n    ret" say
end

# That call's code: to memcheck.sl's check, when the program has one.
[*] -> [*]
word put-mc-sys
    "_mc_sys" find-name 0 == if "__l2_mc_sys:\n    ret" say ret end
    "__l2_mc_sys:\n    pushfq\n    cmp qword [rel __l2_mc_hook], 0\n    je .none\n    popfq" say
    "    jmp [rel __l2_mc_sys_hook]\n.none:\n    popfq\n    ret" say
end

# A call of memcheck.sl's _mc_at_exit ([* | status:int] -> [* | status:int]) with
# the status in the register (reg: its name), when the program has it.
[*, reg:ptr | n:int] -> [*]
word put-mc-call
    tc-checks? if 2dup "_tc_at_exit" put-exit-call end
    "_mc_at_exit" put-exit-call
end

[*, reg:ptr, n:int, word:ptr | wn:int] -> [*]
word put-exit-call
    find-name
    let ra rn e in
        e if
            "    sub r12, 8\n    mov [r12], " put ra rn put nl
            "    call " put e Entry.name@ e Entry.name_len@ put-name nl
            "    mov " put ra rn put ", [r12]\n    add r12, 8" say
        end
    end
end

# --check-memory's exit (rdi: the status): the last checks, then exit.
[*] -> [*]
word put-mc-exit
    "__l2_mc_exit:" say
    "rdi" put-mc-call
    "    mov eax, 60\n    syscall" say
    mc-sys? if put-mc-sys end
end

# The program's own of C's word (malloc and the like, k its number): a
# jump to memcheck.sl's entry; without it (entry 0) the extern that
# extern-entry left a comment.
[*, entry:Entry, k:int, name:ptr | n:int] -> [*]
word put-mc-c-name
    let e:Entry k a n in
        e if
            "global " put a n put ":function\n" put
            a n put ":\n    lea rax, [rel __l2_mc_c]\n    mov r10d, " put k put-dec
            "\n    jmp " put e.name@ e.name_len@ put-name nl
        else
            "extern " put a n put nl
        end
    end
end

# --check-memory of a program that calls C functions: its malloc, free,
# calloc and realloc, which the C libraries' calls reach too, and the
# table of the C library's own.
[*] -> [*]
word put-mc-c
    code on @ "\nextern " has-text? code on @ "\n;extern " has-text? or not if ret end
    "_mc_c_entry" find-name
    dup 0 "malloc" put-mc-c-name dup 1 "free" put-mc-c-name
    dup 2 "calloc" put-mc-c-name dup 3 "realloc" put-mc-c-name
    if
        "extern __libc_malloc\nextern __libc_free\nextern __libc_calloc\nextern __libc_realloc" say
        "section .data\nalign 8\n__l2_mc_c: dq __libc_malloc, __libc_free, __libc_calloc, __libc_realloc\nsection .text" say
    end
end

# The program's code finds the main thread's block through GS.
[*] -> [* | bool]
word gs-used?
    gs-st @ 2 band 0 == if 0 ret end
    own-start @ if 1 ret end
    code on @ "[gs:152]" has-text?
end

# l2_gs_start: GS made the main thread's header (128 bytes before its
# block; its cells are filled in once threads start, see core.sl's tls)
# before any of the program's code runs; the registers are kept.
[*] -> [*]
word put-gs-start
    gs-used? opt-lib @ not and not if ret end
    "l2_gs_start:\n    push rax\n    push rcx\n    push rsi\n    push rdi\n    push r11\n" put
    "    lea rsi, [rel __tls_main - 128]\n    mov edi, 0x1001\n    mov eax, 158\n    syscall\n" put
    "    test rax, rax\n    jnz .refused\n    pop r11\n    pop rdi\n    pop rsi\n    pop rcx\n    pop rax\n    ret\n" put
    ".refused:\n    mov edi, 2\n    lea rsi, [rel l2_gs_text]\n    mov edx, 69\n    mov eax, 1\n    syscall\n" put
    "    mov edi, 70\n    mov eax, 231\n    syscall" say
    "l2_gs_text: db \"error: the system refuses to set GS (arch_prctl): build with --no-gs\", 10" say
end

# The default start: argc and argv kept, the stacks set, main called, the
# value it leaves the exit code.
[*] -> [*]
word put-start
    "global _start" say
    "_start:" say
    "    mov rdi, [rsp]" say
    "    lea rsi, [rsp + 8]" say
    "    mov [rel sys_argc], rdi" say
    "    mov [rel sys_argv], rsi" say
    "    lea r12, [rel dstack_top]" say
    "    lea r13, [rel rstack_top]" say
    gs-used? if "    call l2_gs_start" say end
    c-cbs @ if "    call l2_threads_init" say end
    put-start-checks
    opt-live @ if "    call w_live_2dstart" say end
    "    call w_main" say
    "    xor edi, edi" say
    "    lea rcx, [rel dstack_top]" say
    "    cmp r12, rcx" say
    "    je .exit" say
    "    mov rdi, [r12]" say
    ".exit:" say
    opt-live @ if "    push rdi\n    call w_live_2dstop\n    pop rdi" say end
    mc-on? tc-checks? or if "    jmp __l2_mc_exit" say ret end
    # (--live: its thread ends with the program)
    opt-live @ if "    mov eax, 231" else "    mov eax, 60" end say
    "    syscall" say
end

# --libc: the C library starts the program; its main runs the L2 main
# and returns the value it leaves
[*] -> [*]
word put-libc-main
    "global main" say
    "main:" say
    "    push rbx" say
    "    push rbp" say
    "    push r12" say
    "    push r13" say
    "    push r14" say
    "    push r15" say
    "    sub rsp, 8" say
    "    mov [rel sys_argc], rdi" say
    "    mov [rel sys_argv], rsi" say
    "    lea r12, [rel dstack_top]" say
    "    lea r13, [rel rstack_top]" say
    gs-used? if "    call l2_gs_start" say end
    c-cbs @ if "    call l2_threads_init" say end
    put-start-checks
    opt-live @ if "    call w_live_2dstart" say end
    "    call w_main" say
    "    mov rax, 0" say
    "    lea rcx, [rel dstack_top]" say
    "    cmp r12, rcx" say
    "    je .no_exit_value" say
    "    mov rax, [r12]" say
    ".no_exit_value:" say
    opt-live @ if "    push rax\n    push rax\n    call w_live_2dstop\n    pop rax\n    pop rax" say end
    mc-on? tc-checks? or if "rax" put-mc-call end
    "    add rsp, 8" say
    "    pop r15" say
    "    pop r14" say
    "    pop r13" say
    "    pop r12" say
    "    pop rbp" say
    "    pop rbx" say
    "    ret" say
end

# The runtime's labels other code reaches (first: an :asm body may name
# them extern, which nasm takes only after their definition); a library's
# weak, so that a program linking it (or two libraries) has one of each.
# The stacks' sizes before them: in the header, so that nasm in parallel parts
# (np-plan) repeats them in each.
[*] -> [*]
word put-runtime-globals
    "%define DSTK_BYTES " put opt-dsz @ dup 0 == if drop 65536 end put-dec nl
    "%define RSTK_BYTES " put opt-rsz @ dup 0 == if drop 65536 end put-dec nl
    "%define TLS_BYTES 65536" say
    opt-rtx @ if
        "extern sys_argc\nextern sys_argv\nextern dstack\nextern dstack_top\nextern rstack\nextern rstack_top" say
        # (the eval library's code between two labels: --leak-check traces
        # the program's own calls, not the library's)
        mod-on @ not if "l2s_lib_text_lo:" say end
        ret
    end
    "sys_argc" rt-data
    "sys_argv" rt-data
    # (libl2's eval reads the program's stack)
    "dstack" rt-data
    "dstack_top" rt-data
    "rstack" rt-data
    "rstack_top" rt-data
    "section .data\nalign 8" say
    "sys_argc: dq 0" say
    "sys_argv: dq 0" say
    "section .text" say
end

# A library's words, global (each the definition its name selects, written,
# not inline, compile-only or an extern; typed functions, so a host taking one
# gets no copy of its code).
[*] -> [*]
word put-lib-globals
    0
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e Entry.label@ 0 >= e Entry.flags@ 68 band 0 == and
                e Entry.flags@ 144 band 144 != and
                e Entry.kind@ 0 == and
                and-if e extern-label? not end
                and-if e Entry.name@ e Entry.name_len@ find-name e == end
                and-if e Entry.name@ e Entry.name_len@ "<top>" s= not end
                if
                    "global " put
                    obuf @ e Entry.label@ +
                    let p in
                        while p u8@ ':' != do
                            p u8@ emit 1 p+!
                        end
                    end
                    ":function" say
                end
            end
            1 i+!
        end
    end
end

# A runtime buffer global (:data), weak in a library; one with
# --emit-header has its own of those only the compiler's code names (nasm
# wants the others, which code declares extern, global).
[*, addr:ptr | n:int] -> [*]
word rt-data
    opt-hdr @ if 2dup " sys_argc sys_argv dstack dstack_top " hd-listed? not if 2drop ret end end
    "global " put put
    opt-lib @ if ":data weak" else ":data" end put nl
end

# After the program's words: syscall, the start (unless the program has its
# own), the strings, and the runtime's stacks and buffers.
[*] -> [*]
word epilogue
    # (--debug: code the compiler makes is <generated>: the source file's line
    # sequence ends with its words)
    opt-debug @ if "%line 1+1 \"<generated>\"" say end
    put-aliases
    put-extern-labels
    opt-live @ if live-stubs end
    dict dce-named? if put-syscall end
    opt-lib @ if
        # (--emit-header: C's functions alone)
        opt-hdr @ if hd-put-functions else
            put-lib-globals
            opt-cabi @ if
                put-sysv-wrappers
            end
        end
        # (a library's :asm _start calls main too)
        own-start @ "main" find-name 0 != and if
            "main:" say
            "    jmp w_main" say
        end
    else
        own-start @ if
            # (main by that name, for the :asm _start, which calls it)
            "main:" say
            "    jmp w_main" say
        elif opt-libc @ if
            put-libc-main
        else
            put-start
        end
    end
    put-check-routines
    c-cbs @ opt-lib @ not and own-start @ not and if put-threads-init end
    put-gs-start
    opt-rtx @ mod-on @ not and if "l2s_lib_text_hi:" say end
    # (the strings and floats: read-only)
    "section .rodata" say
    # (the strings the code kept names: none of the dropped words' only)
    str-used
    let used in
        nstrings @ for
            nstrings @ r@ -
            let k in
                used if used k + u8@ else 1 end
                # (an embedded file: put-embeds's)
                embeds @ if k strings entry @ embed-of not and end
                if
                    "S" put k put-dec ": db " put
                    k strings entry dup Text.at@ swap Text.len@
                    let a n in
                        # (", " between the bytes)
                        n for
                            a n + r@ - u8@ put-dec ", " put
                        end
                    end
                    "0" say
                end
            end
        end
        used if used hfree end
    end
    put-flts
    "section .data" say
    put-late-matches
    opt-se @ if
        # (meta.sl's `extern l2_source_catalog:weak` made a comment: the
        # catalog is defined below, and nasm 2.x does not take an extern of
        # a label the file defines)
        ct-data ct-data-n @
        let a n in
            0
            let i in
                while i 29 + n <= do
                    a i + u8@ 'e' == if
                        a i + 29 "extern l2_source_catalog:weak" s=
                        i 0 == or-if a i + 1 - u8@ is? ['\n' | ' ' | '\t'] end and
                        if a i + ';' u8! end
                    end
                    1 i+!
                end
            end
        end
    end
    ct-data ct-data-n @ 0 put-data
    # (a --debug library: the table names its words for its DWARF
    # information, frame-table's; its labels are its own)
    opt-ch @ opt-lib @ not opt-debug @ or and if
        put-crash-data
    end
    opt-wt @ if
        put-word-table
    end
    opt-live @ if
        put-live-info
    end
    opt-se @ if
        put-source-embed
    end
    embeds @ if str-used dup put-embeds dup if hfree else drop end end
    "section .bss" say
    nbss @ if "[rel bss_list_" nbss @ refs-used else 0 end
    let used in
        nbss @ for i in
            used if used i + u8@ else 1 end if
                "alignb 16" say
                "bss_list_" put i put-dec ": resq " put i bss entry @ 1 + put-dec nl
            end
        end
        used if used hfree end
    end
    ct-pre-n @ if
        "section .text" say
        ct-pre ct-pre-n @ put
        "section .bss" say
    end
    put-ct-bss
    opt-ch @ if rt-crash-bss end
    fault-line? if
        "alignb 16" say
        "__l2_fault_stack: resb 16384" say
    end
    opt-cov @ if
        "alignb 4096" say
        "__l2_points: resb " put cov-size put-dec nl
    end
    # (compile-time code's bss in place of the runtime's has its symbols)
    bss-set @ opt-rtx @ or if
        opt-rtx @ if
            "extern list_capture_sp\nextern list_capture_stack\nextern l2_tls_on\nextern __tls_main" say
        end
        "alignb 8" say
        "l2_c_stacks: resq 2" say
        ret
    end
    # (the stacks at 64-byte boundaries, so their tops are at one too
    # with the default sizes: where in a cache line the top cells sit
    # otherwise followed the program's data, and moved a hot loop's time
    # by some 7%)
    "alignb 64" say
    opt-sg @ if
        "dstack_guard: resb 8192" say
    end
    "dstack: resb " put opt-dsz @ dup 0 == if drop 65536 end put-dec nl
    "dstack_top:" say
    opt-hdr @ if "l2_ch_dtop:" say end
    # (some room between the top and the next guard page: -O1 code loads the
    # cell at r12 ahead, an empty stack's too, and `10 dump` shows cells past
    # the live ones)
    opt-sg @ if "resb 4096" say end
    "alignb 64" say
    opt-sg @ if
        "rstack_guard: resb 8192" say
    end
    "rstack: resb " put opt-rsz @ dup 0 == if drop 65536 end put-dec nl
    "rstack_top:" say
    opt-hdr @ if "l2_ch_rtop:" say end
    "list_capture_sp" rt-data
    "list_capture_stack" rt-data
    "l2_tls_on" rt-data
    "alignb 16" say
    "list_capture_sp: resq 1" say
    "list_capture_stack: resq 1024" say
    # (set while threads run: the code finds its thread's state through GS)
    "l2_tls_on: resq 1" say
    # (the main thread's block of the stdlib's state: core.sl's tls)
    "__tls_main" rt-data
    # (its header 128 bytes before it, as every thread's)
    "alignb 64" say
    "resb 128" say
    "__tls_main: resb 65536" say
    "l2_c_stacks: resq 2" say
end
