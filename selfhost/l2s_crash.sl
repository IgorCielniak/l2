# l2s's crash handler (--crash-handler, --debug): what a program says when it
# crashes, and the table that gives it the source lines.
#
#   error: segmentation fault in word get at a.sl:4: reading address 8 (a null pointer?)
#     called from use at a.sl:9
#     called from main at a.sl:14
#
# The table, __l2_lines, has a row for each piece of code of another line:
# its place (a file and a line) and its site.  A site says that the code is
# of a word copied into its caller, or of a macro: its name, where it was
# called, and the site that call is in.  So the words on the way are named,
# copied or called.  --debug's lines are its %line's (see l2s_dwarf.sl).
# Without --debug they are the ops' places, which go with the code as
# notes, `;%l2ln KEY`, the KEY a place and a site in one number (crl-pack).
#
# The table is read only and holds no addresses (they are counted from
# ..@l2dw_text, the code's start), so a damaged program still has it.

import short_circuit.sl
global crl-defs         # the program's words' places, in the order of the
global crl-defs-n       # crash handler's table (__l2_crash_nK)

# A copied word: what it is called, where, and the site it was called in.
struct CrashSite
    field name ptr
    field len int
    field call int          # the call's place (file << 22 | line)
    field up int            # (an id, 0: in the word the code belongs to)
end

global crl-tab           # the sites (a buffer of CrashSite), ids from 1
global crl-len
global crl-cap
global crl-heads         # their chains by hash (ids), and each one's next
global crl-next
global crl-next-cap
global crl-site          # the site of the ops being written
global crl-call          # the place of the op being written
global crl-asm-at        # where the :asm word being read is defined
global crl-last          # the last note's key
global crl-memo-from     # crl-nest's last answer: the site,
global crl-memo-name     # the word's name,
global crl-memo-call     # the call's place,
global crl-memo-to       # and the site made of them

const CRL_HASHES 4096
# (a place of no file)
const CRL_NOWHERE 0xffc00000

#crl-on? [*] -> [* | flag:flag]
# The ops' places are written as notes for the table.
word crl-on? opt-annot @ 8 band end

#crl-begin [*] -> [*]
# --crash-handler without --debug: the notes are wanted (not with the options
# that write notes of their own).
word crl-begin
    opt-ch @ opt-debug @ opt-lib @ or opt-annot @ or opt-pgo @ or opt-prof @ or not and if opt-annot 8 ! end
end

#crl-rec [* | id:int] -> [* | s:CrashSite]
word crl-rec 1 - crl-tab @ as CrashSite swap CrashSite.[] end

#crl-make [*, name:ptr, len:int, call:int | up:int] -> [* | id:int]
# The site's id, made when there is none.
word crl-make
    let a n call up in
        crl-heads @ 0 == if CRL_HASHES 8 * halloc crl-heads! crl-heads @ CRL_HASHES 8 * 0 fill-bytes end
        a 4 shr call 31 * + up 131 * + CRL_HASHES 1 - band 8 * crl-heads @ +
        let head in
            head @
            while dup do
                dup crl-rec
                let s:CrashSite in
                    s.name@ a == s.call@ call == and s.up@ up == and s.len@ n == and if ret end
                end
                crl-next @ swap 8 * + @
            end
            drop
            crl-tab CrashSite.size oa-room
            crl-tab @ crl-len @ +
            let s:CrashSite in a s.name! n s.len! call s.call! up s.up! end
            CrashSite.size crl-len+!
            crl-len @ CrashSite.size /
            let id in
                id crl-next-cap @ >= if
                    id 2 * 1024 max crl-next-cap!
                    crl-next @ if crl-next @ crl-next-cap @ 8 * hrealloc else crl-next-cap @ 8 * halloc end crl-next!
                end
                crl-next @ id 8 * + head @ !
                head id !
                id
            end
        end
    end
end

#crl-place [* | place] -> [* | p:int]
# An op's place (see cfg-place) as the table has it: file << 22 | line
# (CRL_NOWHERE for one the parser hid).
word crl-place
    let pl in
        pl 7 band dup 1 == swap 4 == or if CRL_NOWHERE ret end
        pl 1 47 shl 1 - band -8 band as File
        let f in
            f 0 == if CRL_NOWHERE ret end
            f files - File.size / 1022 min 22 shl pl 47 shr 0x3fffff min bor
        end
    end
end

#crl-pack [*, place | site:int] -> [* | key:int]
# The place and the site in one number, its low three bits free (0: no
# place).
word crl-pack
    let pl site in
        pl 0 == if 0 ret end
        site 35 shl pl crl-place 3 shl bor
    end
end

#crl-nest-site [*, site:int, name:ptr, len:int | call:int] -> [* | site':int]
# The site when the word its code is in is itself copied, called at the
# place.
word crl-nest-site
    let s a n call in
        s 0 == if a n call 0 crl-make ret end
        s crl-rec
        let r:CrashSite in
            r.name@ r.len@ r.call@ r.up@ a n call crl-nest-site crl-make
        end
    end
end

#crl-nest [*, key:int, entry:Entry | call-key:int] -> [* | key':int]
# An op's key in the copy of the word it is of, called at the other key's
# place (an op with none is at the call).
word crl-nest
    let k e:Entry c in
        k 0 == if c ret end
        c 3 shr 0xffffffff band c!
        k 35 shr
        let s in
            s crl-memo-from @ == e.name@ crl-memo-name @ == and c crl-memo-call @ == and crl-memo-to @ 0 != and not if
                s crl-memo-from! e.name@ crl-memo-name! c crl-memo-call!
                s e.name@ e.name_len@ c crl-nest-site crl-memo-to!
            end
        end
        crl-memo-to @ 35 shl k 1 35 shl 1 - band bor
    end
end

#crl-enter [* | entry:Entry] -> [*]
# The ops written next are the word's, copied at the op being written.
word crl-enter
    let e:Entry in
        e.name@ e.name_len@ crl-call @ 0 == if CRL_NOWHERE else crl-call @ crl-place end crl-site @ crl-make crl-site!
    end
end

#crl-key-text [* | key:int] -> [* | s:ptr]
# The note of the key, a C string (0: none).
word crl-key-text
    let k in
        k 0 == if 0 ret end
        tx-begin "    ;%l2ln " tx-append k 3 shr tx-int tx-string
        g_ir_last_loc k !
    end
end

#crl-note-rc [*, kind | place] -> [*]
# In a build written from the ops: the op's note, before its code.
word crl-note-rc
    dup crl-call!
    # (a build written from the tokens has its notes from them)
    rc-plain? not if 2drop ret end
    let k pl in
        k 4 == k 5 == or k 15 == or k 20 == or k 21 == or k 23 == or if ret end
        pl crl-site @ crl-pack
        let key in
            key 0 == key crl-last @ == or if ret end
            key crl-last!
            "    ;%l2ln " type key 3 shr put-dec nl
        end
    end
end

#crl-defs-begin [* | n:int] -> [*]
word crl-defs-begin
    crl-defs @ if crl-defs @ hfree end
    dup crl-defs-n! 1 + 8 * halloc crl-defs!
end

#crl-def [*, i:int | entry:Entry] -> [*]
# Where the i-th word of the table is defined.
word crl-def
    def-name-at
    let i a in
        a if a addr-file else 0 end
        let f in
            f if f files - File.size / 1022 min 22 shl f a file-line-of 0x3fffff min bor else CRL_NOWHERE end
            crl-defs @ i 8 * + swap !
        end
    end
end

#crl-asm-placed [*] -> [*]
# An :asm word's ops are at its definition (they were made at its end).
word crl-asm-placed
    rc-st? opt-cfg @ and not if ret end
    rc-flush
    rc-n @ for i in rc-ln @ i 8 * + crl-asm-at @ ! end
end

#crl-note-token [*] -> [*]
# In a build written from the tokens (--check-dstack's, --check-rstack's): the
# token's note.
word crl-note-token
    ov-place 0 crl-pack
    let key in
        key 0 == key crl-last @ == or if ret end
        key crl-last!
        "    ;%l2ln " type key 3 shr put-dec nl
    end
end

#crl-place! [* | p:int] -> [*]
# The frame pass: the code after here is of that place.
word crl-place!
    let p in
        p 0x3fffff band 0 == p 22 shr 1022 >= or if
            -1 pf-cfile swap ! 0 pf-cline swap !
        else
            p 22 shr files entry dw-path pf-file-no pf-cfile swap !
            p 0x3fffff band pf-cline swap !
        end
    end
end

#crl-word [* | i:int] -> [*]
# The frame pass: the i-th word's code starts.  Until its first note it is
# at its definition's place (an :asm word all of it).
word crl-word
    dup crl-on? 0 != swap crl-defs-n @ < and if 8 * crl-defs @ + @ crl-place! else drop end
end

#crl-line [*, p:ptr | end:ptr] -> [*]
# The frame pass: a line `;%l2ln KEY`, the code after it is of that place and
# site.
word crl-line
    over - dup 12 > and-if over 11 "    ;%l2ln " s= end not if 2drop ret end
    drop 11 + 20 pf-dw-num drop
    let k in
        k 0xffffffff band crl-place!
        k 32 shr dw-at!
    end
end

# ---- The table

# What the table says of a site, --debug's (a macro's expansion) or a copied
# word's.
struct SiteText
    field name ptr
    field len int
    field macro int         # 1: a macro
    field path ptr          # the call's file, as %line has it (0: not known)
    field path_len int
    field line int
    field up int
end

# A name written.
struct CrashName
    field name ptr
    field at int            # where it is in the table's text
    field next int          # the next of its hash (an id, from 1; 0: none)
end

global crl-names         # the names written (a buffer of CrashName)
global crl-names-len
global crl-names-cap
global crl-name-heads    # their chains by hash
global crl-text-at       # how long the text is

#crl-site-of [*, id:int | t:SiteText] -> [*]
word crl-site-of
    let id t:SiteText in
        opt-debug @ if
            id dw-rec
            let q:DwExp in
                q.name@ t.name! q.len@ t.len! 1 t.macro!
                q.cpath@ t.path! q.cpath_len@ t.path_len! q.cline@ t.line!
                q.up@ t.up!
            end
        else
            id crl-rec
            let s:CrashSite in
                s.name@ t.name! s.len@ t.len! 0 t.macro! s.up@ t.up!
                s.call@ 0x3fffff band t.line!
                s.call@ 22 shr
                let f in
                    f 1022 >= if 0 0 else f files entry dw-path end t.path_len! t.path!
                end
            end
        end
    end
end

#crl-place-out [*, file:int | line:int] -> [*]
# A place as a cell of the table (file -1: none).
word crl-place-out
    let f l in
        f 0 < f 1022 > or l 0 <= or if CRL_NOWHERE else f 22 shl l 0x3fffff min bor end put-dec
    end
end

#crl-name-out [*, name:ptr | len:int] -> [* | at:int]
# The name in the table's text, written when it is new: where it is.
word crl-name-out
    let a n in
        a 4 shr CRL_HASHES 1 - band 8 * crl-name-heads @ +
        let head in
            head @
            while dup do
                1 - crl-names @ as CrashName swap CrashName.[]
                dup CrashName.name@ a == if CrashName.at@ ret end
                CrashName.next@
            end
            drop
            crl-names CrashName.size oa-room
            crl-names @ crl-names-len @ +
            let t:CrashName in a t.name! crl-text-at @ t.at! head @ t.next! end
            CrashName.size crl-names-len+!
            head crl-names-len @ CrashName.size / !
        end
        n if "    " type a n put-db-bytes end
        crl-text-at @ n crl-text-at+!
    end
end

#crl-path-named [*, path:ptr | len:int] -> [*, path:ptr | len:int]
# A file's path as a report says it: one of the compiler's own library is
# told from the compiler's directory (stdlib/mem.sl), wherever that is.
word crl-path-named
    let a n in
        0 incs entry text-of let root rn in
            # (the directory's text ends with a /)
            rn 0 == if a n ret end
            a n root rn starts? not if a n ret end
            a rn + n rn - let b m in
                b m "stdlib/" starts? b m "libs/" starts? or if b m else a n end
            end
        end
    end
end

#crl-path-out [*, path:ptr | len:int] -> [* | n:int]
# A file's path in the table's text, its \ and " as they are: its length.
word crl-path-out
    crl-path-named
    let a n in
        n 1 max halloc 0 0
        let b m k in
            while k n < do
                a k + u8@ '\\' == k 1 + n < and if 1 k+! end
                b m + a k + u8@ u8!
                1 k+! 1 m+!
            end
            m if "    " type b m put-db-bytes end
            b hfree
            m crl-text-at+!
            m
        end
    end
end

#crl-sites-used [* | rows:int] -> [*, ids:ptr | n:int]
# The sites of the rows and those they were called in: each one's number in
# the table (from 1; 0: not in it), and how many there are.
word crl-sites-used
    opt-debug @ if dw-len @ DwExp.size / else crl-len @ CrashSite.size / end
    let rows total in
        total 1 + 8 * halloc 0
        let ids n in
            ids total 1 + 8 * 0 fill-bytes
            SiteText.size halloc
            let t:SiteText in
                rows for r in
                    r dw-row-id
                    begin
                        dup 0 == if break end
                        ids over 8 * + dup @ if drop break end
                        1 n+! n !
                        t crl-site-of t.up@
                    again
                    drop
                end
                t hfree
            end
            ids n
        end
    end
end

#crl-defs-out [*] -> [*]
# --debug: where each word of the crash handler's table is defined, for the
# code that has no line (an :asm word's).
word crl-defs-out
    opt-debug @ not if ret end
    "align 4" say
    "__l2_line_defs:" say
    crl-defs-n @ for i in
        crl-defs @ i 8 * + @
        let p in
            "    dd " type
            p 22 shr 1022 >= if -1 else p 22 shr files entry dw-path pf-file-no end
            p 0x3fffff band crl-place-out nl
        end
    end
end

#crl-out [*] -> [*]
# The table, after the frame table (its rows are the frame pass's).
word crl-out
    # (--profile's rows are of keys, no files)
    opt-annot @ 2 band if 0 else pf-lrows OaBuf.n@ PfLine.size / end
    0 crl-text-at! 0 crl-names-len!
    crl-name-heads @ 0 == if CRL_HASHES 8 * halloc crl-name-heads! end
    crl-name-heads @ CRL_HASHES 8 * 0 fill-bytes
    let rows in
        "section .rodata" say
        "align 8" say
        "__l2_lines:" say
        "    dq " type rows put-dec nl
        rows crl-sites-used
        let ids nsites in
            rows for r in
                pf-lrows OaBuf.a@ as PfLine r PfLine.[]
                let q:PfLine in
                    "    dd ..@l2ln_" type r put-dec " - ..@l2dw_text, " type
                    q.file@ q.line@ crl-place-out ", " type
                    r dw-row-id 8 * ids + @ put-dec nl
                end
            end
            # (the sites in their numbers' order, their names after them)
            nsites 1 + 8 * halloc SiteText.size halloc
            let order t:SiteText in
                opt-debug @ if dw-len @ DwExp.size / else crl-len @ CrashSite.size / end
                for i in
                    ids i 1 + 8 * + @ dup if 8 * order + i 1 + ! else drop end
                end
                crl-defs-out
                "__l2_line_text:" say
                nsites for i in
                    order i 1 + 8 * + @ t crl-site-of
                    t.name@ t.len@ crl-name-out drop
                end
                # (the files of calls that no row has)
                nsites for i in
                    order i 1 + 8 * + @ t crl-site-of
                    t.path_len@ if t.path@ t.path_len@ pf-file-no drop end
                end
                pf-files OaBuf.n@ Text.size /
                let nf in
                    nf 1 + 16 * halloc
                    let fs in
                        nf for i in
                            fs i 16 * + dup crl-text-at @ !
                            pf-files OaBuf.a@ as Text i Text.[] text-of crl-path-out swap 8 + swap !
                        end
                        "align 4" say
                        "__l2_line_files:" say
                        nf for i in
                            "    dd " type fs i 16 * + dup @ put-dec ", " type 8 + @ put-dec nl
                        end
                        fs hfree
                    end
                end
                "__l2_line_sites:" say
                nsites for i in
                    order i 1 + 8 * + @ t crl-site-of
                    "    dd " type t.up@ 8 * ids + @ put-dec ", " type
                    t.name@ t.len@ crl-name-out put-dec ", " type
                    t.len@ t.macro@ 31 shl bor put-dec ", " type
                    t.path_len@ if t.path@ t.path_len@ pf-file-no else -1 end t.line@ crl-place-out nl
                end
                order hfree t hfree
            end
            ids hfree
        end
    end
end

# ---- The handler

# How the program's part of it keeps what it knows: rbp is the start of its
# frame on the signal stack, rbx the interrupted state (ucontext_t), r14 the
# signal, r15 the siginfo.  In the frame:
#
#   0    the signal stack's start    8, 16, 24   r14, r15, rbx
#   32   what the first line says after the place: 0 nothing, 1 the text at
#        40 (48 long), 2 how the address at 40 was used, 3 who sent it
#   56   1: the first line's word is still to come
#   64   an address of the code not said yet, 72 how many times on end
#   80   the lines said              88          the addresses not said
#   96   the last four of those (the address, how many times)
#   160  a stack_t                   184         where the walk ends
#   192  the last line's name, 200 its length, 208 its place, 216 how many
#        times it was to be said on end
#   224  the names said of the address, 232 1: not all of them the same
#
# It goes on after a fault of its own (the stack is gone, the tables are
# damaged): the handler is entered again, on the same stack, and jumps to
# __l2_crash_next, which each part sets to what comes after it.  A second
# thread that crashes meanwhile waits for the end of the process.

word rt-crash-install
    "__l2_install_crash_handler:
    lea rax, [rel __l2_crash_stack]
    lea rcx, [rel dstack_top]
    mov [rax], rcx
    lea rcx, [rel dstack_guard]
    mov [rax + 16], rcx
    add rcx, 8192
    mov [rax + 24], rcx
    lea rcx, [rel rstack_guard]
    mov [rax + 32], rcx
    add rcx, 8192
    mov [rax + 40], rcx
    sub rsp, 32
    mov [rsp], rax
    mov qword [rsp + 8], 0
    mov qword [rsp + 16], 16384
    mov rdi, rsp
    xor esi, esi
    mov eax, 131
    syscall
    lea rax, [rel __l2_crash]
    mov [rsp], rax
    mov eax, 0x4C000004
    mov [rsp + 8], rax
    lea rax, [rel __l2_crash_restorer]
    mov [rsp + 16], rax
    mov qword [rsp + 24], 0
    mov r9d, 0x0b080704
.install:
    movzx edi, r9b
    mov rsi, rsp
    xor edx, edx
    mov r10d, 8
    mov eax, 13
    syscall
    shr r9d, 8
    jnz .install
    ; (no address of the code stays there: who looks through the stack for
    ; return addresses would take it for one)
    mov [rsp], r9
    mov [rsp + 16], r9
    add rsp, 32
    ret
__l2_crash_restorer:
    mov eax, 15
    syscall" say
end

word rt-crash-handler
    "__l2_crash:
    mov r8, rdx
    mov r14, rdi
    mov eax, 186
    syscall
    mov ecx, eax
    xor eax, eax
    lock cmpxchg [rel __l2_crash_tid], ecx
    jz .first
    cmp eax, ecx
    je .again
.wait:
    mov eax, 34
    syscall
    jmp .wait
.again:
    mov rbp, [rel __l2_crash_frame_at]
    mov rsp, rbp
    mov r14, [rbp + 8]
    mov r15, [rbp + 16]
    mov rbx, [rbp + 24]
    mov rax, [rel __l2_crash_next]
    jmp rax
.first:
    mov rbx, r8
    mov r15, rsi
    sub rsp, 240
    mov rbp, rsp
    mov rdi, rsp
    mov ecx, 30
    xor eax, eax
    cld
    rep stosq
    mov [rbp + 8], r14
    mov [rbp + 16], r15
    mov [rbp + 24], rbx
    mov [rel __l2_crash_frame_at], rbp
    lea rax, [rel .head_failed]
    mov [rel __l2_crash_next], rax
    xor edi, edi
    lea rsi, [rbp + 160]
    mov eax, 131
    syscall
    mov rax, [rbp + 160]
    mov [rbp], rax
    lea rdi, [rel __l2_crash_cwd]
    mov esi, 1024
    mov eax, 79
    syscall
    mov qword [rbp + 56], 1
    lea rsi, [rel __l2_crash_t_error]
    call __l2_crash_say
    cmp r14d, 8
    je .fpe
    cmp r14d, 7
    je .bus
    cmp r14d, 4
    je .ill
    ; (code run in a stack's page is a wrong call, no overflow)
    mov rax, [rbx + 168]
    cmp rax, [r15 + 16]
    je .segv
    mov rsi, r15
    mov rdx, rbx
    call __l2_fault_kind
    cmp qword [rbx + 160], 65536
    jb .segv
    call __l2_fault_text
    test ecx, ecx
    jz .segv
    lea rax, [rsi + rdx + 7]
    mov [rbp + 40], rax
    sub ecx, edx
    sub ecx, 8
    mov [rbp + 48], rcx
    mov qword [rbp + 32], 1
    add rsi, 7
    call __l2_crash_write
    jmp .where
.segv:
    lea rsi, [rel __l2_crash_t_segv]
    jmp .access
.bus:
    lea rsi, [rel __l2_crash_t_bus]
.access:
    mov rax, [r15 + 16]
    mov [rbp + 40], rax
    mov qword [rbp + 32], 2
    cmp dword [r15 + 8], 0
    jg .kind
    mov qword [rbp + 32], 3
    jmp .kind
.ill:
    lea rsi, [rel __l2_crash_t_ill]
    jmp .sent
.fpe:
    lea rsi, [rel __l2_crash_t_fpe]
    cmp dword [r15 + 8], 1
    jne .sent
    push rsi
    call __l2_crash_operand
    pop rsi
    cmp ecx, -1
    je .sent
    test rax, rax
    jnz .too_large
    lea rsi, [rel __l2_crash_t_zero]
    jmp .kind
.too_large:
    lea rsi, [rel __l2_crash_t_large]
    mov qword [rbp + 32], 4
    jmp .kind
.sent:
    cmp dword [r15 + 8], 0
    jg .kind
    mov qword [rbp + 32], 3
.kind:
    call __l2_crash_say
.where:
    mov r8, [rbx + 168]
    call __l2_crash_names
    test eax, eax
    jnz .callers
    cmp qword [rbp + 32], 2
    jne .no_word
    mov r8, [rbx + 168]
    cmp r8, [rbp + 40]
    je .no_word
    lea rsi, [rel __l2_crash_t_in_c]
    call __l2_crash_say
.no_word:
    call __l2_crash_detail
    jmp .callers
.head_failed:
    lea rax, [rel .callers]
    mov [rel __l2_crash_next], rax
    lea rsi, [rel __l2_crash_t_damaged]
    call __l2_crash_say
.callers:
    mov qword [rbp + 56], 0
    lea rax, [rel .callers_failed]
    mov [rel __l2_crash_next], rax
    mov qword [rbp + 184], -1
    mov r12, [rbx + 160]
    mov r8, [rbx + 168]
    mov r15d, 0x400000
    mov r9, [rbp]
    test r9, r9
    jz .top
    mov rax, [r9 + 48]
    test rax, rax
    jz .top
    mov [rbp + 184], rax
.top:
    cmp qword [rbp + 32], 2
    jne .walk
    cmp r8, [rbp + 40]
    jne .walk
    mov r8, [r12]
    add r12, 8
    dec r8
    jmp .caller
.walk:
    call __l2_crash_frame
    cmp rax, -2
    je .walked
    test rax, rax
    js .unwalked
    add r12, rax
    lea rax, [r12 + 8]
    cmp rax, [rbp + 184]
    ja .walked
    mov r8, [r12]
    mov r12, rax
    dec r8
.caller:
    dec r15d
    jz .walked
    call __l2_crash_root
    je .walked
    cmp r8, [rbp + 64]
    jne .other
    inc qword [rbp + 72]
    jmp .walk
.other:
    push r8
    call .say_run
    pop r8
    mov [rbp + 64], r8
    mov qword [rbp + 72], 1
    jmp .walk
.unwalked:
    mov r13d, 32
    mov rax, [rbp + 184]
    cmp rax, -1
    je .scan
    sub rax, r12
    shr rax, 3
    cmp rax, r13
    cmovb r13, rax
.scan:
    test r13, r13
    jz .walked
    mov r8, [r12]
    add r12, 8
    dec r13
    dec r8
    call __l2_crash_word
    test rdx, rdx
    jz .scan
    ; (a return address: a call is before it)
    cmp byte [r8 - 4], 0xe8
    je .caller
    cmp byte [r8 - 1], 0xff
    je .caller
    cmp byte [r8 - 2], 0xff
    je .caller
    cmp byte [r8 - 5], 0xff
    jne .scan
    jmp .caller
.callers_failed:
    lea rax, [rel .depth]
    mov [rel __l2_crash_next], rax
    call .say_rest
    lea rsi, [rel __l2_crash_t_no_stack]
    call __l2_crash_say
    jmp .depth
.walked:
    call .say_rest
.depth:
    lea rax, [rel .end]
    mov [rel __l2_crash_next], rax
    mov r9, [rbp]
    test r9, r9
    jz .end
    mov rax, [r9]
    test rax, rax
    jz .end
    mov rcx, [rbx + 72]
    cmp rcx, [r9 + 8]
    jb .end
    lea rdx, [rax + 8192]
    cmp rcx, rdx
    ja .end
    sub rax, rcx
    sar rax, 3
    push rax
    lea rsi, [rel __l2_crash_t_depth]
    call __l2_crash_say
    pop rax
    push rax
    call __l2_crash_num
    pop rax
    lea rsi, [rel __l2_crash_t_cells]
    cmp rax, 1
    jne .cells
    lea rsi, [rel __l2_crash_t_cell]
.cells:
    call __l2_crash_say
.end:
    lea rsi, [rel __l2_crash_t_newline]
    call __l2_crash_say
    ; the signal again, as if there were no handler
    lea rsi, [rel __l2_crash_default]
    mov edi, r14d
    xor edx, edx
    mov r10d, 8
    mov eax, 13
    syscall
    push 0
    mov edi, 2
    mov rsi, rsp
    xor edx, edx
    mov r10d, 8
    mov eax, 14
    syscall
    mov eax, 39
    syscall
    mov edi, eax
    mov esi, [rel __l2_crash_tid]
    mov edx, r14d
    mov eax, 234
    syscall
    lea edi, [r14 + 128]
    mov eax, 231
    syscall
.say_run:
    mov rcx, [rbp + 72]
    test rcx, rcx
    jz .said
    mov qword [rbp + 72], 0
    mov r8, [rbp + 64]
    cmp qword [rbp + 80], 12
    jb .say_one
    mov rax, [rbp + 88]
    inc qword [rbp + 88]
    and eax, 3
    shl eax, 4
    mov [rbp + rax + 96], r8
    mov [rbp + rax + 104], rcx
.said:
    ret
.say_one:
    push rcx
    mov qword [rbp + 224], 0
    mov qword [rbp + 232], 0
    call __l2_crash_names
    pop rcx
    test eax, eax
    jz .said
    dec rcx
    jz .said
    cmp qword [rbp + 232], 0
    jne .all_again
    imul rcx, [rbp + 224]
    add [rbp + 216], rcx
    ret
.all_again:
    add [rbp + 216], rcx
    jmp __l2_crash_times
.say_rest:
    call .say_run
    call __l2_crash_times
    mov rax, [rbp + 88]
    mov qword [rbp + 88], 0
    xor r13d, r13d
    mov r12, rax
    sub rax, 4
    jle .say_last
    mov r13, rax
    lea rsi, [rel __l2_crash_t_more]
    push rax
    call __l2_crash_say
    pop rax
    call __l2_crash_num
    lea rsi, [rel __l2_crash_t_calls]
    call __l2_crash_say
.say_last:
    cmp r13, r12
    jae __l2_crash_times
    mov eax, r13d
    and eax, 3
    shl eax, 4
    mov r8, [rbp + rax + 96]
    mov rcx, [rbp + rax + 104]
    call .say_one
    inc r13
    jmp .say_last
__l2_crash_say:
    movzx edx, byte [rsi]
    inc rsi
__l2_crash_write:
    mov eax, 1
    mov edi, 2
    syscall
    ret" say
    # (the program's start is no caller to tell of: _start's code, or what
    # libc calls)
    "__l2_crash_root:" say
    opt-libc @ if
        "    lea r9, [rel main]
    cmp r8, r9
    jb .words
    lea r9, [rel main.no_exit_value]
    cmp r8, r9
    ja .words
    cmp r8, r8
    ret
.words:" say
    end
    "    call __l2_crash_frame
    cmp rax, -2
    ret" say
    rt-crash-tables rt-crash-lines rt-crash-operand
end

# The word an address is in (r8: its name at rsi, rdx bytes long, 0 for
# none), and how far rsp is from the return address there (rax: -1 not
# known, -2 the program's start).  stdlib/except.sl, memcheck.sl and stack.sl
# call them too: only rcx, r9 and r10 change besides.
word rt-crash-tables
    "__l2_crash_word:
    lea r10, [rel __l2_crash_words]
    xor ecx, ecx
    lea r9, [rel __l2_text_end]
    cmp r8, r9
    jae .none
    mov rdx, [r10]
.search:
    cmp rcx, rdx
    jae .found
    lea r9, [rcx + rdx]
    shr r9, 1
    lea rsi, [r9 + r9 * 2]
    cmp [r10 + rsi * 8 + 8], r8
    ja .below
    lea rcx, [r9 + 1]
    jmp .search
.below:
    mov rdx, r9
    jmp .search
.found:
    test rcx, rcx
    jz .none
    mov r9, rcx
    lea rcx, [rcx + rcx * 2]
    mov rsi, [r10 + rcx * 8 - 8]
    mov rdx, [r10 + rcx * 8]
    ret
.none:
    xor edx, edx
    ret
__l2_crash_frame:
    lea r10, [rel __l2_frames]
    xor ecx, ecx
    lea r9, [rel __l2_text_end]
    cmp r8, r9
    jae .none
    mov r9, [r10]
.search:
    cmp rcx, r9
    jae .found
    lea rax, [rcx + r9]
    shr rax, 1
    shl rax, 4
    cmp [r10 + rax + 8], r8
    ja .below
    shr rax, 4
    lea rcx, [rax + 1]
    jmp .search
.below:
    shr rax, 4
    mov r9, rax
    jmp .search
.found:
    test rcx, rcx
    jz .none
    shl rcx, 4
    mov rax, [r10 + rcx]
    ret
.none:
    mov rax, -1
    ret" say
end

# The report's parts: what an address is called (__l2_crash_names: the words
# copied and the macros it is in, then the word; eax 0 when it has none),
# a place, a number, and the rest of the first line.
word rt-crash-lines
    "__l2_crash_names:
    push r12
    push r13
    push r8
    mov r12d, 0xffc00000
    xor r13d, r13d
    lea r9, [rel __l2_text_end]
    cmp r8, r9
    jae .word
    lea r9, [rel ..@l2dw_text]
    sub r8, r9
    jb .word
    lea r10, [rel __l2_lines]
    xor ecx, ecx
    mov rdx, [r10]
.search:
    cmp rcx, rdx
    jae .found
    lea r9, [rcx + rdx]
    shr r9, 1
    lea rsi, [r9 + r9 * 2]
    mov eax, [r10 + rsi * 4 + 8]
    cmp rax, r8
    ja .below
    lea rcx, [r9 + 1]
    jmp .search
.below:
    mov rdx, r9
    jmp .search
.found:
    test rcx, rcx
    jz .word
    lea rcx, [rcx + rcx * 2]
    mov r12d, [r10 + rcx * 4]
    mov r13d, [r10 + rcx * 4 + 4]
.site:
    test r13d, r13d
    jz .word
    lea r10, [rel __l2_line_sites]
    dec r13
    shl r13, 4
    add r13, r10
    mov eax, [r13 + 4]
    mov edx, [r13 + 8]
    mov edi, edx
    shr edi, 31
    and edx, 0x7fffffff
    lea rsi, [rel __l2_line_text]
    add rsi, rax
    call .item
    mov r12d, [r13 + 12]
    mov r13d, [r13]
    jmp .site
.word:
    mov r8, [rsp]
    call __l2_crash_word
    xor eax, eax
    test rdx, rdx
    jz .done" say
    opt-debug @ if
        "    mov ecx, r12d
    shr ecx, 22
    cmp ecx, 1022
    jb .placed
    lea r10, [rel __l2_line_defs]
    mov r12d, [r10 + r9 * 4 - 4]
.placed:" say
    end
    "    xor edi, edi
    call .item
    mov eax, 1
.done:
    pop r8
    pop r13
    pop r12
    ret
.item:
    inc qword [rbp + 224]
    cmp qword [rbp + 56], 0
    jne .new
    cmp rdx, [rbp + 200]
    jne .new
    cmp r12d, [rbp + 208]
    jne .new
    mov r8, [rbp + 192]
    xor ecx, ecx
.compare:
    cmp ecx, edx
    jae .again
    mov al, [r8 + rcx]
    cmp al, [rsi + rcx]
    jne .new
    inc ecx
    jmp .compare
.again:
    inc qword [rbp + 216]
    ret
.new:
    cmp qword [rbp + 224], 1
    je .first
    mov qword [rbp + 232], 1
.first:
    push rsi
    push rdx
    push rdi
    call __l2_crash_times
    pop rdi
    cmp qword [rbp + 56], 0
    jne .line
    pop rdx
    pop rsi
    push rsi
    push rdx
    mov [rbp + 192], rsi
    mov [rbp + 200], rdx
    mov [rbp + 208], r12d
    mov qword [rbp + 216], 1
.line:
    lea rsi, [rel __l2_crash_t_from]
    lea rax, [rel __l2_crash_t_from_macro]
    test edi, edi
    cmovnz rsi, rax
    cmp qword [rbp + 56], 0
    je .prefix
    lea rsi, [rel __l2_crash_t_in]
    test edi, edi
    jz .prefix
    lea rsi, [rel __l2_crash_t_in_macro]
.prefix:
    call __l2_crash_say
    pop rdx
    pop rsi
    mov ecx, 200
    cmp rdx, rcx
    cmova rdx, rcx
    call __l2_crash_write
    call __l2_crash_place
    inc qword [rbp + 80]
    cmp qword [rbp + 56], 0
    je .said
    mov qword [rbp + 56], 0
    jmp __l2_crash_detail
.said:
    ret
__l2_crash_times:
    mov rax, [rbp + 216]
    mov qword [rbp + 216], 0
    cmp rax, 1
    jbe .said
    push rax
    lea rsi, [rel __l2_crash_t_open]
    call __l2_crash_say
    pop rax
    call __l2_crash_num
    lea rsi, [rel __l2_crash_t_times]
    jmp __l2_crash_say
.said:
    ret
__l2_crash_place:
    mov eax, r12d
    shr eax, 22
    cmp eax, 1022
    jae .none
    test r12d, 0x3fffff
    jz .none
    lea r10, [rel __l2_line_files]
    lea r10, [r10 + rax * 8]
    mov eax, [r10]
    mov edx, [r10 + 4]
    lea rsi, [rel __l2_line_text]
    add rsi, rax
    lea r8, [rel __l2_crash_cwd]
    xor ecx, ecx
.same:
    mov al, [r8 + rcx]
    test al, al
    jz .under
    cmp ecx, edx
    jae .path
    cmp al, [rsi + rcx]
    jne .path
    inc ecx
    jmp .same
.under:
    test ecx, ecx
    jz .path
    cmp ecx, edx
    jae .path
    cmp byte [rsi + rcx], 47
    jne .path
    inc ecx
    add rsi, rcx
    sub edx, ecx
.path:
    push rsi
    push rdx
    lea rsi, [rel __l2_crash_t_at]
    call __l2_crash_say
    pop rdx
    pop rsi
    call __l2_crash_write
    lea rsi, [rel __l2_crash_t_colon]
    call __l2_crash_say
    mov eax, r12d
    and eax, 0x3fffff
    jmp __l2_crash_num
.none:
    ret
__l2_crash_detail:
    mov rax, [rbp + 32]
    cmp eax, 2
    je .address
    cmp eax, 3
    je .sender
    cmp eax, 4
    je .large
    cmp eax, 1
    jne .nothing
    mov rsi, [rbp + 40]
    mov rdx, [rbp + 48]
    jmp __l2_crash_write
.large:
    lea rsi, [rel __l2_crash_t_large_hint]
    jmp __l2_crash_say
.sender:
    lea rsi, [rel __l2_crash_t_sender]
    call __l2_crash_say
    mov eax, [r15 + 16]
    jmp __l2_crash_num
.address:
    mov rax, [rbp + 40]
    cmp dword [r15 + 8], 128
    je .no_address
    lea rsi, [rel __l2_crash_t_execute]
    cmp rax, [rbx + 168]
    je .used
    lea rsi, [rel __l2_crash_t_write]
    test byte [rbx + 192], 2
    jnz .used
    lea rsi, [rel __l2_crash_t_read]
.used:
    call __l2_crash_say
    mov rax, [rbp + 40]
    call __l2_crash_address
    cmp r14d, 7
    je .past
    mov rax, [rbp + 40]
    lea rcx, [rax + 4096]
    lea rsi, [rel __l2_crash_t_null]
    cmp rcx, 8192
    jb .hint
    lea rsi, [rel __l2_crash_t_data]
    cmp rax, [rbx + 168]
    je .hint
    lea rsi, [rel __l2_crash_t_constant]
    cmp dword [r15 + 8], 2
    jne .nothing
    test byte [rbx + 192], 2
    jnz .hint
.nothing:
    ret
.past:
    lea rsi, [rel __l2_crash_t_past]
    cmp dword [r15 + 8], 2
    jne .nothing
.hint:
    jmp __l2_crash_say
.no_address:
    call __l2_crash_operand
    cmp ecx, 1
    jne .hidden
    push r8
    lea rsi, [rel __l2_crash_t_use]
    call __l2_crash_say
    pop rax
    call __l2_crash_address
    lea rsi, [rel __l2_crash_t_wild]
    jmp __l2_crash_say
.hidden:
    lea rsi, [rel __l2_crash_t_hidden]
    jmp __l2_crash_say
__l2_crash_address:
    lea rcx, [rax + 4096]
    cmp rcx, 8192
    jb __l2_crash_num
    sub rsp, 24
    lea rsi, [rsp + 24]
    xor edx, edx
.digit:
    mov ecx, eax
    and ecx, 15
    add ecx, 48
    cmp ecx, 58
    jb .put
    add ecx, 39
.put:
    dec rsi
    mov [rsi], cl
    inc edx
    shr rax, 4
    jnz .digit
    sub rsi, 2
    mov word [rsi], 0x7830
    add edx, 2
    call __l2_crash_write
    add rsp, 24
    ret
__l2_crash_num:
    sub rsp, 32
    lea rsi, [rsp + 32]
    mov r9, rax
    test rax, rax
    jns .positive
    neg rax
.positive:
    mov ecx, 10
.digit:
    xor edx, edx
    div rcx
    add dl, 48
    dec rsi
    mov [rsi], dl
    test rax, rax
    jnz .digit
    test r9, r9
    jns .write
    dec rsi
    mov byte [rsi], 45
.write:
    lea rdx, [rsp + 32]
    sub rdx, rsi
    call __l2_crash_write
    add rsp, 32
    ret" say
end

# The operand of the instruction at the interrupted rip: ecx 0 a register's
# value in rax, 1 memory (its address in r8, and when it is a division's its
# value in rax), -1 not known.  Enough of x86's encoding for the loads,
# stores and divisions the compiler writes.
word rt-crash-operand
    "__l2_crash_operand:
    mov rsi, [rbx + 168]
    xor r10d, r10d
.prefix:
    movzx eax, byte [rsi]
    inc rsi
    cmp al, 0x66
    je .prefix
    cmp al, 0xf2
    je .prefix
    cmp al, 0xf3
    je .prefix
    mov ecx, eax
    and ecx, 0xf0
    cmp ecx, 0x40
    jne .opcode
    mov r10d, eax
    movzx eax, byte [rsi]
    inc rsi
.opcode:
    mov r11d, eax
    cmp al, 0x0f
    jne .one
    inc rsi
    jmp .modrm
.one:
    cmp al, 0x40
    jb .low
    cmp al, 0x63
    je .modrm
    cmp al, 0x80
    jb .unknown
    cmp al, 0x90
    jb .modrm
    cmp al, 0xc6
    je .modrm
    cmp al, 0xc7
    je .modrm
    cmp al, 0xf6
    jae .modrm
    jmp .unknown
.low:
    test al, 4
    jnz .unknown
.modrm:
    movzx edi, byte [rsi]
    inc rsi
    mov eax, edi
    and eax, 7
    mov ecx, edi
    shr ecx, 6
    cmp ecx, 3
    je .register
    cmp eax, 4
    je .indexed
    cmp eax, 5
    jne .based
    test ecx, ecx
    jz .unknown
.based:
    test r10d, 1
    jz .base
    add eax, 8
.base:
    call .value
    mov r8, rax
    jmp .moved
.indexed:
    movzx edx, byte [rsi]
    inc rsi
    xor r8d, r8d
    mov eax, edx
    shr eax, 3
    and eax, 7
    test r10d, 2
    jz .index
    add eax, 8
.index:
    cmp eax, 4
    je .no_index
    call .value
    push rcx
    mov ecx, edx
    shr ecx, 6
    shl rax, cl
    pop rcx
    mov r8, rax
.no_index:
    mov eax, edx
    and eax, 7
    cmp eax, 5
    jne .indexed_base
    test ecx, ecx
    jnz .indexed_base
    movsxd rax, dword [rsi]
    add r8, rax
    jmp .memory
.indexed_base:
    test r10d, 1
    jz .add_base
    add eax, 8
.add_base:
    call .value
    add r8, rax
.moved:
    test ecx, ecx
    jz .memory
    cmp ecx, 1
    je .byte
    movsxd rax, dword [rsi]
    add r8, rax
    jmp .memory
.byte:
    movsx rax, byte [rsi]
    add r8, rax
.memory:
    mov ecx, 1
    cmp r14d, 8
    jne .out
    mov rax, [r8]
    jmp .size
.register:
    test r10d, 1
    jz .plain
    add eax, 8
.plain:
    call .value
    xor ecx, ecx
.size:
    cmp r11d, 0xf6
    je .byte_size
    test r10d, 8
    jnz .out
    mov eax, eax
.out:
    ret
.byte_size:
    movzx eax, al
    ret
.unknown:
    mov ecx, -1
    ret
.value:
    lea r9, [rel __l2_crash_registers]
    movzx eax, byte [r9 + rax]
    mov rax, [rbx + rax]
    ret" say
end

#crash-text [*, name:ptr, nn:int, text:ptr | tn:int] -> [*]
# A text of the report's, its length before it.
word crash-text
    let a n t tn in
        "__l2_crash_t_" type a n type ": db " type tn put-dec nl
        "    " type t tn put-db-bytes
    end
end

word rt-crash-messages
    "section .rodata" say
    "error" "error: " crash-text
    "segv" "segmentation fault" crash-text
    "bus" "bus error" crash-text
    "ill" "illegal instruction" crash-text
    "fpe" "arithmetic error" crash-text
    "zero" "division by zero" crash-text
    "large" "division overflow" crash-text
    "large_hint" " (the quotient does not fit)" crash-text
    "in" " in word " crash-text
    "in_macro" " in macro " crash-text
    "in_c" " in a C function" crash-text
    "at" " at " crash-text
    "colon" ":" crash-text
    "from" "\n  called from " crash-text
    "from_macro" "\n  called from macro " crash-text
    "read" ": reading address " crash-text
    "write" ": writing address " crash-text
    "execute" ": executing address " crash-text
    "use" ": using address " crash-text
    "null" " (a null pointer?)" crash-text
    "data" " (it holds no code)" crash-text
    "constant" " (it can only be read: a string literal?)" crash-text
    "wild" " (no program has such an address: is it another value?)" crash-text
    "hidden" ": an address that no program has (is it another value?)" crash-text
    "past" " (past the end of a mapped file?)" crash-text
    "sender" ": sent by process " crash-text
    "damaged" "\n  (the program's tables are damaged)" crash-text
    "no_stack" "\n  (the rest of the stack cannot be read)" crash-text
    "open" " (" crash-text
    "times" " times)" crash-text
    "more" "\n  ... " crash-text
    "calls" " more calls" crash-text
    "depth" "\ndata stack: " crash-text
    "cell" " cell" crash-text
    "cells" " cells" crash-text
    "newline" "\n" crash-text
    # (where ucontext_t has x86's registers, by their numbers)
    "__l2_crash_registers: db 144, 152, 136, 128, 160, 120, 112, 104, 40, 48, 56, 64, 72, 80, 88, 96" say
    "section .data" say
end

word rt-crash-bss
    "alignb 16" say
    "__l2_crash_stack: resb 16384" say
    "__l2_crash_cwd: resb 1024" say
    "__l2_crash_default: resq 4" say
    "__l2_crash_next: resq 1" say
    "__l2_crash_frame_at: resq 1" say
    "__l2_crash_tid: resq 1" say
end
