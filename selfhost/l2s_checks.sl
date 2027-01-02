# Of l2s.sl, the compiler: what a program has in it beside its words: the run-time checks'
# code, the word table, the source; libraries and their C names; --run and --leak-check.

# ---- The run-time checks (--check-rstack, --check-dstack, --stack-guard,
# --crash-handler): its routines

# The program's start installs __l2_fault: --crash-handler reports more,
# and an :asm _start sets nothing up.
[*] -> [* | bool]
word fault-line? opt-sg @ opt-ch @ not and opt-lib @ not and own-start @ not and end

[*] -> [*]
word rt-guard-page
    "__l2_guard_page:\n    add rdi, 4095\n    and rdi, -4096\n    mov rsi, 4096\n    xor edx, edx\n    mov rax, 10\n    syscall\n    ret\n" put
end

# Which stack a SIGSEGV is the overflow of: the siginfo in rsi and the
# interrupted state in rdx give 1 in eax (the data stack's), 2 (the return
# stack's), 3 (the native stack's), 4 (the data stack's underflow) or 0
# (another fault).  The nearest of the three stack pointers to the address,
# at most 64 KiB away: so it is right on threads and in coroutines too,
# whose guard pages nothing else knows.  In a C function r12 and r13 are
# C's: they count only when r12 is at the running code's data stack
# (core.sl's TLS_DSTACK, else the thread's header, else the main stack).
[*] -> [*]
word rt-fault-kind
    "__l2_fault_kind:
    xor eax, eax
    cmp dword [rsi + 8], 0
    jle .none
    mov r8, [rsi + 16]
    lea rcx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .block
    mov rcx, [gs:8]
.block:
    mov r10, [rcx + 49408]
    mov r11, [rcx + 49416]
    test r11, r11
    jnz .bounds
    lea r10, [rel dstack]
    lea r11, [rel dstack_top]
    cmp qword [rel l2_tls_on], 0
    je .bounds
    mov r10, [gs:32]
    mov r11, [gs:24]
.bounds:
    mov r9, r8
    sub r9, [rdx + 160]
    mov rcx, r9
    neg rcx
    cmovns r9, rcx
    mov eax, 3
    mov rcx, [rdx + 72]
    lea rdi, [r10 - 65536]
    cmp rcx, rdi
    jb .nearest
    lea rdi, [r11 + 65536]
    cmp rcx, rdi
    ja .nearest
    mov rdi, r8
    sub rdi, rcx
    mov rcx, rdi
    neg rcx
    cmovns rdi, rcx
    cmp rdi, r9
    jae .return
    mov r9, rdi
    mov eax, 1
    cmp r8, r11
    jb .return
    mov eax, 4
.return:
    mov rdi, r8
    sub rdi, [rdx + 80]
    mov rcx, rdi
    neg rcx
    cmovns rdi, rcx
    cmp rdi, r9
    jae .nearest
    mov r9, rdi
    mov eax, 2
.nearest:
    xor ecx, ecx
    cmp r9, 65536
    cmovae eax, ecx
.none:
    ret" say
end

# __l2_fault_text's case of the kind: its line (`error: `, the stack's
# overflow, the hint).
[*, stack:ptr, sn:int, hint:ptr, hn:int | kind:int] -> [*]
word fault-case
    let s sn h hn k in
        "    cmp eax, " put k put-dec "\n    jne .not" put k put-dec
        "\n    lea rsi, [rel .text" put k put-dec "]\n    mov edx, " put sn put-dec
        "\n    mov ecx, " put sn hn + 8 + put-dec
        "\n    ret\n.text" put k put-dec ": db \"error: " put s sn put h hn put "\", 10\n.not" put k put-dec ":" say
    end
end

# The line for the kind in eax: at rsi, ecx bytes long (0: none), what
# overflowed 7 bytes in and edx bytes long.
[*] -> [*]
word rt-fault-text
    "__l2_fault_text:" say
    "data stack overflow"
    opt-ch @ if " (a recursion without an end? --stack-size makes the stack larger)" else " (a recursion without an end? --stack-size makes the stack larger, --crash-handler names the words)" end 1 fault-case
    "return stack overflow"
    opt-ch @ if " (a recursion without an end? --rstack-size makes the stack larger)" else " (a recursion without an end? --rstack-size makes the stack larger, --crash-handler names the words)" end 2 fault-case
    "native stack overflow"
    opt-ch @ if " (a recursion without an end? ulimit -s makes the stack larger)" else " (a recursion without an end? ulimit -s makes the stack larger, --crash-handler names the words)" end 3 fault-case
    "data stack underflow"
    " (more taken than there was: --check-dstack names the word)" 4 fault-case
    "    xor edx, edx\n    xor ecx, ecx\n    ret" say
end

# One of __l2_fault's lines at the label, its length before it.
[*, label:ptr, n:int, text:ptr | tn:int] -> [*]
word fault-db
    let l n t tn in
        l n put ": db " put tn 41 + put-dec ", \"error: " put t tn put " (--crash-handler names the word)\", 10" say
    end
end

# --small: as few bytes as can be.
[*] -> [* | bool]
word small? opt-strip @ 2 == end

# Without --crash-handler (whose own is l2s_crash.sl's): a SIGSEGV or a
# division's SIGFPE gets a line on stderr, a stack's overflow (the guard pages) one of
# its own.  Then the signal again with its default action (SA_RESETHAND), from
# where it was: the process ends as it would have, its core as it was.  (A
# signal another process sent gets no line.)  A C library that has a handler of
# its own by now (--libc) keeps it.  With --small only the overflow is told.
[*] -> [*]
word rt-fault-handler
    "__l2_fault_install:
    sub rsp, 72
    lea rax, [rel __l2_fault]
    mov [rsp], rax
    mov eax, 0x8C000004
    mov [rsp + 8], rax
    lea rax, [rel __l2_fault_restorer]
    mov [rsp + 16], rax
    mov qword [rsp + 24], 0" say
    small? not if "    mov edi, 8\n    call .set" say end
    "    mov edi, 11
    call .set
    jne .done
    lea rax, [rel __l2_fault_stack]
    mov [rsp], rax
    mov qword [rsp + 8], 0
    mov qword [rsp + 16], 16384
    mov rdi, rsp
    xor esi, esi
    mov eax, 131
    syscall
.done:
    add rsp, 72
    ret
.set:
    lea rsi, [rsp + 8]
    lea rdx, [rsp + 40]
    mov r10d, 8
    mov eax, 13
    syscall
    cmp qword [rsp + 40], 0
    je .ours
    lea rsi, [rsp + 40]
    xor edx, edx
    mov eax, 13
    syscall
    cmp qword [rsp + 40], 0
.ours:
    ret
__l2_fault:
    mov ebx, edi
    mov rbp, rsi
    cmp dword [rsi + 8], 0
    jle .again" say
    small? not if "    cmp edi, 8
    jne .memory
    mov rax, [rdx + 144]
    lea rsi, [rel .zero]
    cmp qword [rdx + 136], -1
    jne .ours_told
    neg rax
    jno .ours_told
    lea rsi, [rel .large]
    jmp .ours_told
.memory:
    mov eax, [rdx + 192]            ; the fault's error code: bit 1, a write; bit 4, code run
    mov [rbp + 120], eax            ; (kept in siginfo, where nothing is)
    test al, 16
    jnz .far" say end
    "    call __l2_fault_kind
    call __l2_fault_text
    test ecx, ecx" say
    small? if "    jz .again" say else "    jnz .tell
    lea rsi, [rel .null]
    mov rax, [rbp + 16]
    shr rax, 12
    jnz .far
    cmp dword [rbp + 8], 128
    jne .ours_told
.far:
    lea rsi, [rel .bad]
    cmp dword [rbp + 8], 2
    jne .ours_told
    test byte [rbp + 120], 2
    jz .ours_told
    lea rsi, [rel .kept]
.ours_told:
    movzx ecx, byte [rsi]
    inc rsi
.tell:" say end
    "    mov edx, ecx
    mov edi, 2
    mov eax, 1
    syscall
.again:
    mov eax, 39
    syscall
    mov r8, rax
    mov eax, 186
    syscall
    mov rdi, r8
    mov rsi, rax
    mov edx, ebx
    mov eax, 234
    syscall
    ret" say
    small? not if
        ".zero" "division by zero" fault-db
        ".large" "division overflow, the smallest number by -1" fault-db
        ".null" "segmentation fault: address 0, or one near it, was used" fault-db
        ".bad" "segmentation fault: a bad address was used" fault-db
        ".kept" "segmentation fault: memory that can only be read was written to (a text of the program? str_copy gives one to change)" fault-db
    end
    "__l2_fault_restorer:
    mov eax, 15
    syscall" say
end

[*] -> [*]
word rt-dstack-fail
    "__l2_dstack_fail:\n    mov rax, 1\n    mov rdi, 2\n    lea rsi, [rel __l2_dstack_msg]\n    mov rdx, 37\n    syscall\n    pop rsi\n    mov rdx, rsi\n.scan:\n    cmp byte [rdx], 10\n    je .found\n    inc rdx\n    jmp .scan\n.found:\n    sub rdx, rsi\n    inc rdx\n    mov rax, 1\n    mov rdi, 2\n    syscall\n    mov rax, 231\n    mov rdi, 134\n    syscall\n__l2_dstack_msg:\n    db 101, 114, 114, 111, 114, 58, 32, 100, 97, 116, 97, 32, 115, 116, 97, 99, 107, 32, 117, 110, 100, 101, 114, 102, 108, 111, 119, 32, 105, 110, 32, 119, 111, 114, 100, 58, 32\n" put
end

[*] -> [*]
word rt-rstack-fail
    "__rstack_fail:\n    mov rax, 1\n    mov rdi, 2\n    lea rsi, [rel __l2_rstack_msg]\n    mov rdx, 37\n    syscall\n    pop rsi\n    mov rdx, rsi\n.scan:\n    cmp byte [rdx], 10\n    je .found\n    inc rdx\n    jmp .scan\n.found:\n    sub rdx, rsi\n    inc rdx\n    mov rax, 1\n    mov rdi, 2\n    syscall\n    mov rax, 231\n    mov rdi, 134\n    syscall\n__l2_rstack_msg:\n    db 101,114,114,111,114,58,32,114,101,116,117,114,110,32,115,116,97,99,107,32,99,104,97,110,103,101,100,32,98,121,32,119,111,114,100,58,32\n" put
end

# ---- What a program has in it beside its words -------------------------------

# The length of the option's name (note-option's).
[*, addr:ptr | n:int] -> [* | n:int]
word option-name-len
    let a n in
        a 1 + u8@ '-' == if
            0 while dup n < and-if a over + u8@ '=' != end do 1 + end
            ret
        end
        a n "-Wl," starts_with? if 4 ret end
        n 2 > if "oIDlLvWp" a 1 + u8@ has-byte? if 2 ret end end
        n
    end
end

# The ops' places kept, as for --dump-cfg (1), when what is written with
# the code needs them.
[*] -> [*]
word ops-places
    crl-begin
    opt-cov @ opt-annot @ opt-pgo @ or opt-irrep @ 4 band or rc-plain? and or opt-ov @ or tc-checks? or opt-cfg @ 0 == and if opt-cfg 2 ! end
end

# The routines of the checks, in the program's text.
[*] -> [*]
word put-check-routines
    put-err-exits
    ov-reports
    tc-tables
    rs-used @ if
        rt-rstack-fail
    end
    mc-on? tc-checks? or opt-lib @ not and if put-mc-exit end
    mc-on? opt-lib @ not and if put-mc-c end
    opt-cov @ if cov-places end
    # (a library's words check their stacks too; the rest is a program's)
    opt-lib @ if
        opt-ds @ if
            rt-dstack-fail
        end
        ssa-chk-stubs
        ret
    end
    opt-sg @ if
        rt-guard-page
    end
    opt-ds @ if
        rt-dstack-fail
    end
    fault-line? if rt-fault-handler end
    opt-ch @ if rt-crash-install rt-crash-handler end
    fault-line? opt-ch @ or if rt-fault-kind rt-fault-text end
    opt-sg @ opt-ch @ or opt-ds @ or opt-prof @ or if
        "__l2_text_end:" say
    end
    ssa-chk-stubs
    # (what --check-memory's walk goes past: stdlib/memcheck.sl's _mc_chain)
    mc-on? if "__l2_checks_end:" say end
end

[* | entry:Entry] -> [*]
word put-start-call "    call " put dup Entry.name@ swap Entry.name_len@ put-name nl end

# At the start: the guard pages and the crash handler installed.
[*] -> [*]
word put-start-checks
    opt-sg @ if
        "    lea rdi, [rel dstack_guard]" say
        "    call __l2_guard_page" say
        "    lea rdi, [rel rstack_guard]" say
        "    call __l2_guard_page" say
    end
    opt-ch @ if "    call __l2_install_crash_handler" say end
    fault-line? if "    call __l2_fault_install" say end
    # (before the words at the start, which may allocate too)
    mc-on? if
        "_mc_start" find-name
        let e in
            e if "    call " put e Entry.name@ e Entry.name_len@ put-name nl end
        end
    end
    &put-start-call each-start
end

# The text of the label written for the definition.
[* | entry:Entry] -> [*, addr:ptr | n:int]
word label-text
    obuf @ swap Entry.label@ +
    0
    let p n in
        while p n + u8@ ':' != do
            1 n+!
        end
        p n
    end
end

# The entries with code (their labels written), in the order of
# their code.
[*] -> [*, arr:ptr | n:int]
word coded-entries
    nwords @ 8 * ct-alloc 0
    let arr n in
        nwords @ for
            dict nwords @ r@ - Entry.[]
            dup Entry.label@ 0 >= if
                arr n 8 * + swap !
                1 n+!
            else
                drop
            end
        end
        # (their code's order is their labels' order in the output)
        1
        let i in
            while i n < do
                i
                let j in
                    while j 0 > and-if arr j 1 - 8 * + @ Entry.label@ arr j 8 * + @ Entry.label@ > end do
                        arr j 1 - 8 * + @ arr j 8 * + @
                        arr j 1 - 8 * + swap ! arr j 8 * + swap !
                        -1 j+!
                    end
                end
                1 i+!
            end
        end
        arr n
    end
end

# The label at pos in the output.
[* | pos:int] -> [*, a:any | n:int]
word pos-label-text
    obuf @ swap +
    0
    let p n in
        while p n + u8@ ':' != do
            1 n+!
        end
        p n
    end
end

# A row of the crash handler's table: a place of code.
struct CrashRow
    field at int            # the label's place in the output
    field entry Entry*
    field body int          # it is a register body's (wr_)
end

# The crash handler's messages and its table of the words' code
# (their labels, in order, and names).
[*] -> [*]
word put-crash-data
    rt-crash-messages
    coded-entries
    0
    let arr n0 n in
        # (the rows: a label's place, its entry, 1 a register body's (wr_);
        # _start is last, its own)
        n0 crash-rcap @ + 1 + CrashRow.size * halloc
        let rows:CrashRow in
            n0 for
                arr n0 r@ - 8 * + @
                let e:Entry in
                    e.name@ e.name_len@ "_start" s= not if
                        rows n CrashRow.[] let r:CrashRow in e.label@ r.at! e r.entry! 0 r.body! end
                        1 n+!
                    end
                end
            end
            0
            let i in
                while i crash-rcap @ < do
                    crash-rpos @ i 8 * + @ dup 0 >= if
                        rows n CrashRow.[] let r:CrashRow in r.at! dict i Entry.[] r.entry! 1 r.body! end
                        1 n+!
                    else
                        drop
                    end
                    1 i+!
                end
            end
            # (in their code's order)
            1
            let i in
                while i n < do
                    i
                    let j in
                        while j 0 > and-if rows j 1 - CrashRow.[] CrashRow.at@ rows j CrashRow.[] CrashRow.at@ > end do
                            rows j 1 - CrashRow.[]
                            let x in
                                0
                                let k in
                                    while k CrashRow.size < do
                                        x k + @ x k + CrashRow.size + @
                                        let u v in
                                            x k + v !
                                            x k + CrashRow.size + u !
                                        end
                                        8 k+!
                                    end
                                end
                            end
                            -1 j+!
                        end
                    end
                    1 i+!
                end
            end
            "align 8\n__l2_crash_words:" say
            # (--libc: libc's start, none of the program's; a library has none
            # either)
            "    dq " put n opt-libc @ opt-lib @ or not + put-dec nl
            n crl-defs-begin
            n for
                n r@ -
                let i in
                    rows i CrashRow.[]
                    let r:CrashRow in
                        i r.entry@ crl-def
                        "    dq " put
                        r.body@ if r.at@ pos-label-text else r.entry@ label-text end put
                        ", __l2_crash_n" put i put-dec
                        ", " put r.entry@ Entry.name_len@ put-dec nl
                    end
                end
            end
            opt-libc @ opt-lib @ or not if "    dq _start, __l2_crash_n" put n put-dec ", 6" say end
            n for
                n r@ -
                let i in
                    "__l2_crash_n" put i put-dec ": " put
                    rows i CrashRow.[] CrashRow.entry@ dup Entry.name@ swap Entry.name_len@ put-db-bytes
                end
            end
            opt-libc @ opt-lib @ or not if "__l2_crash_n" put n put-dec ": " put "_start" put-db-bytes end
            rows hfree
        end
    end
    crash-rpos-reset
end

# Compile-time code's bss text.  --stack-guard with a layout it replaced:
# the guard regions below the standard stacks it holds, and on their own
# when it has neither those stacks nor guards of its own (the code names
# them).
[*] -> [*]
word put-ct-bss
    ct-bss ct-bss-n @
    let a n in
        bss-set @ opt-sg @ and opt-lib @ not and not if a n 1 put-data ret end
        0 0 0 0
        let dg rg pass p in
            2 for
                a p!
                while p a n + < do
                    p a n + p - bss-line-len
                    let k in
                        pass 0 == if
                            p k trim-blanks
                            let t tn in
                                tn 13 >= if
                                    t 13 "dstack_guard:" s= if 1 dg! end
                                    t 13 "rstack_guard:" s= if 1 rg! end
                                end
                            end
                        else
                            dg 0 == p k "dstack: resb DSTK_BYTES" s= and if
                                "dstack_guard: resb 8192" say 1 dg!
                            end
                            rg 0 == p k "rstack: resb RSTK_BYTES" s= and if
                                "resb 4096\nrstack_guard: resb 8192" say 1 rg!
                            end
                            p k put
                            p k + a n + < if nl end
                        end
                        k 1 + p+!
                    end
                end
                1 pass!
            end
            dg 0 == if "dstack_guard: resb 8192" say end
            rg 0 == if "rstack_guard: resb 8192" say end
        end
    end
end

var le-start                    # live-entries takes _start too (--source-embed's catalog)

# The name of the entry at x before that of the one at y or the same.
[*, x:ptr | y:ptr] -> [* | bool]
word entry-name<=
    @ dup Entry.name@ swap Entry.name_len@ rot @ dup Entry.name@ swap Entry.name_len@ text< not
end

# The definitions in force (one of each name, not _start unless
# le-start), by name.
[*] -> [*, arr:ptr | n:int]
word live-entries
    nwords @ 8 * ct-alloc 0
    let arr n in
        nwords @ for
            dict nwords @ r@ - Entry.[]
            let e in
                e Entry.seen@ e Entry.name@ e Entry.name_len@ "_start" s= not le-start @ or and if
                    arr n 8 * + e !
                    1 n+!
                end
            end
        end
        arr n 8 &entry-name<= np-msort
        # (one of each name)
        0 0
        let i k in
            while i n < do
                k 0 == or-if
                    arr k 1 - 8 * + @ dup Entry.name@ swap Entry.name_len@ arr i 8 * + @ dup Entry.name@ swap Entry.name_len@ s= not
                end
                if
                    arr k 8 * + arr i 8 * + @ !
                    1 k+!
                end
                1 i+!
            end
            arr k
        end
    end
end

# Those of them with code (not the copies of a word for one quotation or
# word, "NAME[quot_N]" and "NAME[&WORD]": no program can name them).
[*] -> [*, arr:ptr | n:int]
word coded-live
    live-entries
    0
    let arr n k in
        n for
            arr n r@ - 8 * + @
            let e:Entry in
                e.label@ 0 >= e.flags@ 0x20000000000000 band 0 == and if
                    arr k 8 * + e !
                    1 k+!
                end
            end
        end
        arr k
    end
end

# l2_word_table: the count, then (name, its length, its code) by name.
[*] -> [*]
word put-word-table
    coded-live
    let arr n in
        "global l2_word_table:data" say
        "align 8" say
        "l2_word_table:" say
        "    dq " put n put-dec nl
        n for
            n r@ -
            let i in
                "    dq l2_wtab_name_" put i put-dec ", " put arr i 8 * + @ Entry.name_len@ put-dec
                # (--live: the word's cell, not its code as it is now)
                ", " put arr i 8 * + @ dup label-text drop u8@ 'v' == if
                    "w_" put label-text 2 - swap 2 + swap
                else label-text end put nl
            end
        end
        n for
            n r@ -
            let i in
                "l2_wtab_name_" put i put-dec ": " put
                arr i 8 * + @ dup Entry.name@ swap Entry.name_len@ put-db-bytes0
            end
        end
    end
end

# The catalog's source of a definition: of l2s's own syscall (the first
# entry, which has none), a cimport's syscall kept under it.
[* | entry:Entry] -> [* | str:StrRec]
word cat-source
    dup def-source dup if nip ret end
    drop
    dict != if 0 ret end
    1
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e Entry.name@ e Entry.name_len@ "syscall" s= if
                    e def-source dup if ret end drop
                end
            end
            1 i+!
        end
        0
    end
end

# --source-embed: the input's text (l2_source_embed) and the catalog of
# the definitions' sources (l2_source_catalog).
[*] -> [*]
word put-source-embed
    "section .data" say
    "global l2_source_embed:data" say
    "global l2_source_embed_len:data" say
    "align 8" say
    "l2_source_embed:" say
    input-file
    dup File.start@ swap File.end@ over -
    let a n in
        0
        let i in
            while i n <= do
                "    db " put
                i
                let k in
                    while k i 16 + < k n <= and do
                        k i > if ", " put end
                        "0x" put
                        k n < if a k + u8@ else 0 end
                        dup 4 shr hex_char emit 15 band hex_char emit
                        1 k+!
                    end
                end
                nl
                16 i+!
            end
        end
        "align 8" say
        "l2_source_embed_len:" say
        "    dq " put n put-dec nl
    end
    le-start 1 ! live-entries le-start 0 !
    let arr n in
        n 8 * ct-alloc 0
        let srcs k in
            n for
                arr n r@ - 8 * + @
                # (a const never used is not registered: no word)
                dup Entry.kind@ 1 == over Entry.flags@ 0x40000 band 0 == and if 0 else dup cat-source end
                dup if
                    srcs k 8 * + swap !
                    arr k 8 * + swap !
                    1 k+!
                else
                    drop drop
                end
            end
            "global l2_source_catalog:data" say
            "align 8" say
            "l2_source_catalog:" say
            "    dq " put k put-dec nl
            k for
                k r@ -
                let i in
                    "    dq l2_srccat_name_" put i put-dec ", " put arr i 8 * + @ Entry.name_len@ put-dec
                    ", l2_srccat_src_" put i put-dec ", " put srcs i 8 * + @ @ put-dec nl
                end
            end
            k for
                k r@ -
                let i in
                    "l2_srccat_name_" put i put-dec ":" say
                    arr i 8 * + @ dup Entry.name@ swap Entry.name_len@ put-db32
                    "l2_srccat_src_" put i put-dec ":" say
                    srcs i 8 * + @ str-text put-db32
                end
            end
        end
    end
end

# The bytes and 0, 32 to a "db" line.
[*, addr:ptr | n:int] -> [*]
word put-db32
    let a n in
        0
        let i in
            while i n <= do
                "    db " put
                i
                let k in
                    while k i 32 + < k n <= and do
                        k i > if ", " put end
                        k n < if a k + u8@ else 0 end put-dec
                        1 k+!
                    end
                end
                nl
                32 i+!
            end
        end
    end
end

# ---- Libraries (--artifact other than exe, --c-abi) ----------------------

# --artifact's kind (a library unless exe).
[*, addr:ptr | n:int] -> [*]
word set-artifact
    let a n in
        a n "exe" s= if
            opt-lib 0 ! art-kind 0 ! ret
        end
        a n "shared" s= if
            opt-lib 1 ! art-kind 1 ! ret
        end
        a n "static" s= if
            opt-lib 1 ! art-kind 2 ! ret
        end
        a n "obj" s= if
            opt-lib 1 ! art-kind 3 ! ret
        end
        # (a module: an object whose runtime data is the program's)
        a n "module" s= if
            opt-lib 1 ! art-kind 3 ! mod-on 1 ! opt-rtx 1 ! ret
        end
        # (a usage error: the value given, exit status 2)
        2 "[error] --artifact must be exe, shared, static, obj or module (got '" write-all
        2 a n write-all 2 "')\n" write-all
        2 exit
    end
end

# The name as C takes it (a character it does not take
# as _, and _ before a leading digit), in the pool.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word c-abi-name
    pool-free @
    let a n start in
        n 0 > and-if a u8@ is? ['0'..'9'] end if
            '_' pool-byte
        end
        n for
            a n + r@ - u8@
            dup c-ident-char? not if
                drop '_'
            end
            pool-byte
        end
        start pool-free @ start -
    end
end

[* | c:int] -> [* | bool]
word c-ident-char?
    is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '_']
end

# The words a library exports, in the order of their code: the
# definitions in force with code (an inline one only if preserved), not
# immediate.
[*] -> [*, arr:ptr | n:int]
word exported-entries
    coded-entries
    0
    let arr n0 n in
        n0 for
            arr n0 r@ - 8 * + @
            let e:Entry in
                e.seen@
                e.flags@ 1 band not and
                e.kind@ 2 != e.flags@ 128 band not and e.flags@ 512 band or and
                e.kind@ 6 != and
                # (an immediate word read again as a runtime word: it gets no
                # wrapper)
                dup if e imm-reread? not and end
                if
                    arr n 8 * + e !
                    1 n+!
                end
            end
        end
        arr n
    end
end

# The definition is an immediate word's, read again for a library
# (lib-reread): an immediate definition of its name is there too.
[* | entry:Entry] -> [* | bool]
word imm-reread?
    dup Entry.name@ over Entry.name_len@ bucket @
    let e:Entry o:Entry in
        while o 0 != do
            o e != o.name@ o.name_len@ e.name@ e.name_len@ s= and
            o.flags@ 1 band 0 != and o.kind@ 6 == and if
                1 ret
            end
            o.next@ o!
        end
        0
    end
end

# The SysV wrapper of each exported word, l2_NAME(argc, ...), and their C
# declarations (for the header).
[*] -> [*]
word put-sysv-wrappers
    exported-entries
    let arr n in
        n 0 == if
            ret
        end
        # (each name as C takes it)
        n Text.size * ct-alloc
        let base:Text in
            n for
                n r@ -
                let i in
                    arr i 8 * + @ dup Entry.name@ swap Entry.name_len@ c-abi-name
                    base i Text.[] swap Text.len! base i Text.[] swap Text.at!
                end
            end
            n Text.size * ct-alloc 0 hdr-n 0 !
            let names:Text nn in
                "" say
                "; -----------------------------------------------------------------------------" say
                "; SysV C ABI Wrappers" say
                "; -----------------------------------------------------------------------------" say
                0
                let i in
                    while i n < do
                        base i Text.[] dup Text.at@ swap Text.len@
                        0
                        let ba bn same in
                            n for
                                base n r@ - Text.[] dup Text.at@ swap Text.len@ ba bn s= if
                                    1 same+!
                                end
                            end
                            same 1 > if
                                # (the name with its word's bytes in hex)
                                pool-free @
                                ba bn pool-append "__" pool-str
                                arr i 8 * + @ dup Entry.name@ swap Entry.name_len@
                                let wa wn in
                                    wn for
                                        wa wn + r@ - u8@
                                        dup 4 shr hex_char pool-byte 15 band hex_char pool-byte
                                    end
                                end
                                pool-free @ over -
                                let ca cn in
                                    while
                                        ca cn names nn name-in?
                                        ca cn base n name-in? or
                                    do
                                        '_' pool-byte 1 cn+!
                                    end
                                    ca cn
                                end
                            else
                                ba bn names nn name-in? if
                                    "a SysV wrapper's name collides with another's" l2s-die
                                end
                                ba bn
                            end
                        end
                        let ca cn in
                            names nn Text.[] ca Text.at! names nn Text.[] cn Text.len!
                            1 nn+!
                            arr i 8 * + @ ca cn put-sysv-wrapper
                        end
                        1 i+!
                    end
                end
                hdr-names names !
                hdr-n nn !
            end
        end
    end
end

# The name is one of the k (address, length) pairs.
[*, addr:ptr, n:int, arr:Text | k:int] -> [* | bool]
word name-in?
    let a n arr k in
        k for
            arr k r@ - Text.[] dup Text.at@ swap Text.len@ a n s= if
                1 ret
            end
        end
        0
    end
end

# l2_NAME: the arguments pushed, the word called, its top
# returned.
[*, entry:Entry, addr:ptr | n:int] -> [*]
word put-sysv-wrapper
    let e ca cn in
        "global l2_" put ca cn put ":function" say
        "l2_" put ca cn put ":" say
        "    push rbp" say
        "    mov rbp, rsp" say
        "    push rbx" say
        "    push r12" say
        "    push r13" say
        "    sub rsp, 72" say
        "    mov [rbp - 96], r14" say
        "    mov [rbp - 88], r15" say
        "    mov [rbp - 80], rdi" say
        "    mov [rbp - 72], rsi" say
        "    mov [rbp - 64], rdx" say
        "    mov [rbp - 56], rcx" say
        "    mov [rbp - 48], r8" say
        "    mov [rbp - 40], r9" say
        "    lea r12, [rel dstack_top]" say
        "    lea r13, [rel rstack_top]" say
        "    xor ecx, ecx" say
        ".l2_" put ca cn put "_args_loop:" say
        "    cmp rcx, [rbp - 80]" say
        "    jae .l2_" put ca cn put "_args_done" say
        "    cmp rcx, 5" say
        "    jae .l2_" put ca cn put "_stack_arg" say
        "    mov rax, [rbp + rcx * 8 - 72]" say
        "    jmp .l2_" put ca cn put "_push_arg" say
        ".l2_" put ca cn put "_stack_arg:" say
        "    mov rax, [rbp + rcx * 8 - 24]" say
        ".l2_" put ca cn put "_push_arg:" say
        "    sub r12, 8" say
        "    mov [r12], rax" say
        "    inc rcx" say
        "    jmp .l2_" put ca cn put "_args_loop" say
        ".l2_" put ca cn put "_args_done:" say
        "    call " put e label-text put nl
        "    mov rax, [r12]" say
        "    add r12, 8" say
        "    mov r14, [rbp - 96]" say
        "    mov r15, [rbp - 88]" say
        "    add rsp, 72" say
        "    pop r13" say
        "    pop r12" say
        "    pop rbx" say
        "    pop rbp" say
        "    ret" say
        "" say
    end
end

# The C header of the wrappers, next to the output (its suffix .h).
[*] -> [*]
word write-c-header
    c-header-path
    let path in
        path c-header-begin
        let mark in
            hdr-n @ for
                hdr-names@ hdr-n @ r@ - Text.[]
                "int64_t l2_" put dup Text.at@ swap Text.len@ put "(size_t argc, ...);" say
            end
            path mark c-header-end
        end
    end
end

# The output's path with the suffix .h (in the pool).
[*] -> [* | cstr:any]
word c-header-path
    out-path @ dup strlen
    let pa pn in
        pn
        let k in
            # (the suffix after the last / goes)
            pn
            let j in
                while j 0 > and-if pa j 1 - + u8@ '/' != end do
                    j 1 - pa + u8@ '.' == if
                        # (a name's leading dot is not its suffix's)
                        j 1 > and-if pa j 2 - + u8@ '/' != end if j 1 - k! end
                        0 j!
                    else
                        -1 j+!
                    end
                end
            end
            pool-free @
            pa k pool-append ".h" pool-str 0 pool-byte
        end
    end
end

# A header's text begun, in the output's buffer from mark on.
[* | path:ptr] -> [* | mark:any]
word c-header-begin
    drop on @
    "/* Auto-generated by L2 compiler with " put opt-hdr @ if "--emit-header" else "--c-abi" end put ". Do not edit. */" say
    "#ifndef L2_WRAPPERS_" put put-guard "_H" say
    "#define L2_WRAPPERS_" put put-guard "_H" say
    "" say
    "#include <stdint.h>" say
    "" say
    "#include <stddef.h>" say
    "" say
    "#ifdef __cplusplus" say
    "extern \"C\" {" say
    "#endif" say
    "" say
end

# The header ended, and written to the path.
[*, path:ptr | mark:int] -> [*]
word c-header-end
    let path mark in
        "" say
        "#ifdef __cplusplus" say
        "}" say
        "#endif" say
        "" say
        "#endif /* L2_WRAPPERS_" put put-guard "_H */" say
        path 0x241 420 syscall.open
        dup 0 < if
            "cannot write the C header" l2s-die
        end
        dup obuf @ mark + on @ mark - write-all
        syscall.close drop
        on mark !
        "wrote " path dup strlen info-line
    end
end

# The input's stem, as C takes it, in capitals.
[*] -> [*]
word put-guard
    input-file dup File.path@ swap File.path_len@
    let a n in
        n
        let j in
            while j 0 > and-if a j 1 - + u8@ '/' != end do
                -1 j+!
            end
            a j + n j -
        end
    end
    let a n in
        n
        let k in
            n
            let j in
                while j 0 > do
                    a j 1 - + u8@ '.' == if
                        j 1 - k! 0 j!
                    else
                        -1 j+!
                    end
                end
            end
            # (".x" keeps its dot: the stem is the whole name)
            k 0 == if n k! end
            a k c-abi-name
        end
    end
    let a n in
        n for
            a n + r@ - u8@
            dup is? ['a'..'z'] if 32 - end
            emit
        end
    end
end

# The program assembled and linked, as 1 asm-tmp (for --ct-run-main
# and --leak-check): with own, by l2s's own assembler when it can (the
# executable itself without a library to link, else the object ld links);
# else, and when it cannot, by nasm and ld.
[* | own:int] -> [*]
word build-program
    opt-debug @ not and if
        oa-user-libs? not opt-libc @ not and if
            code on @ 1 asm-tmp drop 0 oa-build-exe if oa-free ret end
        end
        oa-free
        # (its object: the executable's path and .o)
        1 asm-tmp dup 3 + halloc
        let pa pn ob in
            ob pa pn memcpy 2drop
            ob pn + ".o" memcpy 2drop ob pn + 2 + 0 u8!
            code on @ ob oa-build-obj
            ob hfree
        end
        oa-free
        if
            # (the own linker's, unless ld links it)
            lk-ct-link if ret end
            ct-tb-n @
            let s in
                "ld -z noexecstack --eh-frame-hdr -o '" tb-append 1 asm-tmp tb-append "' '" tb-append 1 asm-tmp tb-append
                ".o'" tb-append uses-eval? if tb-eval-lib end tb-link-args
                " -dynamic-linker /lib64/ld-linux-x86-64.so.2 -lc -lm >&2; s=$?; rm -f '" tb-append
                1 asm-tmp tb-append ".o'; exit $s" tb-append
                ct-tb s + ct-tb-n @ s - sh-run
                ct-tb-n s !
                0 != if
                    "the program to run cannot be built (ld)" l2s-die
                end
            end
            ret
        end
    end
    0 asm-tmp drop 0x241 0x180 syscall.open
    dup 0 < if
        "cannot write the program to run" l2s-die
    end
    dup code on @ write-all
    syscall.close drop
    ct-tb-n @
    let s in
        "nasm -f elf64 -o '" tb-append 1 asm-tmp tb-append ".o' '" tb-append 0 asm-tmp tb-append
        # (the own linker links the object after, unless ld does)
        lk-choice 2 < if
            "' >&2; s=$?; rm -f '" tb-append 0 asm-tmp tb-append "'; exit $s" tb-append
        else
            # (-z noexecstack: nasm's object has no .note.GNU-stack, and ld
            # warns of an executable stack when it links libraries with one)
            "' && ld -z noexecstack --eh-frame-hdr -o '" tb-append 1 asm-tmp tb-append "' '" tb-append 1 asm-tmp tb-append
            # (linked as the program is: its -l libraries, archives and objects)
            ".o'" tb-append uses-eval? if tb-eval-lib end tb-link-args
            " -dynamic-linker /lib64/ld-linux-x86-64.so.2 -lc -lm >&2; s=$?; rm -f '" tb-append
            1 asm-tmp tb-append ".o' '" tb-append 0 asm-tmp tb-append "'; exit $s" tb-append
        end
        ct-tb s + ct-tb-n @ s - sh-run
        ct-tb-n s !
        0 != if
            "the program to run cannot be built (nasm, ld)" l2s-die
        end
    end
    lk-choice 2 < if lk-ct-link drop end
end

# The program's argv[0] (a C string): the output's path (a.out when none was
# given), ./ before a relative one, and one under the working directory
# relative to it.
[*] -> [* | addr:ptr]
word run-argv0
    out-path @ dup 0 == if drop "a.out" c-string drop end
    dup strlen
    pool-free @
    let a n start in
        a u8@ '/' == if
            # (the working directory read past the pool's end, the name
            # made after it)
            start 0x1000 + 4096 syscall.getcwd drop
            start 0x1000 + dup strlen
            let ca cn in
                cn 0 > n cn 1 + > and and-if
                    a ca cn memeq a cn + u8@ '/' == and
                end
                if
                    "./" pool-str a cn + 1 + n cn - 1 - pool-append 0 pool-byte
                    start
                else
                    a
                end
            end
        elif a n "../" starts_with? a n "./" starts_with? or if
            a
        else
            "./" pool-str a n pool-append 0 pool-byte
            start
        end
    end
end

# The --ct-argv arguments (C strings) stored at dst, then the program's
# (after --), their count.
[* | dst:ptr] -> [* | n:int]
word ct-argv-list
    1 0
    let dst i k in
        while i run-from @ if run-from @ 1 - else argc end < do
            argv i 8 * + @ dup strlen
            let a n in
                a n "--ct-argv" s= i 1 + argc < and if
                    1 i+!
                    dst k 8 * + argv i 8 * + @ !
                    1 k+!
                elif a n "--ct-argv=" starts_with? if
                    dst k 8 * + a 10 + !
                    1 k+!
                end
            end
            1 i+!
        end
        # (then the arguments after --)
        run-from @ if
            run-from @ i!
            while i argc < do
                dst k 8 * + argv i 8 * + @ !
                1 k+!
                1 i+!
            end
        end
        k
    end
end

# The definition the program starts at (its own _start when it
# defines one, else main).
[*] -> [* | entry:Entry]
word run-entry
    "_start" tok-len swap ! tok swap !
    find-word dup 0 == if
        drop "main" tok-len swap ! tok swap ! find-word
    end
end

# What a program that ended by a signal did wrong, on stderr (a shell says it
# of what it started itself; --crash-handler has said more).
[* | sig:int] -> [*]
word say-signal
    match
        [11] => "SIGSEGV, it read or wrote memory it may not use"
        [8] => "SIGFPE, a division by zero or a quotient that is too large"
        [4] => "SIGILL, an instruction this processor does not have"
        [7] => "SIGBUS, memory that is not there, as past the end of a mapped file"
        [6] => "SIGABRT, it stopped itself"
        [_] => ret
    end
    let why:str in
        opt-ch @ if ret end
        ct-tb-n @ let s in
            "error: the program ended by the signal " tb-append why tb-append
            " (--crash-handler names the word and the line)\n" tb-append
            s tb-take str-text let a n in 2 a n syscall.write drop end
        end
    end
end

# The program built and run, its output to fd (argv[0], then the --ct-argv
# arguments); not run when a compile-time directive ran its start already.
[* | fd:int] -> [* | status:int]
word run-program
    let fd in
        run-entry dup 0 != swap ct-ran-entry @ == and if
            0 ret
        end
        1 build-program
        asm-cmd 0x80000 + 1 asm-tmp drop
        let av bin in
            av run-argv0 !
            av 8 + ct-argv-list
            av swap 1 + 8 * + 0 !
            # (main runs as the program: one ct.execute pair, runtime mode)
            cx-rt 1 !
            ct-exec-wanted? if "main" ct-exec-begin else -1 end
            syscall.fork
            dup 0 == if
                drop
                fd 1 != if fd 1 syscall.dup2 drop end
                bin av envp syscall.execve drop
                127 syscall.exit
            end
            let pid in
                0
                pid 0 >= if
                    drop av 0x7f8 + dup 0 !
                    pid swap 0 0 syscall.wait4 drop
                    av 0x7f8 + @
                    # (a signal's status as the shell reports it: 128 + its
                    # number)
                    dup 0x7f band if 0x7f band dup say-signal 128 + else 8 shr 255 band end
                end
            end
            swap dup 0 >= if ct-exec-end else drop end
            cx-rt 0 !
            bin syscall.unlink drop
        end
    end
end

# ---- --leak-check: the program run under ptrace ----------------------------
# The system calls the program's own code makes (not its C library's) that
# map memory or open descriptors are followed; at its end, the regions still
# mapped and the descriptors still open (past 2) are reported with the words
# that made them.

# The program's code: a loaded part of its file (lk-rng).
struct LeakRange
    field start int
    field end int
    field offset int        # in the file
end

# The registers of the program stopped (user_regs_struct, lk-regs).
struct LeakRegs
    field r15 int
    field r14 int
    field r13 int
    field r12 int
    field rbp int
    field rbx int
    field r11 int
    field r10 int
    field r9 int
    field r8 int
    field rax int
    field rcx int
    field rdx
    field rsi int
    field rdi int
    field nr int            # the system call
    field rip int
    field cs int
    field eflags int
    field rsp int
    field ss int
    field rest int 6
end

# A region mapped (lk-mreg).  A site is an array: its length, the place of
# the call, then the addresses of code on the stack.
struct LeakRegion
    field start int
    field len int
    field site ptr
end

# A call that went wrong: what is said of it (lk-man, lk-fan).
struct LeakAnomaly
    field text ptr
    field len int
    field site ptr
end

# A descriptor open (lk-fds).
struct LeakFd
    field fd int
    field how ptr           # the call that opened it
    field how_len int
    field site ptr
end

# How many calls were made, and descriptors opened and closed (lk-cnt).
struct LeakCounts
    field mmap int
    field munmap int
    field mremap int
    field opened int
    field closed int
end

# A function of the program (lk-fn, ascending).
struct LeakFn
    field at int
    field name ptr
    field name_len int
end

# The lines of a report with the same kind and call site (lk-grp).
struct LeakGroup
    field kind ptr
    field kind_len int
    field site ptr          # as text
    field site_len int
    field count int
    field bytes int
    field start int         # the first region, and its size
    field len int
    field fds ptr           # the descriptors: 9 at most, as the report names 8 and "..."
    field nfds int
end

# n bytes of zeros (ct-alloc's memory is fresh).
[* | n:int] -> [* | addr:ptr]
word lk-alloc ct-alloc end

# In the program's code (a range of lk-rng: start, end, file
# offset).
[* | addr:int] -> [* | bool]
word lk-own?
    let a in
        a lk-lib-lo @ >= a lk-lib-hi @ < and if 0 ret end
        lk-nrng @ for
            lk-rng@ lk-nrng @ r@ - LeakRange.[]
            dup LeakRange.start@ a <= swap LeakRange.end@ a >= and if
                1 ret
            end
        end
        0
    end
end

# The executable's code ranges, from its program headers, and its file
# in memory (lk-file).
[*] -> [*]
word lk-load-exe
    1 asm-tmp drop 0 0 syscall.open
    dup 0 < if
        "--leak-check: cannot read the program" l2s-die
    end
    statbuf
    let fd sb:Stat in
        fd sb syscall.fstat drop
        sb.size@
        let size in
            size 8 + lk-alloc lk-file swap !
            fd lk-file @ size read-full drop
            fd syscall.close drop
        end
    end
    lk-file @
    let f:ElfHdr in
        8 LeakRange.size * lk-alloc lk-rng! lk-nrng 0 !
        f.phoff@ f.phentsize@ f.phnum@
        let phoff phsize phnum in
            phnum for
                f phoff + phnum r@ - phsize * +
                let ph:ElfPhdr in
                    ph.type@ 1 == ph.flags@ 1 band and lk-nrng @ 8 < and if
                        lk-rng@ lk-nrng @ LeakRange.[]
                        dup ph.vaddr@ LeakRange.start!
                        dup ph.vaddr@ ph.memsz@ + LeakRange.end!
                        ph.offset@ LeakRange.offset!
                        lk-nrng lk-nrng @ 1 + !
                    end
                end
            end
        end
    end
end

# The C string is the n bytes at addr.
[*, cstr:ptr, addr:ptr | n:int] -> [* | bool]
word lk-sym-is?
    let c a n in
        c n a n s= and-if c n + u8@ 0 == end
    end
end

# The eval library's code in the program (its labels l2s_lib_text_lo and
# _hi in the symbol table; none: lk-lib-lo and -hi 0).
[*] -> [*]
word lk-lib-range
    lk-lib-lo 0 ! lk-lib-hi 0 !
    lk-file @
    let f:ElfHdr in
        f.shoff@ f.shentsize@ f.shnum@
        let sho she shn in
            shn for
                f sho + shn r@ - she * +
                let sh:ElfShdr in
                    sh.type@ 2 == if
                        f sho + sh.link@ she * + ElfShdr.offset@ f +
                        f sh.offset@ +
                        sh.size@ ElfSym.size /
                        let str sy ns in
                            ns for
                                sy as ElfSym ns r@ - ElfSym.[]
                                let e:ElfSym in
                                    str e.name@ +
                                    dup "l2s_lib_text_lo" lk-sym-is? if lk-lib-lo e.value@ ! end
                                    "l2s_lib_text_hi" lk-sym-is? if lk-lib-hi e.value@ ! end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# The bytes of the program's code at a run-time address,
# in lk-file.
[* | addr:int] -> [*, addr:ptr | bool]
word lk-code
    let a in
        lk-nrng @ for
            lk-rng@ lk-nrng @ r@ - LeakRange.[]
            let g:LeakRange in
                g.start@ a <= a 5 + g.end@ <= and if
                    lk-file @ g.offset@ + a g.start@ - + 1 ret
                end
            end
        end
        0 0
    end
end

# The call site of the system call stopped at: rip, then the
# values of the 1024 bytes above rsp that are addresses in the program's
# code (an array: its length, then them).
[*] -> [* | site:ptr]
word lk-site
    lk-regs @
    let rg:LeakRegs in
        lk-mem @ lk-scan @ 1024 rg.rsp@ syscall.pread64
        dup 0 < if drop 0 end 8 /
        let words in
            words 2 + 8 * lk-alloc
            let s in
                s 8 + rg.rip@ !
                1
                let k in
                    words for
                        lk-scan @ words r@ - 8 * + @
                        dup lk-own? if
                            s k 1 + 8 * + swap !
                            1 k+!
                        else
                            drop
                        end
                    end
                    s k !
                end
                s
            end
        end
    end
end

# ---- The ledger of regions

[*, start:int, len:int | site:ptr] -> [*]
word lk-add
    lk-mreg@ lk-nmreg @ LeakRegion.[]
    let st ln si r:LeakRegion in
        st r.start! ln r.len! si r.site!
    end
    lk-nmreg lk-nmreg @ 1 + !
end

# [lo, lo + length in pages) taken out of the
# regions it overlaps (what is left of each kept); the bytes it covered,
# and the site of the lowest region.
[*, lo:int | length:int] -> [*, covered:any | site:ptr]
word lk-release
    over swap 4095 + 4096 / 4096 * +
    0 -1 0 0 lk-nmreg @
    let lo hi covered first fsite i initial in
        initial for
            i lk-nmreg @ < if
                lk-mreg@ i LeakRegion.[]
                dup LeakRegion.start@ over LeakRegion.len@ over + rot LeakRegion.site@
                let rs re rsite in
                    rs hi >= re lo <= or if
                        1 i+!
                    else
                        rs first < first -1 == or if
                            rs first! rsite fsite!
                        end
                        lk-mreg@ i LeakRegion.[] dup LeakRegion.size + swap lk-nmreg @ i - 1 - LeakRegion.size * copy-bytes
                        lk-nmreg lk-nmreg @ 1 - !
                        re hi min rs lo max - covered+!
                        rs lo < if
                            rs lo rs - rsite lk-add
                        end
                        re hi > if
                            hi re hi - rsite lk-add
                        end
                    end
                end
            end
        end
        covered fsite
    end
end

# An anomaly (its text, site).
[*, text-addr:ptr, text-n:int, site:ptr, list:LeakAnomaly | count-var:ptr] -> [*]
word lk-anomaly
    let ta tn si list cv in
        list cv @ LeakAnomaly.[]
        let a:LeakAnomaly in ta a.text! tn a.len! si a.site! end
        cv cv @ 1 + !
    end
end

# The text from start on (taken back).
[* | start:int] -> [*, addr:ptr | n:int]
word lk-text
    let s in
        ct-tb s + ct-tb-n @ s - ct-str str-text
        ct-tb-n s !
    end
end

[*, length:int, result:int | site:ptr] -> [*]
word lk-mmap
    lk-cnt@ dup LeakCounts.mmap@ 1 + LeakCounts.mmap!
    let ln res si in
        res 0 < ln 0 <= or if
            ret
        end
        res ln lk-release drop drop
        res ln si lk-add
    end
end

[*, addr:int, length:int, result:int | site:ptr] -> [*]
word lk-munmap
    lk-cnt@ dup LeakCounts.munmap@ 1 + LeakCounts.munmap!
    let ad ln res si in
        res 0 != ln 0 <= or if
            ret
        end
        ad ln lk-release drop 0 == if
            ct-tb-n @
            let s in
                "munmap of 0x" tb-append ad tb-hex " (" tb-append ln tb-dec
                " bytes), which the program did not map" tb-append
                s lk-text si lk-man @ lk-nman lk-anomaly
            end
        end
    end
end

[*, old:int, len:int, new-len:int, result:int | site:ptr] -> [*]
word lk-mremap
    lk-cnt@ dup LeakCounts.mremap@ 1 + LeakCounts.mremap!
    let old oln nln res si in
        res 0 < if
            ret
        end
        oln 0 <= nln 0 <= or if
            ct-tb-n @
            let s in
                "mremap of 0x" tb-append old tb-hex " from " tb-append oln tb-dec " to " tb-append
                nln tb-dec " bytes" tb-append
                s lk-text si lk-man @ lk-nman lk-anomaly
            end
            ret
        end
        old oln lk-release
        let covered at in
            covered oln < if
                ct-tb-n @
                let s in
                    "mremap of 0x" tb-append old tb-hex " (" tb-append oln tb-dec " bytes), which the program " tb-append
                    covered 0 == if "did not map" else "mapped only in part" end tb-append
                    s lk-text si lk-man @ lk-nman lk-anomaly
                end
            end
            res nln lk-release drop drop
            res nln at if at else si end lk-add
        end
    end
end

# ---- The ledger of descriptors, and those the program was started with
# (lk-inh)

[* | fd:int] -> [*]
word lk-inh-drop
    0
    let fd k in
        lk-ninh @ for
            lk-inh @ lk-ninh @ r@ - 8 * + @
            dup fd != if
                lk-inh @ k 8 * + swap !
                1 k+!
            else
                drop
            end
        end
        lk-ninh k !
    end
end

# In lk-fds (-1: not there).
[* | fd:int] -> [* | index:int]
word lk-fd-index
    let fd in
        lk-nfds @ for
            lk-nfds @ r@ -
            lk-fds@ over LeakFd.[] LeakFd.fd@ fd == if
                ret
            end
            drop
        end
        -1
    end
end

[* | index:int] -> [*]
word lk-fd-remove
    let i in
        lk-fds@ i LeakFd.[] dup LeakFd.size + swap lk-nfds @ i - 1 - LeakFd.size * copy-bytes
        lk-nfds lk-nfds @ 1 - !
    end
end

[*, fd:int, how-addr:ptr, how-n:int | site:ptr] -> [*]
word lk-fd-open
    let fd ha hn si in
        fd 0 < if
            ret
        end
        lk-cnt@ dup LeakCounts.opened@ 1 + LeakCounts.opened!
        fd lk-inh-drop
        fd lk-fd-index
        dup 0 >= if lk-fd-remove else drop end
        lk-fds@ lk-nfds @ LeakFd.[]
        let f:LeakFd in fd f.fd! ha f.how! hn f.how_len! si f.site! end
        lk-nfds lk-nfds @ 1 + !
    end
end

[*, fd:int, how-addr:ptr, how-n:int | site:ptr] -> [*]
word lk-fd-replace
    let fd ha hn si in
        fd 0 < if
            ret
        end
        fd lk-fd-index
        dup 0 >= if
            lk-cnt@ dup LeakCounts.closed@ 1 + LeakCounts.closed!
            lk-fd-remove
        else
            drop
        end
        fd ha hn si lk-fd-open
    end
end

[*, fd:int, result:int | site:ptr] -> [*]
word lk-fd-close
    let fd res si in
        res -9 == if
            ct-tb-n @
            let s in
                "close of fd " tb-append fd tb-dec ", which is not open (closed twice?)" tb-append
                s lk-text si lk-fan @ lk-nfan lk-anomaly
            end
            ret
        end
        fd lk-fd-index
        dup 0 >= if
            lk-cnt@ dup LeakCounts.closed@ 1 + LeakCounts.closed!
            lk-fd-remove
        else
            drop fd lk-inh-drop
        end
    end
end

[*, first:int, last:int | result:int] -> [*]
word lk-fd-close-range
    let first last res in
        res 0 != if
            ret
        end
        0
        let i in
            while i lk-nfds @ < do
                lk-fds@ i LeakFd.[] LeakFd.fd@
                dup first >= swap last <= and if
                    lk-cnt@ dup LeakCounts.closed@ 1 + LeakCounts.closed!
                    i lk-fd-remove
                else
                    1 i+!
                end
            end
        end
        0
        let k in
            lk-ninh @ for
                lk-inh @ lk-ninh @ r@ - 8 * + @
                dup first >= over last <= and not if
                    lk-inh @ k 8 * + swap !
                    1 k+!
                else
                    drop
                end
            end
            lk-ninh k !
        end
    end
end

# The name of a call that opens a descriptor (0 0: none).
[* | nr:int] -> [*, addr:ptr | n:int]
word lk-opener
    match
        [2] => "open" [257] => "openat" [437] => "openat2" [85] => "creat" [41] => "socket"
        [43] => "accept" [288] => "accept4" [32] => "dup" [213] => "epoll_create"
        [291] => "epoll_create1" [284] => "eventfd" [290] => "eventfd2" [283] => "timerfd_create"
        [282] => "signalfd" [289] => "signalfd4" [253] => "inotify_init" [294] => "inotify_init1"
        [319] => "memfd_create" [300] => "fanotify_init" [323] => "userfaultfd"
        [298] => "perf_event_open" [434] => "pidfd_open" [424] => "pidfd_getfd"
        [_] => 0 0
    end
end

[* | nr:int] -> [* | bool]
word lk-traced?
    dup is? [9 | 11 | 25 | 3 | 33 | 292 | 72 | 436 | 22 | 293 | 53]
    swap lk-opener drop 0 != or
end

# A call made, in the ledgers.
[*, nr:int, a0:int, a1:int, a2:int, a3:int, result:int | site:ptr] -> [*]
word lk-record
    let nr a0 a1 a2 a3 res si in
        nr 9 == if a1 res si lk-mmap ret end
        nr 11 == if a0 a1 res si lk-munmap ret end
        nr 25 == if a0 a1 a2 res si lk-mremap ret end
        nr 3 == if a0 0xffffffff band res si lk-fd-close ret end
        nr 33 == if res "dup2" si lk-fd-replace ret end
        nr 292 == if res "dup3" si lk-fd-replace ret end
        nr 72 == if
            a1 is? [0 | 1030] if
                res "fcntl F_DUPFD" si lk-fd-open
            end
            ret
        end
        nr 436 == if a0 a1 res lk-fd-close-range ret end
        nr is? [22 | 293 | 53] if
            res 0 == lk-mem @ 0 >= and if
                nr 53 == if a3 else a0 end
                let at in
                    lk-mem @ lk-scan @ 8 at syscall.pread64 8 == if
                        "socketpair"
                        nr 293 == if drop drop "pipe2" end
                        nr 22 == if drop drop "pipe" end
                        let ha hn in
                            lk-scan @ u32@ ha hn si lk-fd-open
                            lk-scan @ 4 + u32@ ha hn si lk-fd-open
                        end
                    end
                end
            end
            ret
        end
        nr lk-opener
        dup 0 != if
            let ha hn in
                res ha hn si lk-fd-open
            end
        else
            drop drop
        end
    end
end

# ---- Naming call sites: the program's functions (from nm), by address

# A word's name from its label (w_, or a renamed definition's ? and a letter,
# taken off; a _ before a digit too; _ and two lowercase hex digits of an
# ASCII byte not a letter, digit or _ undone; -O3's register body wr_ as w_);
# another label as it is.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word lk-demangle
    let a n in
        n 3 > and-if a 3 "wr_" s= end if
            n 1 - lk-alloc
            let b in
                b 'w' u8!
                a 2 + b 1 + n 2 - copy-bytes
                b n 1 - lk-demangle
            end
            ret
        end
        n 2 > and-if a 2 "w_" s= end
        n 2 > and-if a u8@ '?' == a 1 + u8@ is_alpha? and end or
        not if
            a n ret
        end
        pool-free @ 2
        let start i in
            i 1 + n < and-if a i + u8@ '_' == a i 1 + + u8@ is? ['0'..'9'] and end if
                1 i+!
            end
            while i n < do
                i 2 + n < and-if
                    a i + u8@ '_' == a i 1 + + u8@ lower-hex? and a i 2 + + u8@ lower-hex? and
                end
                if
                    a i 1 + + u8@ hex_digit_value 4 shl a i 2 + + u8@ hex_digit_value bor
                    # (a byte from 0x80 up is a name's own _ and two letters:
                    # __h_region_add's _ad)
                    dup is_alnum? over '_' == or over 0x80 >= or if
                        drop a i + u8@ pool-byte 1 i+!
                    else
                        pool-byte 3 i+!
                    end
                else
                    a i + u8@ pool-byte 1 i+!
                end
            end
            start pool-free @ start -
            # (a label is ambiguous where its name has _ and two hex digits
            # (__l2t_defaults): the name of a word the program defines)
            over over find-name 0 == if
                a 2 + n 2 -
                over u8@ '_' == n 3 > and and-if over 1 + u8@ is? ['0'..'9'] end if
                    swap 1 + swap 1 -
                end
                over over find-name if
                    rot drop rot drop
                else
                    drop drop
                end
            end
        end
    end
end

# 0-9 or a-f.
[* | c:int] -> [* | bool]
word lower-hex?
    dup is? ['0'..'9'] swap is? ['a'..'f'] or
end

# lk-fn: the program's functions, ascending (address, name address,
# name length).
[*] -> [*]
word lk-load-names
    lk-fnn 0 !
    ct-tb-n @
    let s in
        "nm -n --defined-only '" tb-append 1 asm-tmp tb-append "' > '" tb-append 0 asm-tmp tb-append
        "' 2>/dev/null" tb-append
        ct-tb s + ct-tb-n @ s - sh-run drop
        ct-tb-n s !
    end
    0 asm-tmp drop 0 0 syscall.open
    dup 0 < if
        drop ret
    end
    statbuf
    let fd sb:Stat in
        fd sb syscall.fstat drop
        sb.size@
        let size in
            size 8 + lk-alloc
            let text in
                fd text size read-full drop
                fd syscall.close drop
                0 asm-tmp drop syscall.unlink drop
                # (a line each: "ADDRESS T NAME\n", 21 bytes at least)
                size 21 / 2 + LeakFn.size * lk-alloc lk-fn!
                text dup size +
                let p e in
                    while p e < do
                        p e line-end
                        let q in
                            p q p - lk-nm-line
                            q 1 + p!
                        end
                    end
                end
            end
        end
    end
end

# An nm line, "address type label": a function kept (t or T, not
# a local label of nasm's, one of l2s's branch labels or a callback's entry).
[*, addr:ptr | n:int] -> [*]
word lk-nm-line
    let a n in
        0 0
        let v i in
            while i n < and-if a i + u8@ 32 != end do
                v 4 shl a i + u8@ hex_digit_value bor v!
                1 i+!
            end
            1 i+!
            i n >= if
                ret
            end
            a i + u8@
            let ty in
                ty 't' != ty 'T' != and if
                    ret
                end
            end
            2 i+!
            i n >= if
                ret
            end
            a i + n i -
            let la ln in
                ln for
                    la ln + r@ - u8@ '.' == if
                        ret
                    end
                end
                la u8@ 'L' == if
                    ret
                end
                ln 5 >= and-if la 5 "l2cb_" s= end if
                    ret
                end
                # (a builtin syscall's labels, syscall_N_...: inside its word)
                ln 9 >= and-if la 8 "syscall_" s= la 8 + u8@ is_digit? and end if
                    ret
                end
                lk-fn@ lk-fnn @ LeakFn.[]
                let g:LeakFn in
                    v g.at!
                    la ln lk-demangle g.name_len! g.name!
                end
                lk-fnn lk-fnn @ 1 + !
            end
        end
    end
end

# The function at addr (-1: before the first).
[* | addr:int] -> [* | index:int]
word lk-function
    0 lk-fnn @
    let a lo hi in
        while lo hi < do
            lo hi + 2 /
            lk-fn@ over LeakFn.[] LeakFn.at@ a <= if
                1 + lo!
            else
                hi!
            end
        end
        lo 1 -
    end
end

[* | index:int] -> [*, addr:ptr | n:int]
word lk-fname lk-fn@ swap LeakFn.[] dup LeakFn.name@ swap LeakFn.name_len@ end

# "word <- caller <- ..." ("" when unknown).
[* | site:ptr] -> [*, addr:ptr | n:int]
word lk-resolve
    let si in
        si 0 == if "" ret end
        si @ 0 == if "" ret end
        lk-fnn @ -1 == if
            lk-load-names
        end
        lk-fnn @ 0 == if "" ret end
        si 8 + @ lk-function
        dup 0 < if
            drop "" ret
        end
        6 8 * lk-alloc 1
        let cur frames n in
            frames cur !
            1 1
            let i go in
                while go and-if i si @ < end do
                    n 6 >= if 0 go! end
                    go if
                        frames n 1 - 8 * + @ lk-fname
                        over over "main" s= rot rot "_start" s= or if 0 go! end
                    end
                    go if
                        si i 1 + 8 * + @
                        let rt in
                            rt 5 - lk-code
                            if
                                dup u8@ 0xe8 == if
                                    1 + u32@ dup 0x80000000 band if 0x100000000 - end rt +
                                    lk-function frames n 1 - 8 * + @ == if
                                        rt 1 - lk-function
                                        dup 0 < if
                                            drop 0 go!
                                        else
                                            frames n 8 * + swap !
                                            1 n+!
                                        end
                                    end
                                else
                                    drop
                                end
                            else
                                drop
                            end
                        end
                    end
                    1 i+!
                end
            end
            ct-tb-n @ 1
            let s first in
                n for
                    frames n r@ - 8 * + @ lk-fname
                    # (the built-in syscall's own: it counts as its caller's)
                    over over "_start" s= r@ n == n 1 > and if 2 pick 2 pick "syscall" s= or end if
                        drop drop
                    else
                        first not if " <- " tb-append end
                        tb-append
                        0 first!
                    end
                end
                s lk-text
            end
        end
    end
end

# Mapped by a word that runs before main (ct-program-at-start): what those leave is the
# program's for as long as it runs, as the tables of a `prepared` word.
[* | site:ptr] -> [* | bool]
word lk-before-main?
    let si in
        start-list @ 0 == or-if si 0 == end or-if si @ 0 == end if 0 ret end
        lk-fnn @ -1 == if lk-load-names end
        lk-fnn @ 0 == if 0 ret end
        1 si @ 1 max range i in
            # (what was called, by the call before a return address)
            si i 1 + 8 * + @ let rt in
                rt 5 - lk-code if
                    dup u8@ 0xe8 != if drop continue end
                    1 + u32@ dup 0x80000000 band if 0x100000000 - end rt + lk-function let f in
                        f 0 < if continue end
                        start-list @ @ for k in
                            start-list @ k list-at 8 + @ str-text f lk-fname s= if 1 ret end
                        end
                    end
                else drop end
            end
        end
        0
    end
end

# Those regions are no leaks.
[*] -> [*]
word lk-drop-start
    0 let kept in
        lk-nmreg @ for i in
            lk-mreg@ i LeakRegion.[] let r:LeakRegion in
                r.site@ lk-before-main? not if
                    r lk-mreg@ kept LeakRegion.[] LeakRegion.size copy-bytes
                    1 kept+!
                end
            end
        end
        lk-nmreg kept !
    end
end

# ---- The report: lines grouped by (kind, call site), the biggest groups
# first

[*, kind-a:ptr, kind-n:int, site-a:ptr | site-n:int] -> [* | group:LeakGroup]
word lk-group
    let ka kn sa sn in
        lk-ngrp @ for
            lk-grp@ lk-ngrp @ r@ - LeakGroup.[]
            let g:LeakGroup in
                g.kind@ g.kind_len@ ka kn s= g.site@ g.site_len@ sa sn s= and if
                    g ret
                end
            end
        end
        lk-grp@ lk-ngrp @ LeakGroup.[]
        # (a new group: the fds report reuses the memory report's groups)
        let g:LeakGroup in
            g LeakGroup.size 0 fill-bytes
            ka g.kind! kn g.kind_len! sa g.site! sn g.site_len!
            9 8 * lk-alloc g.fds!
            lk-ngrp lk-ngrp @ 1 + !
            g
        end
    end
end

# The text written to fd.
[*, addr:ptr, n:int | fd:int] -> [*]
word lk-write
    rot rot write-all
end

# The groups' lines (fds: as descriptors), the 12 biggest.
[* | fd:int] -> [*]
word lk-print-details
    let fd in
        # (stable, by count, biggest first)
        1
        let i in
            while i lk-ngrp @ < do
                i
                let j in
                    while j 0 > and-if lk-grp@ j 1 - LeakGroup.[] LeakGroup.count@ lk-grp@ j LeakGroup.[] LeakGroup.count@ < end do
                        lk-grp@ j 1 - LeakGroup.[] lk-scan @ 80 copy-bytes
                        lk-grp@ j LeakGroup.[] lk-grp@ j 1 - LeakGroup.[] 80 copy-bytes
                        lk-scan @ lk-grp@ j LeakGroup.[] 80 copy-bytes
                        -1 j+!
                    end
                end
                1 i+!
            end
        end
        lk-ngrp @ 12 min for
            lk-grp@ lk-ngrp @ 12 min r@ - LeakGroup.[]
            ct-tb-n @
            let g:LeakGroup s in
                g.kind@ g.kind_len@
                let ka kn in
                    kn 8 >= and-if ka 8 "anomaly:" s= end if
                        "[ctvm]   " tb-append ka 8 + kn 8 - tb-append
                        g.count@ 1 > if " (x" tb-append g.count@ tb-dec ")" tb-append end
                        g.site_len@ if ", in " tb-append g.site@ g.site_len@ tb-append end
                    else
                        lk-fdmode @ not if
                            g.count@ 1 == if
                                "[ctvm]   " tb-append g.len@ tb-dec " bytes at 0x" tb-append g.start@ tb-hex
                                " still mapped" tb-append
                            else
                                "[ctvm]   " tb-append g.count@ tb-dec " regions, " tb-append g.bytes@ tb-dec
                                " bytes still mapped" tb-append
                            end
                            g.site_len@ if ", mapped in " tb-append g.site@ g.site_len@ tb-append end
                        else
                            g.count@ 1 == if
                                "[ctvm]   fd " tb-append g lk-fd-list " (" tb-append ka kn tb-append
                                ") still open" tb-append
                            else
                                "[ctvm]   " tb-append g.count@ tb-dec " fds (" tb-append ka kn tb-append
                                ": " tb-append g lk-fd-list ") still open" tb-append
                            end
                            g.site_len@ if ", opened in " tb-append g.site@ g.site_len@ tb-append end
                        end
                    end
                end
                "\n" tb-append
                s lk-text fd lk-write
            end
        end
        lk-ngrp @ 12 > if
            ct-tb-n @
            let s in
                "[ctvm]   ... and " tb-append lk-ngrp @ 12 - tb-dec " more call sites\n" tb-append
                s lk-text fd lk-write
            end
        end
    end
end

# Its descriptors, 8 at most, ", " between.
[* | group:LeakGroup] -> [*]
word lk-fd-list
    let g:LeakGroup in
        g.nfds@ 8 min for
            g.nfds@ 8 min r@ -
            dup 0 > if ", " tb-append end
            8 * g.fds@ + @ tb-dec
        end
        g.nfds@ 8 > if ", ..." tb-append end
    end
end

# The regions still mapped and the anomalies, reported (to stderr
# when there are, else to stdout).
[*] -> [* | bool]
word lk-report-maps
    0
    let bytes in
        lk-nmreg @ for
            lk-mreg@ lk-nmreg @ r@ - LeakRegion.[] LeakRegion.len@ bytes+!
        end
        lk-nmreg @ 0 > lk-nman @ 0 > or
        let issues in
            issues if 2 else out-fd @ end
            ct-tb-n @
            let fd s in
                "[ctvm] mmap leak check " tb-append issues if "failed" else "passed" end tb-append
                ": leaked_regions=" tb-append lk-nmreg @ tb-dec " leaked_bytes=" tb-append bytes tb-dec
                " mmap_calls=" tb-append lk-cnt@ LeakCounts.mmap@ tb-dec " munmap_calls=" tb-append lk-cnt@ LeakCounts.munmap@ tb-dec
                " mremap_calls=" tb-append lk-cnt@ LeakCounts.mremap@ tb-dec " anomalies=" tb-append lk-nman @ tb-dec
                "\n" tb-append
                s lk-text fd lk-write
                issues if
                    lk-ngrp 0 ! lk-fdmode 0 !
                    lk-nmreg @ for
                        lk-mreg@ lk-nmreg @ r@ - LeakRegion.[]
                        let r:LeakRegion in
                            "leak" r.site@ lk-resolve lk-group
                            let g:LeakGroup in
                                g.count@ 0 == if
                                    r.start@ g.start! r.len@ g.len!
                                end
                                1 g.count+!
                                r.len@ g.bytes+!
                            end
                        end
                    end
                    lk-nman @ lk-man @ lk-group-anomalies
                    fd lk-print-details
                end
            end
            issues
        end
    end
end

# Anomalies into groups, as "anomaly:" and their text.
[*, count:int | list:LeakAnomaly] -> [*]
word lk-group-anomalies
    let cnt list in
        cnt for
            list cnt r@ - LeakAnomaly.[]
            ct-tb-n @
            let an:LeakAnomaly s in
                "anomaly:" tb-append an.text@ an.len@ tb-append
                s lk-text an.site@ lk-resolve lk-group
                dup LeakGroup.count@ 1 + LeakGroup.count!
            end
        end
    end
end

# The descriptors still open (past 2) and the anomalies, reported.
[*] -> [* | bool]
word lk-report-fds
    0
    let leaked in
        lk-nfds @ for
            lk-fds@ lk-nfds @ r@ - LeakFd.[] LeakFd.fd@ 2 > if 1 leaked+! end
        end
        leaked 0 > lk-nfan @ 0 > or
        let issues in
            issues if 2 else out-fd @ end
            ct-tb-n @
            let fd s in
                "[ctvm] fd leak check " tb-append issues if "failed" else "passed" end tb-append
                ": leaked_fds=" tb-append leaked tb-dec " opened=" tb-append lk-cnt@ LeakCounts.opened@ tb-dec
                " closed=" tb-append lk-cnt@ LeakCounts.closed@ tb-dec " anomalies=" tb-append lk-nfan @ tb-dec
                "\n" tb-append
                s lk-text fd lk-write
                issues if
                    # (by descriptor number)
                    1
                    let i in
                        while i lk-nfds @ < do
                            i
                            let j in
                                while j 0 > and-if lk-fds@ j 1 - LeakFd.[] LeakFd.fd@ lk-fds@ j LeakFd.[] LeakFd.fd@ > end do
                                    lk-fds@ j 1 - LeakFd.[] lk-scan @ 32 copy-bytes
                                    lk-fds@ j LeakFd.[] lk-fds@ j 1 - LeakFd.[] 32 copy-bytes
                                    lk-scan @ lk-fds@ j LeakFd.[] 32 copy-bytes
                                    -1 j+!
                                end
                            end
                            1 i+!
                        end
                    end
                    lk-ngrp 0 ! lk-fdmode 1 !
                    lk-nfds @ for
                        lk-fds@ lk-nfds @ r@ - LeakFd.[]
                        let f:LeakFd in
                            f.fd@ 2 > if
                                f.how@ f.how_len@ f.site@ lk-resolve lk-group
                                let g:LeakGroup in
                                    1 g.count+!
                                    g.nfds@ 9 < if
                                        g.fds@ g.nfds@ 8 * + f.fd@ !
                                        1 g.nfds+!
                                    end
                                end
                            end
                        end
                    end
                    lk-nfan @ lk-fan @ lk-group-anomalies
                    fd lk-print-details
                end
            end
            issues
        end
    end
end

# Text from start (a string record's text, with a 0 after it).
[* | start:int] -> [* | addr:ptr]
word lk-cstr lk-text drop end

# The descriptors the program starts with (lk-inh), from /proc.
[* | pid:any] -> [*]
word lk-inherited
    ct-tb-n @
    let pid s in
        "/proc/" tb-append pid tb-dec "/fd" tb-append
        s lk-cstr 0x10000 0 syscall.open
    end
    dup 0 < if
        drop ret
    end
    4096 lk-alloc
    let fd buf in
        begin
            fd buf 4096 syscall.getdents64
            dup 0 <= if
                drop fd syscall.close drop ret
            end
            0
            let got at in
                while at got < do
                    buf at + 19 +
                    let nm in
                        nm u8@ is? ['0'..'9'] if
                            0
                            let v in
                                while nm u8@ is? ['0'..'9'] do
                                    v 10 * nm u8@ '0' - + v!
                                    1 nm+!
                                end
                                lk-inh @ lk-ninh @ 8 * + v !
                                lk-ninh lk-ninh @ 1 + !
                            end
                        end
                    end
                    buf at + 16 + u16@ at+!
                end
            end
        again
    end
end

# --leak-check: the program built and run traced (its own code's
# calls that map memory or open descriptors in the ledgers), then the
# report; the program's exit status, or 1 when something is reported.
[*] -> [* | status:int]
word lk-run
    1 build-program
    lk-load-exe
    lk-lib-range
    216 lk-alloc lk-regs swap !
    1024 lk-alloc lk-scan swap !
    "lk-mreg" grow-table lk-mreg! lk-nmreg 0 !
    "lk-fds" grow-table lk-fds! lk-nfds 0 !
    "lk-inh" grow-table lk-inh swap ! lk-ninh 0 !
    "lk-man" grow-table lk-man swap ! lk-nman 0 !
    "lk-fan" grow-table lk-fan swap ! lk-nfan 0 !
    48 lk-alloc lk-cnt!
    "lk-grp" grow-table lk-grp! lk-ngrp 0 !
    lk-fnn -1 !
    lk-mem -1 !
    # (the program's path, and its argv: argv[0] alone)
    1 asm-tmp
    let pa pn in
        pn 1 + lk-alloc
        dup pa swap pn 1 + copy-bytes
    end
    24 lk-alloc 16 lk-alloc
    let path args st in
        args run-argv0 ! args 8 + 0 !
        syscall.fork
        dup 0 == if
            drop
            # (the program's stdout is l2s's)
            out-fd @ 1 != if
                out-fd @ 1 syscall.dup2 drop
            end
            0 0 0 0 syscall.ptrace drop
            path args envp syscall.execve drop
            127 syscall.exit
        end
        let pid in
            pid 0 < if
                "--leak-check: cannot trace the program here" l2s-die
            end
            pid st 0 0 syscall.wait4 drop
            st @ 0xff band 0x7f != if
                "--leak-check: cannot trace the program here" l2s-die
            end
            # (TRACESYSGOOD, EXITKILL and TRACEEXEC: an exec's stop is an
            # event, so a plain SIGTRAP is the program's own, an int3's)
            0x4200 pid 0 0x100011 syscall.ptrace drop
            pid lk-inherited
            ct-tb-n @
            let s in
                "/proc/" tb-append pid tb-dec "/mem" tb-append
                s lk-cstr 0 0 syscall.open lk-mem swap !
            end
            0 0 0 0 0 0 0 0 0 0 1
            let incall pending pnr pa0 pa1 pa2 pa3 psite deliver code go in
                while go do
                    24 pid 0 deliver syscall.ptrace drop
                    0 deliver!
                    pid st 0 0 syscall.wait4 0 < if
                        0 go!
                    else
                        st @ 0xffffffff band
                        let sv in
                            sv 0x7f band 0 == if
                                sv 8 shr 0xff band code! 0 go!
                            end
                            go and-if sv 0x7f band 0x7f != end if
                                sv 0x7f band 128 + code! 0 go!
                            end
                            go if
                                sv 8 shr 0xff band
                                let stop in
                                    stop 0x85 != if
                                        # (a signal for the program, not an event's stop)
                                        sv 16 shr 0 == if stop deliver! end
                                    else
                                        12 pid 0 lk-regs @ syscall.ptrace drop
                                        lk-regs @
                                        let rg:LeakRegs in
                                            incall not if
                                                1 incall!
                                                rg.nr@ lk-traced? rg.rip@ lk-own? and if
                                                    1 pending!
                                                    rg.nr@ pnr!
                                                    rg.rdi@ pa0! rg.rsi@ pa1!
                                                    rg.rdx@ pa2! rg.r10@ pa3!
                                                    lk-site psite!
                                                end
                                            else
                                                0 incall!
                                                pending if
                                                    0 pending!
                                                    pnr pa0 pa1 pa2 pa3 rg.rax@ psite lk-record
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                lk-mem @ 0 >= if
                    lk-mem @ syscall.close drop
                end
                lk-drop-start lk-report-maps lk-report-fds or
                dup lk-issues swap !
                1 asm-tmp drop syscall.unlink drop
                if 1 else code 0xff band end
            end
        end
    end
end
