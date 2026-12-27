# --check-overflow: the stdlib's signed arithmetic (+ - * neg abs inc dec
# shl sal +!) stops the program when its result does not fit in 64 bits:
#
#   error: integer overflow in word: f (FILE.sl:12): 9223372036854775807 + 1
#
# exit status 134.  The definitions are read, checked and run at compile
# time as always; then each call of one of these words in the ops of a word
# the program reaches is made a call of an inline :asm word of its own,
# __l2_ov_K_N: the operation, and a jump to L2OV_N when it overflows, whose
# code after the program's names the word, the line and the values.  A word
# marked `wrapping` keeps the words it calls (and the q( ... ) in it).

global opt-ov           # --check-overflow
global ov-in            # the inline word whose body is read in the caller (0: none)
global ov-n             # the sites made
global ov-tab           # the sites (OvSite)
global ov-cap
global ov-own           # by entry number, the definition a q( ... )'s word is written in

struct OvSite
    field word int          # the word checked (1 to 10, as ov-word)
    field entry Entry*      # the definition it is called in
    field place int         # as cfg-place's
end

#ov-word [* | entry:Entry] -> [* | k:int]
# Which of the words checked the entry is (0: none): the stdlib's.
word ov-word
    let e:Entry in
        e 0 == if 0 ret end
        e.flags@ 16 band 0 == if 0 ret end
        e.name@ e.name_len@
        match
            ["+"] => 1 ["-"] => 2 ["*"] => 3 ["neg"] => 4 ["abs"] => 5
            ["inc"] => 6 ["dec"] => 7 ["shl"] => 8 ["sal"] => 9 ["+!"] => 10
            [_] => 0
        end
        dup if e lw-rec Def.file@ file-stdlib? not if drop 0 end end
    end
end

#ov-wraps? [* | entry:Entry] -> [* | flag:flag]
# The definition is marked `wrapping`, or is a quotation in one that is.
word ov-wraps?
    begin
        dup 0 == if drop 0 ret end
        # (the modifier's flag)
        dup Entry.flags@ 0x2000000000000 band if drop 1 ret end
        ov-outer
    again
end

#ov-outer [* | entry:Entry] -> [* | entry':Entry]
# The definition the q( ... )'s word is written in (0: no such word).
word ov-outer
    ov-own @ 0 == if drop 0 ret end
    entry-no 8 * ov-own @ + @
end

#ov-owners [*] -> [*]
# ov-own, from the calls of the quotations' blocks (NAME_qb).
word ov-owners
    ov-own nwords @ 8 * zero-pages !
    ncalls @ 0
    let n i in
        while i n < do
            cl-tab i CallSite.[]
            let c:CallSite in
                c.name@ c.name_len@
                let a len in
                    len 3 > if a len + 3 - 3 "_qb" s= else 0 end if
                        a len 3 - find-name
                        c.by@ -2 band as Entry
                        let w outer in
                            w 0 != w outer != and if
                                w entry-no 8 * ov-own @ +
                                dup @ 0 == if outer ! else drop end
                            end
                        end
                    end
                end
            end
            i 1 + i!
        end
    end
end

#ov-place [*] -> [* | place]
# An op's place (cfg-place), for an expansion's the line of its call: that
# of the first text under it which is a file's (the options that read the
# places too keep theirs).  (ct-program-call-lines' places are these.)
word ov-place
    cfg-at @ opt-cov @ or opt-annot @ 3 band or opt-pgo @ or if cfg-place ret end
    tok @ addr-file if cfg-place ret end
    mdepth @ 0x7fffffffffff band as InputFrame
    let m:InputFrame in
        while m do
            m.cur@ addr-file
            let f in
                f if m.line@ 47 shl f bor ret end
            end
            m.depth@ 0x7fffffffffff band as InputFrame m!
        end
    end
    cfg-place
end

#ov-site [*, k:int, entry:Entry | place] -> [* | n:int]
# A site's number.
word ov-site
    ov-n @ ov-cap @ >= if
        ov-cap @ 2 * 256 max
        let c in
            ov-tab ov-tab @ dup if c OvSite.size * hrealloc else drop c OvSite.size * halloc end !
            ov-cap c !
        end
    end
    ov-tab @ ov-n @ OvSite.[]
    let k e pl s:OvSite in
        k s.word! e s.entry! pl s.place!
    end
    ov-n @ ov-n over 1 + !
end

#ov-body [* | k:int] -> [*, addr:ptr | n:int]
# The checked word's declaration and body, its label numbered 0: the values stay in rax and rcx, which the report reads.
word ov-body
    match
        [1] => "[*, a:rax | b:rcx] -> [* | r:rdx] {\n    mov rdx, rax\n    add rdx, rcx\n    jo L2OV_0000000\n}"
        [2] => "[*, a:rax | b:rcx] -> [* | r:rdx] {\n    mov rdx, rax\n    sub rdx, rcx\n    jo L2OV_0000000\n}"
        [3] => "[*, a:rax | b:rcx] -> [* | r:rdx] {\n    mov rdx, rax\n    imul rdx, rcx\n    jo L2OV_0000000\n}"
        [4] => "[* | a:rax] -> [* | r:rdx] {\n    mov rdx, rax\n    neg rdx\n    jo L2OV_0000000\n}"
        [5] => "[* | a:rax] -> [* | r:rdx] {\n    mov rdx, rax\n    neg rdx\n    jo L2OV_0000000\n    cmovs rdx, rax\n}"
        [6] => "[* | a:rax] -> [* | r:rdx] {\n    mov rdx, rax\n    add rdx, 1\n    jo L2OV_0000000\n}"
        [7] => "[* | a:rax] -> [* | r:rdx] {\n    mov rdx, rax\n    sub rdx, 1\n    jo L2OV_0000000\n}"
        # (the value back from the result by one of the right shifts: no bit
        # but copies of the sign, or zeros, went out)
        [8 | 9] => "[*, a:rax | b:rcx] -> [* | r:rdx] {\n    cmp rcx, 63\n    ja L2OV_0000000\n    mov rdx, rax\n    shl rdx, cl\n    mov rsi, rdx\n    sar rsi, cl\n    mov rdi, rdx\n    shr rdi, cl\n    cmp rsi, rax\n    cmove rdi, rax\n    cmp rdi, rax\n    jne L2OV_0000000\n}"
        [_] => "[*, p:rdi | b:rcx] -> [*] {\n    mov rax, [rdi]\n    mov rdx, rax\n    add rdx, rcx\n    jo L2OV_0000000\n    mov [rdi], rdx\n}"
    end
end

#ov-shown [* | k:int] -> [*, addr:ptr | n:int]
# How the report shows it: @ the first value, $ the second.
word ov-shown
    match
        [1 | 10] => "@ + $" [2] => "@ - $" [3] => "@ * $" [4] => "@ neg" [5] => "@ abs"
        [6] => "@ inc" [7] => "@ dec" [8] => "@ $ shl" [_] => "@ $ sal"
    end
end

#ov-protos [*] -> [*]
# The words __l2_ov_K, read at the end: the sites' are copies of them.
word ov-protos
    10 for
        11 r@ -
        ct-tb-n @
        let k s in
            "inline :asm __l2_ov_" tb-append k tb-dec " " tb-append k ov-body tb-append " ;" tb-append
            s tb-take str-text tail-add
        end
    end
    compile-tail
end

#ov-number [*, addr:ptr | n:int] -> [*]
# A site's number written at addr, 7 digits.
word ov-number
    let a n in
        7 for
            a r@ + 1 - n 10 % '0' + u8!
            n 10 / n!
        end
    end
end

#ov-text [*, addr:ptr, len:int | n:int] -> [* | str]
# A copy of the text, its labels site n's.
word ov-text
    let a len n in
        len 16 + halloc
        let t in
            t len !
            t 8 + a len memmove
            t 8 + len + 0 u8!
            0
            let i in
                while i 12 + len <= do
                    t 8 + i + @ 0xffffffffff band 0x5f564f324c == if t 13 + i + n ov-number i 11 + i! end
                    i 1 + i!
                end
            end
            t
        end
    end
end

#ov-define [*, k:int | n:int] -> [*, addr:ptr | len:int]
# Site n's word, a copy of __l2_ov_K: its name.
word ov-define
    let k n in
        ct-tb-n @
        let s in "__l2_ov_" tb-append k tb-dec s tb-take str-text find-name end
        ct-tb-n @
        let s in "__l2_ov_" tb-append k tb-dec "_" tb-append n tb-dec s tb-take str-text rc-name end
        tok @ tok-len @
        let p:Entry a len ot otn in
            tok a ! tok-len len !
            add-word
            tok ot ! tok-len otn !
            let e:Entry in
                # (its body to copy, kind, seen, flags, :asm text)
                p.asm@ if p.asm@ p.asm_len@ n ov-text 8 + e.asm! p.asm_len@ e.asm_len! end
                p.kind@ e.kind! p.body@ e.body! p.body_n@ e.body_n! p.body_x@ e.body_x!
                1 e.seen! p.ct@ e.ct! p.flags@ e.flags!
                p.asmtext@ str-text n ov-text e.asmtext!
                p ad-rec
                let r in
                    AsmDecl.size halloc
                    let q:AsmDecl in
                        q r AsmDecl.size memmove
                        q.mid@ str-text n ov-text q.mid!
                        0 q.ra!
                        e q ad-set
                    end
                end
            end
            a len
        end
    end
end

#ov-op [*, entry:Entry, i:int | op:CodeOp] -> [*]
# Op i of the definition: a call of a word checked made one of its site's.
word ov-op
    dup rc-callee ov-word
    let e i o:CodeOp k in
        k 0 == if ret end
        k e e rc-dl-slot @ dup if i 8 * + @ end ov-site
        let n in
            k n ov-define
            let a len in a o.x! len o.y! 0 o.z! end
        end
    end
end

#ov-apply [*] -> [*]
# The calls checked, in the words the program reaches.
word ov-apply
    opt-ov @ not rc-off @ or if ret end
    ov-protos
    mark-reached
    ov-owners
    nwords @ 0
    let top i in
        while i top < do
            dict i Entry.[]
            let e:Entry in
                e rc-rec dup CodeOps.at@ swap CodeOps.count@
                let p n in
                    n 0 != if opt-lib @ if 1 else reached i + u8@ end else 0 end
                    e.flags@ 16 band 0 == and
                    if e ov-wraps? not else 0 end if
                        0
                        let j in
                            while j n < do
                                p j CodeOp.[] dup CodeOp.kind@ 7 == if e j rot ov-op else drop end
                                j 1 + j!
                            end
                        end
                    end
                end
            end
            i 1 + i!
        end
    end
end

#ov-jump? [*, start:ptr | end:ptr] -> [* | flag:flag]
# The line of :asm text jumps to a site's report.
word ov-jump? over - "L2OV_" has-text? end

#ov-put-report [* | n:int] -> [*]
# Site n's report: the routine called, and what it says (1 and 2: the
# first and the second value).
word ov-put-report
    ov-tab @ over OvSite.[]
    let n s:OvSite in
        "L2OV_0000000:\n" n ov-text str-text type
        "    call __l2_ov_fail" say
        ct-tb-n @
        let t in
            # (a quotation's: the word it is written in)
            s.entry@ while dup ov-outer dup do nip end drop
            dup Entry.name@ swap Entry.name_len@ tb-append
            s.place@
            let pl in
                pl 0x7fffffffffff band as File dup 4096 > if
                    " (" tb-append dup File.path@ swap File.path_len@ tb-append ":" tb-append pl 47 shr tb-dec ")" tb-append
                else drop end
            end
            ": " tb-append
            s.word@ ov-shown
            let a len in
                0
                let i in
                    while i len < do
                        a i + u8@ dup '@' == if drop 1 elif dup '$' == if drop 2 end tb-byte
                        i 1 + i!
                    end
                end
            end
            10 tb-byte
            ct-tb t + ct-tb-n @ t - put-db-bytes
            ct-tb-n t !
        end
    end
end

#ov-reports [*] -> [*]
# The reports of the sites the program's text jumps to, and the routine.
word ov-reports
    ov-n @ 0 == if ret end
    ov-n @ 1 + halloc
    dup ov-n @ 1 + 0 fill-bytes
    on @ obuf @
    let seen len a in
        a len + len!
        while a 6 + len < do
            # (the bytes of L2OV_, read as one)
            a @ 0xffffffffff band 0x5f564f324c == if
                a 5 + a!
                0
                while a u8@ dup '0' >= swap '9' <= and do 10 * a u8@ '0' - + a 1 + a! end
                dup ov-n @ < if seen + 1 u8! else drop end
            else
                a 1 + a!
            end
        end
        0
        let i in
            while i ov-n @ < do
                seen i + u8@ if i ov-put-report end
                i 1 + i!
            end
        end
        seen hfree
    end
    "__l2_ov_fail:\n    pop r13\n    mov r14, rax\n    mov r15, rcx\n    lea rbx, [rel __l2_ov_msg]\n    sub rsp, 1024\n    mov rdi, rsp\n.next:\n    lea rax, [rsp + 960]\n    cmp rdi, rax\n    jb .room\n    call .flush\n.room:\n    mov al, [rbx]\n    inc rbx\n    cmp al, 2\n    jbe .value\n    mov [rdi], al\n    inc rdi\n    cmp al, 10\n    jne .next\n    call .flush\n    mov eax, 231\n    mov edi, 134\n    syscall\n.value:\n    cmp al, 1\n    ja .second\n    je .first\n    mov rbx, r13\n    jmp .next\n.first:\n    mov rax, r14\n    jmp .number\n.second:\n    mov rax, r15\n.number:\n    test rax, rax\n    jns .positive\n    mov byte [rdi], 45\n    inc rdi\n    neg rax\n.positive:\n    mov r10d, 10\n    xor ecx, ecx\n.divide:\n    xor edx, edx\n    div r10\n    add edx, 48\n    push rdx\n    inc ecx\n    test rax, rax\n    jnz .divide\n.digits:\n    pop rdx\n    mov [rdi], dl\n    inc rdi\n    dec ecx\n    jnz .digits\n    jmp .next\n.flush:\n    lea rsi, [rsp + 8]\n    mov rdx, rdi\n    sub rdx, rsi\n    mov edi, 2\n    mov eax, 1\n    syscall\n    lea rdi, [rsp + 8]\n    ret\n__l2_ov_msg:\n" type
    ct-tb-n @
    let t in
        "error: integer overflow in word: " tb-append 0 tb-byte
        ct-tb t + ct-tb-n @ t - put-db-bytes
        ct-tb-n t !
    end
end
