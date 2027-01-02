# Of l2s.sl, the compiler: C functions, structs, directives, aliases and private names.

# ---- C functions -----------------------------------------------------------
#
# extern NAME IN OUT (IN integers, a result when OUT is not 0), extern NAME
# (the call alone), and extern RET NAME(TYPE name, ...): the arguments are
# taken from the stack, the first deepest, into rdi ... r9 and xmm0 ... xmm7
# (a double is a cell of its bits, a float that double narrowed), the rest on
# the native stack; an int, short or char result is extended by its type, a
# float one widened to a double.  A variadic one takes the count of its extra
# arguments, a literal, last.  Structs by value are not taken.  The program is
# then linked with libc:
#
#     ld prog.o -o prog -dynamic-linker /lib64/ld-linux-x86-64.so.2 -lc -lm
#
# An extern's signature, in the pool: an ExternSig and the type of each
# parameter after it, a cell each.  The types: 0 void, 1 a 64-bit integer or a
# pointer, 2 double, 3 float, 11 int, 12 unsigned int, 13 short, 14
# unsigned short, 15 char, 16 unsigned char or bool, 17 (the last one
# only) the address of the function to call: extern RET (*NAME)(TYPE name,
# ...) makes a word that names no C function and takes that address on top
# of its arguments (after a variadic one's extra arguments).

# Of a C type's name, its words joined by spaces.
[*, addr:ptr | n:int] -> [* | type:int]
word type-code
    let a n in
        a n "void" s= if 0 ret end
        a n "double" s= a n "f64" s= or if 2 ret end
        a n "float" s= a n "f32" s= or if 3 ret end
        a n "int" s= a n "int32_t" s= or a n "i32" s= or if 11 ret end
        a n "unsigned int" s= a n "uint32_t" s= or a n "u32" s= or if 12 ret end
        a n "short" s= a n "short int" s= or a n "int16_t" s= or a n "i16" s= or if 13 ret end
        a n "unsigned short" s= a n "unsigned short int" s= or
        a n "uint16_t" s= or a n "u16" s= or if 14 ret end
        a n "char" s= a n "signed char" s= or a n "int8_t" s= or a n "i8" s= or if 15 ret end
        a n "unsigned char" s= a n "uint8_t" s= or a n "u8" s= or
        a n "bool" s= or a n "_Bool" s= or if 16 ret end
        a n "enum" s= n 5 > and-if a 5 "enum " s= end or if 11 ret end
        # (struct NAME, or another name, maybe a cstruct's: found when the
        # function is called)
        n 7 >= and-if a 7 "struct " s= end
        let st in
            st if
                7 a+! -7 n+!
            end
                        src-free @ 7 + -8 band src-free swap !
            src-free @
            dup n CTypeName.len!
            dup st CTypeName.tagged!
            src-free over CTypeName.name.addr !
            a n src-append
            0 swap -
        end
    end
end

# A qualifier, left out of a type.
[*, addr:ptr | n:int] -> [* | bool]
word qualifier?
    let a n in
        a n "const" s= a n "volatile" s= or
        a n "restrict" s= or a n "register" s= or
    end
end

# The type the n tokens of parts (an array
# of address and length pairs) spell, with the stars after them; with no
# words, the default (-1: an error).
[*, parts:Text, n:int, stars:any | default:int] -> [* | type:int]
word c-type
    pool-free @
    let parts n stars default start in
        n for
            parts n r@ - Text.[] text-of
            pool-free @
            let a k mark in
                pool-free @ start > if
                    ' ' pool-byte
                end
                pool-free @
                k for
                    a k + r@ - u8@
                    dup '*' == if
                        drop 1 stars+!
                    else
                        pool-byte
                    end
                end
                pool-free @ over -
                let w wn in
                    wn 0 == w wn qualifier? or if
                        pool-free mark !
                    end
                end
            end
        end
        start pool-free @ start -
        pool-free start !
        let a n in
            n 0 == if
                default 0 < if
                    "[parser-extern-invalid] expected a C type" fail-got
                end
                default
            else
                a n type-code
            end
        end
        stars 0 > if
            drop 1
        end
    end
end

# A token that can be part of a C function's type and name
# (letters, digits, _ and *; - . : and ~ after a letter: a private
# name's unit, which may begin with any of them: .part.sl:__on_exit).
[*, addr:ptr | n:int] -> [* | bool]
word prefix-token?
    let a n in
        n 0 == if 0 ret end
        a n "word" s= a n "end" s= or a n ":asm" s= or a n "extern" s= or
        a n "import" s= or a n "priority" s= or a n "macro" s= or
        a n "inline" s= or a n "preserve" s= or if
            0 ret
        end
        0
        let ident in
            n for
                a n + r@ - u8@
                let c in
                    c '*' != if
                        c is_alnum? c '_' == or if
                            ident not c digit-value 10 < and if
                                a n ".sl:" has-text? ret
                            end
                            1 ident!
                        else
                            ident c is? ['-' | '.' | ':' | '~'] and not if
                                a n ".sl:" has-text? ret
                            end
                        end
                    end
                end
            end
        end
        1
    end
end

# The tokens up to a (, and whether there is one (else the
# input is as it was after the first).
[*] -> [*, pairs:any, n:int | bool]
word read-prefix
    pool-free @ 0 lex-keep
    let pre np st in
        tok @ tok-len @ prefix-token? not if
            st lex-drop
            pre 0 0 ret
        end
        tok @ pool-cell tok-len @ pool-cell
        1 np!
        begin
            peek-token
            let pa pn in
                pa pn "(" s= if
                    token
                    st lex-drop
                    pre np 1 ret
                end
                pa pn prefix-token? not if
                    st lex-back-counted
                    pre 0 0 ret
                end
                token
                tok @ pool-cell tok-len @ pool-cell
                1 np+!
            end
        again
    end
end

# The signature, for the entry (its types in xargs).
[*, n:int, variadic:int, bare:int | result:int] -> [* | sig:ExternSig]
word put-signature
    pool-free @
    let n variadic bare result sig in
        result pool-cell n pool-cell variadic pool-cell bare pool-cell
        n for
            xargs n r@ - 8 * + @ pool-cell
        end
        sig
    end
end

# The parameters, after the (: their types in xargs.
[*] -> [*, n:int | variadic:int]
word read-params
    0 0
    let n variadic in
        peek-token ")" s= if
            token
            0 0 ret
        end
        begin
            pool-free @ 0 0
            let parts:Text count closing in
                begin
                    token
                    tok-len @ 0 == if
                        "[parser-extern-invalid] the declaration of a C function does not end: `)` is missing" fail
                    end
                    "," tok= ")" tok= or if
                        ")" tok= closing!
                        break
                    end
                    "(" tok= if break end
                    tok @ pool-cell tok-len @ pool-cell
                    1 count+!
                again
                count 1 == if
                    parts text-of "..." s= if
                        closing not if
                            "[parser-extern-invalid] expected `)` after `...`" fail-got
                        end
                        n 1 ret
                    end
                end
                "(" tok= if
                    "[parser-extern-invalid] a parameter that is a function pointer is written void*" fail-tok
                end
                count 0 == if
                    "[parser-extern-invalid] expected the type of a parameter" fail-got
                end
                count 1 == n 0 == and closing and if
                    parts text-of "void" s= if
                        0 0 ret
                    end
                end
                count 0
                let types stars in
                    count 1 > if
                        parts count 1 - Text.[] text-of
                        let a k in
                            while k 0 > and-if a u8@ '*' == end do
                                1 a+! -1 k+! 1 stars+!
                            end
                            0
                            k for
                                a k + r@ - u8@ '*' == or
                            end
                            k 0 > swap not and if
                                count 1 - types!
                            else
                                0 stars!
                            end
                        end
                    end
                    n 64 >= if
                        "[parser-extern-invalid] too many parameters" fail
                    end
                    xargs n 8 * + parts types stars -1 c-type !
                    1 n+!
                end
                pool-free parts !
                closing if
                    n 0 ret
                end
            end
        again
    end
end

const C_FNPTR 17                # the type of a function pointer's word's last argument

# The extern calls the function its last argument is the address of.
[* | sig:ExternSig] -> [* | bool]
word fnptr-extern?
    let sig:ExternSig in
        sig 0 == if 0 ret end
        sig.count@ 0 > and-if sig ExternSig.size + sig.count@ 1 - 8 * + @ C_FNPTR == end
    end
end

# The type of argument i of argc in a call: a parameter's, or an integer's
# (an extra argument's), or C_FNPTR.
[*, sig:ExternSig, i:int | argc:int] -> [* | type:int]
word extern-arg-type
    let sig:ExternSig i argc in
        sig fnptr-extern? if
            i argc 1 - == if C_FNPTR ret end
            i sig.count@ 1 - >= if 1 ret end
        end
        i sig.count@ < if sig ExternSig.size + i 8 * + @ c-resolve-type else 1 end
    end
end

[*] -> [*]
word fnptr-fail
    "[parser-extern-invalid] a function pointer is declared extern RET (*NAME)(TYPE name, ...)" fail-tok
end

# extern RET (*NAME)(TYPE name, ...), from its * (see above).
[* | result:int] -> [*]
word compile-fnptr
    # (the ( read, for the definition's place)
    tok @ tok-line @
    let result pa pl in
        token
        tok-len @ 1 == if token else tok tok @ 1 + ! tok-len tok-len @ 1 - ! end
        tok @ tok-len @
        let a k in
            k 0 > and-if a u8@ dup c-word? swap is_digit? not and end not if fnptr-fail end
            token ")" tok= not if fnptr-fail end
            token "(" tok= not if fnptr-fail end
            read-params
            ds-end tok @ tok-len @ + !
            let n variadic in
                n 64 >= if
                    "[parser-extern-invalid] too many parameters" fail
                end
                xargs n 8 * + C_FNPTR !
                tok a ! tok-len k !
                add-word
                # (its place is found from the (, as if it were the name)
                tok-line @ tok pa ! tok-line pl ! over lw-note tok-line swap ! tok a !
                n 1 + variadic 0 result put-signature extern-entry
            end
        end
    end
end

# --check-memory: memcheck.sl imported at the first extern of a program
# with the stdlib (its malloc may be C's alone, with no import of an
# allocator).
[*] -> [*]
word mc-import
    mc-on? not if ret end
    "_tls_lock" find-name 0 == "_mc_c_entry" find-name 0 != or if ret end
    tok @ tok-len @ tok-line @ prio @ prio-set @
    let t n l p ps in
        prio 0 ! prio-set 0 !
        tok "memcheck.sl" tok-len swap ! !
        "stdlib/" open-at
        2 for
            dup 0 < if drop 2drop 2 r@ - incs entry text-of open-at end
        end
        dup 0 >= if
            dup imported? if syscall.close drop 2drop else compile-file end
        else drop 2drop end
        tok t ! tok-len n ! tok-line l ! prio p ! prio-set ps !
    end
end

# An extern declaration, its place noted.
[*] -> [*]
word compile-extern
    mc-import
    ds-end 0 !
    tok @ nwords @
    let kw n0 in
        compile-extern-decl
        nwords @ n0 > if
            # (the modifiers after it are its; immediate and compile-only no word's)
            dict nwords @ 1 - Entry.[] last-def over ! 0 last-entry!
            # (a C signature's end is its `)`, its name read again after it)
            kw ds-end @ dup 0 == if drop tok @ tok-len @ + end ds-note
        end
    end
end

[*] -> [*]
word compile-extern-decl
    "extern" sandbox-check
    prio-set @ not if
        prio 1 !
    end
    tok-line @ tok-column
    token
    tok-len @ 0 == if
        ct-tb-n @
        let l c s in
            "[parser-extern-invalid] extern missing name at " tb-append l tb-dec ":" tb-append c tb-dec
            s tb-take str-text fail
        end
    end
    2drop
    "(" tok= if fnptr-fail end
    peek-token
    let pa pn in
        pn 0 > and-if pa u8@ digit-value 10 < end
    end
    if
        # NAME IN OUT
        add-word
        token parse-number drop
        0
        peek-token drop u8@ digit-value 10 < if
            drop token parse-number drop
        end
        let e ni no in
            ni for
                xargs ni r@ - 8 * + 1 !
            end
            e ni 0 0 no 0 != put-signature extern-entry
        end
        ret
    end
    read-prefix
    let pre:Text np found in
        found not if
            add-word 0 0 1 0 put-signature extern-entry ret
        end
        # (RET (*NAME)(...): the ( read is the pointer's)
        peek-token let a k in k 0 > and-if a u8@ '*' == end end if
            pre np 0 -1 c-type compile-fnptr ret
        end
        pre np 1 - Text.[] text-of
        0
        let a k stars in
            while k 0 > and-if a u8@ '*' == end do
                1 a+! -1 k+! 1 stars+!
            end
            pre np 1 - stars 11 c-type
            read-params
            ds-end tok @ tok-len @ + !
            let result n variadic in
                tok a ! tok-len k !
                k 0 == if
                    "[parser-extern-invalid] expected the name of a C function" fail-got
                end
                add-word n variadic 0 result put-signature extern-entry
            end
        end
    end
end

# callback RET NAME(TYPE name, ...): NAME.cb pushes the address of a C
# function of that signature which runs the word NAME on the program's
# stacks (those its C call recorded, else the registers' less 512 bytes:
# a signal handler's): the arguments pushed in C order (narrow integers
# extended by their types, a float widened), the top cell returned.

# The instruction extending a narrow integer (0 0 when none).
[* | type:int] -> [*, addr:ptr | n:int]
word extension
    dup 11 == if drop "movsxd rax, eax" ret end
    dup 12 == if drop "mov eax, eax" ret end
    dup 13 == if drop "movsx rax, ax" ret end
    dup 14 == if drop "movzx eax, ax" ret end
    dup 15 == if drop "movsx rax, al" ret end
    16 == if "movzx eax, al" ret end
    0 0
end

# The label of a callback's C entry.
[*, name-addr:ptr | name-len:int] -> [*]
word put-cb-label "l2cb_" put put-name end

# A callback's code for a thread the program did not start (its thread
# pointer not its header's): a header, a block of the stdlib's state, a
# capture block and stacks of its own, in one mapping it keeps until the
# program ends, made its GS base (core.sl's TLS_HDR_ cells: the header at
# 0, the block at 128, the capture block at 69632, the return stack's top
# at 147456, the data stack from 151552 to its top at 217024, a guard page
# below each of the two; the record
# its own, starting at the stacks' tops).  The registers but rax are kept: the
# arguments are in them.
[*, name:ptr | n:int] -> [*]
word put-cb-attach
    let w wn in
        "    push rdi\n    push rsi\n    push rdx\n    push rcx\n    push r8\n    push r9\n    push r10\n" put
        "    push r11\n    xor edi, edi\n    mov esi, 217088\n    mov edx, 3\n    mov r10d, 34\n    mov r8, -1\n" put
        "    xor r9d, r9d\n    mov eax, 9\n    syscall\n    cmp rax, -4096\n    ja " put w wn put-cb-label
        "_nomem\n    mov rdx, rax\n    mov [rdx], rdx\n    lea rcx, [rdx + 128]\n    mov [rdx + 8], rcx\n" put
        "    lea rcx, [rdx + 69632]\n    mov [rdx + 16], rcx\n    lea rcx, [rdx + 217024]\n    mov [rdx + 24], rcx\n" put
        "    mov [rdx + 48], rcx\n    lea rcx, [rdx + 151552]\n    mov [rdx + 32], rcx\n    lea rcx, [rdx + 147456]\n    mov [rdx + 56], rcx\n" put
        "    lea rcx, [rdx + 48]\n    mov [rdx + 40], rcx\n    mov rcx, [fs:0]\n    mov [rdx + 64], rcx\n" put
        "    mov edi, 0x1001\n    mov rsi, rdx\n    mov eax, 158\n    syscall\n    test rax, rax\n    jnz " put
        w wn put-cb-label "_nomem\n    lea rdi, [rsi + 77824]\n    mov esi, 4096\n    xor edx, edx\n    mov eax, 10\n    syscall\n" put
        "    add rdi, 69632\n    mov eax, 10\n    syscall\n" put
        "    pop r11\n    pop r10\n    pop r9\n    pop r8\n    pop rcx\n" put
        "    pop rdx\n    pop rsi\n    pop rdi\n    jmp " put w wn put-cb-label "_own" say
        w wn put-cb-label "_nomem:\n    mov edi, 2\n    lea rsi, [rel " put w wn put-cb-label
        "_nomem_text]\n    mov edx, 55\n    mov eax, 1\n    syscall\n    mov edi, 70\n    mov eax, 231\n" put
        "    syscall" say
        w wn put-cb-label "_nomem_text: db \"error: no memory for the stacks of a callback's thread\", 10" say
    end
end

[*] -> [*]
word compile-callback
    "callback" sandbox-check
    ds-kw tok @ !
    token
    read-prefix
    let pre:Text np found in
        found not np 2 < or if
            "[parser-extern-invalid] callback expects a C signature: <type> NAME(<params>)" fail
        end
        pre np 1 - Text.[] text-of
        0
        let a k stars in
            while k 0 > and-if a u8@ '*' == end do
                1 a+! -1 k+! 1 stars+!
            end
            pre np 1 - stars -1 c-type c-resolve-type
            read-params
            let result n variadic in
                variadic if
                    "[parser-extern-invalid] a callback cannot be variadic" fail
                end
                n for
                    xargs r@ 1 - 8 * + dup @ c-resolve-type !
                end
                result 100 >= if
                    "[parser-extern-invalid] a callback cannot take or return a struct by value" fail
                end
                n for
                    xargs r@ 1 - 8 * + @ 100 >= if
                        "[parser-extern-invalid] a callback cannot take or return a struct by value" fail
                    end
                end
                # (only read, inside a definition: refused then)
                cb-only @ if ret end
                # (the label of the C entry is the word's own, l2cb_ before it)
                ds-end tok @ tok-len @ + !
                a k
                let w wn in
                    pool-free @
                    a k pool-append ".cb" pool-str
                    tok swap ! tok-len k 3 + !
                    add-word
                    let e:Entry in
                        e ds-kw @ ds-end @ ds-note
                        # (an :asm word, its place the callback line's)
                        e.flags.addr dup @ 0x200000 bor !
                        c-cbs 1 !
                        o-init e w so-put
                        # (it calls the word)
                        cur-def@ cur-def e ! w wn call-add cur-def!
                        e put-def-label
                        # (the text from here is its :asm body too, which
                        # compile-time code runs: written into a buffer of its
                        # own, then to the output and kept)
                        cb-text-begin
                        "    lea rax, [rel " put w wn put-cb-label "]" say
                        "    sub r12, 8" say
                        "    mov [r12], rax" say
                        "    ret" say
                        w wn put-cb-label ":" say
                        "    push rbp" say
                        "    mov rbp, rsp" say
                        "    push rbx" say
                        "    push r12" say
                        "    push r13" say
                        "    push r14" say
                        "    push r15" say
                        # (the record: the thread's, its header's once
                        # thread headers are on; a thread the program did
                        # not start, whose thread pointer is not its
                        # header's, gets a header and stacks of its own
                        # first: put-cb-attach; without a C library's
                        # thread pointer, the header's 0, every thread is
                        # the program's)
                        "    lea rbx, [rel l2_c_stacks]" say
                        "    cmp qword [rel l2_tls_on], 0" say
                        "    je " put w wn put-cb-label "_record" say
                        "    mov rax, [gs:64]" say
                        "    test rax, rax" say
                        "    jz " put w wn put-cb-label "_own" say
                        "    cmp rax, [fs:0]" say
                        "    je " put w wn put-cb-label "_own" say
                        w wn put-cb-attach
                        w wn put-cb-label "_own:" say
                        "    mov rbx, [gs:40]" say
                        w wn put-cb-label "_record:" say
                        "    push qword [rbx]" say
                        "    push qword [rbx + 8]" say
                        "    push rbx" say
                        "    mov rax, [rbx]" say
                        "    test rax, rax" say
                        "    jz " put w wn put-cb-label "_stacks" say
                        "    mov r12, rax" say
                        "    mov r13, [rbx + 8]" say
                        # (the word's code from here on: a signal handler
                        # that interrupts it takes its registers, not these)
                        "    mov qword [rbx], 0" say
                        w wn put-cb-label "_stacks:" say
                        "    sub r12, 512" say
                        "    sub r13, 512" say
                        n 0 > if
                            "    sub r12, " put n 8 * put-dec nl
                        end
                        0 0 0
                        let gp xmm stacked in
                            n for
                                n r@ -
                                let i in
                                    xargs i 8 * + @
                                    let ty in
                                        ty is? [2 | 3]
                                        dup not gp 6 < and ty extension nip 0 <= and
                                        let fp direct in
                                            direct if
                                                # (no extension: stored from
                                                # its register)
                                                "    mov " put n 1 - i - put-cell ", " put gp put-int-reg nl
                                                1 gp+!
                                            elif fp xmm 8 < and if
                                                ty 3 == if
                                                    "    cvtss2sd xmm" put xmm put-dec ", xmm" put xmm put-dec nl
                                                end
                                                "    movq rax, xmm" put xmm put-dec nl
                                                1 xmm+!
                                            else
                                                fp not gp 6 < and if
                                                    "    mov rax, " put gp put-int-reg nl
                                                    1 gp+!
                                                else
                                                    "    mov rax, [rbp + " put stacked 8 * 16 + put-dec "]" say
                                                    1 stacked+!
                                                    ty 3 == if
                                                        "    movq xmm15, rax" say
                                                        "    cvtss2sd xmm15, xmm15" say
                                                        "    movq rax, xmm15" say
                                                    end
                                                end
                                                ty extension
                                                dup 0 > if
                                                    "    " put say
                                                else
                                                    drop drop
                                                end
                                            end
                                            direct not if
                                                "    mov " put n 1 - i - put-cell ", rax" say
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        # (the word called as any call of it is)
                        tok w ! tok-len wn ! tok-line lineno @ !
                        add-ref
                        "    call " put w wn put-name nl
                        result 0 != if
                            "    mov rax, [r12]" say
                            result is? [2 | 3] if
                                "    movq xmm0, rax" say
                            end
                            result 3 == if
                                "    cvtsd2ss xmm0, xmm0" say
                            end
                        end
                        "    pop rbx" say
                        "    pop qword [rbx + 8]" say
                        "    pop qword [rbx]" say
                        "    pop r15" say
                        "    pop r14" say
                        "    pop r13" say
                        "    pop r12" say
                        "    pop rbx" say
                        "    pop rbp" say
                        "    ret" say
                        # (and the ret an :asm definition ends with)
                        "    ret" say
                        e cb-text-end
                        rc-end
                        e publish
                    end
                end
            end
        end
    end
end

# The extern is C's malloc, free, calloc or realloc.
[* | entry:Entry] -> [* | bool]
word mc-c-name?
    ct-tb-n @
    let e s in
        " " tb-append e put-symbol-tb " " tb-append
        " malloc free calloc realloc " ct-tb s + ct-tb-n @ s - has-text?
        ct-tb-n s !
    end
end

# The entry an extern's.
[*, entry:Entry | signature:ExternSig] -> [*]
word extern-entry
    let e:Entry sig in
        7 e.kind!
        sig e.body!
        e.name@ e.name_len@ "l2_source_catalog_lookup" s= opt-se @ not and if
            # (the runtime's: the program has no sources embedded, so the
            # lookup finds none: 0, and 0 at out_len)
            "l2_source_catalog_lookup:" say
            "    test rdx, rdx" say
            "    jz .none" say
            "    mov qword [rdx], 0" say
            ".none:" say
            "    xor eax, eax" say
            "    ret" say
        elif sig fnptr-extern? not if
            # (no `$` escape: NASM 3 refuses `$` before a letter in the
            # directive, reading a hex number; calls keep `call $name`)
            # (--check-memory: a comment, for put-mc-c)
            mc-on? and-if e mc-c-name? end if ";" put end
            "extern " put e put-symbol nl
        end
        e.flags@ 0x20000 bor e.flags!
        e publish
    end
end

# A C type with its name found (see type-code).
[* | type:int] -> [* | type:int]
word c-resolve-type
    dup 0 >= if ret end
    0 swap - as CTypeName
    let r:CTypeName in
        r.name.addr r.len@ ctypes nctypes @ find-in
        dup -1 != if
            100 + ret
        end
        drop
        r.tagged@ if
            ct-tb-n @
            let s in
                "[extern-type-invalid] unknown cstruct '" tb-append r.name.addr r.len@ tb-append
                "' used in extern signature" tb-append
                # (found as the call is written: while emitting the
                # definition)
                cur-def@ 0 != cur-def@ top-entry @ != and if dg-pemit cur-def@ ! end
                s tb-take str-text fail
            end
        end
        1
    end
end

# An extern's C name: its name after the last dot (an aliased
# extern's).
[* | entry:Entry] -> [*]
word put-symbol
    dup Entry.name@ swap Entry.name_len@
    let a n in
        n
        while dup 0 > and-if dup 1 - a + u8@ '.' != end do
            1 -
        end
        a over + n rot - put
    end
end

[* | n:int] -> [*]
word put-int-reg
    dup 0 == if drop "rdi" put ret end
    dup 1 == if drop "rsi" put ret end
    dup 2 == if drop "rdx" put ret end
    dup 3 == if drop "rcx" put ret end
    4 == if "r8" put ret end
    "r9" put
end

# Memory of that size (an anonymous mmap) at r15.
[* | size:int] -> [*]
word put-mmap
    "    xor rdi, rdi" say
    "    mov rsi, " put put-dec nl
    "    mov rdx, 3" say
    "    mov r10, 34" say
    "    mov r8, -1" say
    "    xor r9, r9" say
    "    mov rax, 9" say
    "    syscall" say
    "    mov r15, rax" say
end

# 0|1: the program's stacks recorded before a C call (0), the record
# cleared after it (1); a plain build's (an op, written once the program
# is read) only where a callback is declared.
[* | after:int] -> [*]
word put-c-stacks
    rc-st? if 21 swap 0 rc-put ret end
    # (-O3's SSA form's call, once the program is read: only with
    # callbacks, as the op's)
    rc-off @ if c-cbs @ not if drop ret end end
    rc-c-stacks
end

[* | int] -> [*]
word rc-c-stacks
    # (the record: the thread's header's, [gs:40], once thread headers
    # are on, else l2_c_stacks, in r11; the db is a je over the 9-byte mov)
    "    lea r11, [rel l2_c_stacks]" say
    "    cmp qword [rel l2_tls_on], 0" say
    "    db 0x74, 0x09" say
    "    mov r11, [gs:40]" say
    if
        "    mov qword [r11], 0" say
    else
        "    mov [r11], r12" say
        "    mov [r11 + 8], r13" say
        # (--emit-header: l2_ch_enter takes the thread's header for the
        # library's; the db is a je over the two instructions after it)
        opt-hdr @ if
            "    cmp qword [rel l2_tls_on], 0" say
            "    db 0x74, 0x10" say
            "    lea r11, [rel l2_ch_state]" say
            "    mov [gs:80], r11" say
        end
    end
end

# The k-th cell of the stack, [r12 + 8k].
[* | k:int] -> [*]
word put-cell dup if "[r12 + " put 8 * put-dec "]" put else drop "[r12]" put end end

# The call of a C function (through the PLT in a library or a
# position-independent executable).
[* | entry:Entry] -> [*]
word put-c-call
    "    call $" put put-symbol
    opt-lib @ opt-pie @ or if " wrt ..plt" put end
    nl
end

# The call of the function whose address is the argument there.
[* | place:ArgPlace] -> [*]
word put-fnptr-call
    let place:ArgPlace in
        place.how@ 0 == if
            "    call " put place.at@ put-int-reg nl
        else
            "    call qword [rsp + " put place.at@ put-dec "]" say
        end
    end
end

# A call of the extern.
[* | entry:Entry] -> [*]
word put-extern-call
    dup Entry.body@
    let e sig:ExternSig in
        # (a plain build's call is one op, of the ops between 22 and 23: a
        # word calling it is copied into its callers when small) (the op 22
        # notes the extern, for the call-site checks)
        sig.bare@ if
            rc-st? if 22 2 e rc-put end
            e put-c-call
            ret
        end
        sig.count@
        sig.variadic@ if
            lit-taken? not if
                "[parser-extern-invalid] a variadic C function takes the count of its extra arguments, a literal, last" fail-got
            end
            # (the stack cache's constants on top pushed as literals before
            # it)
            rc-st? if 20 0 opt-cfg @ opt-verbose @ 2 >= or if lit-val @ else 0 end rc-put end
            pushed -1 !
            lit-val @ +
        end
        rc-st? if 22 2 e rc-put end
        0 0 0 sig.result@ c-resolve-type
        let argc ints sses off result in
            # (a struct result in memory: its address first)
            result 100 >= if
                result ctype-entry CType.nclasses@ 0 < if
                    1 ints!
                end
            end
            # where each argument goes: xargs holds, for each, its
            # register's number or its offset, and whether it is in an xmm
            # register (1), a float in one (2), on the stack (3), a float
            # there (4), a struct in registers (5: the first integer and
            # xmm registers, the first in the low byte) or a struct on the
            # stack (6)
            argc 64 > if
                "[parser-extern-invalid] too many arguments" fail-got
            end
            argc for
                argc r@ -
                let i in
                    sig i argc extern-arg-type
                    dup is? [2 | 3]
                    let ty sse in
                        ty 100 >= if
                            ty ctype-entry 0 0
                            let ce:CType ni nx in
                                ce.nclasses@ for
                                    ce.nclasses@ r@ - ce.class@[] 2 == if
                                        1 nx+!
                                    else
                                        1 ni+!
                                    end
                                end
                                ce.nclasses@ 0 >= ints ni + 6 <= and sses nx + 8 <= and if
                                    xargs i ArgPlace.[] dup ints sses 8 shl bor ArgPlace.at! 5 ArgPlace.how!
                                    ni ints+!
                                    nx sses+!
                                else
                                    xargs i ArgPlace.[] dup off ArgPlace.at! 6 ArgPlace.how!
                                    ce.size@ 7 + 8 / 8 * off+!
                                end
                            end
                            continue
                        end
                        sse if sses 8 < else ints 6 < end if
                            sse if
                                sses ty 3 == 2 1 rot if drop else nip end
                                1 sses+!
                            else
                                ints 0
                                1 ints+!
                            end
                        else
                            off ty 3 == 4 3 rot if drop else nip end
                            8 off+!
                        end
                        let where how in
                            xargs i ArgPlace.[] dup where ArgPlace.at! how ArgPlace.how!
                        end
                    end
                end
            end
            "    mov r14, rsp" say
            "    sub rsp, " put off 15 + put-dec nl
            "    and rsp, -16" say
            result 100 >= if
                result ctype-entry CType.size@ 1 max put-mmap
                result ctype-entry CType.nclasses@ 0 < if
                    "    mov rdi, r15" say
                end
            end
            argc for
                argc r@ -
                let idx in
                    xargs argc 1 - idx - ArgPlace.[] dup ArgPlace.at@ swap ArgPlace.how@
                    sig argc 1 - idx - argc extern-arg-type
                    let where how ty in
                        how 5 == if
                            "    mov rax, " put idx put-cell nl
                            where 0xff band where 8 shr ty ctype-entry
                            let gi xi ce:CType in
                                ce.nclasses@ for
                                    ce.nclasses@ r@ -
                                    let k in
                                        k ce.class@[] 2 == if
                                            "    movq xmm" put xi put-dec
                                            1 xi+!
                                        else
                                            "    mov " put gi put-int-reg
                                            1 gi+!
                                        end
                                        ", [rax + " put k 8 * put-dec "]" say
                                    end
                                end
                            end
                        end
                        how 6 == if
                            "    mov rax, " put idx put-cell nl
                            ty ctype-entry CType.size@ 0
                            let size done in
                                while done 8 + size <= do
                                    "    mov r11, [rax + " put done put-dec "]" say
                                    "    mov qword [rsp + " put where put-dec " + " put done put-dec "], r11" say
                                    8 done+!
                                end
                                while done size < do
                                    "    mov r11b, byte [rax + " put done put-dec "]" say
                                    "    mov byte [rsp + " put where put-dec " + " put done put-dec "], r11b" say
                                    1 done+!
                                end
                            end
                        end
                        how 0 == if
                            "    mov " put where put-int-reg ", " put idx put-cell nl
                        end
                        how is? [1 | 2] if
                            "    mov rax, " put idx put-cell nl
                            "    movq xmm" put where put-dec ", rax" say
                            how 2 == if
                                "    cvtsd2ss xmm" put where put-dec ", xmm" put where put-dec nl
                            end
                        end
                        how is? [3 | 4] if
                            "    mov rax, " put idx put-cell nl
                            how 4 == if
                                "    movq xmm15, rax" say
                                "    cvtsd2ss xmm15, xmm15" say
                                "    movq rax, xmm15" say
                            end
                            "    mov qword [rsp + " put where put-dec "], rax" say
                        end
                    end
                end
            end
            argc 0 > if
                "    add r12, " put argc 8 * put-dec nl
            end
            "    mov al, " put sses put-dec nl
            # (the stacks, for a callback the function calls: in a plain
            # build only where the program declares a callback)
            0 put-c-stacks
            sig fnptr-extern? if xargs argc 1 - ArgPlace.[] put-fnptr-call else e put-c-call end
            1 put-c-stacks
            "    mov rsp, r14" say
            result 100 >= if
                result ctype-entry 0 0
                let ce:CType ri rx in
                    ce.nclasses@ for
                        ce.nclasses@ r@ -
                        let k in
                            k ce.class@[] 2 == if
                                "    movq [r15 + " put k 8 * put-dec "], xmm" put rx put-dec nl
                                1 rx+!
                            else
                                "    mov [r15 + " put k 8 * put-dec "], " put
                                ri if "rdx" else "rax" end put nl
                                1 ri+!
                            end
                        end
                    end
                end
                "    sub r12, 8" say
                "    mov [r12], r15" say
                ret
            end
            begin
                result 0 == if ret end
                result is? [2 | 3] if
                    result 3 == if
                        "    cvtss2sd xmm0, xmm0" say
                    end
                    "    sub r12, 8" say
                    "    movq rax, xmm0" say
                    "    mov [r12], rax" say
                    ret
                end
                result 11 == if "    movsxd rax, eax" say end
                result 12 == if "    mov eax, eax" say end
                result 13 == if "    movsx rax, ax" say end
                result 14 == if "    movzx eax, ax" say end
                result 15 == if "    movsx rax, al" say end
                result 16 == if "    movzx eax, al" say end
                push-rax
                break
            again
        end
    end
end

# A cstruct passed or returned by value is a type of 100 + its index: its
# eightbytes' classes (CType) are the SysV ABI's.

# The two merged.
[*, cur:int | in:int] -> [* | class:int]
word merge-class
    let cur inc in
        cur 0 == if inc ret end
        cur inc == if cur ret end
        cur 1 == inc 1 == or if 1 ret end
        inc
    end
end

# Merged into the entry's chunk (one past the second:
# in memory).
[*, entry:CType, chunk:int | class:int] -> [*]
word add-class
    let e:CType k c in
        k 1 > if
            -1 e.nclasses!
            ret
        end
        k k e.class@[] c merge-class e.class![]
    end
end

# A cstruct type's.
[* | type:int] -> [* | c:CType]
word ctype-entry 100 - ctypes entry end

# ---- Structs ---------------------------------------------------------------
#
# struct NAME (field F WIDTH)* end, cstruct NAME (cfield F TYPE [COUNT|...])*
# end and cunion, the words NAME.size, NAME.F.size, NAME.F.offset, NAME.F@
# and NAME.F! and a cstruct's NAME.align, written as words (not inline) and
# read next.  A struct's WIDTH is a number of bytes or a type (i8 u8 i16 u16
# i32 u32 i64 u64 ptr f32 f64): @ and ! read and write that width (1, 2 and 4
# bytes zero-extended, a signed type's sign-extended, f32 converted from and
# to a double), and a field of another width has NAME.F.addr instead; a
# cstruct's 8-byte fields have @ and !.

# "word NAME.FIELDSUFFIX "
# (NAME the struct's, in the pool before the text, at sa sn).
[*, field-addr:ptr, field-n:int, suffix-addr:ptr | suffix-n:int] -> [*]
word gen-head
    let fa fn xa xn in
        "word " pool-str
        struct-name @ struct-name-len @ pool-str
        fn 0 > if
            "." pool-str fa fn pool-str
        end
        xa xn pool-str " " pool-str
    end
end

# A word of that value.
[*, field-addr:ptr, field-n:int, suffix-addr:ptr, suffix-n:int | value:int] -> [*]
word gen-value
    let v in
        gen-head v pool-dec " end\n" pool-str
    end
end

# Its @ and ! (8 bytes)
[*, field-addr:ptr | field-n:int] -> [*]
word gen-access 1 gen-access-of end

# The word reading a field of that access (see field-width).
[* | access:int] -> [*, addr:ptr | n:int]
word field-load
    match
        [1] => "@" [2] => "u8@" [3] => "i8@" [4] => "u16@" [5] => "i16@"
        [6] => "u32@" [7] => "i32@" [_] => "f32@"
    end
end

# The word writing a field of that access.
[* | access:int] -> [*, addr:ptr | n:int]
word field-store
    match
        [1] => "!" [2] => "u8!" [3] => "u8!" [4] => "u16!" [5] => "u16!"
        [6] => "u32!" [7] => "u32!" [_] => "f32!"
    end
end

# Its @ and ! of that access (see field-width), or (0) its .addr.
[*, field-addr:ptr, field-n:int | access:int] -> [*]
word gen-access-of
    let fa fn k in
        k 0 == if
            fa fn ".addr" gen-head
            struct-name @ struct-name-len @ pool-str "." pool-str fa fn pool-str
            ".offset + end\n" pool-str
            ret
        end
        fa fn "@" gen-head
        struct-name @ struct-name-len @ pool-str "." pool-str fa fn pool-str
        ".offset + " pool-str k field-load pool-str " end\n" pool-str
        fa fn "!" gen-head
        "swap " pool-str
        struct-name @ struct-name-len @ pool-str "." pool-str fa fn pool-str
        ".offset + swap " pool-str k field-store pool-str " end\n" pool-str
    end
end

# The token as a struct field's width: a number of bytes or a type, its
# size and how @ and ! reach it (0 none, 1 8 bytes, 2 u8, 3 i8, 4 u16,
# 5 i16, 6 u32, 7 i32, 8 f32); 0 0 0 when it is neither.
[*] -> [*, size:int, access:int | ok:bool]
word field-width
    tok @ tok-len @
    let a n in
        a n "i64" s= a n "u64" s= or a n "ptr" s= or a n "f64" s= or if 8 1 1 ret end
        a n "u8" s= if 1 2 1 ret end
        a n "i8" s= if 1 3 1 ret end
        a n "u16" s= if 2 4 1 ret end
        a n "i16" s= if 2 5 1 ret end
        a n "u32" s= if 4 6 1 ret end
        a n "i32" s= if 4 7 1 ret end
        a n "f32" s= if 4 8 1 ret end
    end
    parse-number not if drop 0 0 0 ret end
    dup
    match
        [8] => 1 [1] => 2 [2] => 4 [4] => 6 [_] => 0
    end
    1
end

# The words of each field of the struct being read: its size, its offset,
# its @ and ! (or its .addr); none of a field whose words are made when
# they are used.
[*] -> [*]
word gen-fields
    sf-n @ sf-first @ - for i in
        sf-first @ i + sf-ent
        let f:FieldRec in
            f.lazy@ not if
                f.name@ f.name_len@ ".size" f sf-size gen-value
                f.name@ f.name_len@ ".offset" f.off@ gen-value
                f.name@ f.name_len@ f.access@ gen-access-of
            end
        end
    end
end

[*] -> [*]
word compile-struct
    token
    tok-len @ 0 == if
        "[parser-struct-invalid] a struct without a name" fail
    end
    struct-name tok @ ! struct-name-len tok-len @ !
    gen-place sr-begin
    0
    let off in
        begin
            token
            tok-len @ 0 == if
                "[parser-struct-invalid] the struct does not end: `end` is missing" fail
            end
            "end" tok= if
                break
            end
            "field" tok= not if
                "{" tok= if "a struct is written `struct NAME field x int field y int end`" help+ else "a field is written `field NAME TYPE`: `field x int`" help+ end
                "[parser-struct-invalid] expected `field` or `end`" fail-got
            end
            token
            off field-read off!
        again
        off 1 0 sr-end
        # (the struct's size first, then each field's words)
        pool-free @
        let start in
            "" ".size" off gen-value
            gen-fields
            gen-at start GenAt.start! gen-at pool-free @ GenAt.end!
            start pool-free @ push-input
        end
    end
end

# The words of a struct are made at its name (the token, when it is in
# its file).
[*] -> [*]
word gen-place
    file@ and-if tok @ file@ File.start@ >= tok @ file@ File.end@ < and tok @ in-cimp? or end if
        gen-at tok @ GenAt.at! gen-at file@ GenAt.file! gen-at tok-line @ GenAt.line!
        # (in a cimport's declarations: on the cimport's line)
        tok @ in-cimp? if gen-at cimp-f@ cimp-ls @ file-line-of GenAt.line! end
    end
end

var cimp-q
var rd-tok                      # the end of a compile-time word read ahead
var rd-len                      # (its address, length and line), where its
var rd-line                     # definition again is told
var et-a                        # ct-word-ahead?: the last end
var et-n
var et-l                        # the header's name of the last cimport
table gen-at 0x4000000 GenAt    # where the words of text the compiler makes are
                                # (a struct's name): address, file, line, and
                                # the text (start, end)

# Of a cfield's type (one token).
[*, addr:ptr | n:int] -> [*, size:int | alignment:int]
word cfield-size
    let a n in
        n 0 > if
            a n + 1 - u8@ '*' == if
                8 8 ret
            end
        end
        a n "char" s= a n "int8_t" s= or a n "uint8_t" s= or a n "bool" s= or
        a n "_Bool" s= or a n "i8" s= or a n "u8" s= or if
            1 1 ret
        end
        a n "short" s= a n "int16_t" s= or a n "uint16_t" s= or
        a n "i16" s= or a n "u16" s= or if
            2 2 ret
        end
        a n "int" s= a n "int32_t" s= or a n "uint32_t" s= or
        a n "i32" s= or a n "u32" s= or a n "float" s= or a n "f32" s= or if
            4 4 ret
        end
        a n "void" s= if
            0 1 ret
        end
        8 8
    end
end

# A cstruct (kind 0) or a cunion (1); 2 added: in a definition (its
# words' text pushed after the error's notes are taken, see
# cstruct-in-def).
[* | kind:int] -> [*]
word compile-cstruct
    dup 2 band swap 1 band
    token
    tok-len @ 0 == if
        if "[parser-struct-invalid] cunion name missing after 'cunion'" else
        "[parser-struct-invalid] cstruct name missing after 'cstruct'" end fail
    end
    struct-name tok @ ! struct-name-len tok-len @ !
    gen-place sr-begin
    pool-free @ 0 1 0
    let indef union start off maxalign usize in
        nctypes @ ctypes entry
        dup 0 CType.nclasses! dup 0 0 CType.class![] 1 0 CType.class![]
        begin
            token
            tok-len @ 0 == if
                "[parser-struct-invalid] unterminated cstruct definition (missing 'end')" fail
            end
            "end" tok= if
                break
            end
            "cfield" tok= not if
                ct-tb-n @
                let s in
                    "[parser-struct-invalid] expected 'cfield' or 'end' in " tb-append
                    union if "cunion" else "cstruct" end tb-append " '" tb-append
                    struct-name @ struct-name-len @ tb-append "' definition" tb-append
                    s tb-take str-text fail
                end
            end
            token
            tok @ tok-len @ sf-after-open? drop
            tok @ tok-len @
            token
            tok @ tok-len @ sf-ctype
            # (its class: a nested cstruct's index, -1 INTEGER, -2 SSE)
            "struct" tok= if
                token
                # (a pointer, struct NAME* or struct NAME *: 8 bytes, NAME
                # not looked up: the struct itself or one declared later)
                tok-len @ 0 > and-if tok @ tok-len @ + 1 - u8@ '*' == end
                peek-token
                let pa pn in
                    pn 0 > and-if pa u8@ '*' == end
                end
                dup if token end
                sf-ctype-end
                or if
                    1 sf-acc! 8 8 -1
                else
                    tok @ tok-len @ ctypes nctypes @ find-in
                    dup -1 == if
                        ct-tb-n @
                        let s in
                            "[parser-struct-invalid] unknown cstruct '" tb-append tok @ tok-len @ tb-append
                            "' used in a cfield" tb-append
                            s tb-take str-text fail
                        end
                    end
                    tok @ tok-len @ sr-find sf-st!
                    2 pick 2 pick sf-st @ sf-holds-open? drop
                    dup ctypes entry dup CType.size@ swap CType.align@ rot
                end
            else
                tok @ tok-len @ cfield-size
                tok @ tok-len @ "float" s= tok @ tok-len @ "double" s= or
                tok @ tok-len @ "f32" s= or tok @ tok-len @ "f64" s= or
                tok-len @ 0 > and-if tok @ tok-len @ + 1 - u8@ '*' != end and
                if -2 else -1 end
            end
            1 0 sf-counted!
            open-count? if
                # (as C's flexible array member: the type's alignment, no room)
                union if ct-tb-n @ "[parser-struct-invalid] an array of open length cannot be in a cunion" sf-error end
                drop 0 2 sf-counted!
            end
            peek-token
            let pa pn in
                pn 0 > and-if pa u8@ digit-value 10 < end if
                    drop token parse-number drop
                    1 sf-counted!
                    # (0: no elements, as C's flexible array member: the
                    # type's alignment, no room)
                    dup 0 < if
                        # (the field's name under its type's size, alignment
                        # and class)
                        ct-tb-n @
                        let s in
                            "[parser-struct-invalid] cfield '" tb-append 5 pick 5 pick tb-append
                            "' needs a positive element count" tb-append
                            s tb-take str-text fail
                        end
                    end
                end
            end
            let fa fn size align cls count in
                size 0 <= if
                    "[parser-struct-invalid] expected the type of a cfield" fail-got
                end
                union if
                    0 off!
                end
                align 1 > if
                    off align + 1 - align / align * off!
                end
                # (the classes of its elements' eightbytes)
                nctypes @ ctypes entry
                let ce:CType in
                    count for
                        off count r@ - size * +
                        let at in
                            cls 0 >= if
                                cls ctypes entry
                                let ne:CType in
                                    ne.nclasses@ 0 < if
                                        -1 ce.nclasses!
                                    else
                                        ne.nclasses@ for
                                            ce at 8 / ne.nclasses@ r@ - +
                                            ne.nclasses@ r@ - ne.class@[] add-class
                                        end
                                    end
                                end
                            else
                                at 8 / at size + 1 - 8 /
                                let first last in
                                    cls -2 == first last != and if
                                        -1 ce.nclasses!
                                    end
                                    last first - 1 + for
                                        ce last 1 + r@ - cls -2 == 2 1 rot if drop else nip end add-class
                                    end
                                end
                            end
                        end
                    end
                end
                fa fn off size sf-acc @ sf-counted @ if count else -1 end sf-st @ sf-ta @ sf-tn @ sf-add
                sf-counted @ 2 == if sf-n @ 1 - sf-ent 1 FieldRec.open! else field-value end
                size count * size!
                sf-counted @ 2 != if fa fn ".size" size gen-value end
                fa fn ".offset" off gen-value
                size 8 == if
                    fa fn gen-access
                end
                size off+!
                size usize > if
                    size usize!
                end
                align maxalign > if
                    align maxalign!
                end
            end
        again
        union if usize else off end
        maxalign 1 > if
            maxalign + 1 - maxalign / maxalign *
        end
        let total in
            total maxalign union 1 + sr-end
            nctypes @ ctypes entry
            dup struct-name @ CType.name!
            dup struct-name-len @ CType.name_len!
            dup total CType.size!
            dup maxalign CType.align!
            # (in memory past 16 bytes; else an eightbyte without a class
            # is INTEGER)
            total 16 > if
                dup -1 CType.nclasses!
            end
            dup CType.nclasses@ 0 == if
                dup total 7 + 8 / CType.nclasses!
                2 for i in dup i CType.class@[] 0 == if dup i 1 CType.class![] end end
            end
            drop
            nctypes nctypes @ 1 + !
            # (its size and alignment read first, then its fields' words) (in
            # a definition: the error's notes the parser's now, not those of
            # the text read next)
            indef if context-notes nt-pre nt-n @ ! dg-noctx 1 ! end
            pool-free @
            let fend in
                "" ".size" total gen-value
                "" ".align" maxalign gen-value
                gen-at start GenAt.start! gen-at pool-free @ GenAt.end!
                start fend push-input
                fend pool-free @ push-input
            end
        end
    end
end

# ---- Directives ------------------------------------------------------------
#
# Before a file is read: a line that starts with `ifdef NAME`, `ifndef NAME`
# (NAME the rest of the line), `elsedef`, `endif`, `define NAME` or `flags
# "OPTIONS"` is a directive, and the lines of a branch left out are dropped
# (here made blank, so the lines keep their numbers).

# ---- Records of the directives, compile-time code and rewrites -------------

# A source cursor.
struct Cursor
    field text StrRec*
    field at int            # its position, in code points
    field byte int          # and in bytes
    field name StrRec*      # the source's
end

# A stretch of text (ns-skips).
struct Range
    field start ptr
    field end ptr
end

# A token of a C constant expression (ctoks).
struct CToken
    field kind int          # 0 a number, 1 a name, 2 an operator
    field value int
    field at ptr
    field len int
end

# An include directory's file hidden by one next to the importing file, told
# (shadows).
struct Shadow
    field file File*
    field name ptr
    field name_len int
end

# A cimport's declarations (cimp-tab).
struct CImport
    field start ptr
    field end ptr
    field line_start ptr    # its line's start in the file
    field file File*
end

# The arguments of `sh -c COMMAND`, as execve takes them.
struct ShellArgs
    field sh ptr
    field flag ptr
    field command ptr
    field none ptr          # 0
end

# A Syntax's origins (so-tab's slot): count, then the records.
struct OriginSlot
    field key ptr           # 0: free
    field origins Origins*
end
struct Origins
    field count int
    field items Origin 1    # count of them
end

# A node of the chains ao-find looks in (ax-nodes).
struct OriginNode
    field origin int        # the origin's number
    field next int          # the next node's (0: none)
end

# A block open in the body being compiled (ctb-tab).
struct CtBlock
    field line int
    field col int
end

# A for loop open in it (cli-stk).
struct CtLoop
    field name ptr
    field name_len int      # 0: none
    field kept int          # the index is kept
    field depth int         # the let blocks open at it
end

# A name of a let block of it (cg-locs).
struct CtLocal
    field name ptr
    field name_len int
    field slot int
    field place int         # its block's depth * 65536 + its cell in the block
end

# A control frame open in it (cgf).
struct CtFrame
    field map CtMap*
    field matches int       # the matches open at it
    field blocks int        # the compiler's own blocks open at it (ctb-n)
    field lets int          # the let blocks (cg-wdepth)
    field cells int         # its locals' cells (0: it has none), and what was before them:
    field nloc int          # cg-nloc
    field slot int          # cg-slot
    field nst int           # let-nst
    field line int          # where it opens (a block word's)
    field col int
    field w WordFrame
end

# A label of it (cg-labs), and an operation going to one (cg-lfix).
struct CgLabel
    field name StrRec*
    field at int            # the operation it is before (-1: not placed)
end
struct CgJump
    field op int            # the operation
    field label int
end

# The compile-time code's state of a context (see ctx-save).
struct Ctx
    field nsp ptr           # where its data stack goes on natively (0: the outermost's)
    field nrsp ptr          # the return stack native code called it with
    field sp ptr
    field floor ptr
    field rp ptr
    field lp ptr
    field frames int        # in cstack
    field free
    field loc int           # ct-op-loc, the place of the code that called it
    field cfloor int
    field depth int         # bi-depth
    field tail int          # ct-tail
    field calls int         # ct-calls
    field stack ptr         # its arrays: data, return and loop stacks, words running
    field rstack ptr
    field lstack ptr
    field cstack ptr
end

# The output kept while text goes to a buffer of its own (cb-body-at).
struct OutKept
    field buf ptr
    field len int
    field own ptr           # the buffer
end

# The trap's and the compile-time heap's state (cth-vars).
struct HeapVars
    field lock int
    field block ptr         # the stacks' block
    field next ptr          # the heap's next address, its end
    field end ptr
    field free HeapRange*   # the free ranges, by address
    field nfree int
end

# A free range of the compile-time heap (cth-free).
struct HeapRange
    field at ptr
    field len int
end

# A word's pointer and its stub (wp-tab).
struct WordStub
    field entry Entry*
    field stub ptr
end

# A run of a quotation's text taken as it is from a source (qs-runs).
struct TextRun
    field at int            # in the quotation
    field from ptr
    field len int
end

# A $( ... ) of a quotation.
struct Repeat
    field parts Value*
    field count int
    field sep int           # the separator's byte (-1: none)
    field min int
    field at ptr            # its token, for errors
end

# The input's state, and all of it (lex-keep's).
struct LexKept
    field state LexState
    field tokens int
    field mfloor int
    field file File*
end

# A binding in force (ct-binds).
struct Binding
    field name StrRec*
    field value Value
end

# The bindings of a group's turn (see binds-block).
struct Bindings
    field count int
    field items Binding 1   # count of them
end

# A clause entered (ct-saves).
struct ClauseSave
    field nbinds int        # the bindings before it
    field after LexState    # the input's state after what it took
end

# An input value a match read (ct-mi).
struct MatchInput
    field value Value
    field after LexState
    field free
end

# An element of a pattern (see match).
struct MatchElem
    field kind int          # 0 a token, 1 *, 2 a binding, 3 a group, 4 a range
    field text StrRec*      # the token's text, the binding's name
    field constraint int    # 0 none, 1 any, 2 ident, 3 int, 4 float, 5 number,
                            # 6 string, 7 char, 8 literal, 9 syntax
    field lo                # a range's ends; a group's elements and their number
    field hi
    field sep StrRec*       # a group's separator (0: none)
    field least int         # and its least count
end

# A clause's pattern, and one of its alternatives.
struct ClausePat
    field count int
    field alts ClauseAlt*
    field fail int          # the operation its failure goes to
end
struct ClauseAlt
    field elems MatchElem*
    field count int
end

# $NAME in code.
struct NameUse
    field name StrRec*
    field param int         # the macro's parameter of the name (-1: none)
end

# A label of ct-label... with the name it is shown by (cel-tab, their labels
# ascending).
struct ShownLabel
    field name ptr
    field name_len int
    field label int
    field shown ptr
    field shown_len int
    field next int          # the next of its hash chain (from 1, 0: none)
end

const CEL_CHAINS 16384       # (a power of two)
global cel-hash             # their chains by name, CEL_CHAINS cells (0: none yet)
global cel-hn               # how many are in them

# A capture of a rule's match (rw-caps).
struct Capture
    field name StrRec*
    field seq int           # of a sequence
    field at int            # its first token in the window
    field count int
end

# A token of the matching window (tw).
struct WinToken
    field at ptr
    field len int
    field after LexState    # the input's state after it
    field tokens int        # tok-count at it (the window's first)
end

# A token read, as --macro-preview's log has it (log-at).
struct LogToken
    field at ptr
    field len               # its line * 2^32 + its length
    field file              # its File
end

# A rewrite the parser applied (rwp-tab), and a token compile-time code gave
# (see rw-preview).
struct Applied
    field start ptr
    field end ptr
    field list CtList*        # its tokens
    field text ptr
    field text_len int
end
struct GivenToken
    field anchor ptr        # the file's token before it
    field at ptr
    field len int
    field line int
    field prev_line int     # the line of the one before
end
struct LineToken
    field at ptr
    field len int
    field line int
end

# Loop detection's state (rw-lp-block): the window of a stage, and a
# sequence seen in it.
struct LoopWin
    field used int
    field at                # where it is (rw-loop-check's two)
    field from int
    field kept int          # how many of its tokens are before the input's
                            # unchanged tail
    field seen CtList*        # LoopSeen
    field free
end
struct LoopSeen
    field key StrRec*       # the lexemes before the tail (rw-key-put's text)
    field step int
    field rule Rule*        # 0: at the start
end

# What the rules did in their loops (rw-lp-block): the windows of tokens they
# went over, and the loops told.
struct RuleLoops
    field wins LoopWin 2    # each stage's
    field reports CtList*
    field run LoopWin*      # the windows of a run on a list
end

# rw-save's copy: the cells, then the rules, the token hooks, the packs and
# each definition's pack.
struct RulesCopy
    field cells int 8      # rw-cell's
    field npacks int
    field ndefs int         # 0 without packs
    field prev RulesCopy*   # rw-classify's copy before it (rw-copies)
    # (rw-keep's: the lists of pipelines themselves, each's items and room)
    field pipes ptr 2
    field items ptr 2
    field room int 2
end
struct RuleCopy
    field rule Rule*
    field priority int
    field enabled int
    field pipeline StrRec*
    field guard StrRec*
end
struct PackCopy
    field active int
    field removed int
end

# The line at p (to e) is the directive (kind
# 1 ifdef, 2 ifndef, 3 elsedef, 4 endif, 5 define, 6 flags) and its word (w wn),
# alone or followed by white space.
[*, p:ptr, e:ptr, kind:int, w:ptr | wn:int] -> [*, p:ptr, e:ptr, kind:int | bool]
word directive-is
    let p e kind w wn in
        p e kind
        e p - wn >= if
            p wn w wn s= if
                e p - wn == if
                    1 ret
                end
                kind 3 < kind 5 >= or if
                    p wn + u8@ 33 < ret
                end
            end
        end
        0
    end
end

# The directive of the line at p
# (e its end, trimmed), kind 0 when it is none.
[*, p:ptr, e:ptr | inactive:any] -> [*, kind:int, arg-addr:ptr|0 | arg-len:int]
word directive
    let p e inactive in
        p e
        1 "ifdef" directive-is if 5 ret-arg ret end drop
        2 "ifndef" directive-is if 6 ret-arg ret end drop
        3 "elsedef" directive-is if drop drop drop 3 0 0 ret end drop
        4 "endif" directive-is if drop drop drop 4 0 0 ret end drop
        inactive not if
            5 "define" directive-is if 6 ret-arg ret end drop
            6 "flags" directive-is if 5 ret-arg flags-arg ret end drop
        end
        drop drop 0 0 0
    end
end

# The argument after the directive's
# word (n bytes): the rest of the line, or for define its first word.
[*, p:ptr, e:ptr, kind:int | n:int] -> [*, kind:int, arg-addr:ptr | arg-len:int]
word ret-arg
    let p e kind n in
        p n +
        while dup e < and-if dup u8@ 33 < end do
            1 +
        end
        kind 5 == if
            dup
            while dup e < and-if dup u8@ 32 > end do
                1 +
            end
        else
            e
        end
        over -
        kind rot rot
    end
end

# Flags takes a string or an option (else the
# line is code, kind 0).
[*, kind:int, addr:ptr | n:int] -> [*, kind:int, addr:ptr | n:int]
word flags-arg
    dup 0 > if
        over u8@ is? ['"' | '-'] if
            ret
        end
    end
    drop drop drop 0 0 0
end

var kept-n                      # what was read that may outlive the text it was in, counted: a
                                # form other than top-level code, a preprocessor directive, a
                                # compile-time call (libl2s gives back an eval's top-level code, its
                                # words and their records, when its text read none: see ev-reclaim)

var std-cache                   # the stdlib's real path with a / after it (a ct-str; 0: not found yet)

var imp-conts 16                # each import's importer's state after it (a halloc'd cell a file,
                                # by its index: 0 none) and the cells there is room for (see
                                # import-resume)

# (a copy: a define's line is made blank).
[*, addr:ptr | n:int] -> [*]
word add-define
    c-string
    ndefs @ defs entry as Text
    let a n e:Text in
        a e.at!
        n e.len!
    end
    ndefs ndefs @ 1 + !
end

[*, addr:ptr | n:int] -> [* | bool]
word defined?
    defs ndefs @ find-in -1 !=
end

# The name not defined any more (when it was).
[*, addr:ptr | n:int] -> [*]
word undefine
    defs ndefs @ find-in
    dup 0 < if drop ret end
    ndefs @ 1 - defs entry swap defs entry 64 copy-bytes
    ndefs ndefs @ 1 - !
end

# --check-memory (its define): the program's exits go through
# __l2_mc_exit, memcheck.sl's last checks.
[*] -> [* | bool]
word mc-on? "__L2_CHECK_MEMORY" defined? end

# --check-memory, on the command line or in a flags pragma: a program's,
# whose exits run the last checks; its chains need the crash handler's
# tables.  For another artifact it does nothing.  =full: as -O0 too, where
# every @ and ! is core.sl's :asm, its check.
[*] -> [*]
word mc-options
    mc-on? not if ret end
    art-kind @ 0 == if
        opt-ch 1 !
    else
        "__L2_CHECK_MEMORY" undefine "__L2_CHECK_MEMORY_FULL" undefine
    end
    "__L2_CHECK_MEMORY_FULL" defined? if opt-nopass dup @ 7 bor ! opt-o0 1 ! opt-o2 0 ! opt-o3 0 ! end
end

# --check-memory=full: the memory a system call takes or fills is checked before
# it, by a call of __l2_mc_sys (all registers and the flags are kept).
[*] -> [* | bool]
word mc-sys? "__L2_CHECK_MEMORY_FULL" defined? end

# A line of an :asm body written, that call before its syscall instruction.  A line
# `;checked N` is the call too, with the number N: memcheck.sl's _mc_sys_look
# has what memory the word is about to use.  The 128 bytes below the stack pointer are the
# word's (it may have its buffer there): the call's return address goes below them, as lea
# leaves the flags alone.
[*, addr:ptr | n:int] -> [*]
word mc-sys-line
    2dup ";checked " text-find
    let a n k in
        k 0 >= if
            "    push rax\n    mov eax, " put a k + 9 + n k - 9 - say
            "    call __l2_mc_sys\n    pop rax" say ret
        end
        ct-tb-n @
        let s in a n "lea rsp, [rsp - 128]\n    call __l2_mc_sys\n    lea rsp, [rsp + 128]\n    syscall" syscall-as s tb-take str-text say end
    end
end

# Blank, but the newlines.
[*, start:ptr | end:ptr] -> [*]
word blank
    let p e in
        while p e < do
            p u8@ '\n' != if
                p 32 u8!
            end
            1 p+!
        end
    end
end

# An error of the preprocessor lines: its message (the text from s on in
# ct-tb, "[CODE] " first), at no token (no handler resumes it).
[*, s:int, code-addr:ptr, code-n:int | line:int] -> [*]
word pp-fail
    let s ca cn ln in
        s tb-take str-text
        file@ 0 file!
        2 pick cn 3 + + 2 pick cn 3 + - ct-str 1 ca cn "preprocessor_error" rec-terminal
        file!
        0 0 0 ln dg-error 2drop dg-finish
    end
end noreturn

# A directive without the name it needs.
[*, kind:int | line:int] -> [*]
word pp-no-name
    let kind ln in
        ct-tb-n @
        let s in
            kind 6 == if
                "[preprocessor-flags-invalid] flags directive missing arguments at " tb-append
                file@ file-abs-path str-text tb-append ":" tb-append ln tb-dec
                s "preprocessor-flags-invalid" ln pp-fail
            end
            "[preprocessor-directive-invalid] " tb-append
            kind 1 == if "ifdef" tb-append end kind 2 == if "ifndef" tb-append end
            kind 5 == if "define" tb-append end
            " missing symbol name at " tb-append
            file@ file-abs-path str-text tb-append ":" tb-append ln tb-dec
            s "preprocessor-directive-invalid" ln pp-fail
        end
    end
end noreturn

# Past what is no directive and no string, in text that is active: white
# space, comments, and the words of the lines (the first ones of lines too,
# but one that starts as a directive does: ifdef, ifndef, elsedef, endif,
# define, flags).  tok-line is the last line with something on it.
[*, p:ptr:rsi, end:ptr:rdi, line:int:rcx | bol:bool:rax] -> [*, p2:ptr:rsi, line2:int:rcx | bol2:bool:rax]
:asm pp-skip {
.top:
    cmp rsi, rdi
    jae .done
    movzx edx, byte [rsi]
    cmp edx, 34
    ja .other
    je .done                ; (a string)
    cmp edx, 33
    je .word_at
    inc rsi
    cmp edx, 10
    jne .top
    inc rcx
    mov eax, 1
    jmp .top
.other:
    cmp edx, 39
    je .done
    cmp edx, 96
    je .done
    cmp edx, 35
    je .comment
.word_at:
    test rax, rax
    jz .word
    lea r8d, [rdx - 100]    ; (d, e, f, i)
    cmp r8d, 5
    ja .plain
    mov r9d, 0x27
    bt r9d, r8d
    jc .done
.plain:
    xor eax, eax
    mov [rel v_tok_line], rcx
.word:
    inc rsi
    cmp rsi, rdi
    jae .done
    cmp byte [rsi], 32
    ja .word
    jmp .top
.comment:
    test rax, rax
    jz .in_comment
    xor eax, eax
    mov [rel v_tok_line], rcx
.in_comment:
    inc rsi
    cmp rsi, rdi
    jae .done
    cmp byte [rsi], 10
    jne .in_comment
    jmp .top
.done:
}
;

# What a line says of an `else` after it: 1 it may be that of an `if` in the
# line, 2 no `if` before the line's end is open (a definition begins or ends in
# it, at its first column), 0 nothing.
[*, p:ptr | e:ptr] -> [* | state:int]
word pp-line-ifs
    0 0 0
    let p e ifs ends def in
        # (a comment: the line ends before it; the text has a 0 or a line's end
        # before it)
        p
        while dup e < do
            dup u8@ '#' == if dup 1 - u8@ 33 < if dup e! break end end
            1 +
        end
        drop
        p 1 - u8@ is? ['\n' | 0] p e < and and-if p u8@ 32 > end def!
        while p e < do
            while p e < and-if p u8@ 33 < end do 1 p+! end
            p
            while p e < and-if p u8@ 32 > end do 1 p+! end
            let a in
                a p a -
                let w wn in
                    def 1 == if
                        w wn "end" s= if 2 ret end
                        w wn "word" s= w wn "inline" s= or w wn "macro" s= or w wn "import" s= or
                        w wn "test" s= or w wn "const" s= or if 2 else 0 end def!
                    end
                    w wn "if" s= if 1 ifs+! end
                    w wn "end" s= if 1 ends+! end
                end
            end
        end
        def if ends ifs > ifs 0 == or if 2 else 1 end ret end
        ifs if 1 else 0 end
    end
end

# Whether the lines before p may have an `if` whose `else` comes after it.
[*, start:ptr | p:ptr] -> [* | bool]
word pp-open-if?
    let start p in
        while p start > do
            p 1 -
            while dup start > and-if dup 1 - u8@ '\n' != end do 1 - end
            dup p 1 - pp-line-ifs
            let state in p! state if state 1 == ret end end
        end
        0
    end
end

# The warning of an `else` in skipped text that is no `if`'s: `elsedef` is what
# goes with ifdef and ifndef (at line from).
[*, p:ptr, line:int | from:int] -> [*]
word pp-else
    "skipped-else" "" warn-off? if drop drop drop ret end
    let p line from in
        line p col-of 4 "elsedef" fix+
        ct-tb-n @
        let s in
            "this `else` is in the text the ifdef or ifndef at line " tb-append from tb-dec
            " leaves out, and no `if`'s, so nothing after it is compiled either; did you mean `elsedef`?" tb-append
            "skipped-else" s tb-take str-text file@ line p col-of 4 lint-report
        end
    end
end

[*, start:ptr | end:ptr] -> [*]
word preprocess
    over swap 0 0 1 lineno @ 0 0 0
    # (from, fline: where the text an ifdef or ifndef leaves out begins; ifs:
    # what its lines say of an `else`, see pp-line-ifs)
    let start p e inactive ncond bol line from fline ifs in
        while p e < do
            inactive not if p e line bol pp-skip bol! line! p! p e >= if break end end
            p u8@
            let c in
                c '\n' == if
                    1 p+! 1 bol! 1 line+!
                    continue
                end
                c 33 < if
                    1 p+!
                    continue
                end
                # (the line's end, where it is needed)
                bol inactive or c '#' == or if
                    p e line-end
                else
                    p
                end
                let q in
                    bol if
                        0 bol!
                        p q trim-span inactive directive
                        let kind a n in
                            tok-line line !
                            kind 0 != if
                                kind a n pi-directive
                                kept-n kept-n @ 1 + !
                                kind is? [1 | 2 | 5 | 6] n 0 == and if
                                    kind line pp-no-name
                                end
                                kind 5 == if
                                    a n pi-define
                                end
                                kind 6 == if
                                    a u8@ '-' == if
                                        # (an option, one word)
                                        a n " \t" any-of? if
                                            ct-tb-n @
                                            let s in
                                                "[preprocessor-flags-invalid] flags directive expects a single quoted string at " tb-append
                                                file@ file-abs-path str-text tb-append ":" tb-append line tb-dec
                                                s "preprocessor-flags-invalid" line pp-fail
                                            end
                                        end
                                        a n pi-flags-line
                                    end
                                end
                                kind 6 == if
                                    n 2 < if 0 else a u8@ '"' == end if
                                        a 1 + n 1 -
                                        let fa fn in
                                            fa fn + fa
                                            while over over > and-if dup u8@ '"' != end do
                                                1 +
                                            end
                                            nip fa - fa swap pi-flags-line
                                        end
                                    end
                                end
                                kind is? [1 | 2] if
                                    inactive not a n pi-defined? kind 2 == if not end and
                                    ncond 8 * conds + over !
                                    1 ncond+!
                                    not if
                                        inactive 0 == if p from! line fline! 0 ifs! end
                                        1 inactive+!
                                    end
                                end
                                kind is? [3 | 4] ncond 0 == and if
                                    ct-tb-n @
                                    let s in
                                        "[preprocessor-directive-invalid] " tb-append
                                        kind 3 == if "elsedef" else "endif" end tb-append
                                        " without matching ifdef/ifndef at " tb-append
                                        file@ file-abs-path str-text tb-append ":" tb-append line tb-dec
                                        s "preprocessor-directive-invalid" line pp-fail
                                    end
                                end
                                kind 3 == if
                                    ncond 1 - 8 * conds +
                                    let top in
                                        inactive top @ if 0 else 1 end == if
                                            top @ if
                                                0 from!
                                                1 inactive+!
                                            else
                                                -1 inactive+!
                                            end
                                            top top @ not !
                                        end
                                    end
                                end
                                kind 4 == if
                                    -1 ncond+!
                                    ncond 8 * conds + @ not if
                                        -1 inactive+!
                                    end
                                end
                                p q blank
                                q p!
                                continue
                            end
                        end
                    end
                    inactive if
                        from if
                            p q trim-span over - "else" s= if
                                inactive 1 == ifs 1 != and if
                                    ifs if 0 else start from pp-open-if? end not if p line fline pp-else end
                                end
                            else
                                p q pp-line-ifs dup if ifs! else drop end
                            end
                        end
                        p q blank
                        q p!
                        continue
                    end
                    c '#' == if
                        q p!
                        continue
                    end
                    c is? ['"' | '`' | '\''] if
                        1 p+!
                        while p e < and-if p u8@ c != end do
                            p u8@ '\\' == if
                                1 p+!
                            end
                            p e < if
                                p u8@ '\n' == if
                                    1 line+!
                                end
                            end
                            1 p+!
                        end
                        1 p+!
                        continue
                    end
                    while p e < and-if p u8@ 32 > end do
                        1 p+!
                    end
                end
            end
        end
        ncond 0 != if
            ct-tb-n @
            let s in
                "[preprocessor-unterminated-conditional] unterminated ifdef/ifndef (" tb-append ncond tb-dec " level(s) deep) in " tb-append
                file@ file-abs-path str-text tb-append
                s "preprocessor-unterminated-conditional" 0 pp-fail
            end
        end
    end
end

# ---- Import aliases --------------------------------------------------------
#
# import PATH as P, the names the file defines (after word, :asm, macro,
# const, struct, cstruct, cunion, global, sized_global, and an extern's)
# become P.NAME in its text, and so do its references to them (&NAME too, and
# the words of its structs, NAME.FIELD...).  The text is read with rules of
# its own: strings, character literals on one line, comments, and ( ) { } [ ]
# ; , each a token.

[* | c:int] -> [* | bool]
word alias-sep?
    let c in
        c is? ['(' | ')' | '{' | '}' | ';' | ',' | '[' | ']']
    end
end

# The string whose first byte (after the ") is at p goes on past its line,
# to a " further on: not when a ; before it on the line may start an
# assembly comment (a lone " there is no string).
[*, p:ptr | e:ptr] -> [* | bool]
word alias-multi?
    let p e in
        p 2 -
        while dup u8@ dup 10 != swap 0 != and do
            dup u8@ ';' == if drop 0 ret end
            1 -
        end
        drop
        while p e < do
            p u8@ '"' == if 1 ret end
            p u8@ '\\' == if p 2 + else p 1 + end p!
        end
        0
    end
end

# The end of the name token at p: at white space, a control character, a
# token of its own or a quote.
[*, p:ptr | e:ptr] -> [* | end:ptr]
word alias-word-end
    let p e in char-classes p e class-word-end end
end

# alias-word-end with char-classes at classes (its '0', '5', '6' and '7' go on).
[*, classes:ptr:rdx, p:ptr:rsi | e:ptr:rdi] -> [* | end:ptr:rsi]
:asm class-word-end {
    jmp .in
.next:
    inc rsi
.in:
    cmp rsi, rdi
    jae .end
    movzx eax, byte [rsi]
    movzx eax, byte [rdx + rax]
    cmp eax, 48
    je .next
    cmp eax, 53
    jae .next
.end:
    lea rax, [rsi + 1]      ; (a [] right after it is a part of it: S.tags[])
    cmp rax, rdi
    jae .done
    cmp word [rsi], 0x5d5b
    jne .done
    add rsi, 2
.done:
}
;

# Past the white space, control characters and comments at p.
[*, p:ptr:rsi | e:ptr:rdi] -> [* | p2:ptr:rsi]
:asm alias-blanks-end {
.top:
    cmp rsi, rdi
    jae .done
    movzx eax, byte [rsi]
    cmp eax, 33
    jb .blank
    cmp eax, 35
    jne .done
.comment:
    inc rsi
    cmp rsi, rdi
    jae .done
    cmp byte [rsi], 10
    jne .comment
    jmp .top
.blank:
    inc rsi
    jmp .top
.done:
}
;

# The next token from p (start = end = e when there
# is none).
[*, p:ptr | e:ptr] -> [*, start:ptr, end:ptr | name?:int]
word alias-next
    over over alias-blanks-end rot drop swap
    let p e in
        begin
            p e >= if
                e e 0 ret
            end
            p u8@
            let c in
                c alias-sep? if
                    p dup 1 + 0 ret
                end
                c is? ['"' | '\''] if
                    p 1 +
                    while dup e < and-if dup u8@ c != over u8@ '\n' != and end do
                        dup u8@ '\\' == if 2 + else 1 + end
                    end
                    # (a string goes on over lines)
                    dup e < and-if dup u8@ '\n' == c '"' == and end and-if p 1 + e alias-multi? end if
                        while dup u8@ '"' != do dup u8@ '\\' == if 2 + else 1 + end end
                    end
                    dup e < if 1 + end
                    e min
                    p swap 0 ret
                end
                p dup e alias-word-end 1 ret
            end
        again
    end
end

# Past the tokens from p on that are plain words whose first byte is not
# marked in stops (256 bytes) or single characters, and the blanks and comments
# between them; line?: up to a token right at a line's start.
[*, stops:ptr:r8, classes:ptr:rdx, p:ptr:rsi, e:ptr:rdi | line:bool:rcx] -> [* | p2:ptr:rsi]
:asm alias-dull-end {
.top:
    cmp rsi, rdi
    jae .done
    movzx eax, byte [rsi]
    cmp eax, 33
    jb .blank
    cmp eax, 35
    je .comment
    test rcx, rcx
    jz .kind
    cmp byte [rsi - 1], 10
    je .done
.kind:
    cmp byte [rdx + rax], 51
    je .blank               ; (a token of its own)
    cmp byte [rdx + rax], 48
    jne .done
    cmp byte [r8 + rax], 0
    jne .done
.next:                      ; (class-word-end)
    inc rsi
    cmp rsi, rdi
    jae .done
    movzx eax, byte [rsi]
    movzx eax, byte [rdx + rax]
    cmp eax, 48
    je .next
    cmp eax, 53
    jae .next
    lea rax, [rsi + 1]
    cmp rax, rdi
    jae .top
    cmp word [rsi], 0x5d5b
    jne .top
    add rsi, 2
    jmp .top
.blank:
    inc rsi
    jmp .top
.comment:
    inc rsi
    cmp rsi, rdi
    jae .done
    cmp byte [rsi], 10
    jne .comment
    jmp .top
.done:
}
;

global alias-stops-at   # alias-stops' bytes (0: not made yet)

# alias-dull-end's marks for ns-names (ns-keyword?'s first letters), then
# room for ns-rename-text's.
[*] -> [* | stops:ptr]
word alias-stops
    alias-stops-at @ dup if ret end drop
    512 halloc
    let t in
        t 512 0 fill-bytes
        "w:cegsmp" for dup u8@ t + 1 u8! 1 + end drop
        t alias-stops-at!
        t
    end
end

# Those for ns-rename-text: the first bytes of the names (ns-firsts'), those
# of the words that start a struct, :asm's and &.
[*, lo:any | hi:any] -> [* | stops:ptr]
word alias-stops-set
    alias-stops 256 +
    let lo hi t in
        128 for i in
            i 64 band if hi else lo end i 63 band shr 1 band
            dup t i + swap u8! t i 128 + + swap u8!
        end
        t 's' + 1 u8! t 'c' + 1 u8! t '&' + 1 u8! t ':' + 1 u8!
        t
    end
end

# A word that defines the name after it (each is in ns-keyword? too).
[*, addr:ptr | n:int] -> [* | bool]
word alias-definer?
    let a n in
        a n "word" s= a n ":asm" s= or a n ":py" s= or a n "macro" s= or
        a n "const" s= or a n "global" s= or a n "sized_global" s= or
        a n "embed" s= or
        a n alias-struct? or
    end
end

# (and each of these)
[*, a:ptr | n:int] -> [* | bool]
word alias-struct?
    let a n in
        a n "struct" s= a n "cstruct" s= or a n "cunion" s= or
    end
end

[*, addr:ptr, n:int | struct?:int] -> [*]
word add-aname
    nanames @ anames entry
    let a n st e:AliasName in
        a e.name!
        n e.name_len!
        st e.struct!
        0 e.private! 0 e.prefix! 0 e.prefix_len! 0 e.derived!
    end
    nanames nanames @ 1 + !
end

# After the parameters of the C declaration that starts there, on its line
# (addr when it has none): their `const` and `struct` define nothing.
[*, addr:ptr | end:ptr] -> [* | addr:ptr]
word ns-decl-end
    over 0
    let p e q depth in
        while q e < do
            q u8@
            let c in
                1 q+!
                c '(' == if 1 depth+!
                elif c ')' == depth 0 > and if
                    -1 depth+!
                    depth 0 == if q ret end
                elif c is? ['\n' | '#'] depth 0 == and if break end
            end
        end
        p
    end
end

# The word before s in the text from lo on (n 0: none).
[*, s:ptr | lo:ptr] -> [*, a:ptr | n:int]
word ns-word-before
    let s lo in
        while s lo > and-if s 1 - u8@ 33 < end do -1 s+! end
        s
        while s lo > and-if s 1 - u8@ 32 > end do -1 s+! end
        s swap over -
    end
end

# The word at s is a name itself, a struct's field's or a definition's (`field word ptr`
# defines no ptr, `word global dup` no dup).
[*, s:ptr | lo:ptr] -> [* | bool]
word ns-name-place?
    ns-word-before
    let a n in
        a n "field" s= a n "cfield" s= or a n "word" s= or a n "macro" s= or a n ":asm" s= or
    end
end

# The names the text defines.
[*, start:ptr | end:ptr] -> [*]
word alias-names
    nanames 0 !
    let p e in
        begin
            p e alias-next
            let s t nm in
                s e >= if
                    break
                end
                t p!
                nm if
                    s t over - alias-definer? if
                        p e alias-next
                        let s2 t2 nm2 in
                            nm2 if
                                s t over - "global" s= if s2 t2 over - typed-name-len s2 + t2! end
                                s2 t2 over - s t over - alias-struct? add-aname
                            end
                        end
                        # (an :asm body defines nothing: `; from word 32 on`)
                        s u8@ ':' == and-if s t over - ":asm" s= end if t e plain-asm-end dup p > if p! else drop end end
                    end
                    s t over - "extern" s= if
                        0 p 0
                        let found q prev in
                            # the token before a ( on the line
                            begin
                                q e alias-next
                                let s3 t3 nm3 in
                                    s3 e >= if break end
                                    s3 t > if
                                        t s3 over - 10 index_of_byte 0 >= if break end
                                    end
                                    s3 t3 over - "(" s= if
                                        prev if
                                            prev found!
                                        end
                                        break
                                    end
                                    nm3 if s3 else 0 end prev!
                                    t3 t!
                                    t3 q!
                                end
                            again
                            found if
                                found dup e alias-next drop nip over - 0 add-aname
                            else
                                p e alias-next
                                if
                                    over - 0 add-aname
                                else
                                    drop drop
                                end
                            end
                        end
                        p e ns-decl-end p!
                    end
                end
            end
        again
    end
end

# ---- Private names and import ... only -------------------------------------
#
# A file's private names (a name it defines starting with `__`, or one defined
# inside a `private ... end` block) become UNIT:NAME in its text before it is
# read, UNIT the string of the file's unit (its basename, ALIAS.basename for a
# copy imported under an alias, ~2, ~3... after it when another unit has the
# string); an aliased copy's other names become ALIAS.NAME, and a name an
# `import X only` brings in, X's unit string and a dot before it.  Each is a
# prefix put in the text (anames' entries: AliasName).

var ns-units:Unit               # the units
var ns-nunits
var ns-popen                    # an open private block: its private's address (0: none)
var ns-pfile                    # and its file
var ns-onames:OnlyNames         # an import's only names, their count
var ns-on
var ns-skips:Range              # the text's import ... only lines, not renamed
var ns-nskip
var mlate:LateName              # the names a match tests that are not defined where it is (LateName, see match-late)
var mlate-n
# (the first of them an eval's text has: libl2s checks and writes those
# from it; the compiler leaves it 0)
var mlate-from
var mlit:LitWord                # the words whose body is one literal (entry, value; see word-literal-note)
var mlit-n

# The text there is an import ... only line's.
[* | addr:ptr] -> [* | bool]
word ns-skip?
    let a in
        ns-nskip @ for
            ns-skips@ ns-nskip @ r@ - Range.[]
            let r:Range in
                a r.start@ >= a r.end@ < and if 1 ret end
            end
        end
        0
    end
end

# A unit has that string.
[*, a:ptr | n:int] -> [* | bool]
word ns-taken?
    let a n in
        ns-nunits @ for
            ns-units@ ns-nunits @ r@ - Unit.[]
            let e:Unit in
                e.text@ e.text_len@ a n s= if 1 ret end
            end
        end
        0
    end
end

# The string of the unit of the file (its device and inode; its path
# when it has none) under the alias (an 0: none), made the first time.
[*, dev:int, ino:int, pa:ptr, pn:int, aa:ptr | an:int] -> [*, ua:ptr | un:int]
word ns-unit
    ns-units@ 0 == if "ns-units" grow-table ns-units! end
    let dev ino pa pn aa an in
        pa pn pi-unit aa an pi-unit
        ns-nunits @ for
            ns-units@ ns-nunits @ r@ - Unit.[]
            let e:Unit in
                e.dev@ dev == e.ino@ ino == and e.alias@ e.alias_len@ aa an s= and
                dev 0 == if e.path@ e.path_len@ pa pn s= and end
                if e.text@ e.text_len@ ret end
            end
        end
        pa pn dir-length ct-tb-n @
        let dl s in
            an if aa an tb-append "." tb-append end
            pa dl + pn dl - tb-append
            ct-tb-n @ 2
            let b k in
                while ct-tb s + ct-tb-n @ s - ns-taken? do
                    ct-tb-n b !
                    "~" tb-append k tb-dec
                    1 k+!
                end
            end
            s tb-take str-text
        end
        let ua un in
            ns-units@ ns-nunits @ Unit.[]
            let e:Unit in
                dev e.dev! ino e.ino! pa e.path! pn e.path_len!
                aa e.alias! an e.alias_len! ua e.text! un e.text_len!
            end
            ns-nunits ns-nunits @ 1 + !
            ua un
        end
    end
end

# The column of a token of a text starting at lo (bytes from its line's
# start) and whether only blanks come before it on its line.
[*, addr:ptr | lo:ptr] -> [*, col:int | first?:int]
word ns-col
    let a lo in
        a 1
        let p first in
            while p lo > and-if p 1 - u8@ '\n' != end do
                p 1 - u8@ dup ' ' != swap '\t' != and if 0 first! end
                -1 p+!
            end
            a p - first
        end
    end
end

# Only blanks (or a comment) after t on its line.
[*, t:ptr | e:ptr] -> [* | bool]
word ns-alone?
    let t e in
        while t e < and-if t u8@ is? [' ' | '\t'] end do 1 t+! end
        t e >= if 1 ret end
        t u8@ is? ['\n' | '#']
    end
end

# The name added last private or not, with no prefix.
[* | private?:int] -> [*]
word ns-mark
    nanames @ 1 - anames entry
    let pr e:AliasName in
        pr e.private! 0 e.prefix! 0 e.prefix_len!
    end
end

# The name added last is made from the one before it, at bytes of it before
# its prefix.
[* | at:int] -> [*]
word ns-derived nanames @ 1 - anames entry swap 1 + AliasName.derived! end

# The name token just before the first ( from p on its line (n 0: none).
[*, p:ptr | e:ptr] -> [*, a:ptr|0 | n:int]
word ns-before-paren
    0 0
    let p e pa pn in
        p
        let q in
            begin
                q e alias-next
                let s t nm in
                    p s e ns-same-line? not if 0 0 ret end
                    s t over - "(" s= if pa pn ret end
                    nm if s pa! t s - pn! else 0 pn! end
                    t q!
                end
            again
        end
    end
end

# A global's NAME!, NAME+!, NAME-! and NAME@ (gvars.sl's) added as names of the text,
# private when the global is.
[*, addr:ptr, n:int | private?:bool] -> [*]
word ns-global-words
    let a n pr in
        "!" "+!" "-!" "@"
        4 for
            let sa sn in
                n sn + ct-alloc
                dup a n memcpy 2drop
                dup n + sa sn memcpy 2drop
                n sn + 0 add-aname
                pr ns-mark 0 ns-derived
            end
        end
    end
end

# The token at s (lo the text's start) is where a library's form that defines
# names stands: first on its line, at most col columns in (a word's body, where
# its word may be a local, is further in).
[*, s:ptr, lo:ptr | col:int] -> [* | bool]
word ns-form-place?
    let s lo col in
        # (no further back than that: most tokens stand in a body)
        s s col - lo max
        let q from in
            while q from > and-if q 1 - u8@ is? [' ' | '\t'] end do -1 q+! end
            q lo == or-if q 1 - u8@ '\n' == end
        end
    end
end

# The column of the first token after t.
[*, t:ptr, e:ptr | lo:ptr] -> [* | col:int]
word ns-first-col
    let t e lo in t e alias-next 2drop lo ns-col drop end
end

# A word ns-names looks at (alias-definer?'s and alias-struct?'s
# among them).
[*, addr:ptr | n:int] -> [* | bool]
word ns-keyword?
    let a n in
        n 3 < n 12 > or if 0 ret end
        a u8@
        match
            ['w'] => a n "word" s=
            [':'] => a n ":asm" s= a n ":py" s= or
            ['c'] => a n "const" s= a n "cstruct" s= or a n "cunion" s= or a n "callback" s= or
            ['e'] => a n "end" s= a n "extern" s= or a n "embed" s= or
            ['g'] => a n "global" s=
            ['s'] => a n "struct" s= a n "sized_global" s= or
            ['m'] => a n "macro" s=
            ['p'] => a n "private" s=
            [_] => 0
        end
    end
end

# The names the text defines (alias-names'), each private or not: a
# private block is a `private` alone on its line, its end the first `end`
# starting a line at or left of its column (the parser checks the end it
# closes the block with is that one); an extern's name is its C
# function's, never private.  The names a library's forms define are
# form-names'.
[*, start:ptr | end:ptr] -> [*]
word ns-names nanames 0 ! ns-names-more end

# (added to those there)
[*, ptr | ptr] -> [*]
word ns-names-more
    0 form-text!
    over 0 0 0
    alias-stops
    let p e lo open ocol icol stops in
        begin
            # (the tokens that change nothing, at once)
            icol 0 == p lo > and if stops char-classes p e 1 alias-dull-end p! end
            p e alias-next
            let s t nm in
                s e >= if
                    break
                end
                t p!
                nm and-if s t over - ns-keyword? end if
                    # (a column only for a private or a block's end: a long
                    # line's would cost its length each)
                    open 0 == s t over - "private" s= and open s t over - "end" s= and or if
                        s lo ns-col
                        let col first in
                            first open 0 == and if
                                t e ns-alone? if 1 open! col ocol! t e lo ns-first-col icol! continue end
                            end
                            first open and col ocol <= and if
                                0 open! 0 icol! continue
                            end
                        end
                    end
                    s t over - alias-definer? and-if s lo ns-name-place? not end if
                        p e alias-next
                        let s2 t2 nm2 in
                            # (`word $(name)` in a quotation names none)
                            nm2 s2 t2 over - "$" s= not and if
                                # (a global's type is no part of its name)
                                s t over - "global" s= if s2 t2 over - typed-name-len s2 + t2! end
                                s2 t2 over - s t over - alias-struct? add-aname
                                open s2 t2 over - "__" starts? or ns-mark
                                s t over - "global" s= s t over - "sized_global" s= or if
                                    s2 t2 over - open s2 t2 over - "__" starts? or ns-global-words
                                end
                            end
                        end
                        s u8@ ':' == and-if s t over - ":asm" s= end if t e plain-asm-end dup p > if p! else drop end end
                    end
                    s t over - "callback" s= if
                        # (the word's NAME.cb: renamed as a struct's words)
                        t e ns-before-paren
                        dup if
                            2dup 1 add-aname
                            open rot rot "__" starts? or ns-mark
                        else
                            2drop
                        end
                        p e ns-decl-end p!
                    end
                    s t over - "extern" s= if
                        0 p 0
                        let found q prev in
                            # the token before a ( on the line
                            begin
                                q e alias-next
                                let s3 t3 nm3 in
                                    s3 e >= if break end
                                    s3 t > if
                                        t s3 over - 10 index_of_byte 0 >= if break end
                                    end
                                    s3 t3 over - "(" s= if
                                        prev if
                                            prev found!
                                        end
                                        break
                                    end
                                    nm3 if s3 else 0 end prev!
                                    t3 t!
                                    t3 q!
                                end
                            again
                            found if
                                found dup e alias-next drop nip over - 0 add-aname 0 ns-mark
                            else
                                p e alias-next
                                if
                                    over - 0 add-aname 0 ns-mark
                                else
                                    drop drop
                                end
                            end
                        end
                        p e ns-decl-end p!
                    end
                elif nm if
                    icol 0 == s lo > and if s 1 - u8@ '\n' == else s lo icol ns-form-place? end if lo e s t open form-names end
                end
            end
        again
    end
end

# The two texts one after the other, a string of its own.
[*, a:ptr, n:int, b:ptr | m:int] -> [*, a:ptr | n:int]
word ns-prefix-str
    ct-tb-n @
    let a n b m s in
        a n tb-append b m tb-append
        s tb-take str-text
    end
end

# The prefix of each name the file (that file, under the alias, if any)
# defines: its private ones UNIT, with an alias the others ALIAS.; any:
# some name has one.
[*, dev:int, ino:int, pa:ptr | pn:int] -> [* | any?:int]
word ns-prefixes
    0 0 0 0 0
    let dev ino pa pn ua un xa xn any in
        nanames @ for
            nanames @ r@ - anames entry
            let e:AliasName in
                e.private@ if
                    un 0 == if
                        dev ino pa pn alias @ alias-len @ ns-unit ":" ns-prefix-str
                        un! ua!
                    end
                    ua e.prefix! un e.prefix_len! 1 any!
                else
                    alias-len @ if
                        xn 0 == if
                            alias @ alias-len @ "." ns-prefix-str xn! xa!
                        end
                        xa e.prefix! xn e.prefix_len! 1 any!
                    end
                end
            end
        end
        any
    end
end

# Each name's prefix ALIAS. (an aliased cimport's declarations).
[*] -> [*]
word ns-alias-all
    alias @ alias-len @ "." ns-prefix-str
    let xa xn in
        nanames @ for
            nanames @ r@ - anames entry
            let e:AliasName in
                xa e.prefix! xn e.prefix_len!
            end
        end
    end
end

# A token at to (before e) is on the line of from.
[*, from:ptr, to:ptr | e:ptr] -> [* | bool]
word ns-same-line?
    let f t e in
        t e >= if 0 ret end
        f t over - 10 index_of_byte 0 <
    end
end

# The unit string of the file an import of that path reads (un 0: none
# found; the import reports it).
[*, pa:ptr | pn:int] -> [*, ua:ptr|0 | un:int]
word ns-target-unit
    tok @ tok-len @
    let pa pn ot on in
        tok pa ! tok-len pn !
        find-import
        tok ot ! tok-len on !
        let a n fd in
            fd 0 < if 0 0 ret end
            fd statbuf syscall.fstat drop
            fd syscall.close drop
            statbuf Stat.dev@ statbuf Stat.ino@ a n 0 0 ns-unit
        end
    end
end

# An "[import-malformed] MSG" error of a preprocessor line: at no token.
[*, a:ptr | n:int] -> [*]
word ns-fail-plain
    file@ 0 file!
    2 pick 19 + 2 pick 19 - ct-str 1 "import-malformed" "import_error" rec-terminal
    file!
    0 0 0 0 dg-error 2drop dg-finish
end noreturn

# The error for an import ... only at s: "MSG NAME".
[*, s:ptr, ma:ptr, mn:int, na:ptr | nn:int] -> [*]
word ns-only-fail
    ct-tb-n @
    let s ma mn na nn b in
        "[import-malformed] " tb-append file@ File.path@ file@ File.path_len@ tb-append ":" tb-append
        1 file@ File.start@
        let ln q in
            while q s < do q u8@ '\n' == if 1 ln+! end 1 q+! end
            ln tb-dec
        end
        ": import ... only " tb-append ma mn tb-append na nn tb-append
        b tb-take str-text ns-fail-plain
    end
end noreturn

# A name the import ... only at s lists, or one made from it, added: its
# alias (an 0: none) at bytes into it, the prefix xa before that; an error when
# it is one of the file's own (the first own).
[*, s:ptr, own:int, a:ptr, n:int, at:int, aa:ptr, an:int, xa:ptr | xn:int] -> [*]
word ns-only-add
    let s own a n at aa an xa xn in
        an if a at aa an ns-prefix-str "." ns-prefix-str a at + n at - ns-prefix-str else a n end
        let na nn in
            own for
                own r@ - anames entry
                let g:AliasName in
                    g.name@ g.name_len@ na nn s= if
                        s a n ": this file defines " ns-prefix-str
                        na nn " too" ns-prefix-str ns-only-fail
                    end
                end
            end
            na nn 1 add-aname 0 ns-mark
            nanames @ 1 - anames entry
            let g:AliasName in
                xa g.prefix! xn g.prefix_len!
            end
        end
    end
end

# The import at s (t after it): with `only` on its line, the names it
# lists (ALIAS.NAME with an alias) renamed in this file, the target's unit
# string and a dot put before them.
[*, s:ptr, t:ptr | e:ptr] -> [* | added?:int]
word ns-only-line
    0 0 0 0
    let s t e pa pn aa an in
        t e alias-next drop
        let s1 t1 in
            t s1 e ns-same-line? not if 0 ret end
            s1 u8@ '"' == if s1 1 + pa! t1 s1 - 2 - pn! else s1 pa! t1 s1 - pn! end
            t1 t!
        end
        t e alias-next drop
        let s2 t2 in
            t s2 e ns-same-line? s2 t2 over - "as" s= and if
                t2 e alias-next drop
                let s3 t3 in
                    t2 s3 e ns-same-line? if s3 aa! t3 s3 - an! t3 t! end
                end
            end
        end
        t e alias-next drop
        let s4 t4 in
            t s4 e ns-same-line? s4 t4 over - "only" s= and not if 0 ret end
            t4 t!
        end
        # (the line keeps its names)
        ns-skips@ 0 == if "ns-skips" grow-table ns-skips! end
        t e over - 10 index_of_byte dup 0 < if drop e else t + end
        ns-skips@ ns-nskip @ Range.[] dup s Range.start! swap Range.end!
        ns-nskip ns-nskip @ 1 + !
        pa pn ns-target-unit
        dup 0 == if 2drop 0 ret end
        "." ns-prefix-str
        nanames @ pa pn form-target
        let xa xn own theirs in
            begin
                t e alias-next drop
                let s5 t5 in
                    t s5 e ns-same-line? not if break end
                    t5 t!
                    s own s5 t5 over - aa an xa xn theirs form-only
                end
            again
        end
        1
    end
end

# The imports of the text (first on their lines) with `only`: their
# names (ns-only-line).
[*, start:ptr | end:ptr] -> [* | any?:int]
word ns-only-scan
    over 0
    let p e lo any in
        begin
            p e alias-next
            let s t nm in
                s e >= if
                    break
                end
                t p!
                nm and-if s t over - "import" s= end if
                    s lo ns-col nip if
                        s t e ns-only-line if 1 any! end
                    end
                end
            end
        again
        any
    end
end

global ns-chains    # the names with a prefix, by ns-chain-of (256 chains of AliasName, the first first)

# The chain of the names that start as the text does up to its first '.'
# (a name's, and a struct's that it is a word of).
[*, addr:ptr | n:int] -> [* | chain:ptr]
word ns-chain-of
    0
    let a n h in
        n for
            a u8@
            let c in
                c '.' == if break end
                h 31 * c + h!
            end
            1 a+!
        end
        h dup 8 shr bxor 255 band 8 * ns-chains @ +
    end
end
wrapping

# The name ends with @ and is one of anames' from that one on that is not made
# from another: a word NAME@ of the text's own, which a global's gives way to.
[*, a:ptr, n:int | from:int] -> [* | bool]
word ns-own-at?
    let a n from in
        a n + 1 - u8@ '@' != if 0 ret end
        nanames @ from - for i in
            from i + anames entry
            let e:AliasName in e.derived@ 0 == if e.name@ e.name_len@ a n s= if 1 ret end end end
        end
        0
    end
end

# The first bytes (128 to 255 as 0 to 127) of the names with a prefix, a
# bit each; the names in their chains.
[*] -> [*, lo:int | hi:int]
word ns-firsts
    ns-chains @ 0 == if 2048 halloc ns-chains! end
    ns-chains @ 2048 0 fill-bytes
    # (a private global's NAME@ where the text defines NAME@ in the open)
    nanames @ for i in
        i anames entry
        let e:AliasName in
            e.derived@ e.private@ 0 != and if e.name@ e.name_len@ 0 ns-own-at? if 0 e.prefix_len! end end
        end
    end
    0 0
    let lo hi in
        nanames @ for
            r@ 1 - anames entry
            let e:AliasName in
                e.prefix_len@ if
                    e.name@ u8@
                    let c in
                        c 64 band if hi 1 c 63 band shl bor hi! else lo 1 c 63 band shl bor lo! end
                    end
                    e.name@ e.name_len@ ns-chain-of
                    let h in h @ e.next! h e ! end
                end
            end
        end
        lo hi
    end
end

# The name's entry with a prefix (or a struct's whose words NAME.FIELD...
# it is), the first: 0 for none (lo and hi ns-firsts').
[*, addr:ptr, n:int, lo:int | hi:int] -> [* | entry:AliasName|0]
word ns-hit
    3 pick u8@
    let c in c 64 band if nip else drop end c 63 band shr 1 band end
    0 == if 2drop 0 ret end
    2dup ns-chain-of @
    let a n e:AliasName in
        while e 0 != do
            e.name@ e.name_len@
            let ea en in
                ea en a n s= if e ret end
                e.struct@ n en 1 + > and if
                    a en ea en s= a en + u8@ '.' == and if e ret end
                end
            end
            e.next@ e!
        end
        0
    end
end

# The first byte that is no blank of the line at is in (start: the text's).
[*, at:ptr | start:ptr] -> [* | p:ptr]
word ns-line-from
    let at start in
        at
        let p in
            while p start > and-if p 1 - u8@ '\n' != end do -1 p+! end
            while p at < and-if p u8@ 33 < end do 1 p+! end
            p
        end
    end
end

# The text has the other (2 bytes or more) on a line that starts with first.
[*, start:ptr, end:ptr, a:ptr, n:int, first:ptr | fn:int] -> [* | bool]
word ns-on-line?
    5 pick
    let start e a n f fn p in
        begin
            p e over - a n text-find dup 0 < if drop 0 ret end
            p +
            let at in
                at start ns-line-from
                let l in l fn + e <= if l fn f fn s= if 1 ret end end end
                # (each line once)
                at e over - '\n' index_of_byte dup 0 < if drop 0 ret end
                at + p!
            end
        again
    end
end

# The text may have an import ... only (the word is in many comments, and in
# compile-only).
[*, start:ptr | end:ptr] -> [* | bool]
word ns-only? "only" "import" ns-on-line? end

# ns-rename-file leaves the text as it is: no alias, no __ in it, no line
# that starts with private and no import ... only.
[*, start:ptr | end:ptr] -> [* | bool]
word ns-names-nothing?
    alias-len @ if 2drop 0 ret end
    let p e in
        p e over - "__" has-text? if 0 ret end
        p e "private" "private" ns-on-line? if 0 ret end
        p e ns-only? not
    end
end

# The file's text (file, alias) with its names' prefixes put in, written
# after it; as it is when it has none.
[*, start:ptr | end:ptr] -> [*, start:any | end:any]
word ns-rename-file
    let s e in
        ns-nskip 0 !
        s e ns-names-nothing? if nanames 0 ! s e ret end
        s e ns-only? form-all!
        s e ns-names
        file@ File.dev@ file@ File.ino@ file@ File.path@ file@ File.path_len@ ns-prefixes
        form-all @ and-if s e ns-only-scan end or
        if s e ns-rename-text else s e end
    end
end

# A `private` outside definitions: a block's start, alone on its line.
[*] -> [*]
word compile-private
    ns-popen @ if
        "[parser-control-mismatch] a private block inside a private block" fail-here
    end
    tok @ first-on-line? tok @ tok-len @ + src-end @ ns-alone? and not if
        "[parser-control-mismatch] 'private' opens a block alone on its line" fail-here
    end
    ns-popen tok @ ! ns-pfile file@ !
end

# The `end` at t is the one that closes the private block of the private
# at p: first on its line at or left of its column, and no line between
# starts with such an end.
[*, p:ptr | t:ptr] -> [* | bool]
word ns-end-ok?
    let p t in
        file@ File.start@
        let lo in
            p lo ns-col drop
            t lo ns-col
            let pc tc tf in
                tf 0 == tc pc > or if 0 ret end
                p
                let k in
                    while k t < do
                        k u8@ '\n' == if
                            k 1 +
                            let b in
                                while b t < and-if b u8@ is? [' ' | '\t'] end do 1 b+! end
                                b k 1 + - pc <= b 3 + t <= and if
                                    b 3 "end" s= b 3 + u8@ dup 33 < swap '#' == or and if 0 ret end
                                end
                            end
                        end
                        1 k+!
                    end
                end
                1
            end
        end
    end
end

# The `end` of the open private block.
[*] -> [*]
word compile-private-end
    ns-pfile @ file@ == and-if ns-popen @ tok @ ns-end-ok? end not if
        "[parser-control-mismatch] a private block's 'end' is the first 'end' that starts a line at or left of its 'private' (indent the definitions in it)" fail-here
    end
    ns-popen 0 !
end

# The file ended in a private block: an error at its private.
[*] -> [*]
word ns-eof-check
    ns-popen @ 0 == ns-pfile @ file@ != or if ret end
    1 file@ File.start@
    let ln q in
        while q ns-popen @ < do q u8@ '\n' == if 1 ln+! end 1 q+! end
        tok ns-popen @ ! tok-len 7 ! tok-line ln !
    end
    ns-popen 0 !
    # (published to compiler.error's handlers, as terminal)
    rec-f file@ ! rec-ln tok-line @ !
    dg-n @
    "unclosed private block at EOF" ct-str 1 "parser-control-unclosed" "parser_error" rec-terminal
    rec-f 0 !
    dg-n @
    dg-col tok-column ! dg-len tok-len @ ! dg-line tok-line @ ! dg-noctx 1 !
    "[parser-control-unclosed] unclosed private block at EOF" 0 0 file@ tok-line @ dg-error 2drop
    dg-first
end

# The name after an import's as.  Written before each name of the file, in
# its text: one no source can have (made by compile-time code) is refused.
[*] -> [*]
word alias-read
    token
    tok @ esc-place if
        ct-tb-n @
        let s in
            "[import-malformed] '" tb-append tok @ tok-len @ tb-append "' cannot be an import's name after as: it is no word" tb-append
            s tb-take str-text fail-tok
        end
    end
    alias tok @ ! alias-len tok-len @ !
end

# The text with the file's names as ALIAS.NAME,
# written after it.
[*, start:ptr | end:ptr] -> [*, start:any | end:any]
word alias-rename
    over over alias-names ns-alias-all ns-rename-text
end

# The name is the `*` of an effect ([* | x], [*, a | b] or [*]), not the
# word: one with a `[` before it and `]`, `,` or `|` after.
[*, addr:ptr | n:int] -> [* | bool]
word effect-star?
    let a n in
        n 1 == and-if a u8@ '*' == end not if 0 ret end
        a 1 -
        let p in
            while p u8@ is? [32 | 9] do -1 p+! end
            p u8@ '[' != if 0 ret end
        end
        a 1 +
        let p in
            while p u8@ is? [32 | 9] do 1 p+! end
            p u8@ is? [']' | ',' | '|']
        end
    end
end

# Where the token leaves the text: 0 in no struct, 1 in one, 2 after its
# `field`, 3 it is a field's name.
[*, addr:ptr, n:int | state:int] -> [* | state:int]
word ns-in-struct
    let a n k in
        k 2 == if 3 ret end
        a n "struct" s= a n "cstruct" s= or a n "cunion" s= or if 1 ret end
        k 0 == a n "end" s= or if 0 ret end
        a n "field" s= a n "cfield" s= or if 2 else 1 end
    end
end

# A local with the name of one of the text's own words.
struct HiddenName
    field name ptr
    field name_len int
    field at ptr            # where it is made
end

const SHADOWS 16
global ns-shadows:HiddenName  # the last of them, in a ring
global ns-nshadow   # how many there were

[*, addr:ptr | n:int] -> [* | bool]
word ns-binder?
    let a n in a n "let" s= a n "for" s= or a n "range" s= or a n "foreach" s= or end
end

# The token s to t stands where a `let` (`for`, `range`, `foreach`) names its
# locals: names alone between that word, on the same line, and an `in`.
[*, s:ptr, t:ptr, lo:ptr | e:ptr] -> [* | bool]
word ns-binding?
    let s t lo e in
        0
        begin
            s lo ns-word-before
            let a n in
                n 0 == or-if dup 16 >= end if drop 0 ret end
                a s over - '\n' index_of_byte 0 >= if drop 0 ret end
                a n ns-binder? if break end
                a n "in" s= a n "end" s= or if drop 0 ret end
                a s!
            end
            1 +
        again
        drop
        0
        begin
            t e alias-next
            let a b nm in
                nm 0 == or-if dup 16 >= end if drop 0 ret end
                a b over - "in" s= if break end
                a b over - ns-binder? if drop 0 ret end
                b t!
            end
            1 +
        again
        drop 1
    end
end

[*, addr:ptr | n:int] -> [*]
word ns-shadow-add
    ns-shadows@ 0 == if SHADOWS HiddenName.size * halloc ns-shadows! end
    let a n in
        ns-shadows@ ns-nshadow @ SHADOWS % HiddenName.[] let h:HiddenName in a h.name! n h.name_len! a h.at! end
        1 ns-nshadow+!
    end
end

# The block of a local made at is over before the word at s: a line between
# starts with an `end` or a definition no further in than its own line does.
[*, at:ptr, s:ptr | lo:ptr] -> [* | bool]
word ns-scope-over?
    let at s lo in
        at lo ns-line-from lo ns-col drop
        let col in
            begin
                at s over - '\n' index_of_byte dup 0 < if drop 0 ret end
                at + 1 + at!
                at
                while dup s < and-if dup u8@ is? [' ' | '\t'] end do 1 + end
                let q in
                    q s >= if 0 ret end
                    q at - col <= if
                        char-classes q s class-word-end q -
                        let n in
                            q n "end" s= or-if q u8@ '[' == q n alias-definer? or q n "inline" s= or end if 1 ret end
                        end
                    end
                end
            again
        end
    end
end

# The name at a is a local's of the text, not the word's.
[*, addr:ptr, n:int | lo:ptr] -> [* | bool]
word ns-shadowed?
    let a n lo in
        ns-nshadow @ SHADOWS min for i in
            ns-shadows@ i HiddenName.[]
            let h:HiddenName in
                h.name@ h.name_len@ a n s= and-if h.at@ a lo ns-scope-over? not end if 1 ret end
            end
        end
        0
    end
end

# The text with each name that has a prefix (anames') and its references
# (&NAME too, a struct's words NAME.FIELD...) after the prefix, written
# after it.  The name of a struct's field is none of them, nor what an :asm
# body has (a word is w_NAME there: `cmp` is the instruction).
[*, start:ptr | end:ptr] -> [*, start:any | end:any]
word ns-rename-text
    src-free @ ns-firsts 0
    2 pick 2 pick alias-stops-set
    0 0
    0 ns-nshadow!
    let p e out lo hi rec stops asm0 asm1 in
        p p
        let p0 in
        let last in
            begin
                rec 0 == if stops char-classes p e 0 alias-dull-end p! end
                p e alias-next
                let s t nm in
                    s e >= if
                        break
                    end
                    t p!
                    s asm0 > s asm1 < and if asm1 p! continue end
                    s u8@ ':' == if
                        s t over - ":asm" s= if
                            t e plain-asm-end asm1!
                            asm1 if t e over - '{' index_of_byte t + asm0! end
                        end
                    end
                    # (rec: 1 in a struct, 2 after its `field`)
                    nm and-if s t s - rec ns-in-struct dup rec! 3 != end and-if s ns-skip? not end if
                        s t over -
                        let a n in
                            # (a quotation's backticks and a pointer's & are
                            # not the name's)
                            while n 0 > and-if a u8@ '`' == end do 1 a+! -1 n+! end
                            while n 0 > and-if a n + 1 - u8@ '`' == end do -1 n+! end
                            n 1 > and-if a u8@ '&' == end if 1 a+! -1 n+! end
                            n 0 > if a n lo hi ns-hit else 0 end
                            dup if a n effect-star? if drop 0 end end
                            # (a local of the same name, and what is said of it)
                            dup 0 == and-if n 0 > end and-if a n ':' index_of_byte 0 > end if
                                a n ':' index_of_byte
                                let k in
                                    a k lo hi ns-hit if
                                        # (`global NAME:TYPE`: NAME is the one meant)
                                        s p0 ns-word-before "global" s= if drop k n! a n lo hi ns-hit
                                        elif s t p0 e ns-binding? if a k ns-shadow-add end
                                    end
                                end
                            end
                            dup if
                                s t p0 e ns-binding? if
                                    a n ns-shadow-add drop 0
                                elif ns-nshadow @ and-if a n p0 ns-shadowed? end if
                                    drop 0
                                end
                            end
                            dup if
                                let h:AliasName in
                                    # (>NAME's is after the >)
                                    h.derived@ dup if 1 - end
                                    let at in
                                        last a at + over - rt-append
                                        # (not in the file: its origins skip it)
                                        ains-tab@ 0 == if "ains-tab" grow-table ains-tab! end
                                        ains-tab@ ains-n @ Text.[] dup src-free @ Text.at! h.prefix_len@ Text.len!
                                        ains-n ains-n @ 1 + !
                                        h.prefix@ h.prefix_len@ src-append
                                        a at + n at - src-append
                                    end
                                    a n + last!
                                end
                            else
                                drop
                            end
                        end
                    end
                end
            again
            last e over - rt-append
        end
        end
        out src-free @
    end
end

# At src-free.
[*, addr:ptr | n:int] -> [*]
word src-append
    dup src-free @ + >r
    src-free @ swap copy-bytes
    src-free r> !
end

# The bytes put in the text at src-free.
[*, addr:ptr | n:int] -> [*]
word rt-insert
    ains-tab@ 0 == if "ains-tab" grow-table ains-tab! end
    ains-tab@ ains-n @ Text.[] dup src-free @ Text.at! over Text.len!
    ains-n ains-n @ 1 + !
    src-append
end

# The bytes of a text appended, and what is noted as put in there.
[*, addr:ptr | n:int] -> [*]
word rt-append
    ains-n @ 0 == if src-append ret end
    let a n in
        a ains-index
        let i in
            while i ains-at dup a u< not swap a n + u< and do
                # (those of the text itself come before the new ones)
                ains-tab@ i Text.[] Text.at@ a - src-free @ +
                ains-tab@ i Text.[] Text.len@
                ains-tab@ ains-n @ Text.[] dup rot Text.len! swap Text.at!
                ains-n ains-n @ 1 + !
                1 i+!
            end
        end
        a n src-append
    end
end
