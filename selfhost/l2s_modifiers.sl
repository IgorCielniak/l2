# Of l2s.sl, the compiler, which imports this file in its place: the operands of :asm
# words, user-defined modifiers.

# ---- :asm words that declare their operands --------------------------------
#
# `[*, a:REG | b:REG] -> [* | c:REG]` above `:asm NAME { BODY } ;` names the
# register each value is in: the compiler writes the loads from the data stack
# before the body and the stores after it.  The inputs are read top first from their cells, and those the word
# drops popped: one as soon as it is read (`mov REG, [r12]`, `add r12, 8`),
# more after all the loads (`add r12, 16`); then the body; a word that leaves
# more than it takes moves r12 down after the body; then the outputs are
# stored, top first, but for one that is an input left in its own cell (its
# name alone).  A record per word (ad-tab): the inputs and the
# outputs top first, each a name and a register (-1: none; 0-15 the general
# ones as x86 numbers them, 16-31 xmm0-15), a general register for each xmm
# one in the code -O3 reads (the SSA form keeps values in general registers),
# and the texts -O3 needs (AsmDecl).

[*] -> [* | p:ptr:rax]
inline :asm ad-tab { lea rax, [rel l2s_vars + 0x4a90] } ;        # the records (AsmDecl, by entry, 0: none)
[*] -> [* | p:ptr:rax]
inline :asm ad-cap { lea rax, [rel l2s_vars + 0x4a98] } ;        # ad-tab's entries
[*] -> [* | p:ptr:rax]
inline :asm ad-cur { lea rax, [rel l2s_vars + 0x4aa0] } ;        # the record of the :asm word being read (0: none)

[*] -> [* | int]
inline word ad-max 16 end

# The entry's record (0: it declares no operands).
[* | entry:Entry] -> [* | rec:AsmDecl]
word ad-rec
    dict - Entry.size /
    dup 0 < over ad-cap @ >= or ad-tab @ 0 == or if drop 0 ret end
    ad-tab @ swap 8 * + @
end

[*, entry:Entry | rec:AsmDecl] -> [*]
word ad-set
    let e r in
        e dict - Entry.size /
        let i in
            i ad-cap @ >= if
                i 1024 + ad-cap @ 2 * max
                let c in
                    ad-tab @ if ad-tab @ c 8 * hrealloc else c 8 * halloc end ad-tab swap !
                    ad-tab @ ad-cap @ 8 * + c ad-cap @ - 8 * 0 fill-bytes
                    ad-cap c !
                end
            end
            ad-tab @ i 8 * + r !
        end
    end
end

# A register's number (above): -1 none, -2 one the compiler keeps (rsp,
# rbp, r12, r13).
[*, addr:ptr | n:int] -> [* | reg:int]
word ad-reg
    let a n in
        n is? [4..5] and-if a 3 "xmm" s= end if
            a 3 + n 3 - ad-num
            let v ok in
                ok v 16 < and if v 16 + ret end
            end
            -1 ret
        end
        a n
        match
            ["rax"] => 0 ["rcx"] => 1 ["rdx"] => 2 ["rbx"] => 3 ["rsi"] => 6 ["rdi"] => 7
            ["r8"] => 8 ["r9"] => 9 ["r10"] => 10 ["r11"] => 11 ["r14"] => 14 ["r15"] => 15
            ["rsp"] => -2 ["rbp"] => -2 ["r12"] => -2 ["r13"] => -2
            [_] => -1
        end
    end
end

# A decimal number, all of the text.
[*, addr:ptr | n:int] -> [*, value:int | ok:bool]
word ad-num
    let a n in
        0 0
        let v i in
            n 0 == n 2 > or if 0 0 ret end
            while i n < do
                a i + u8@ dup '0' < swap '9' > or if 0 0 ret end
                v 10 * a i + u8@ '0' - + v!
                1 i+!
            end
            n 2 == a u8@ '0' == and if 0 0 ret end
            v 1
        end
    end
end

[* | reg:int] -> [*, addr:ptr | n:int]
word ad-name
    dup 16 >= if
        16 - "xmm0xmm1xmm2xmm3xmm4xmm5xmm6xmm7xmm8xmm9" drop
        over 10 < if swap 4 * + 4 ret end
        drop 10 - "xmm10xmm11xmm12xmm13xmm14xmm15" drop swap 5 * + 5 ret
    end
    dup 8 >= if
        8 - "r8 r9 r10r11r12r13r14r15" drop swap 3 * + dup 2 + u8@ ' ' == if 2 else 3 end ret
    end
    "raxrcxrdxrbxrsprbprsirdi" drop swap 3 * + 3
end

# Past white space (newlines too) in the text read.
[*] -> [*]
word ad-blanks
    while more and-if peek 33 < end do adv end
end

# An error at a place in the declaration.
[*, msg-rec:StrRec, at:ptr, len:int | line:int] -> [*]
word ad-fail
    let m a l ln in
        tok a ! tok-len l 1 max ! tok-line ln !
        m str-text fail-here
    end
end noreturn

# "operand 'x' of :asm NAME" (to ct-tb).
[*, rec:AsmDecl | name-item:OperandIn] -> [*]
word ad-what
    let r it:OperandIn in
        "operand '" tb-append it.name@ it.name_len@ tb-append "' of ':asm " tb-append
        asm-nt AsmName.name@ asm-nt AsmName.name_len@ tb-append "'" tb-append
    end
end

# A name written as a register is (eax, r8d, xmm20, ymm1, ...): never a kind.
[*, addr:ptr | n:int] -> [* | bool]
word ad-reg-like?
    let a n in
        a n ad-reg -1 != if 1 ret end
        0
        let g in
            while g 16 < do
                a n g ad-is-reg? if 1 ret end
                1 g+!
            end
        end
        a n + 1 - u8@ is? ['0'..'9']
        n 1 > n 3 <= and a u8@ 'r' == and n 3 > n 5 <= and and-if a 1 + 2 "mm" s= end or and
    end
end

# The kind of an operand (what follows its name) kept in the item: KIND:REG,
# or KIND alone; the register's text ("" for none, ":" for nothing after a :).
[*, addr:ptr, n:int, item:OperandIn | out:bool] -> [*, addr:ptr | n:int]
word ad-kind
    let a n it o in
        a n + 1 - u8@ ':' == if a n + 1 - 1 ret end
        n
        while dup 0 > and-if dup a + 1 - u8@ ':' != end do 1 - end
        let k in
            k 0 == if
                # (one part: a register, or a kind)
                a n ad-reg-like? if a n ret end
                n 1 + k!
            end
            o if it as OperandOut a OperandOut.kind! it as OperandOut k 1 - OperandOut.kind_len!
            else it a OperandIn.kind! it k 1 - OperandIn.kind_len! end
            a k + n k - 0 max
        end
    end
end

# The operand is a vector: its register an xmm one and its kind one of two
# cells, both of them in it (the one on top the low half).
[*, item:OperandIn | out:bool] -> [* | bool]
word ad-vector?
    let it:OperandIn o in
        it.reg@ 16 < if 0 ret end
        o if it as OperandOut OperandOut.kind@ it as OperandOut OperandOut.kind_len@ else it.kind@ it.kind_len@ end
        let a n in
            n 0 <= if 0 ret end
            kd-init
            a n file @ kd-resolve dup 0 < if drop 0 ret end
            kd-cells 2 ==
        end
    end
end

# One side of the declaration, from after its [ to past its ]: the items
# (name:KIND:REG, the kind or the register or both left out: name:X is a
# register when X names one, else a kind), in the text's order.
[*, rec:AsmDecl | out:bool] -> [*]
word ad-side
    let r:AsmDecl o in
        0 1
        let cnt first in
            begin
                ad-blanks
                more not if
                    ct-tb-n @
                    let s in
                        "[parser-asm-invalid] the declaration of ':asm " tb-append asm-nt AsmName.name@ asm-nt AsmName.name_len@ tb-append
                        "' has no ']'" tb-append
                        s tb-take cur @ 1 lineno @ ad-fail
                    end
                end
                peek ']' == if adv break end
                # (whose memory it is comes before the name: -W memory reads that)
                src-end @ cur @ - 4 > and-if cur @ 4 "own " s= cur @ 4 "tmp " s= or end if adv adv adv adv ad-blanks end
                cur @ lineno @
                let ia il in
                    0 let open in
                        # (the blanks of `Map(k v)` are in the item)
                        while more and-if open 0 > or-if peek 32 > peek ',' != and peek '|' != and peek ']' != and end end do
                            peek '(' == if 1 open+! elif peek ')' == if -1 open+! end
                            adv
                        end
                    end
                    cur @ ia -
                    let ilen in
                        ilen 0 == if
                            ct-tb-n @
                            let s in
                                "[parser-asm-invalid] expected an operand in the declaration of ':asm " tb-append
                                asm-nt AsmName.name@ asm-nt AsmName.name_len@ tb-append "', got '" tb-append peek tb-byte "'" tb-append
                                s tb-take ia 1 il ad-fail
                            end
                        end
                        ia ilen "*" s= if
                            first not if
                                "[parser-asm-invalid] '*' (the cells below the operands) comes first in a side of the declaration" ct-str
                                ia ilen il ad-fail
                            end
                        elif ia ilen "..." has-text? if
                            "[parser-asm-invalid] a declaration of operands has no '...': each operand is a cell" ct-str
                            ia ilen il ad-fail
                        else
                            cnt ad-max >= if
                                ct-tb-n @
                                let s in
                                    "[parser-asm-operand-count] ':asm " tb-append asm-nt AsmName.name@ asm-nt AsmName.name_len@ tb-append
                                    "' declares more than 16 " tb-append o if "outputs" else "inputs" end tb-append
                                    s tb-take ia ilen il ad-fail
                                end
                            end
                            o if cnt r ad-out OperandOut.size else cnt r ad-in OperandIn.size end 0 fill-bytes
                            o if cnt r ad-out else cnt r ad-in end
                            let it:OperandIn in
                                0
                                let c in
                                    while c ilen < and-if ia c + u8@ ':' != end do 1 c+! end
                                    ia it.name! c it.name_len! -1 it.reg! -1 it.gen!
                                    o if it as OperandOut -1 OperandOut.cell! it as OperandOut -1 OperandOut.input! end
                                    c 0 == if
                                        ct-tb-n @
                                        let s in
                                            "[parser-asm-invalid] an operand of ':asm " tb-append asm-nt AsmName.name@ asm-nt AsmName.name_len@ tb-append
                                            "' has no name: write NAME:REG" tb-append
                                            s tb-take ia ilen il ad-fail
                                        end
                                    end
                                    c ilen < if
                                        ia c + 1 + ilen c - 1 -
                                        it o ad-kind
                                        2dup ad-reg
                                        let ra rn g in
                                            rn 0 != g 0 < and if
                                                ct-tb-n @
                                                let s in
                                                    g -2 == if
                                                        "[parser-asm-operand-register] register '" tb-append ra rn tb-append "' of " tb-append
                                                        r it ad-what
                                                        " is the compiler's (rsp the native stack, rbp the frames of let, r12 the data stack, r13 the return stack)" tb-append
                                                    else
                                                        "[parser-asm-operand-register] unknown register '" tb-append ra rn tb-append "' for " tb-append
                                                        r it ad-what
                                                        " (an operand is NAME:TYPE:REG, the type or the register left out)" tb-append
                                                    end
                                                    s tb-take
                                                end
                                                "an operand's register is one of rax rbx rcx rdx rsi rdi r8 r9 r10 r11 r14 r15 xmm0-xmm15" help+
                                                ra rn il ad-fail
                                            end
                                            rn 0 == if -1 g! end
                                            g it.reg! g it.gen!
                                            g 16 >= if r.flags@ 1 bor r.flags! end
                                            # (a vector: its high cell, then the low one)
                                            it o ad-vector? if
                                                r.flags@ 16 bor r.flags!
                                                cnt 1 + ad-max >= if
                                                    "[parser-asm-operand-count] an :asm word declares at most 16 cells on a side" ct-str
                                                    ia ilen il ad-fail
                                                end
                                                o if cnt 1 + r ad-out else cnt 1 + r ad-in end
                                                let lo:OperandIn in
                                                    it lo o if OperandOut.size else OperandIn.size end copy-bytes
                                                    1 lo.half! 2 it.half! -1 it.reg! -1 it.gen!
                                                end
                                                1 cnt+!
                                            end
                                        end
                                    end
                                end
                            end
                            1 cnt+!
                        end
                        0 first!
                    end
                end
                ad-blanks
                more and-if peek ',' == peek '|' == or end if adv end
            again
            cnt o if r.nouts! else r.nins! end
        end
    end
end

# A side's items top first.
[*, rec:AsmDecl | out:bool] -> [*]
word ad-reverse
    let r:AsmDecl o in
        o if r.nouts@ OperandOut.size else r.nins@ OperandIn.size end
        let n sz in
            0
            let i in
                while i n 2 / < do
                    o if i r ad-out n 1 - i - r ad-out else i r ad-in n 1 - i - r ad-in end
                    let x y in
                        sz 8 / for
                            x r@ 1 - 8 * + y r@ 1 - 8 * +
                            let p q in p @ q @ p swap ! q swap ! end
                        end
                    end
                    1 i+!
                end
            end
        end
    end
end

# The input of that name (-1: none).
[*, rec:AsmDecl, addr:ptr | n:int] -> [* | k:int]
word ad-input
    let r:AsmDecl a n in
        0
        let k in
            while k r.nins@ < do
                k r ad-in
                let it:OperandIn in it.name@ it.name_len@ a n s= it.half@ 0 == and if k ret end end
                1 k+!
            end
        end
        -1
    end
end

# Two operands in one register: an error (an output's record starts as an
# input's).
[*, rec:AsmDecl, a:ptr, b:ptr | what:StrRec] -> [*]
word ad-clash
    let r a:OperandIn b:OperandIn w in
        ct-tb-n @
        let s in
            "[parser-asm-operand-clash] " tb-append w str-text tb-append " '" tb-append a.name@ a.name_len@ tb-append
            "' and '" tb-append b.name@ b.name_len@ tb-append "' of ':asm " tb-append asm-nt AsmName.name@ asm-nt AsmName.name_len@ tb-append
            "' are both in " tb-append b.reg@ ad-name tb-append
            s tb-take
        end
        "give each its own register (an output that is an input's value unchanged is written by its name alone)" help+
        b.name@ b.name_len@ tok-line @ ad-fail
    end
end

# The declaration made whole: each output's register and where its value
# comes from; the clashes and the outputs without a register errors.
[* | rec:AsmDecl] -> [*]
word ad-check
    let r:AsmDecl in
        r.nins@ r.nouts@ -
        let d in
            r.nins@ for
                r.nins@ r@ -
                let k in
                    k for
                        k r@ - r ad-in k r ad-in
                        let a:OperandIn b:OperandIn in
                            a.name@ a.name_len@ b.name@ b.name_len@ s= a.half@ 1 == b.half@ 2 == and not and if
                                ct-tb-n @
                                let s in
                                    "[parser-asm-operand-clash] two inputs of ':asm " tb-append asm-nt AsmName.name@ asm-nt AsmName.name_len@ tb-append
                                    "' are named '" tb-append b.name@ b.name_len@ tb-append "'" tb-append
                                    s tb-take
                                end
                                b.name@ b.name_len@ tok-line @ ad-fail
                            end
                            a.reg@ 0 >= a.reg@ b.reg@ == and if r a b "inputs" ct-str ad-clash end
                        end
                    end
                end
            end
            r.nouts@ for
                r.nouts@ r@ -
                let j in
                    j r ad-out
                    let it:OperandOut in
                        r it.name@ it.name_len@ ad-input
                        let k in
                            k 0 >= if
                                k r ad-in
                                let ik:OperandIn in
                                    it.reg@ 0 < if
                                        k it.input!
                                        ik.reg@ it.reg! ik.gen@ it.gen!
                                        k d - j == if k it.cell! end
                                    end
                                end
                            end
                            it.reg@ 0 < it.cell@ 0 < and it.half@ 2 != and if
                                ct-tb-n @
                                let s in
                                    "[parser-asm-operand-register] output '" tb-append it.name@ it.name_len@ tb-append
                                    "' of ':asm " tb-append asm-nt AsmName.name@ asm-nt AsmName.name_len@ tb-append "' has no register" tb-append
                                    k 0 >= if ": its input has none, and it is not left in that input's cell" tb-append end
                                    it.kind_len@ if
                                        " ('" tb-append it.kind@ it.kind_len@ tb-append "' is not a register: it is read as its kind)" tb-append
                                    end
                                    s tb-take
                                end
                                "write NAME:REG (an input's value left in its cell is written by the input's name alone)" help+
                                it.name@ it.name_len@ tok-line @ ad-fail
                            end
                        end
                    end
                end
            end
            # (two values stored from one register)
            r.nouts@ for
                r.nouts@ r@ -
                let j in
                    j for
                        j r@ - r ad-out j r ad-out
                        let a:OperandOut b:OperandOut in
                            a.cell@ 0 < b.cell@ 0 < and a.reg@ b.reg@ == and
                            a.name@ a.name_len@ b.name@ b.name_len@ s= not and if r a b "outputs" ct-str ad-clash end
                        end
                    end
                end
            end
        end
    end
end

global ad-scr       # the declaration being read: its record, with room for the most operands

# A record of no operand yet, with room for ad-max of each side.
[*] -> [* | rec:AsmDecl]
word ad-scratch
    ad-scr @ 0 == if AsmDecl.size OperandIn.size OperandOut.size + ad-max * + halloc ad-scr! end
    ad-scr @ AsmDecl.size 0 fill-bytes
    ad-scr @
    let r:AsmDecl in
        r AsmDecl.size + r.ins!
        r.ins@ ad-max OperandIn.[] as OperandOut r.outs!
        r
    end
end

# The scratch record's copy, as long as its operands are.
[* | rec:AsmDecl] -> [* | rec:AsmDecl]
word ad-kept
    let r:AsmDecl in
        r.nins@ OperandIn.size * r.nouts@ OperandOut.size *
        let ni no in
            AsmDecl.size ni + no + ct-alloc
            let q:AsmDecl in
                r q AsmDecl.size copy-bytes
                q AsmDecl.size + q.ins!
                q.ins@ ni + q.outs!
                r.ins@ q.ins@ ni copy-bytes
                r.outs@ q.outs@ no copy-bytes
                q
            end
        end
    end
end

# The declaration of an :asm word, from after its [ (the reader past it):
# its record, ad-cur.
[*] -> [*]
word asm-decl-read
    ad-scratch
    cur @ 1 -
    let r:AsmDecl st in
        -1 r.wrat!
        r 0 ad-side
        ad-blanks
        more and-if src-end @ cur @ - 2 >= and-if cur @ 2 "->" s= end end not if
            "[parser-asm-invalid] expected '->' and the outputs after the inputs of the declaration" ct-str cur @ 1 lineno @ ad-fail
        end
        adv adv ad-blanks
        more and-if peek '[' == end not if
            "[parser-asm-invalid] expected '[' after '->' in the declaration" ct-str cur @ 1 lineno @ ad-fail
        end
        adv
        r 1 ad-side
        # (a return stack's effect after it, R: [...] -> [...] or R: ?, is
        # the effect's)
        cur @ lineno @
        let sc sl in
            ad-blanks
            src-end @ cur @ - 2 >= and-if cur @ 2 "R:" s= end if
                adv adv ad-blanks
                more and-if peek '?' == end if
                    adv
                else
                    2 for
                        while more and-if peek ']' != end do adv end
                        more if adv end
                    end
                end
            else
                cur sc ! lineno sl !
            end
        end
        cur @ lineno @
        let sc sl in
            ad-blanks
            src-end @ cur @ - 2 >= and-if cur @ 2 "||" s= end if
                "[parser-asm-invalid] a declaration of operands has one set of outputs (no '||')" ct-str cur @ 2 lineno @ ad-fail
            end
            cur sc ! lineno sl !
        end
        st cur @ st - ct-str r.decl!
        r 0 ad-reverse r 1 ad-reverse
        r ad-check
        r ad-kept ad-cur swap !
    end
end

# A number in decimal, to the pool (n >= 0).
[* | n:int] -> [*]
word ad-pdec
    dup 9 > if dup 10 / ad-pdec end
    10 % '0' + pool-byte
end

# [r12] or [r12 + off], to the pool.
[* | off:int] -> [*]
word ad-cell
    "[r12" pool-append
    dup 0 > if " + " pool-append dup ad-pdec end drop
    "]" pool-append
end

# A line to the pool: reg loaded from the cell at r12 + off (store: stored
# to it; half 1: from that cell and the one above it).
[*, reg:int, off:int, half:int | store:bool] -> [*]
word ad-move
    let g off half st in
        "    " pool-append
        half if "movups " elif g 16 >= if "movq " else "mov " end pool-append
        st if
            off ad-cell ", " pool-append g ad-name pool-append
        else
            g ad-name pool-append ", " pool-append off ad-cell
        end
        '\n' pool-byte
    end
end

# add r12, n (n > 0) or sub r12, -n (n < 0), a line to the pool.
[* | n:int] -> [*]
word ad-r12
    dup 0 > if "    add r12, " else "    sub r12, " end pool-append
    dup 0 < if neg end ad-pdec '\n' pool-byte
end

# A body's line without its comment and the space around it.
[*, start:ptr | end:ptr] -> [*, start:ptr | end:ptr]
word ad-code-line
    let s e in
        s
        while dup e < and-if dup u8@ ';' != end do 1 + end
        s swap trim-span
    end
end

# The line at p: where the next starts, and its code (ad-code-line).
[*, p:ptr | e:ptr] -> [*, next:ptr, start:ptr | end:ptr]
word ad-line-at
    let p e in
        p e line-end
        let q in
            q 1 + e min p q ad-code-line
        end
    end
end

# The text has that one in it.
[*, start:ptr, end:ptr, addr:ptr | n:int] -> [* | bool]
word ad-has?
    let s e a n in
        s e s - a n has-text?
    end
end

# The body may be copied where the word is called, its operands in their
# registers (-O3): no label, jump, ret, call or loop, nothing of the stacks'
# or the frames' registers (rsp, r12, r13, rbp), at most 8 lines.
[*, addr:ptr | n:int] -> [* | bool]
word ad-body-ok?
    let a n in
        a n + a 0
        let e p count in
            while p e < do
                p e ad-line-at
                let nx s t in
                    t s > if
                        t 1 - u8@ ':' == if 0 ret end
                        s u8@ is? ['j' | 'J'] if s t ov-jump? not if 0 ret end end
                        s t ret-line? if 0 ret end
                        t s - 4 >= and-if s 4 "call" s= s 4 "loop" s= or end if 0 ret end
                        s t "rsp" ad-has? s t "esp" ad-has? or s t "r12" ad-has? or
                        s t "r13" ad-has? or s t "rbp" ad-has? or s t "ebp" ad-has? or if 0 ret end
                        1 count+!
                        count 8 > if 0 ret end
                    end
                    nx p!
                end
            end
        end
        1
    end
end

# The text is one of the list's words (each between two spaces).
[*, addr:ptr, n:int, list:ptr | list-n:int] -> [* | bool]
word ad-in-list?
    let a n la ln in
        ct-tb-n @
        let s in
            " " tb-append a n tb-append " " tb-append
            s tb-take str-text
            let ta tn in la ln ta tn has-text? end
        end
    end
end

# The text names the register, or a part of it (rax: eax, ax, al, ah too).
[*, addr:ptr, n:int | reg:int] -> [* | bool]
word ad-is-reg?
    let a n g in
        g ad-name
        let ra rn in
            a n ra rn s= if 1 ret end
            g 16 >= n 0 == or if 0 ret end
            n 1 -
            let last in
                g 8 >= if
                    a last ra rn s= last a + u8@ is? ['d' | 'w' | 'b'] and ret
                end
                # (ex x: eax, ax; xl: sil)
                n 3 == a u8@ 'e' == and if a 1 + 2 ra 1 + 2 s= ret end
                n 2 == if a 2 ra 1 + 2 s= if 1 ret end end
                n 3 == a 2 + u8@ 'l' == and if a 2 ra 1 + 2 s= ret end
                g 4 < n 2 == and if
                    a u8@ ra 1 + u8@ == a 1 + u8@ is? ['l' | 'h'] and ret
                end
            end
        end
        0
    end
end

# An instruction of the body writes the register: as its first operand, or
# one that writes it without naming it.
[*, addr:ptr, n:int | reg:int] -> [* | bool]
word ad-changes?
    let a n g in
        a n + a
        let e p in
            while p e < do
                p e ad-line-at
                let nx s t in
                    nx p!
                    s
                    while dup t < and-if dup u8@ 32 > end do 1 + end
                    let q in
                        # (its mnemonic, s to q; its first operand)
                        q
                        while dup t < and-if dup u8@ 33 < end do 1 + end
                        dup
                        while dup t < and-if dup u8@ ',' != end do 1 + end
                        trim-span over -
                        let oa on in
                            s q s -
                            let ma mn in
                                oa on g ad-is-reg?
                                ma mn " cmp test push bt jmp call ucomisd ucomiss comisd comiss " ad-in-list? not and if 1 ret end
                                g is? [0 | 2] if
                                    ma mn " mul div idiv cqo cdq cwd rdtsc cpuid " ad-in-list? if 1 ret end
                                    ma mn "imul" s= s t "," ad-has? not and if 1 ret end
                                end
                                g 0 == if
                                    ma mn " cdqe cwde cbw syscall cmpxchg lodsb lodsw lodsd lodsq in " ad-in-list? if 1 ret end
                                end
                                g is? [1 | 11] if ma mn "syscall" s= if 1 ret end end
                                g 1 == if ma mn " rep repe repne repz repnz loop cpuid " ad-in-list? if 1 ret end end
                                g is? [6 | 7] if
                                    s t "movsb" ad-has? s t "movsq" ad-has? or s t "stosb" ad-has? or
                                    s t "stosq" ad-has? or s t "cmpsb" ad-has? or s t "scasb" ad-has? or
                                    s t "lods" ad-has? or if 1 ret end
                                end
                                ma mn " xchg xadd " ad-in-list? if
                                    oa on + 1 + t trim-span over - g ad-is-reg? if 1 ret end
                                end
                            end
                        end
                    end
                end
            end
        end
        0
    end
end

# An output written by an input's name alone, stored in another cell, whose
# register the body changes: an error.
[*, rec:AsmDecl, addr:ptr | n:int] -> [*]
word ad-check-kept
    let r:AsmDecl a n in
        0
        let j in
            while j r.nouts@ < do
                j r ad-out
                let it:OperandOut in
                    it.input@ 0 >= it.cell@ 0 < and and-if a n it.reg@ ad-changes? end if
                        ct-tb-n @
                        let s in
                            "[parser-asm-operand-clash] output '" tb-append it.name@ it.name_len@ tb-append "' of ':asm " tb-append
                            asm-nt AsmName.name@ asm-nt AsmName.name_len@ tb-append "' is its input's value unchanged, but the body changes " tb-append
                            it.reg@ ad-name tb-append
                            s tb-take
                        end
                        "write NAME:REG for the register's value after the body" help+
                        asm-nt AsmName.name@ asm-nt AsmName.name_len@ asm-nt AsmName.line@ ad-fail
                    end
                end
                1 j+!
            end
        end
    end
end

# The body has a line that is ret.
[*, addr:ptr | n:int] -> [* | bool]
word ad-ret?
    let a n in
        a n + a
        let e p in
            while p e < do
                p e ad-line-at
                let nx s t in
                    t s > if s t ret-line? if 1 ret end end
                    nx p!
                end
            end
        end
        0
    end
end

# How many outputs are stored (not inputs left in their cells).
[* | rec:AsmDecl] -> [* | n:int]
word ad-stores
    let r:AsmDecl in
        0 0
        let c j in
            while j r.nouts@ < do
                j r ad-out OperandOut.cell@ 0 < if 1 c+! end
                1 j+!
            end
            c
        end
    end
end

# The body's lines to the pool, each but the blank ones without the space
# around it and indented (a label not).
[*, addr:ptr | n:int] -> [*]
word ad-body-to-pool
    let a n in
        a n + a
        let e p in
            while p e < do
                p e line-end
                let q in
                    p q trim-span
                    let s t in
                        t s > if
                            s u8@ '.' == s t ad-code-line nip 1 - u8@ ':' == or not if "    " pool-append end
                            s t s - pool-append '\n' pool-byte
                        end
                    end
                    q 1 + p!
                end
            end
        end
    end
end

# The word's code: the loads, the body, the stores, in the pool.
[*, rec:AsmDecl, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word ad-lower
    pool-free @
    let r:AsmDecl a n start in
        r.nins@ r.nouts@ -
        0 0
        let d base k in
            # (one input dropped: popped once it is read, if it is no vector;
            # more: after all the loads, at once)
            while k r.nins@ < do
                k r ad-in OperandIn.reg@ dup 0 >= if k base - 8 * k r ad-in OperandIn.half@ 0 ad-move else drop end
                1 k+!
                k 1 == d 1 == and if 8 ad-r12 1 base! end
            end
            d 1 > if d 8 * ad-r12 end
            a n ad-body-to-pool
            d 0 < if d 8 * ad-r12 end
            0 k!
            while k r.nouts@ < do
                k r ad-out
                let it:OperandOut in
                    it.cell@ 0 < it.half@ 2 != and if it.reg@ k 8 * it.half@ 1 ad-move end
                end
                1 k+!
            end
        end
        start pool-free @ start -
    end
end

# How a general register shows in a body (rax as eax, ax, al too).
[* | reg:int] -> [*, addr:ptr, n:int, addr2:ptr | n2:int]
word ad-mention
    dup 0 == if drop "ax" "al" ret end
    dup 1 == if drop "cx" "cl" ret end
    dup 2 == if drop "dx" "dl" ret end
    dup 6 == if drop "si" "si" ret end
    dup 7 == if drop "di" "di" ret end
    ad-name 2dup
end

# A general register -O3's text may give an xmm operand: no operand's and
# not in the body.
[*, rec:AsmDecl, addr:ptr, n:int | reg:int] -> [* | bool]
word ad-free?
    let r:AsmDecl a n g in
        0
        let i in
            while i r.nins@ < do
                i r ad-in OperandIn.gen@ g == if 0 ret end
                1 i+!
            end
            0 i!
            while i r.nouts@ < do
                i r ad-out OperandOut.gen@ g == if 0 ret end
                1 i+!
            end
        end
        g ad-mention
        let xa xn ya yn in
            a n xa xn has-text? a n ya yn has-text? or not
        end
    end
end

# The first free general register for an xmm operand (-1: none).
[*, rec:AsmDecl, addr:ptr | n:int] -> [* | reg:int]
word ad-pick
    let r a n in
        # (rax rcx rdx rsi rdi r8 r9 r10: not rbx or r14, which -O3's
        # copies of :asm bodies leave alone)
        0
        let i in
            while i 8 < do
                i dup 3 >= if 3 + end
                let g in
                    r a n g ad-free? if g ret end
                end
                1 i+!
            end
        end
        -1
    end
end

# The general registers of -O3's text (ad-mid): an xmm operand's one that
# is free (0: not enough of them).
[*, rec:AsmDecl, addr:ptr | n:int] -> [* | ok:bool]
word ad-gp
    let r:AsmDecl a n in
        # (one with a vector keeps to the xmm registers it names)
        r.flags@ 16 band if 1 ret end
        0
        let i in
            while i r.nins@ < do
                i r ad-in
                let it:OperandIn in
                    it.reg@ 16 >= if
                        r a n ad-pick dup 0 < if drop 0 ret end
                        it.gen!
                    end
                end
                1 i+!
            end
            0 i!
            while i r.nouts@ < do
                i r ad-out
                let it:OperandOut in
                    it.input@ 0 >= if
                        it.input@ r ad-in OperandIn.gen@ it.gen!
                    elif it.reg@ 16 >= if
                        r a n ad-pick dup 0 < if drop 0 ret end
                        it.gen!
                    end
                end
                1 i+!
            end
        end
        1
    end
end

# -O3's text of the body (a line each, without comments): the xmm inputs
# moved from their general registers first, the xmm outputs to theirs after.
[*, rec:AsmDecl, addr:ptr | n:int] -> [* | str:StrRec]
word ad-mid-make
    pool-free @
    let r:AsmDecl a n start in
        0
        let i in
            while i r.nins@ < do
                i r ad-in
                let it:OperandIn in
                    it.reg@ 16 >= r.flags@ 16 band not and if
                        "movq " pool-append it.reg@ ad-name pool-append ", " pool-append
                        it.gen@ ad-name pool-append '\n' pool-byte
                    end
                end
                1 i+!
            end
            a n + a
            let e p in
                while p e < do
                    p e ad-line-at
                    let nx s t in
                        t s > if s t s - pool-append '\n' pool-byte end
                        nx p!
                    end
                end
            end
            0 i!
            while i r.nouts@ < do
                i r ad-out
                let it:OperandOut in
                    it.input@ 0 < it.reg@ 16 >= and r.flags@ 16 band not and if
                        "movq " pool-append it.gen@ ad-name pool-append ", " pool-append
                        it.reg@ ad-name pool-append '\n' pool-byte
                    end
                end
                1 i+!
            end
        end
        start pool-free @ start - ct-str
        pool-free start !
    end
end

# The text is a decimal number of 1 to 9 digits.
[*, a:ptr | e:ptr] -> [*, n:int | bool]
word ad-digits
    let a e in
        e a - 1 < e a - 9 > or if 0 0 ret end
        0
        a
        while dup e < do
            dup u8@ '0' - dup 0 < over 9 > or if 2drop drop 0 0 ret end
            rot 10 * + swap 1 +
        end
        drop 1
    end
end

# The line's rsp in brackets: the k of its [rsp + k] (0: [rsp]; -1: another
# form).
[*, s:ptr | t:ptr] -> [* | k:int]
word ad-rsp-at
    let s t in
        s t s - "[rsp" index_of
        let i in
            i 0 < if -1 ret end
            s i + 4 +
            begin
                dup t >= if drop -1 ret end
                dup u8@ ']' == if drop 0 ret end
                dup u8@ 32 == if 1 + else break end
            again
            dup u8@ '+' != if drop -1 ret end
            1 +
            while dup t < and-if dup u8@ 32 == end do 1 + end
            dup
            while dup t < and-if dup u8@ ']' != end do 1 + end
            ad-digits not if drop -1 end
        end
    end
end

# The body uses the native stack only for room of its own: every line with
# rsp in it takes room (`sub rsp, N`), gives it back (`add rsp, N`), or
# reads rsp or [rsp + K] in the room there is.  (What is above its return
# address is the caller's frame, laid out otherwise at -O3.)
[*, addr:ptr | n:int] -> [* | bool]
word ad-rsp-ok?
    let a n in
        a n "rsp" has-text? not if 1 ret end
        a n + a 0
        let e p room in
            while p e < do
                p e ad-line-at
                let nx s t in
                    s t "rsp" ad-has? if
                        s t s - "sub rsp, " starts? if
                            s 9 + t ad-digits not if drop 0 ret end
                            room+!
                        elif s t s - "add rsp, " starts? if
                            s 9 + t ad-digits not if drop 0 ret end
                            room swap - dup 0 < if drop 0 ret end
                            room!
                        else
                            room 0 == s t s - "xchg" starts? or if 0 ret end
                            # (its first operand is not rsp)
                            s
                            while dup t < and-if dup u8@ 32 != end do 1 + end
                            while dup t < and-if dup u8@ 32 == end do 1 + end
                            t over - "rsp" starts? if 0 ret end
                            s t "[" ad-has? if
                                s t ad-rsp-at
                                dup 0 < if drop 0 ret end
                                # (lea may give the room's end)
                                room s t s - "lea " starts? if 1 + end >= if 0 ret end
                            end
                        end
                    end
                    nx p!
                end
            end
        end
        1
    end
end

# -O3 writes a register entry wr_NAME beside it: the SSA form on, a body
# not copied where it is called, at most 6 inputs in registers and two new
# values stored, nothing of the stacks' registers in the body but room of its
# own on the native stack (ad-rsp-ok?).
[*, entry:Entry | rec:AsmDecl] -> [* | bool]
word ad-wr?
    let e:Entry r:AsmDecl in
        ssa-on? not opt-leak @ or r.flags@ 16 band or if 0 ret end
        r.flags@ 8 band not r.flags@ 4 band or if 0 ret end
        e.flags@ 128 band if 0 ret end
        e rc-asm-small? if 0 ret end
        0 0
        let c v in
            while v r.nins@ < do
                v r ad-in OperandIn.reg@ 0 >= if 1 c+! end
                1 v+!
            end
            c 6 > if 0 ret end
            0 c! 0 v!
            while v r.nouts@ < do
                v r ad-out OperandOut.input@ 0 < if 1 c+! end
                1 v+!
            end
            c 2 > if 0 ret end
        end
        r.mid@ str-text
        let a n in
            a n "r12" has-text? a n "r13" has-text? or
            a n "rbp" has-text? or a n "ebp" has-text? or a n "esp" has-text? or
            if 0 else a n ad-rsp-ok? end
        end
    end
end

# An :asm word that declares its operands: its body with the loads and the
# stores (in the pool), its record kept.
[*, entry:Entry, addr:ptr | n:int] -> [*, entry:Entry, addr:ptr | n:int]
word ad-apply
    ad-cur @
    let e a n r:AsmDecl in
        # (the effect above it, when there is one, agrees)
        e lw-rec Def.effect@ if e ef-read else fx-clear end
        fx-ok @ and-if fx-in @ 0 >= fx-out @ 0 >= and end if
            fx-in @ r.nins@ != fx-out @ r.nouts@ != or if
                ct-tb-n @
                let s in
                    "[parser-asm-operand-count] the declaration of ':asm " tb-append asm-nt AsmName.name@ asm-nt AsmName.name_len@ tb-append "' takes " tb-append
                    r.nins@ tb-dec " and leaves " tb-append r.nouts@ tb-dec ", its effect takes " tb-append
                    fx-in @ tb-dec " and leaves " tb-append fx-out @ tb-dec
                    s tb-take
                end
                "make the effect above the word and the declaration agree (or drop one of them)" help+
                asm-nt AsmName.name@ asm-nt AsmName.name_len@ asm-nt AsmName.line@ ad-fail
            end
        end
        a n ad-ret? r ad-stores 0 > r.nins@ r.nouts@ < or and if
            ct-tb-n @
            let s in
                "[parser-asm-invalid] the body of ':asm " tb-append asm-nt AsmName.name@ asm-nt AsmName.name_len@ tb-append
                "' has a ret: it would return before the stores of its outputs" tb-append
                s tb-take
            end
            asm-nt AsmName.name@ asm-nt AsmName.name_len@ asm-nt AsmName.line@ ad-fail
        end
        r a n ad-check-kept
        e r ad-set
        a n ad-body-ok? if r.flags@ 4 bor r.flags! end
        r a n ad-gp if
            r.flags@ 8 bor r.flags!
            r a n ad-mid-make r.mid!
        end
        e r a n ad-lower
    end
end

# -O3's register entry, wr_NAME, after the word's code (ad-wr?): its body
# (ad-mid) with the inputs in their registers, the outputs left in theirs.
[* | entry:Entry] -> [*]
word ad-wr-emit
    dup ad-rec
    let e:Entry r:AsmDecl in
        r 0 == if ret end
        e r ad-wr? not if ret end
        on @ r.wrat!
        "wr_" put e.name@ e.name_len@ put-mangled
        ct-tb-n @
        let s in
            "call " tb-append obuf @ r.wrat@ + on @ r.wrat@ - tb-append
            s tb-take r.wrl!
        end
        ":" say
        r.mid@ str-text
        let a n in
            a n + a
            let en p in
                while p en < do
                    p en line-end
                    let q in
                        p u8@ '.' == q 1 - u8@ ':' == or not if "    " put end
                        p q p - say
                        q 1 + p!
                    end
                end
            end
        end
        "    ret" say
        r.flags@ 2 bor r.flags!
    end
end

# An :asm word's effect clause, ( effects NAME ... ), read to its ): string-io
# (string, strings, strings-io) is the one effect.
[*] -> [*]
word asm-effects
    0 0
    let count names in
        begin
            token
            tok-len @ 0 == if
                "[parser-effect-clause-invalid] unterminated effect clause in asm definition" fail
            end
            ")" tok= if
                break
            end
            count 0 == if
                tok @ tok-len @ "effect" effect= tok @ tok-len @ "effects" effect= or not if
                    ct-tb-n @
                    let s in
                        "[parser-effect-clause-invalid] effect clause must start with 'effect' or 'effects', got '" tb-append
                        tok @ tok-len @ tb-append "'" tb-append
                        s tb-take str-text fail
                    end
                end
            else
                "," tok= not if
                    tok @ tok-len @ "string" effect= tok @ tok-len @ "strings" effect= or
                    tok @ tok-len @ "string-io" effect= or tok @ tok-len @ "strings-io" effect= or not if
                        ct-tb-n @
                        let s in
                            "[parser-effect-clause-invalid] unknown effect '" tb-append tok @ tok-len @ tb-append
                            "' at " tb-append tb-tok-at
                            s tb-take str-text fail
                        end
                    end
                    1 names+!
                end
            end
            1 count+!
        again
        count 0 == if
            "[parser-effect-clause-invalid] effect clause must include 'effect' or 'effects'" fail
        end
        names 0 == if
            "[parser-effect-clause-invalid] effect clause missing effect names" fail
        end
    end
end

# An asm body has code after a line that is just ret
# (comments after ; and blanks aside).
[*, addr:ptr | n:int] -> [* | bool]
word asm-returns-early?
    0 0
    let a n seen i in
        while i n < do
            i
            let j in
                while j n < and-if a j + u8@ dup '\n' != swap ';' != and end do
                    1 j+!
                end
                a i + j i - trim-blanks
                let ca cn in
                    cn 0 > if
                        seen if
                            1 ret
                        end
                        ca cn "ret" s= if
                            1 seen!
                        end
                    end
                end
                while j n < and-if a j + u8@ '\n' != end do
                    1 j+!
                end
                j 1 + i!
            end
        end
        0
    end
end

# Without the blanks around it.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word trim-blanks
    let a n in
        while n 0 > and-if a u8@ 32 <= end do
            1 a+! -1 n+!
        end
        while n 0 > and-if a n + 1 - u8@ 32 <= end do
            -1 n+!
        end
        a n
    end
end

# An :asm definition's body written, a line each but for the blank ones (a CR
# ending a line too).
[*, addr:ptr | n:int] -> [*]
word say-asm-lines
    2dup "syscall" has-text? 2 pick 2 pick ";checked " has-text? or and-if mc-sys? end
    let a n mc in
        while n 0 > do
            0
            while dup n < and-if a over + u8@ '\n' != end do 1 + end
            let l in
                l
                l 0 > if a l + 1 - u8@ '\r' == if 1 - end end
                let m in
                    0 0
                    let i ink in
                        while i m < do
                            a i + u8@ 32 > if 1 ink! end
                            1 i+!
                        end
                        ink if a m mc if mc-sys-line else say end end
                    end
                end
                l n < if l 1 + else l end
                dup a+! n swap - n!
            end
        end
    end
end

[*] -> [*]
word compile-asm
    "an :asm definition" sandbox-check
    ds-kw tok @ !
    # (what a modifier after it (noinline, compile-only, ...) applies to, as a
    # word's)
    last-on on @ !
    last-nrefs nrefs @ !
    token add-word dup last-def swap ! dup last-entry swap !
    dup
    pres @ if dup Entry.flags.addr dup @ 512 bor ! pres 0 ! end
    # (published after its effect clause: at its name)
    asm-nt tok @ AsmName.name! asm-nt tok-len @ AsmName.name_len! asm-nt tok-line @ AsmName.line!
    crl-on? if ov-place crl-asm-at! end
    "_start" tok= if
        own-start 1 !
        "global _start" say
        "_start:" say
        # (code before it uses GS)
        gs-st @ 2 band if "    call l2_gs_start" say end
    end
    dup put-def-label
    # (--leak-check: a label of this definition's own, which its calls use,
    # nothing copied; a later definition of the name does not take it)
    opt-leak @ if
        "LA" put dict - Entry.size / put-dec ":" say
    else
        drop
    end
    ad-cur 0 !
    last-entry @ ef-operands
    token
    "[" tok= if "[parser-effect-clause-invalid] the effect of an ':asm' word goes on the line above it" fail end
    "(" tok= if
        asm-effects
        token
    end
    tok @ tok-len @ tok-line @
    let ot on ol in
        tok asm-nt AsmName.name@ ! tok-len asm-nt AsmName.name_len@ ! tok-line asm-nt AsmName.line@ !
        dup "asm" publish-def
        tok ot ! tok-len on ! tok-line ol !
    end
    "{" tok= not if
        # (the token found, or the name at the input's end)
        ct-tb-n @
        let s in
            tok-len @ 0 == if
                "[parser-asm-invalid] expected '{' after asm name '" tb-append asm-nt AsmName.name@ asm-nt AsmName.name_len@ tb-append
                "', got end of input" tb-append
            else
                "[parser-asm-invalid] expected '{' after asm name at " tb-append tb-tok-at
            end
            s tb-take str-text fail
        end
    end
    made-asm? if
        asm-from-tokens
    else
        cur @
        while more and-if peek '}' != end do
            peek ';' == if
                while more and-if peek '\n' != end do
                    adv
                end
            else
                asm-quote-skip not if adv end
            end
        end
        more not if
            "[parser-asm-invalid] missing '}' to terminate asm body" fail
        end
        cur @ over -
        2dup asm-body-log
        adv
        pl-here
    end
    ad-cur @ if ad-apply end
    over over force-inline @ if il-own end say-asm-lines
    let e a n in
        e a n ct-str Entry.asmtext!
        e Entry.flags.addr dup @ 16 bor !
        force-inline @ if
            e Entry.flags.addr dup @ 128 bor !
            a n asm-returns-early? if
                ct-tb-n @
                let s in
                    "[definition-modifier-invalid] inline :asm '" tb-append e Entry.name@ e Entry.name_len@ tb-append
                    "' returns before the end of its body (an inlined copy would run on): remove `inline`" tb-append
                    # (at its :asm)
                    dg-col ds-kw @ col-of ! dg-len 4 ! dg-line asm-nt AsmName.line@ !
                    s tb-take str-text 0 0 file @ asm-nt AsmName.line@ fail-at
                end
            end
        end
        # (--leak-check names the words of call sites: none copied)
        a n asm-uncomment
        let sa sn in
            force-inline @ sa sn inlinable? opt-leak @ not and or if
                e sa Entry.asm!
                e sn Entry.asm_len!
            end
        end
        e
    end
    token ";" tok= not if
        # (at its :asm)
        dg-col ds-kw @ col-of ! dg-len 4 ! dg-line asm-nt AsmName.line@ !
        "[parser-asm-invalid] expected ';' after asm definition" 0 0 file @ asm-nt AsmName.line@ fail-at
    end
    dup ds-kw @ tok @ tok-len @ + ds-note
    "    ret" say
    dup ad-wr-emit
    crl-on? if crl-asm-placed end
    rc-end
    "asm" wce-n swap ! wce-a swap !
    dup 1 pv-form
    publish
end

# An instruction or directive that starts a line of an
# :asm body made of tokens (or a label).
[*, addr:ptr | n:int] -> [* | bool]
word asm-starter?
    over over + 1 - u8@ ':' == if
        drop drop 1 ret
    end
    match
        ["mov"] => 1 ["movzx"] => 1 ["movsx"] => 1 ["movsxd"] => 1 ["lea"] => 1
        ["push"] => 1 ["pop"] => 1 ["add"] => 1 ["sub"] => 1 ["imul"] => 1 ["mul"] => 1
        ["idiv"] => 1 ["div"] => 1 ["and"] => 1 ["or"] => 1 ["xor"] => 1 ["not"] => 1
        ["neg"] => 1 ["inc"] => 1 ["dec"] => 1 ["cmp"] => 1 ["test"] => 1 ["call"] => 1
        ["jmp"] => 1 ["je"] => 1 ["jne"] => 1 ["jg"] => 1 ["jge"] => 1 ["jl"] => 1
        ["jle"] => 1 ["ja"] => 1 ["jae"] => 1 ["jb"] => 1 ["jbe"] => 1 ["jnz"] => 1
        ["jz"] => 1 ["ret"] => 1 ["syscall"] => 1 ["nop"] => 1 ["sal"] => 1 ["sar"] => 1
        ["shl"] => 1 ["shr"] => 1 ["rol"] => 1 ["ror"] => 1 ["loop"] => 1 ["cld"] => 1
        ["std"] => 1 ["cmpsb"] => 1 ["stosb"] => 1 ["lodsb"] => 1 ["rep"] => 1
        ["repe"] => 1 ["repne"] => 1 ["section"] => 1 ["global"] => 1 ["extern"] => 1
        ["db"] => 1 ["dw"] => 1 ["dd"] => 1 ["dq"] => 1 ["resb"] => 1 ["resw"] => 1
        ["resd"] => 1 ["resq"] => 1
        [_] => 0
    end
end

# The :asm body is text compile-time code made (emit), on one
# line: then its tokens are put on lines (the source's text is taken when the
# tokens have one).
[*] -> [* | bool]
word made-asm?
    cur @ ct-heap < cur @ ct-stack >= or if
        0 ret
    end
    cur @
    begin
        dup src-end @ >= if
            drop 0 ret
        end
        dup u8@ '\n' == if
            drop 0 ret
        end
        dup u8@ '}' == if
            drop 1 ret
        end
        1 +
    again
end

# The tokens of an :asm body as compile-time code reads it (its text from the
# first byte not a space, a token, then its }), the reader at the }.
[*, addr:ptr | n:int] -> [*]
word asm-body-log
    tok @ tok-len @ tok-line @
    let a n ot on otl in
        a
        let b in
            while b a n + < and-if b u8@ is_space? end do 1 b+! end
            b a n + < if
                lineno @ b
                let l q in
                    while q a n + < do
                        q u8@ '\n' == if -1 l+! end
                        1 q+!
                    end
                    tok b ! tok-len a n + b - ! tok-line l !
                end
                # (one token)
                tok-log-made pl-here
            end
        end
        tok cur @ ! tok-len 1 ! tok-line lineno @ !
        tok-log-put tok-count tok-count @ 1 + ! pl-invalid
        tok ot ! tok-len on ! tok-line otl !
    end
end

# An :asm body read as tokens up to its } (a body made by a
# macro, its text built again): a line for each instruction or label, no space
# inside brackets or before a comma.
[*] -> [*, addr:ptr | n:int]
word asm-from-tokens
    pool-free @ 1 0
    let start ls prev in
        begin
            token
            tok-len @ 0 == if
                "[parser-asm-invalid] missing '}' to terminate asm body" fail
            end
            "}" tok= if
                break
            end
            ls not if
                tok @ tok-len @ asm-starter? if
                    '\n' pool-byte
                else
                    prev '[' == tok @ u8@ ']' == or tok @ u8@ ',' == or not if
                        32 pool-byte
                    end
                end
            end
            tok @ tok-len @ pool-append
            0 ls!
            tok @ tok-len @ + 1 - u8@ prev!
            tok @ u8@ ';' == if
                '\n' pool-byte
                1 ls!
                0 prev!
            end
        again
        start pool-free @ start -
    end
end

# The file was read before (the same device and inode).
[* | fd:int] -> [* | bool]
word imported?
    statbuf syscall.fstat drop
    0
    nfiles @ for
        nfiles @ r@ - files entry
        let e:File in
            e.dev@ statbuf Stat.dev@ == e.ino@ statbuf Stat.ino@ == and
            e.alias@ e.alias_len@ alias @ alias-len @ s= and or
        end
    end
end

[*, path-addr:ptr | path-len:int] -> [*, dir-addr:ptr | dir-len:int]
word dir-of over swap dir-length end

# The length of the directory part, with its /.
[*, path-addr:ptr | path-len:int] -> [* | n:int]
word dir-length
    let a n in
        n
        begin
            dup 0 == if
                break
            end
            dup 1 - a + u8@ '/' == if
                break
            end
            1 -
        again
    end
end

# A copy with a NUL after it.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word c-string
    pool-free @
    let a n start in
        a n pool-append 0 pool-byte
        start n
    end
end

# A source file opened (a NUL is after its path): the text a library's host
# gave under that name, else the file.
[*, path:ptr | n:int] -> [* | fd:int]
word src-open
    live-open @ if 2dup live-open @ call dup 0 >= if nip nip ret end drop end
    drop 0 0 syscall.open
end

# The prefix and the
# token, opened (fd < 0 when it cannot be).
[*, prefix-addr:ptr | prefix-len:int] -> [*, path-addr:ptr, path-len:int | fd:int]
word open-at
    pool-free @
    let a n start in
        a n pool-append
        tok @ tok-len @ pool-append 0 pool-byte
        start pool-free @ start - 1 -
        2dup src-open
        # (for the build cache: a file read, or a place an import is not)
        bc-on @ if dup 0 < if 'a' else 'f' end 3 pick 3 pick bc-note end
    end
end

# The import (the token) is found nowhere: the error, with each place looked.
[*] -> [*]
word import-unresolved
    ct-tb-n @ 0
    let s nt in
        "[import-unresolved] cannot import '" tb-append tok @ tok-len @ tb-append "' from " tb-append
        file @ file-abs-path str-text tb-append
        tb-tried
        import-near
        dg-col tok-column ! dg-len tok @ tok-len @ cp-count ! dg-line tok-line @ !
        s tb-take str-text 0 0 file @ tok-line @ fail-at
    end
end

# "\n  - PATH" for the token in the directory (the
# path made absolute), unless an earlier line has it.
[*, dir-addr:ptr | dir-len:int] -> [*]
word tried+
    ct-tb-n @
    let da dn s in
        "\n  - " tb-append
        ct-tb-n @
        let p in
            da u8@ '/' != dn 0 == or if
                ct-tb ct-tb-n @ + 4096 syscall.getcwd 0 > if
                    0
                    let m in
                        while ct-tb ct-tb-n @ + m + u8@ 0 != do
                            1 m+!
                        end
                        ct-tb-n ct-tb-n @ m + !
                    end
                end
                "/" tb-append
            end
            da dn tb-append
            dn 0 > if
                da dn + 1 - u8@ '/' != if "/" tb-append end
            end
            tok @ tok-len @ tb-append
            # (a line already there: this one dropped)
            ct-tb p + ct-tb-n @ p -
            let la ln in
                ct-tb 0
                let b j in
                    while j s ln - <= do
                        b j + ln la ln s= j 0 > and if
                            b j + 1 - u8@ ' ' != if
                                0
                            else
                                j ln + s == or-if b j + ln + u8@ 10 == end
                            end
                            if
                                ct-tb-n s ! ret
                            end
                        end
                        1 j+!
                    end
                end
            end
        end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm imp-pc { lea rax, [rel l2s_vars + 0x1d00] } ;        # the position before an import

# The file is looked for next to the importing file, then as the path
# says, then in stdlib/ (-I and the compiler's directory are looked in
# elsewhere).
[*] -> [*]
word compile-import
    # (in a frontend's tokens: its import)
    fe-raw @ mdepth @ mfloor @ == and if fe-import ret end
    pi-import
    # (its tokens do not count: the file's are in their place)
    imp-pc tok-pc @ !
    tok @ tok-line @ token
    let it il in
        imp-line il !
        it
        let b in
            while b file @ File.start@ > and-if b 1 - u8@ '\n' != end do -1 b+! end
            imp-col it b - 1 + !
        end
        # (an import first on its line takes the rest of the line, one inside
        # a line a quoted path)
        it first-on-line? if
            tok-len @ 0 == tok-line @ il != or if
                ct-tb-n @
                let s in
                    "[preprocessor-directive-invalid] empty import target in " tb-append
                    file @ file-abs-path str-text tb-append ":" tb-append il tb-dec
                    s tb-take str-text
                    # (an error of a preprocessor line: no handler resumes it,
                    # and it is at no token)
                    file @ file 0 !
                    2 pick 33 + 2 pick 33 - ct-str 1 "preprocessor-directive-invalid" "preprocessor_error" rec-terminal
                    file swap !
                    0 0 0 il dg-error 2drop dg-finish
                end
            end
        else
            # (the library's eval of a text with no file takes an unquoted
            # path anywhere, as libl2's; eval_file's file is a file's)
            tok-len @ 3 < tok @ u8@ '"' != or
            top-eval @ if file @ File.path@ u8@ '<' != and end if
                ct-tb-n @
                let s in
                    "[import-malformed] 'import' must be followed by a non-empty string literal path at " tb-append
                    file @ file-abs-path str-text tb-append ":" tb-append tb-dsp-at ", got '" tb-append
                    tok @ tok-len @ tb-append "'" tb-append
                    s tb-take str-text fail
                end
            end
        end
    end
    tok-len @ 0 == if
        "import without a path" fail
    end
    tok @ u8@ '"' == if
        tok tok @ 1 + !
        tok-len tok-len @ 2 - !
    end
    imp-ta tok @ ! imp-tn tok-len @ !
    pi-looked @ pi-looked0!
    find-import
    dup 0 < if
        import-unresolved
    end
    # as P, on the line
    tok-line @ as-on-line? if
        alias-read
    end
    # only NAME..., on the line
    tok-line @ ns-only-read
    # (a token on another line, whatever it is, changes nothing)
    pi-looked0 @ pi-looked!
    tok-count imp-pc @ !
    let a n fd in
        ns-on @ if
            # (the file under a hidden alias, its own: in this file the
            # names listed stand for its names, see ns-only-line)
            fd statbuf syscall.fstat drop
            statbuf Stat.dev@ statbuf Stat.ino@ a n 0 0 ns-unit
            alias-len @ if "." ns-prefix-str alias @ alias-len @ ns-prefix-str end
            alias-len swap ! alias swap !
            ns-onames @ alias @ OnlyNames.alias! ns-onames @ alias-len @ OnlyNames.alias_len!
            ns-onames @ a OnlyNames.path! ns-onames @ n OnlyNames.path_len!
        end
        # (the import, for the lints: the file it is in, its place, its
        # target and the file it reads)
        edges nedges @ ImportEdge.[]
        let g:ImportEdge in
            file @ g.file! imp-line @ g.line! imp-col @ g.col!
            imp-ta @ g.path! imp-tn @ g.path_len! 0 g.to!
            nedges nedges @ 1 + !
            begin
                fd imported? if
                    fd imported-file g.to!
                    fd syscall.close drop
                else
                    nfiles @ files entry g.to!
                    # (its imports' only names are theirs)
                    ns-onames @ ns-on @
                    let sb sc in
                        a n fd compile-file
                        ns-onames sb ! ns-on sc !
                    end
                end
                break
            again
        end
    end
    ns-on @ if ns-only-check end
    alias-len 0 !
end

# The next token read if it is on the line; else nothing is read.
[* | line:int] -> [* | read?:bool]
word ns-line-token
    lex-state tok-count @
    let ln c e l d mf t n tl otc in
        token
        tok-len @ 0 > tok-line @ ln == and if 1 ret end
        c e l d mf t n tl lex-leave
        tok-count otc !
        0
    end
end

# `only NAME...` after an import's path (and alias), on its line: the
# names read (ns-onames, ns-on).
[* | line:int] -> [*]
word ns-only-read
    let ln in
        ns-on 0 !
        peek-token "only" s= not if ret end
        ln ns-line-token not if ret end
        OnlyNames.size ct-alloc ns-onames swap !
        ns-onames @ 32 Text.size * ct-alloc OnlyNames.names!
        # (the import's line and target, for ns-only-check, and the room)
        ns-onames @ imp-line @ OnlyNames.line! ns-onames @ imp-ta @ OnlyNames.target! ns-onames @ imp-tn @ OnlyNames.target_len!
        ns-onames @ 32 OnlyNames.room!
        while ln ns-line-token do
            # (room for 32, then twice as many each time it is full)
            ns-on @ ns-onames @ OnlyNames.room@ == if
                ns-on @ 2 * Text.size * ct-alloc
                ns-onames @ OnlyNames.names@ over ns-on @ Text.size * copy-bytes
                ns-onames @ swap OnlyNames.names!
                ns-onames @ ns-on @ 2 * OnlyNames.room!
            end
            ns-onames @ OnlyNames.names@ ns-on @ Text.[] dup tok @ Text.at! tok-len @ Text.len!
            ns-on ns-on @ 1 + !
        end
        ns-on @ 0 == if "[import-malformed] 'only' must be followed by the names to import" ns-fail-plain end
    end
end

# A name the text read last (ns-names) defines, not private.
[*, a:ptr | n:int] -> [* | bool]
word ns-public?
    let a n in
        nanames @ for
            nanames @ r@ - anames entry
            let e:AliasName in
                e.name@ e.name_len@ a n s= e.private@ 0 == and if 1 ret end
            end
        end
        0
    end
end

# Each name an import ... only lists is one the file (under its hidden
# alias) defines: else an error.
[*] -> [*]
word ns-only-check
    # (the file's names: its text read again after the text there)
    src-free @
    let save in
        ns-onames @ OnlyNames.path@ 0 0 syscall.open
        let fd in
            fd 0 >= if
                begin
                    fd src-free @ 1048576 syscall.read
                    dup 0 > if src-free @ + src-free swap ! else drop break end
                again
                fd syscall.close drop
            end
        end
        save src-free @ ns-names
        src-free save !
    end
    ns-on @ for
        ns-onames @ OnlyNames.names@ ns-on @ r@ - Text.[]
        let q:Text in
            q.at@ q.len@ ns-public? not if
                ct-tb-n @
                let b in
                    "[import-malformed] " tb-append file @ File.path@ file @ File.path_len@ tb-append ":" tb-append ns-onames @ OnlyNames.line@ tb-dec
                    ": import ... only " tb-append q.at@ q.len@ tb-append ": " tb-append
                    ns-onames @ OnlyNames.target@ ns-onames @ OnlyNames.target_len@ tb-append " defines no public " tb-append q.at@ q.len@ tb-append
                    # (a type's word: the type brings them)
                    0 while dup q.len@ < and-if dup q.at@ + u8@ '.' != end do 1 + end
                    let k in
                        k 0 > k q.len@ < and and-if q.at@ k ns-public? end if
                            " (`only " tb-append q.at@ k tb-append "` brings " tb-append q.at@ q.len@ tb-append " too)" tb-append
                        end
                    end
                    b tb-take str-text ns-fail-plain
                end
            end
        end
    end
    ns-on 0 !
end

[*] -> [* | p:ptr:rax]
inline :asm imp-line { lea rax, [rel l2s_vars + 0xad0] } ;     # the import being read: its line and
[*] -> [* | p:ptr:rax]
inline :asm imp-col { lea rax, [rel l2s_vars + 0xad8] } ;      # column (bytes from 1), its target
[*] -> [* | p:ptr:rax]
inline :asm imp-ta { lea rax, [rel l2s_vars + 0xae0] } ;
[*] -> [* | p:ptr:rax]
inline :asm imp-tn { lea rax, [rel l2s_vars + 0xae8] } ;

# The file read before that is the one open.
[* | fd:int] -> [* | file:File]
word imported-file
    statbuf syscall.fstat drop
    0
    nfiles @ for
        nfiles @ r@ - files entry
        let e:File in
            e.dev@ statbuf Stat.dev@ == e.ino@ statbuf Stat.ino@ == and
            e.alias@ e.alias_len@ alias @ alias-len @ s= and if drop e end
        end
    end
end

# flags "OPTIONS": options of the command line: the -I directories (next to
# the file) and -D names are taken here, the rest is left (-l ... are for the
# linker)
[*] -> [*]
word compile-flags
    # (with no string after it: a word outside a definition)
    peek-token
    let pa pn in
        pn 0 > and-if pa u8@ '"' == end not if top-form ret end
    end
    token
    tok @ 1 + tok-len @ 2 - flags-text
end

# A flags pragma's -o: the output, unless the command line names one
# (noted with the words for the linker, for the build cache).
[*, addr:ptr | n:int] -> [*]
word prag-out
    out-path @ if 2drop ret end
    2dup 'o' -rot prag-link
    pool-free @ rot rot pool-append 0 pool-byte
    out-path swap !
    in-path @ "-o" out-path @ 0 out-file-check
end

# A flags pragma's -O level, unless the command line gives one.
[* | digit:int] -> [*]
word prag-olevel
    opt-oset @ if drop ret end
    let c in
        1 hot-off!
        c '0' == if opt-nopass 7 ! opt-o0 1 ! end
        c is? ['2' | '3'] if opt-o2 1 ! end
        c '3' == if opt-o3 1 ! end
    end
end

# The options.
[*, addr:ptr | n:int] -> [*]
word flags-text
    0 0 0
    let a n take fa fn in
        while n 0 > do
            while n 0 > and-if a u8@ 33 < end do
                1 a+! -1 n+!
            end
            a
            while n 0 > and-if a u8@ 32 > end do
                1 a+! -1 n+!
            end
            a over -
            let w wn in
                take 1 == if
                    w wn add-inc
                end
                take 2 == if
                    w wn add-define
                end
                take 5 == if fa fn w wn long-value end
                take 3 == if 'l' w wn prag-link end
                take 4 == if 'L' w wn prag-link end
                take 6 == if w wn prag-out end
                # (what the linker takes: -l, -L, -Wl, an object or a library,
                # and any other word that names a library)
                take 0 == wn 0 > and if
                    w u8@ '-' != if
                        w wn link-file? w wn "/" has-text? or if
                            'q' w wn prag-link
                        else
                            'l' w wn prag-link
                        end
                    end
                    wn 2 > if
                        w 2 "-l" s= if 'l' w 2 + wn 2 - prag-link end
                        w 2 "-L" s= if 'L' w 2 + wn 2 - prag-link end
                    end
                    wn 4 > if w 4 "-Wl," s= if 'q' w wn prag-link end end
                end
                take 0 == wn 2 >= and if
                    wn 2 == if
                        w 2 "-l" s= if 3 take! end
                        w 2 "-L" s= if 4 take! end
                        # (-o's output, -v's and -W's values)
                        w 2 "-o" s= if 6 take! end
                        w 2 "-v" s= w 2 "-W" s= or if 7 take! end
                    end
                    wn 2 > if w 2 "-o" s= if w 2 + wn 2 - prag-out end end
                    wn 3 == if w 2 "-O" s= if w 2 + u8@ prag-olevel end end
                    w 2 "-I" s= if
                        wn 2 == if
                            1 take!
                        else
                            w 2 + wn 2 - add-inc
                        end
                    end
                    w 2 "-D" s= if
                        wn 2 == if
                            2 take!
                        else
                            w 2 + wn 2 - add-define
                        end
                    end
                    # (a plugin is loaded before the first file is read)
                    w wn "-p" starts_with? w wn "--plugin" s= or w wn "--plugin=" starts_with? or if
                        "[plugin-invalid] flags: -p is an option of the command line (a plugin is loaded before the files are read)" fail
                    end
                    # (the options taken, as on the command line)
                    w 2 "--" s= if
                        w wn value-option? if
                            5 take! w fa! wn fn!
                        else
                            w wn long-option? drop
                            w wn "--check-memory" starts_with? if mc-options end
                        end
                    end
                else
                    0 take!
                end
            end
        end
    end
end

# Whether the linker's word is a path relative to the pragma's file (as
# -I's directories are): a relative -L directory, or an -l library named by
# a relative path with a / in it.
[*, kind:int, addr:ptr | n:int] -> [* | bool]
word prag-rel?
    let k a n in
        n 0 == if 0 ret end
        a u8@ '/' == if 0 ret end
        k 'L' == if 1 ret end
        k 'l' != if 0 ret end
        a n "/" has-text?
    end
end

# The directory of the file the pragma is in, with its / (0 0: none).
[*] -> [*, addr:ptr | n:int]
word prag-dir
    inc-rel @ 0 != if inc-rel @ inc-rel @ inc-rel-n @ dir-length ret end
    file @ 0 != if file @ File.path@ file @ File.path@ file @ File.path_len@ dir-length ret end
    0 0
end

# A flags pragma's word for the linker: 'l' a library, 'L' a directory,
# 'q' an argument as it is ('o' the output, not the linker's); once each.
# A relative path in it is relative to the pragma's file (prag-rel?).
[*, kind:int, addr:ptr | n:int] -> [*]
word prag-link
    let k a n in
        prag-list @ 0 == if prag-list list-make ! end
        ct-tb-n @
        let s in
            k tb-byte
            k a n prag-rel? if prag-dir tb-append end
            a n tb-append
            ct-tb s + ct-tb-n @ s -
            let t tn in
                0
                let i in
                    while i prag-list @ @ < do
                        prag-list @ i list-text t tn s= if ct-tb-n s ! ret end
                        1 i+!
                    end
                end
                prag-list @ 1 t tn ct-str list-push
            end
            ct-tb-n s !
        end
    end
end

# The flags pragmas' words for the linker (before the command line's).
[*] -> [*]
word tb-prag-links
    prag-list @ 0 == if ret end
    0
    let i in
        while i prag-list @ @ < do
            prag-list @ i list-text
            let a n in
                a u8@ 'l' == if a 1 + n 1 - tb-lib end
                a u8@ 'L' == if " -L" tb-append a 1 + n 1 - tb-append end
                a u8@ 'q' == if a 1 + n 1 - tb-quoted end
            end
            1 i+!
        end
    end
end

# An -I directory, next to the file (a relative one; on the
# command line, as it is).
[*, addr:ptr | n:int] -> [*]
word add-inc
    pool-free @
    let a n start in
        # (the file the import scan reads, when it reads one: relative to
        # its directory)
        inc-rel @ 0 != and-if a u8@ '/' != end if
            inc-rel @ inc-rel-n @ dir-length
            inc-rel @ swap pool-append
        elif file @ 0 != and-if a u8@ '/' != end if
            file @ File.path@ file @ File.path_len@ dir-length
            file @ File.path@ swap pool-append
        end
        a n pool-append
        '/' pool-byte
        nincs @ incs entry
        dup start Text.at! pool-free @ start - Text.len!
        nincs nincs @ 1 + !
    end
end

# The environment's value of the name (a C string; 0: none).
[*, a:ptr | n:int] -> [* | value:ptr]
word oa-getenv
    let a n in
        envp
        begin
            dup @ dup 0 == if nip ret end
            dup a n env-named? if nip n + 1 + ret end
            drop 8 +
        again
    end
end

# The variable (NAME=value) is named by the n bytes at a
# (its bytes read up to the first that differs: a variable shorter than
# the name may end the stack's memory).
[*, var:ptr, a:ptr | n:int] -> [* | bool]
word env-named?
    let v a n in
        0
        while dup n < do
            v over + u8@ a 2 pick + u8@ != if drop 0 ret end
            1 +
        end
        v swap + u8@ '=' ==
    end
end

# The install, and its stdlib/, last among the directories imports are
# looked for in: the first two of incs. It is $L2_ROOT when that is set, else
# the nearest directory up from l2s's executable with stdlib/stdlib.sl (the
# executable's own when none has).
[*] -> [*]
word add-own-dirs
    nincs 2 !
    "L2_ROOT" oa-getenv
    dup if dup u8@ 0 == if drop 0 end end
    dup if
        pool-free @
        let v st in
            v dup strlen pool-append
            pool-free @ 1 - u8@ '/' != if '/' pool-byte end
            st pool-free @ st -
        end
    else
        drop
        "/proc/self/exe" drop pool-free @ 4096 syscall.readlink
        # (without /proc: the name it was started by)
        dup 0 <= if drop 0 argv@ pool-free @ over strlen 4096 min dup >r copy-bytes r> end
        pool-free @ swap dir-of
        let a n in
            pool-free a n + !
            n 0
            let dk dfound in
                while dk 1 > dfound not and do
                    pool-free @
                    let dc in
                        a dk pool-append "stdlib/stdlib.sl" pool-append 0 pool-byte
                        dc 0 syscall.access 0 == dfound!
                        pool-free dc !
                    end
                    dfound not if a dk 1 - dir-length dk! end
                end
                dfound if a dk else a n end
            end
        end
    end
    let a n in
        0 incs entry
        dup a Text.at! n Text.len!
        pool-free @
        a n pool-append "stdlib/" pool-str
        1 incs entry
        dup rot Text.at! n 7 + Text.len!
    end
end

# ---- User-defined modifiers ------------------------------------------------
#
# ct-modifier-define registers a modifier: its name, the compile-time word
# that handles it, where it is written (before a definition, after its end,
# or both) and the kinds of definition it takes.  At the top level a token
# naming one is that modifier (elsewhere it is a call as any word): its
# handler runs there with the definition's handle, reads its arguments
# with the parser's words and changes the definition with the ct-def-
# words.  After the end, the handle is the definition just read.  Before a
# definition it stands for the next one, not read yet: the changes given
# to it wait for it (inline, preserve and the priority are taken when it
# is made, the others once it is read), and ct-modifier-later runs a word
# with the real handle then.  Nothing of this runs while no modifier is
# defined.

[*] -> [* | p:ptr:rax]
inline :asm md-tab { lea rax, [rel l2s_vars + 0x4738] } ;      # the modifiers
[*] -> [* | p:ptr:rax]
inline :asm md-n { lea rax, [rel l2s_vars + 0x4740] } ;        # how many (none: the parser never looks)
[*] -> [* | p:ptr:rax]
inline :asm md-end-line { lea rax, [rel l2s_vars + 0x4748] } ;  # the line of the last definition's end (or of a modifier after it)
[*] -> [* | p:ptr:rax]
inline :asm md-end-file { lea rax, [rel l2s_vars + 0x4750] } ;  # and its file
[*] -> [* | p:ptr:rax]
inline :asm md-pend-n { lea rax, [rel l2s_vars + 0x4758] } ;    # the modifiers before the next definition
[*] -> [* | p:ptr:rax]
inline :asm md-pend { lea rax, [rel l2s_vars + 0x4760] } ;      # each (64 at most)
[*] -> [* | p:ptr:rax]
inline :asm md-q { lea rax, [rel l2s_vars + 0x4768] } ;         # the changes waiting for it (1024 at most)
[*] -> [* | p:ptr:rax]
inline :asm md-q-n { lea rax, [rel l2s_vars + 0x4770] } ;       # how many
[*] -> [* | p:ptr:rax]
inline :asm md-inl { lea rax, [rel l2s_vars + 0x4778] } ;       # inline asked for it: compiled as `inline word`
[*] -> [* | p:ModUse:rax]
inline :asm md-ctx { lea rax, [rel l2s_vars + 0x4780] } ;       # the modifier whose handler runs
[*] -> [* | p:ptr:rax]
inline :asm md-tags { lea rax, [rel l2s_vars + 0x47b0] } ;      # the definitions' tags
[*] -> [* | p:ptr:rax]
inline :asm md-tags-n { lea rax, [rel l2s_vars + 0x47b8] } ;    # how many
[*] -> [* | p:ptr:rax]
inline :asm md-tags-cap { lea rax, [rel l2s_vars + 0x47c0] } ;  # and room for how many
[*] -> [* | p:ptr:rax]
inline :asm md-bodies { lea rax, [rel l2s_vars + 0x47c8] } ;    # the bodies modifiers gave (md-max at most)
[*] -> [* | p:ptr:rax]
inline :asm md-bodies-n { lea rax, [rel l2s_vars + 0x47d0] } ;  # how many
[*] -> [* | p:ptr:rax]
inline :asm md-redef { lea rax, [rel l2s_vars + 0x47d8] } ;     # the definitions whose new bodies are read next (md-max at most)
[*] -> [* | p:ptr:rax]
inline :asm md-pend-h { lea rax, [rel l2s_vars + 0x47e0] } ;    # its address: the handle of the definition not read yet
[*] -> [* | p:ptr:rax]
inline :asm mu-err { lea rax, [rel l2s_vars + 0x47f0] } ;       # 1 when a must-use result dropped is an error (--check)
[*] -> [* | p:ptr:rax]
inline :asm pz-stk { lea rax, [rel l2s_vars + 0x47f8] } ;       # the cells pure folding runs a call on (4096)
[*] -> [* | p:ptr:rax]
inline :asm pz-sp { lea rax, [rel l2s_vars + 0x4800] } ;       # how many of them are used
[*] -> [* | p:ptr:rax]
inline :asm pz-steps { lea rax, [rel l2s_vars + 0x4808] } ;       # the ops pure folding may still run
[*] -> [* | p:ptr:rax]
inline :asm pz-depth { lea rax, [rel l2s_vars + 0x4810] } ;       # the calls it has nested
[*] -> [* | p:ptr:rax]
inline :asm pz-frm { lea rax, [rel l2s_vars + 0x4818] } ;       # the cells of the locals pure folding makes (8192)
[*] -> [* | p:ptr:rax]
inline :asm pz-fp { lea rax, [rel l2s_vars + 0x4820] } ;       # the index of the frame of its innermost locals
[*] -> [* | p:ptr:rax]
inline :asm pz-ftop { lea rax, [rel l2s_vars + 0x4828] } ;       # how many of the cells its frames use
global bd-pend      # the Syntax bodies in ct-pend's text
global bd-pend-n
# the most bodies replaced
[*] -> [* | int]
inline word md-max 16384 end
global bd-read-a    # the text of them read last, from its start to its end
global bd-read-e
[*] -> [* | p:ptr:rax]
inline :asm md-redef-n { lea rax, [rel l2s_vars + 0x47e8] } ;   # how many

# The modifier of that name (0: none).
[*, addr:ptr | n:int] -> [* | rec:Modifier]
word md-find
    md-n @
    let a n i in
        while i 0 > do
            -1 i+!
            md-tab @ i Modifier.[]
            dup Modifier.name@ str-text a n s= if ret end
            drop
        end
        0
    end
end

# 2 for an :asm word, else 1 (a word).
[* | entry:Entry] -> [* | bit:int]
word md-kind-bit
    Entry.flags@ 0x200010 band if 2 else 1 end
end

# An error at the running handler's modifier, its code the message's
# ("[code] text") or definition-modifier-error.
[*, msg-addr:ptr | msg-len:int] -> [*]
word md-ctx-fail
    md-ctx ModUse.tok@ 0 == if fail-tok end
    ct-tb-n @
    let a n s in
        a u8@ '[' != if "[definition-modifier-error] " tb-append end
        a n tb-append
        s tb-take str-text
        md-ctx
        let ma mn c:ModUse in
            dg-col c.tok@ col-of ! dg-len c.tok@ c.len@ cp-count ! dg-line c.line@ !
            ma mn 0 0 c.file@ c.line@ fail-at
        end
    end
end noreturn

# An error at a modifier waiting for its definition.
[*, msg-addr:ptr, msg-len:int | slot:int] -> [*]
word md-fail-at
    md-pend @ swap ModUse.[]
    let ma mn p:ModUse in
        dg-col p.tok@ col-of ! dg-len p.tok@ p.len@ cp-count ! dg-line p.line@ !
        ma mn 0 0 p.file@ p.line@ fail-at
    end
end noreturn

# "'NAME'" of the modifier, into ct-tb.
[* | rec:Modifier] -> [*]
word md-tb-name
    "'" tb-append Modifier.name@ str-text tb-append "'" tb-append
end

# An error at the modifier when it does not take the definition's kind.
[*, rec:Modifier | entry:Entry] -> [*]
word md-kind-check
    let m:Modifier e:Entry in
        m.kinds@ dup 0 == swap e md-kind-bit band or if ret end
        ct-tb-n @
        let s in
            "[definition-modifier-invalid] modifier " tb-append m md-tb-name
            m.kinds@ 1 == if " takes words, not the :asm word '" else " takes :asm words, not the word '" end
            tb-append e.name@ e.name_len@ tb-append "'" tb-append
            s tb-take str-text md-ctx-fail
        end
    end
end

# The modifier's handler run with the handle of the entry (the pending
# handle for -1).
[*, rec:Modifier | entry:int] -> [*]
word md-call
    let m:Modifier e in
        m.handler@ str-text find-name
        dup 0 == if
            drop ct-tb-n @
            let s in
                "[definition-modifier-invalid] modifier " tb-append m md-tb-name ": its handler '" tb-append
                m.handler@ str-text tb-append "' is not defined" tb-append
                s tb-take str-text md-ctx-fail
            end
        end
        ct-sp @
        let h sp in
            e -1 == if 11 md-pend-h else 11 e end cpush
            h ct-call
            ct-sp @ sp != if
                ct-tb-n @
                let s in
                    "[definition-modifier-invalid] modifier " tb-append m md-tb-name ": its handler '" tb-append
                    m.handler@ str-text tb-append "' must take the handle and leave nothing" tb-append
                    s tb-take str-text md-ctx-fail
                end
            end
        end
    end
end

global md-end-deep          # how deep in expansions it is
global md-end-use           # and the line of what the outermost one is of

# The last definition, or a modifier of it, ends at the token.
[*] -> [*]
word md-end-note
    md-end-line tok-line @ ! md-end-file file @ !
    mdepth @ 47 shr md-end-deep! tok-line @ md-end-use!
    mdepth @ let m in
        while m 47 shr mfloor @ 47 shr > do
            m 0x7fffffffffff band as InputFrame let r:InputFrame in r.line@ md-end-use! r.depth@ m! end
        end
    end
end

# Whether the last definition ends on the token's line: the line of what
# emitted it, when all of that is read.
[*] -> [* | bool]
word md-end-here?
    file @ md-end-file @ == not if 0 ret end
    tok-line @
    mdepth @ 47 shr md-end-deep @ < mdepth @ mfloor @ <= and if md-end-use @ else md-end-line @ end ==
end

# The modifier the token names at the top level (0: none).  One that only
# follows a definition, not on the line of its end, is a word of that name
# when there is one.
[*] -> [* | rec:Modifier]
word md-here
    tok @ tok-len @ md-find
    dup 0 == if ret end
    dup Modifier.places@ 2 == if
        md-end-here? not if
            tok @ tok-len @ find-name if drop 0 end
        end
    end
end

global md-eb    # where the source the modifiers' handlers emitted starts, + 1 (0: none ran)

# What is read next is another modifier of the definition just read.
[*] -> [* | bool]
word md-more?
    cur @ src-end @ 1
    let a e same in
        begin
            a e >= if break end
            a u8@ '#' == if
                while a e < and-if a u8@ '\n' != end do 1 a+! end
                continue
            end
            a u8@ 32 > if break end
            a u8@ '\n' == if 0 same! end
            1 a+!
        again
        a
        let b in
            while b e < and-if b u8@ 32 > end do 1 b+! end
            a b a -
        end
        let w n in
            w n "immediate" s= w n "compile-only" s= or w n "runtime-only" s= or w n "runtime" s= or
            w n "noinline" s= or w n "noreturn" s= or w n "returns-twice" s= or w n "must-use" s= or
            w n "pure" s= or w n "wrapping" s= or w n "takes-format" s= or w n "on-event" s= or if 1 ret end
            w n md-find
            let m:Modifier in
                m 0 == if 0 ret end
                same if 1 ret end
                m.places@ 2 == and-if w n find-name 0 == end
            end
        end
    end
end

# The source the modifiers of a definition emitted, read once they are all
# read (so those after it are not the made ones').
[*] -> [*]
word md-flush
    md-pend-n @ 0 != if ret end
    md-more? if ret end
    md-eb @ 1 - 0 md-eb! ct-flush
end

# The declaration read last (its keyword; 0: none, or the text goes on
# after it) and the depth of its text: what a suffix modifier follows then is
# not a word it may change.
global decl-last
global decl-last-n
global decl-depth
# the same for the token dispatched now
global decl-at
global decl-at-n

# The declaration just read (or, for one that emits its words, about to be).
[*, keyword:ptr | n:int] -> [*]
word decl-note
    decl-last @ mdepth @ decl-depth @ > and if 2drop ret end
    decl-last-n swap ! decl-last swap ! decl-depth mdepth @ !
end

# The next form's token read: the declaration before it, if there is one (the
# text a declaration emitted is part of it).
[*] -> [*]
word decl-turn
    decl-at 0 !
    decl-last @ if
        mdepth @ decl-depth @ <= if
            decl-at decl-last @ ! decl-at-n decl-last-n @ ! decl-last 0 !
        end
    end
end

# The suffix modifier (the token) follows a word's or an :asm's definition:
# else an error.  With how 1 an extern will do too; with 0 nothing at all
# may be between the two.
[* | how:int] -> [*]
word decl-check
    let how in
        decl-at @ if
            how 1 == if decl-at @ decl-at-n @ "extern" s= if ret end end
        elif how if ret
        elif last-entry @ if ret
        end
    end
    ct-tb-n @
    let s in
        "[definition-modifier-invalid] '" tb-append tok @ tok-len @ tb-append "' " tb-append
        decl-at @ if
            "cannot follow '" tb-append decl-at @ decl-at-n @ tb-append "': it" tb-append
        else
            "must follow a definition directly: it" tb-append
        end
        " changes the word or :asm defined right before it" tb-append
        s tb-take str-text tok-fail
    end
end

# At the top level: the token names a modifier, which is run (after a
# definition: when it may only follow one, or on the line of its end;
# else before the next definition).
[*] -> [* | bool]
word md-top?
    md-here
    dup 0 == if drop 0 ret end
    md-eb @ 0 == if ct-eb-n @ 1 + md-eb! end
    >r md-ctx-save r> md-run md-ctx-restore
    1
end

# The modifier at the token run.
[* | rec:Modifier] -> [*]
word md-run
    let m:Modifier in
        m.places@
        let pl in
            pl 2 == if 2
            elif pl 1 == if 1
            elif last-def @ 0 != md-end-here? and if 2
            else 1
            end
        end
        md-ctx m ModUse.modifier! md-ctx tok @ ModUse.tok! md-ctx tok-len @ ModUse.len! md-ctx tok-line @ ModUse.line!
        md-ctx file @ ModUse.file! md-ctx ModUse.place.addr over !
        2 == if
            last-def @ 0 == if
                ct-tb-n @
                let s in
                    "[definition-modifier-invalid] " tb-append
                    # (a built-in modifier's name: its message)
                    "immediate" tok= "compile-only" tok= or if
                        tok @ tok-len @ tb-append " used without a preceding definition" tb-append
                    elif "runtime" tok= "runtime-only" tok= or if
                        "runtime used without a preceding definition" tb-append
                    else
                        m md-tb-name " must follow a definition" tb-append
                    end
                    s tb-take str-text md-ctx-fail
                end
            end
            last-def-elsewhere? if
                ct-tb-n @
                let s in
                    "[definition-modifier-invalid] " tb-append
                    "immediate" tok= "compile-only" tok= or if
                        tok @ tok-len @ tb-append
                    elif "runtime" tok= "runtime-only" tok= or if
                        "runtime" tb-append
                    else
                        m md-tb-name
                    end
                    " must follow a definition in this file" tb-append
                    s tb-take str-text md-ctx-fail
                end
            end
            "immediate" tok= "compile-only" tok= or "runtime" tok= or "runtime-only" tok= or "noinline" tok= or if
                0 decl-check
            elif "wrapping" tok= if 2 decl-check
            elif decl-at @ if 1 decl-check
            end
            m last-def @ md-kind-check
            last-def @
            let d in
                m d md-call
                # (definitions its handler made: the modifiers after it are
                # still the definition's)
                last-def @ d != if last-def d ! last-entry 0 ! end
            end
            md-end-note
        else
            md-pend-n @ 64 >= if "[definition-modifier-invalid] too many modifiers before a definition" md-ctx-fail end
            md-pend-n @ 0 == if md-q-n 0 ! md-inl 0 ! end
            md-pend @ 0 == if
                md-pend 64 ModUse.size * zero-pages ! md-q 1024 ModChange.size * zero-pages !
                md-pend0 md-pend @ ! md-q0 md-q @ !
            end
            md-pend @ md-pend-n @ ModUse.[]
            dup m ModUse.modifier! dup tok @ ModUse.tok! dup tok-len @ ModUse.len! dup tok-line @ ModUse.line! file @ ModUse.file!
            md-pend-n md-pend-n @ 1 + !
            m -1 md-call
        end
    end
end

# The running handler's context, kept while another runs.
[*] -> [*, m:Modifier, t:ptr, n:int, l:int, f:File | place:int]
word md-ctx-save
    md-ctx ModUse.modifier@ md-ctx ModUse.tok@ md-ctx ModUse.len@ md-ctx ModUse.line@ md-ctx ModUse.file@ md-ctx ModUse.place@
end

[*, m:Modifier, t:ptr, n:int, l:int, f:File | place:int] -> [*]
word md-ctx-restore
    md-ctx swap ModUse.place! md-ctx swap ModUse.file! md-ctx swap ModUse.line! md-ctx swap ModUse.len!
    md-ctx swap ModUse.tok! md-ctx swap ModUse.modifier!
end

# A line starting with a modifier that may come before a definition (what
# follows it on the line its arguments), the definition not on it.
[*, addr:ptr | n:int] -> [* | bool]
word md-line?
    0 0
    let a n i first in
        begin
            while i n < and-if a i + u8@ 32 <= end do 1 i+! end
            i
            let j in
                while j n < and-if a j + u8@ 32 > end do 1 j+! end
                j i == if first ret end
                a i + j i -
                let t tn in
                    first not if
                        t tn md-find dup if Modifier.places@ 1 band 0 != end not if 0 ret end
                        1 first!
                    elif t tn "word" s= t tn ":asm" s= or if
                        0 ret
                    end
                end
                j i!
            end
        again
    end
end

# The token can start the definition modifiers wait for.
[*] -> [* | bool]
word md-def?
    "word" tok= ":asm" tok= or "inline" tok= or "preserve" tok= or "priority" tok= or if 1 ret end
    tok @ tok-len @ md-find dup if Modifier.places@ 1 band 0 != end
end

# Modifiers wait for a definition: the token must start one.
[*] -> [*]
word md-pend-check
    tok-len @ 0 > if md-def? if ret end end
    # (a priority alone, as the native one: it may come before extern,
    # macro and const too, and prio-check tells the rest)
    md-q-n @ 0 == md-inl @ 0 == and pres @ 0 == and prio-set @ and if md-pend-n 0 ! ret end
    md-pend-n 0 !
    md-pend @ ModUse.modifier@
    let m in
        ct-tb-n @
        let s in
            "[definition-modifier-invalid] " tb-append m md-tb-name " must be followed by a definition" tb-append
            s tb-take str-text 0 md-fail-at
        end
    end
end

# The definition the modifiers waited for is read: the changes given
# for it, made, and the words ct-modifier-later named, run, in order.
[*] -> [*]
word md-bind 0 md-bind-from end

# md-bind for the modifiers from number `from` on; those before it wait on.
[* | from:int] -> [*]
word md-bind-from
    md-eb @ 0 == if ct-eb-n @ 1 + md-eb! end
    0 md-pend-n @ md-q-n @
    let from q0 np nq in
        while q0 nq < and-if md-q @ q0 ModChange.[] ModChange.use@ from < end do 1 q0+! end
        md-ctx-save
        md-pend-n from ! md-q-n q0 !
        last-def @
        let e in
            np from - for
                md-pend @ np r@ - ModUse.[]
                let p:ModUse in
                    p md-ctx ModUse.size copy-bytes md-ctx 1 ModUse.place!
                    p.modifier@ e md-kind-check
                end
            end
            nq q0 - for
                md-q @ nq r@ - ModChange.[]
                let q:ModChange in
                    md-pend @ q.use@ ModUse.[] md-ctx ModUse.size copy-bytes md-ctx 1 ModUse.place!
                    q.op@ 0 == if
                        # (ct-modifier-later's word)
                        q.value.payload@ e md-later-run
                    else
                        q.op@ 1000 - q.value.kind@ q.value.payload@ q.value2.kind@ q.value2.payload@ e md-apply
                    end
                end
            end
        end
        md-ctx-restore
    end
end

# md-bind for the modifiers in the text of a new body (the priority it is
# given with); one before that waits for its own definition.
[*] -> [*]
word md-bind-made
    md-pend-n @ for i in
        md-pend @ i ModUse.[] ModUse.tok@
        let t in t sb-pa @ >= t sb-pe @ < and if i md-bind-from ret end end
    end
end

# A change for the definition not read yet (values of kind 7 left out).
[*, op:int, k1:int, v1:StrRec, k2:int | v2:any] -> [*]
word md-queue
    md-q-n @ 1024 >= if "[definition-modifier-invalid] too many changes waiting for a definition" md-ctx-fail end
    md-q @ md-q-n @ ModChange.[]
    let op k1 v1 k2 v2 q:ModChange in
        md-pend-n @ 1 - q.use!
        op q.op!
        k1 q.value.kind! v1 q.value.payload! k2 q.value2.kind! v2 q.value2.payload!
    end
    md-q-n md-q-n @ 1 + !
end

# A definition read at the top level: where it ends, and the modifiers
# that waited for it.
[*] -> [*]
word md-after-def
    md-redef-n @ if md-redef-done if md-bind-made ret end end
    md-end-note
    md-pend-n @ if md-bind end
end

global md-stale   # how many bodies were replaced

# Not written in a file as it is: a macro or compile-time code made it.
[* | entry:Entry] -> [* | bool]
word def-made?
    dup Entry.flags@ 0x8000000000000 band if drop 1 ret end
    lw-rec dup Def.at@ swap Def.shown@ !=
end

# The definition's new body is read: the old one is marked (md-stales), and
# what made it made the new one.
[*, old:Entry | new:Entry] -> [*]
word md-replaced
    let o:Entry e:Entry in
        o.flags@ 0x4000000000000 bor o.flags! 1 md-stale+!
        o def-made? not if ret end
        e.flags@ 0x8000000000000 bor e.flags!
        pm-mkn @ for i in
            pm-mk @ i MadeBy.[] let r:MadeBy in
                r.entry@ o == if e r.name@ r.name_len@ r.file@ r.line@ r.col@ pm-note-add -1 pm-mkw! ret end
            end
        end
    end
end

# The words compile-time code made for the bodies that were replaced (their
# quotations), and those made for them, marked as those are: they go when
# nothing else reaches them, with --no-dce too (mark-reached).
[*] -> [*]
word md-stales
    md-stale @ 0 == if ret end
    pm-makers
    nwords @ for i in
        dict i Entry.[] dup Entry.flags@ 0x4000000000000 band if md-stale-of else drop end
    end
end

[* | entry:Entry] -> [*]
word md-stale-of
    dup Entry.flags.addr dup @ 0x4000000000000 bor !
    lw-rec dup Def.ops_end@ swap Def.ops@
    let to p:LogOp in
        while p to < do
            p.kind@ is? [3 | 12] if p.a@ p.n@ find-name dup if md-stale-made else drop end end
            LogOp.size p+!
        end
    end
end

# md-stale-of a word that was made, and of its neighbours made at the same
# place (a global's NAME! beside it).
[* | entry:Entry] -> [*]
word md-stale-made
    let m in
        m md-made-free? not if ret end
        m md-stale-of
        m pm-made 0 == if ret end
        128 let step in
            2 for
                m step +
                let q in
                    while q dict >= q dict nwords @ Entry.[] < and and-if q md-made-free? and-if q pm-made m pm-made pm-made-same? end end do
                        q md-stale-of
                        step q+!
                    end
                end
                step neg step!
            end
        end
    end
end

# A word that was made, its name too, and that is not marked yet.
[* | entry:Entry] -> [* | bool]
word md-made-free?
    let m:Entry in
        m.flags@ 0x4000000000000 band if 0 ret end
        m def-made? not if 0 ret end
        m lint-named-by-hand? not
    end
end

# Both made at one place (record 0: none is known).
[*, record:MadeBy | record:MadeBy] -> [* | bool]
word pm-made-same?
    let a:MadeBy b:MadeBy in
        a 0 == if 0 ret end
        a.file@ b.file@ == a.line@ b.line@ == and a.col@ b.col@ == and
    end
end

# The definition read is one a modifier gave a new body (its name a
# pending one's): the old one's tags and body are its.
[*] -> [* | bool]
word md-redef-done
    last-def @ md-redef-n @
    let e i in
        while i 0 > do
            -1 i+!
            md-redef @ i ModRedef.[] ModRedef.entry@
            let o:Entry in
                o.name@ o.name_len@ e Entry.name@ e Entry.name_len@ s= if
                    md-redef @ i ModRedef.[] dup ModRedef.size + swap md-redef-n @ i - 1 - ModRedef.size * copy-bytes
                    md-redef-n md-redef-n @ 1 - !
                    md-tags-n @ for
                        md-tags @ md-tags-n @ r@ - ModTag.[]
                        dup ModTag.entry@ o == if e ModTag.entry! else drop end
                    end
                    md-bodies-n @ for
                        md-bodies @ md-bodies-n @ r@ - ModBody.[]
                        dup ModBody.entry@ o == if e ModBody.entry! else drop end
                    end
                    o e md-replaced
                    1 ret
                end
            end
        end
        0
    end
end

# A handle popped: its entry, -1 for the definition not read yet.
[*, word-addr:ptr | word-n:int] -> [*, word-addr:ptr, word-n:int | entry:Entry]
word md-cpop-h
    11 cpop-kind
    dup md-pend-h == if drop -1 end
end

# A handle popped by a word that reads the definition: an error for one
# not read yet.
[*, word-addr:ptr | word-n:int] -> [* | entry:Entry]
word md-reader
    md-cpop-h
    let a n e in
        e -1 == if
            ct-tb-n @
            let s in
                "[definition-modifier-invalid] " tb-append a n tb-append
                ": the definition after the modifier is not read yet (read it in a word ct-modifier-later names)"
                tb-append s tb-take str-text md-ctx-fail
            end
        end
        e
    end
end

# An error when the entry is not a word with an L2 body.
[*, word-addr:ptr, word-n:int | entry:Entry] -> [*]
word md-word-check
    let a n e:Entry in
        e def-has-code? e.flags@ 0x200010 band 0 == and if ret end
        ct-tb-n @
        let s in
            "[definition-argument-invalid] " tb-append a n tb-append ": '" tb-append e.name@ e.name_len@ tb-append
            "' has no L2 body" tb-append
            s tb-take str-text md-ctx-fail
        end
    end
end

# The definition's body, as text: the one a modifier gave it, else its
# source's, from after its name to before its end (0: none).
[* | entry:Entry] -> [* | str:any]
word md-body-of
    let e in
        md-bodies-n @
        let i in
            while i 0 > do
                -1 i+!
                md-bodies @ i ModBody.[]
                dup ModBody.entry@ e == if ModBody.text@ ret end
                drop
            end
        end
        e def-span
        dup 0 == if nip ret end
        let a n in
            # (past the keyword and the name)
            0 0
            let i k in
                while k 2 < i n < and do
                    while i n < and-if a i + u8@ 32 <= end do 1 i+! end
                    while i n < and-if a i + u8@ 32 > end do 1 i+! end
                    1 k+!
                end
                n
                let j in
                    while j i > and-if a j 1 - + u8@ 32 <= end do -1 j+! end
                    j i 3 + >= and-if a j + 3 - 3 "end" s= end if -3 j+! end
                    # (its names as l2s reads them, its tokens where they are)
                    a i + j i - 0 max placed-str
                end
            end
        end
    end
end

# The text of a file's, a Syntax whose tokens keep their places.
[*, addr:ptr | n:int] -> [* | str:StrRec]
word placed-str
    o-init so-obn @
    let a n b in
        0 1 a n ob-add
        a n ct-str dup b ob-take
    end
end

# A new body given as text: its tokens placed at the definition's name.
[*, entry:Entry | body:StrRec] -> [* | body:StrRec]
word body-placed
    dup so-get if nip ret end
    syntax-tokens
    let e:Entry l in
        e.name@ addr-place
        let f p in
            f 0 != p 0 != and if
                # (back from the last: a q( stays one)
                l @ for
                    l r@ 1 - list-at Value.payload@ l r@ 1 - q-paren? p +
                    let t:TokenValue a in
                        f a file-line-of t.line! f t.file! a col-of t.col! a t.at! e.name_len@ t.len!
                    end
                end
            end
        end
        l tokens-syntax
    end
end

# The Syntax body's text is at `at` in ct-pend: its records are its
# tokens' there once that is read.
[*, body:StrRec | at:int] -> [*]
word body-pended
    bd-pend @ 0 == if md-max 3 * BodyStart.size * zero-pages bd-pend! end
    let b at in
        b so-get 0 == if ret end
        bd-pend-n @ md-max 3 * < if
            bd-pend @ bd-pend-n @ BodyStart.[] let q:BodyStart in b q.text! at q.at! end
            1 bd-pend-n+!
        end
    end
end

# ct-pend's text is read at addr: the records of its bodies, there.
[* | addr:ptr] -> [*]
word bodies-placed
    let p in
        bd-pend-n @ for
            bd-pend @ bd-pend-n @ r@ - BodyStart.[] let q:BodyStart in q.text@ p q.at@ + syn-ao end
        end
        0 bd-pend-n!
    end
end

# The definition's body replaced: read again from the text, with its
# modifiers (once: a body given again before that replaces the text).
[*, entry:Entry | str:StrRec] -> [*]
word md-set-body
    over swap body-placed
    let e:Entry b in
        md-bodies @ 0 == if md-bodies md-max ModBody.size * zero-pages ! md-redef md-max ModRedef.size * zero-pages ! end
        0 md-bodies-n @
        let done i in
            while i 0 > do
                -1 i+!
                md-bodies @ i ModBody.[]
                dup ModBody.entry@ e == if b ModBody.text! 1 done! 0 i! else drop end
            end
            done not if
                md-bodies-n @ md-max >= if "[definition-modifier-invalid] too many bodies replaced" md-ctx-fail end
                md-bodies @ md-bodies-n @ ModBody.[]
                dup e ModBody.entry! b ModBody.text!
                md-bodies-n md-bodies-n @ 1 + !
            end
        end
        e.kind@ 6 != if
            0 md-redef-n @
            let q:ModRedef i in
                while i 0 > do
                    -1 i+!
                    md-redef @ i ModRedef.[]
                    dup ModRedef.entry@ e == if q! 0 i! else drop end
                end
                q if
                    # (its text not read yet: given again)
                    q.end@ ct-pend-n @ <= if
                        ct-pend q.start@ + q.end@ q.start@ - 32 fill-bytes
                    end
                else
                    md-redef-n @ md-max >= if "[definition-modifier-invalid] too many bodies replaced" md-ctx-fail end
                    md-redef @ md-redef-n @ ModRedef.[] q!
                    md-redef-n md-redef-n @ 1 + !
                end
                e q.entry! ct-pend-n @ q.start!
            end
        end
        e b 1 set-body-core
        # (where its text ends: the last one taken)
        md-redef-n @ for
            md-redef @ md-redef-n @ r@ - ModRedef.[]
            dup ModRedef.entry@ e == if ct-pend-n @ ModRedef.end! else drop end
        end
    end
end

# A string or Syntax popped (its text); nil an empty one.
[*, word-addr:ptr | word-n:int] -> [*, word-addr:ptr, word-n:int | str:StrRec]
word md-cpop-text
    cpop
    let k v in
        k 7 == if "" ct-str ret end
        k is? [1 | 4] if v ret end
        ct-tb-n @
        let s in
            "[definition-argument-type] " tb-append 2dup tb-append " expects a string or Syntax, got " tb-append
            k kind-text tb-append
            s tb-take str-text fail-tok
        end
    end
end

# A definition flag's bit (inline: 128; 0: not one).
[*, addr:ptr | n:int] -> [* | bit:int]
word md-flag-bit
    let a n in
        a n def-flag-bit dup if ret end drop
        a n "noinline" s= if 0x40000000 ret end
        a n "noreturn" s= if 0x800000000 ret end
        a n "returns-twice" s= if 0x1000000000 ret end
        a n "must-use" s= if 0x100000000000 ret end
        a n "pure" s= if 0x200000000000 ret end
        # (compile-only by a compile-only word it calls)
        a n "implicit-compile-only" s= if 0x8000000 ret end
        a n "wrapping" s= if 0x2000000000000 ret end
        a n "takes-format" s= if 0x1000000000000 ret end
        0
    end
end

# (implicit-compile-only is only asked for)
[*, word-addr:ptr | word-n:int] -> [*, word-addr:ptr, word-n:int | bit:int]
word md-cpop-flag
    1 cpop-kind str-text
    let wa wn fa fn in
        wa wn
        fa fn md-flag-bit
        dup 0x8000000 == if wa wn "ct-def-flag?" s= not else dup 0 == end if
            drop ct-tb-n @
            let s in
                "[definition-argument-invalid] " tb-append 2dup tb-append ": unknown definition flag '" tb-append
                fa fn tb-append "'" tb-append
                s tb-take str-text fail-tok
            end
        end
    end
end

[*, entry:Entry | bit:int] -> [* | bool]
word md-flag?
    let e:Entry b in
        b 128 == if
            e.kind@ 2 == e.flags@ 0x800000 band 0 == and e.flags@ 0x80 band 0 != or ret
        end
        e.flags@ b band 0 !=
    end
end

# immediate, compile-only: only of the definition just read (none after
# another form: 0, as the modifiers do nothing then).
[*, word-addr:ptr, word-n:int | entry:Entry] -> [* | bool]
word md-just-read
    let a n e in
        e last-entry @ == if 1 ret end
        last-entry @ 0 == if 0 ret end
        ct-tb-n @
        let s in
            "[definition-modifier-invalid] " tb-append a n tb-append
            ": immediate and compile-only can be set only on the definition just read" tb-append
            s tb-take str-text md-ctx-fail
        end
    end
end

# The flag set or cleared, as the modifier of its name does.
[*, entry:Entry, bit:int | on:bool] -> [*]
word md-set-flag
    let e:Entry b on in
        on not if
            b 128 == if e 0 def-inline-set e.flags@ 128 -1 bxor band e.flags! ret end
            e.flags@ b -1 bxor band e.flags! ret
        end
        b is? [1 | 4] if
            "ct-def-set-flag" e md-just-read if e b 1 == mod-ct-flag end ret
        end
        b 2048 == if e mod-runtime-only ret end
        b 128 == if e.flags@ 128 bor e.flags! e 1 def-inline-set ret end
        e.flags@ b bor e.flags!
    end
end

# immediate (or compile-only) after the definition just read.
[*, entry:Entry | immediate:bool] -> [*]
word mod-ct-flag
    let e:Entry im in
        e.flags@ 2048 band if
            "cannot be " e "runtime-only" modifier-conflict
        end
        on last-on @ ! e rc-drop
        nrefs last-nrefs @ !
        pushed -1 !
        6 e.kind!
        -1 e.label!
        e.flags@ 0x8000000 -1 bxor band im if 1 else 4 end bor e.flags!
    end
end

[* | entry:Entry] -> [*]
word mod-runtime-only
    let e:Entry in
        e.flags@ 1 band if
            "cannot be runtime-only" e "immediate" modifier-conflict
        end
        # (one made compile-only by the words it uses may be)
        e.flags@ 4 band
        taints e dict - Entry.size / Taint.[] Taint.has@ 1 != and if
            "cannot be runtime-only" e "compile-only" modifier-conflict
        end
        e.flags@ 2048 bor e.flags!
    end
end

# The definition's tag set (again: its value replaced).
[*, entry:Entry, tag:StrRec, kind:int | payload:any] -> [*]
word md-tag-add
    let e t k v in
        md-tags-n @ for
            md-tags @ md-tags-n @ r@ - ModTag.[]
            let q:ModTag in
                q.entry@ e == and-if q.tag@ str-text t str-text s= end if
                    k q.value.kind! v q.value.payload! ret
                end
            end
        end
        md-tags-n @ md-tags-cap @ >= if
            md-tags-cap @ 2 * 256 max
            let c in
                c ModTag.size * ct-alloc
                let t2 in
                    md-tags @ if md-tags @ t2 md-tags-n @ ModTag.size * copy-bytes end
                    md-tags t2 ! md-tags-cap c !
                end
            end
        end
        md-tags @ md-tags-n @ ModTag.[]
        let q:ModTag in
            e q.entry! t q.tag! k q.value.kind! v q.value.payload!
        end
        md-tags-n md-tags-n @ 1 + !
    end
end

# ct-modifier-define [*, name:any, handler:any, place:any | kinds:any] -> [*].
[*] -> [*]
word b-modifier-define
    cpop
    let kk kv in
        "ct-modifier-define" cpop-string-for
        "ct-modifier-define" cpop-string-for own-ct-name
        "ct-modifier-define" cpop-string-for
        let pl h nm in
            nm str-text
            let a n in
                n 0 == if "[definition-modifier-invalid] ct-modifier-define: the name must not be empty" fail-tok end
                a n "word" s= a n ":asm" s= or a n "end" s= or a n "import" s= or
                a n "const" s= or a n "macro" s= or a n "extern" s= or a n "struct" s= or
                a n ":py" s= or a n "private" s= or a n "callback" s= or a n "cimport" s= or
                a n "cstruct" s= or a n "cunion" s= or a n "flags" s= or a n "on-event" s= or
                a n "emit-event" s= or a n "compile-time" s= or if
                    ct-tb-n @
                    let s in
                        "[definition-modifier-invalid] ct-modifier-define: '" tb-append a n tb-append
                        "' is a keyword" tb-append
                        s tb-take str-text fail-tok
                    end
                end
            end
            pl str-text md-place-bits
            kk kv md-kinds-bits
            let places kinds in
                nm str-text md-find
                dup 0 == if
                    drop
                    md-n @ 256 >= if "[definition-modifier-invalid] ct-modifier-define: too many modifiers" fail-tok end
                    md-tab @ 0 == if md-tab 256 Modifier.size * zero-pages ! end
                    md-tab @ md-n @ Modifier.[]
                    md-n md-n @ 1 + !
                end
                let m:Modifier in
                    m.name.addr ev-keep-cell m.handler.addr ev-keep-cell m.places.addr ev-keep-cell m.kinds.addr ev-keep-cell
                    nm m.name! h m.handler! places m.places! kinds m.kinds!
                end
            end
        end
    end
end

# "prefix" 1, "suffix" 2, "both" 3 (else an error).
[*, addr:ptr | n:int] -> [* | bits:int]
word md-place-bits
    let a n in
        a n "prefix" s= if 1 ret end
        a n "suffix" s= if 2 ret end
        a n "both" s= if 3 ret end
        ct-tb-n @
        let s in
            "[definition-modifier-invalid] ct-modifier-define: the place must be \"prefix\", \"suffix\" or \"both\", got \""
            tb-append a n tb-append "\"" tb-append
            s tb-take str-text fail-tok
        end
    end
end

# The kinds of definition a modifier takes: nil any (0), else a list of
# "word" (1) and ":asm" (2).
[*, kind:int | payload:any] -> [* | bits:int]
word md-kinds-bits
    let k l in
        k 7 == if 0 ret end
        k 2 != if
            "[definition-argument-type] ct-modifier-define: the kinds must be a list of strings or nil" fail-tok
        end
        0
        let b in
            l @ for
                l l @ r@ - list-at val@
                let ek ev in
                    ek 1 == if ev str-text else 0 0 end
                    let a n in
                        a n "word" s= if b 1 bor b!
                        elif a n ":asm" s= if b 2 bor b!
                        else
                            "[definition-modifier-invalid] ct-modifier-define: a kind must be \"word\" or \":asm\"" fail-tok
                        end
                    end
                end
            end
            b
        end
    end
end

# ct-modifier-later [*, handle:any | word:any] -> [*]: the word run with the
# definition's handle, once it is read (at once for one read).
[*] -> [*]
word b-modifier-later
    "ct-modifier-later" cpop-string-for own-ct-name
    "ct-modifier-later" md-cpop-h nip nip
    let w e in
        w str-text find-name 0 == if
            ct-tb-n @
            let s in
                "[definition-argument-invalid] ct-modifier-later: '" tb-append w str-text tb-append "' is not defined" tb-append
                s tb-take str-text fail-tok
            end
        end
        e -1 == if
            0 1 w 7 0 md-queue ret
        end
        w e md-later-run
    end
end

# ct-modifier-later's word run with the handle.
[*, word:StrRec | entry:Entry] -> [*]
word md-later-run
    let w e in
        w str-text find-name ct-sp @
        let h sp in
            11 e cpush h ct-call
            ct-sp @ sp != if
                ct-tb-n @
                let s in
                    "[definition-modifier-invalid] ct-modifier-later: '" tb-append w str-text tb-append
                    "' must take the handle and leave nothing" tb-append
                    s tb-take str-text md-ctx-fail
                end
            end
        end
    end
end

# ct-modifier-name (0) and ct-modifier-place (1).
[* | field:int] -> [*]
word b-modifier-ctx
    md-ctx ModUse.place@ 0 == if drop 7 0 cpush ret end
    if
        md-ctx ModUse.place@ 1 == if "prefix" else "suffix" end ct-str 1 swap cpush
    else
        md-ctx ModUse.modifier@ Modifier.name@ 1 swap cpush
    end
end

# ct-modifier-warning [* | message:any] -> [*]: a warning at the modifier.
[*] -> [*]
word b-modifier-warning
    "ct-modifier-warning" cpop-string-for
    ct-reread @ if drop ret end
    md-ctx ModUse.tok@ 0 == if "[definition-modifier-invalid] ct-modifier-warning: no modifier is running" fail-tok end
    let m in
        md-ctx
        let c:ModUse in
            "modifier" m str-text c.file@ c.line@ c.tok@ col-of c.tok@ c.len@ cp-count lint-report
        end
    end
end

# The words reading a definition: ct-def-name (0), ct-def-kind (1),
# ct-def-place (2), ct-def-tokens (3), ct-def-effect (4), ct-def-priority
# (5), ct-tags-of (6), ct-def-flag? (7).
[* | op:int] -> [*]
word b-def-read
    let op in
        op 7 == if "ct-def-flag?" md-cpop-flag nip nip else 0 end
        op match
            [0] => "ct-def-name" [1] => "ct-def-kind" [2] => "ct-def-place" [3] => "ct-def-tokens"
            [4] => "ct-def-effect" [5] => "ct-def-priority" [6] => "ct-tags-of" [_] => "ct-def-flag?"
        end
        md-reader
        let b e in
            op match
                [0] => 1 e Entry.name@ e Entry.name_len@ ct-str cpush
                [1] => e md-kind-text ct-str 1 swap cpush
                [2] => e md-place cpush
                [3] => e def-has-code? e Entry.flags@ 0x200010 band 0 == and if e md-body-of else 0 end
                       dup if 4 swap cpush else drop 7 0 cpush end
                [4] => e md-effect-push
                [5] => e Entry.prio@ cpush-int
                [6] => e md-tags-push
                [_] => e b md-flag? cpush-int
            end
        end
    end
end

[* | entry:Entry] -> [*, addr:ptr | n:int]
word md-kind-text
    let e:Entry in
        e.flags@ 0x200010 band if ":asm" ret end
        e extern? if "extern" ret end
        e macro-entry? if "macro" ret end
        e.kind@ 1 == if "const" ret end
        "word"
    end
end

# Its effect's counts pushed: the one declared by compile-time code, else
# its effect's (nil, nil: none known).
[* | entry:Entry] -> [*]
word md-effect-push
    dup effect-of
    dup 0 == if
        drop fx-read
        fx-ok @ if
            fx-in @ dup 0 < if drop 7 0 cpush else cpush-int end
            fx-out @ dup 0 < if drop 7 0 cpush else cpush-int end
        else
            7 0 cpush 7 0 cpush
        end
        ret
    end
    nip
    let r:SetEffect in
        r.ins@ dup 0 < if drop 7 0 cpush else cpush-int end
        r.outs@ dup 0 < if drop 7 0 cpush else cpush-int end
    end
end

# A map of its tags and their values pushed.
[* | entry:Entry] -> [*]
word md-tags-push
    map-make
    let e mp in
        md-tags-n @ for
            md-tags @ md-tags-n @ r@ - ModTag.[]
            let q:ModTag in
                q.entry@ e == if mp q.tag@ str-text q.value.kind@ q.value.payload@ map-sput end
            end
        end
        8 mp cpush
    end
end

[* | op:int] -> [*, addr:ptr | n:int]
word md-op-name
    match
        [0] => "ct-def-set-flag" [1] => "ct-def-set-priority" [2] => "ct-def-rename" [3] => "ct-def-set-body"
        [4] => "ct-def-wrap" [5] => "ct-def-tag" [_] => "ct-def-set-effect"
    end
end

# The words changing a definition: ct-def-set-flag (0), ct-def-set-priority
# (1), ct-def-rename (2), ct-def-set-body (3), ct-def-wrap (4), ct-def-tag
# (5), ct-def-set-effect (6).  For the definition not read yet the change
# waits for it (inline, preserve and the priority are taken when it is
# made).
[* | op:int] -> [*]
word b-def-write
    let op in
        op match
            [0] => cpop-flag "ct-def-set-flag" md-cpop-flag nip nip let on bit in 0 bit 0 on end
            [1] => "[definition-argument-type] ct-def-set-priority expects an integer priority" 0 cpop-int-as 0 swap 7 0
            [2] => "ct-def-rename" cpop-string-for 1 swap 7 0
            [3] => "ct-def-set-body" md-cpop-text nip nip 1 swap 7 0
            [4] => "ct-def-wrap" md-cpop-text nip nip "ct-def-wrap" md-cpop-text nip nip let af bf in 1 bf 1 af end
            [5] => cpop "ct-def-tag" cpop-string-for let k v t in 1 t k v end
            [_] => "ct-def-set-effect" cpop-effect-count "ct-def-set-effect" cpop-effect-count let o i in 0 i 0 o end
        end
        op md-op-name md-cpop-h nip nip
        let k1 v1 k2 v2 e in
            e -1 == if
                # (taken when it is made, as the modifiers of these names)
                op 0 == v1 128 == and v2 and if md-inl 1 ! ret end
                op 0 == v1 512 == and v2 and if pres 1 ! ret end
                op 1 == if prio v1 ! prio-set 1 ! ret end
                op 1000 + k1 v1 k2 v2 md-queue ret
            end
            op k1 v1 k2 v2 e md-apply
        end
    end
end

# A change b-def-write reads made to the definition.
[*, op:int, k1:int, v1:any, k2:int, v2:any | entry:Entry] -> [*]
word md-apply
    let op k1 v1 k2 v2 e in
        op 2 == if ct-held-n 1 +! else e ct-held-entry end
        op md-op-name
        let wa wn in
            op match
                [0] => e v1 v2 md-set-flag
                [1] => 11 e cpush 0 v1 cpush wa wn 1 b-def-set-priority cpop 2drop
                [2] => 11 e cpush 1 v1 cpush 1 b-rename cpop 2drop
                [3] => wa wn e md-word-check e v1 md-set-body
                [4] => wa wn e md-word-check
                       e md-body-of
                       let body in
                           ct-tb-n @
                           let s in
                               v1 str-text tb-append
                               v2 @ if " defer " tb-append v2 str-text tb-append " end" tb-append end
                               32 tb-byte
                               o-init so-obn @
                               v1 so-get 0 ob-copy
                               body so-get ct-tb-n @ s - ob-copy
                               body str-text tb-append
                               s tb-take dup rot ob-take
                               e swap md-set-body
                           end
                       end
                [5] => e v1 k2 v2 md-tag-add
                [_] => wa wn e md-word-check
                       e effect-of
                       dup 0 == if drop effs neffs @ SetEffect.[] neffs neffs @ 1 + ! end
                       let r:SetEffect in e as int r.key! v1 r.ins! v2 r.outs! end
            end
        end
    end
end

# ct-defs-tagged [* | tag:any] -> [* | handles:any]: in the order tagged.
[*] -> [*]
word b-defs-tagged
    "ct-defs-tagged" cpop-string-for list-make
    let t l in
        md-tags-n @ for
            md-tags @ md-tags-n @ r@ - ModTag.[]
            let q:ModTag in
                q.tag@ str-text t str-text s= if l 11 q.entry@ list-push end
            end
        end
        2 l cpush
    end
end

# An error at the token read last (not the one the
# parser dispatched).
[*, msg-addr:ptr | msg-len:int] -> [*]
word tok-fail
    dg-col tok @ col-of ! dg-len tok @ tok-len @ cp-count ! dg-line tok-line @ !
    0 0 file @ tok-line @ fail-at
end

# 'preserve' (the token) followed by a definition, checked.
[*] -> [*]
word preserve-check
    pres @ if
        "[definition-modifier-invalid] duplicate 'preserve' before definition" tok-fail
    end
    peek-token
    let pa pn in
        pa pn "word" s= pa pn ":asm" s= or not if
            "[definition-modifier-invalid] 'preserve' must be followed by 'word' or ':asm'" tok-fail
        end
    end
end

# The forms of the input, an error the parser may go on after skipping to
# the next one
[*] -> [*]
word compile-top
    md-pend-n @ if md-nest else compile-top-1 end
end

global md-pend0     # md-pend and md-q of the text's own definitions
global md-q0

# compile-top while modifiers wait for a definition (compile-time code
# their handler ran reads a text): they wait for one after it.
[*] -> [*]
word md-nest
    md-pend-n @ md-q-n @ md-inl @ md-pend @ md-q @
    let n qn inl p q in
        md-pend-n 0 ! md-q-n 0 ! md-inl 0 !
        md-pend 64 ModUse.size * ct-alloc ! md-q 1024 ModChange.size * ct-alloc !
        compile-top-1
        md-pend-n n ! md-q-n qn ! md-inl inl ! md-pend p ! md-q q !
    end
end

[*] -> [*]
word compile-top-1
    jb @ jb 8 + @ jb 16 + @ jb 24 + @ jb 32 + @ jb-on @ emit-src @ rw-snap @
    tr-save
    let j0 j1 j2 j3 j4 j5 es rs t0 t1 t2 t3 in
        jb-on 1 !
        # (after an error: no modifier's handler runs, the rules are those
        # of the text's start)
        jb-set if md-ctx 0 ModUse.place! md-ctx 0 ModUse.tok! rs rw-in end
        t0 t1 t2 t3 tr-restore
        compile-forms
        jb j0 ! jb 8 + j1 ! jb 16 + j2 ! jb 24 + j3 ! jb 32 + j4 ! jb-on j5 !
        emit-src es !
    end
end

[*] -> [*]
word compile-forms
    # (the parser's input, after an error in a text read on its own too;
    # no expansion running, no immediate word)
    pl-off 0 ! pl-floor 0 ! 0 own-text! hk-name 0 ! xr-ct 0 ! xr-pend 0 ! xp-n 0 ! pv-lg 0 ! pl-fr 0 ! emit-src 0 ! md-eb 0 !
    pi-on @ if pi-continue end
    begin
        pi-at @ if cur @ pi-at @ - pi-end @ pi-at @ - u<= if pi-here end end
        rec-mark
        md-eb @ if md-flush end
        ct-pend-n @ 0 > if
            ct-pend ct-pend-n @ ct-str
            ct-pend-n 0 !
            bd-pend-n @ if
                dup str-text drop bodies-placed
                bd-read-a over str-text drop ! bd-read-e over str-text + !
            end
            str-text over + sb-pa 2 pick ! sb-pe over ! push-input
            # (not a macro's own text)
            top-call @ if top-call @ lex-drop 0 top-call! end
        end
        token
        file @ pi-file @ == if tok-line @ pi-form! end
        disp-set
        decl-turn
        md-pend-n @ if md-pend-check end
        tok-len @ 0 == if
            ns-eof-check
            ef-alone
            break
        end
        ef-pend @ if tok @ tok-len @ ef-no-word? if ef-alone end end
        # (top-level code's taken back below)
        kept-n kept-n @ 1 + !
        prio-check
        rewrite? if
            continue
        end
        "private" tok= if
            compile-private continue
        end
        ns-popen @ if
            "end" tok= ctl-n @ ctl-base @ <= and if
                compile-private-end continue
            end
        end
        "word" tok= if
            md-inl @ if
                md-inl 0 ! compile-inline
            else
                tr @ if tr-tsc compile-word tr-def-parsed else compile-word end
            end
            md-after-def continue
        end
        ":asm" tok= if
            md-inl @ if
                md-inl 0 ! force-inline 1 ! compile-asm force-inline 0 !
            else
                tr @ if tr-tsc compile-asm tr-def-parsed else compile-asm end
            end
            md-after-def continue
        end
        ":py" tok= if
            body-form? drop continue
        end
        "import" tok= if
            compile-import "import" decl-note continue
        end
        "const" tok= if
            "const" decl-note compile-const continue
        end
        # (a definition of the name keeps it)
        "embed" tok= and-if find-word 0 == end if
            "embed" decl-note compile-embed continue
        end
        type-keyword? if
            "type" decl-note compile-kind continue
        end
        # (not only at a line's start: the words `emit` writes are one line)
        "[" tok= if ef-starts? else ef-token? end if
            compile-effect continue
        end
        "no-effects" tok= and-if find-word 0 == end if
            file @ if file @ ef-quiet-add end continue
        end
        "extern" tok= if
            compile-extern "extern" decl-note continue
        end
        # (a flags line's: one in a line, after other text, is a word as
        # any other)
        "flags" tok= tok @ first-on-line? and if
            "flags" decl-note compile-flags continue
        end
        "callback" tok= if
            "callback" decl-note cb-only 0 ! compile-callback continue
        end
        "cimport" tok= if
            "cimport" decl-note compile-cimport continue
        end
        "struct" tok= if
            "struct" decl-note compile-struct continue
        end
        "cstruct" tok= if
            "cstruct" decl-note 0 compile-cstruct continue
        end
        "cunion" tok= if
            "cunion" decl-note 1 compile-cstruct continue
        end
        md-n @ if md-top? if continue end end
        "immediate" tok= "compile-only" tok= or if
            # (none before it: an error)
            last-def @ 0 == if
                "immediate" tok= if
                    "[definition-modifier-invalid] immediate used without a preceding definition"
                else
                    "[definition-modifier-invalid] compile-only used without a preceding definition"
                end
                tok-fail
            end
            last-def-elsewhere? if
                "immediate" tok= if
                    "[definition-modifier-invalid] immediate must follow a definition in this file"
                else
                    "[definition-modifier-invalid] compile-only must follow a definition in this file"
                end
                tok-fail
            end
            0 decl-check
            last-entry @ "immediate" tok= mod-ct-flag
            continue
        end
        "on-event" tok= if
            compile-on-event continue
        end
        "emit-event" tok= if
            compile-emit-event continue
        end
        "compile-time" tok= if
            ct-only-last
            last-entry 0 !
            # (the one a directive ran last: --ct-run-main does not run main
            # again)
            0 compile-time-now ct-ran-entry swap ! continue
        end
        "static-assert" tok= if
            last-entry 0 !
            compile-static-assert continue
        end
        "noinline" tok= if
            # (not copied into its callers by the optimizer)
            last-def @ 0 == if "[definition-modifier-invalid] 'noinline' must follow a definition" tok-fail end
            last-def-elsewhere? if "[definition-modifier-invalid] 'noinline' must follow a definition in this file" tok-fail end
            0 decl-check
            last-entry @ Entry.flags.addr dup @ 0x40000000 bor !
            continue
        end
        "noreturn" tok= if
            # (a path does not go on after a call of it: the checks and
            # lints read it)
            last-def @ 0 == if "[definition-modifier-invalid] 'noreturn' must follow a definition" tok-fail end
            last-def-elsewhere? if "[definition-modifier-invalid] 'noreturn' must follow a definition in this file" tok-fail end
            1 decl-check
            last-def @ Entry.flags.addr dup @ 0x800000000 bor !
            continue
        end
        "pure" tok= if
            # (no memory writes, no syscalls, only pure calls: pure-check;
            # a call with literal arguments is folded, rc-fold-pure)
            last-def @ 0 == if "[definition-modifier-invalid] 'pure' must follow a definition" tok-fail end
            last-def-elsewhere? if "[definition-modifier-invalid] 'pure' must follow a definition in this file" tok-fail end
            1 decl-check
            last-def @ Entry.flags.addr dup @ 0x200000000000 bor !
            continue
        end
        "wrapping" tok= if
            # (its arithmetic may overflow: --check-overflow leaves it)
            last-def @ 0 == if "[definition-modifier-invalid] 'wrapping' must follow a definition" tok-fail end
            last-def-elsewhere? if "[definition-modifier-invalid] 'wrapping' must follow a definition in this file" tok-fail end
            2 decl-check
            last-def @ Entry.flags.addr dup @ 0x2000000000000 bor !
            continue
        end
        "must-use" tok= if
            # (its result is to be used: a drop of it is the must-use lint's)
            last-def @ 0 == if "[definition-modifier-invalid] 'must-use' must follow a definition" tok-fail end
            last-def-elsewhere? if "[definition-modifier-invalid] 'must-use' must follow a definition in this file" tok-fail end
            1 decl-check
            last-def @ Entry.flags.addr dup @ 0x100000000000 bor !
            continue
        end
        "takes-format" tok= if
            # (its last input is a printf format: see l2s_fmt.sl)
            last-def @ 0 == if "[definition-modifier-invalid] 'takes-format' must follow a definition" tok-fail end
            last-def-elsewhere? if "[definition-modifier-invalid] 'takes-format' must follow a definition in this file" tok-fail end
            1 decl-check
            last-def @ Entry.flags.addr dup @ 0x1000000000000 bor !
            continue
        end
        "returns-twice" tok= if
            # (its call may be gone on from again later, as get_addr's: -O3
            # does not take a word calling it)
            last-def @ 0 == if "[definition-modifier-invalid] 'returns-twice' must follow a definition" tok-fail end
            last-def-elsewhere? if "[definition-modifier-invalid] 'returns-twice' must follow a definition in this file" tok-fail end
            1 decl-check
            last-def @ Entry.flags.addr dup @ 0x1000000000 bor !
            continue
        end
        # (the next definition kept whole)
        "preserve" tok= if
            preserve-check
            pres 1 ! continue
        end
        "runtime-only" tok= "runtime" tok= or if
            last-def @ 0 == if
                "[definition-modifier-invalid] runtime used without a preceding definition" tok-fail
            end
            last-def-elsewhere? if
                "[definition-modifier-invalid] runtime must follow a definition in this file" tok-fail
            end
            0 decl-check
            last-entry @ mod-runtime-only
            continue
        end
        last-entry 0 !
        "macro" tok= if
            "macro" decl-note compile-macro continue
        end
        "inline" tok= if
            # (the next token looked at, not read)
            peek-token
            let pa pn in
                pa pn "word" s= pa pn ":asm" s= or pa pn "preserve" s= or not if
                    "[definition-modifier-invalid] 'inline' must be followed by 'word', ':asm', or 'preserve'" fail
                end
            end
            token
            ":asm" tok= if
                force-inline 1 !
                compile-asm
                force-inline 0 !
                md-after-def continue
            end
            "preserve" tok= if
                preserve-check
                token
                pres 1 !
            end
            ":asm" tok= if
                force-inline 1 !
                compile-asm
                force-inline 0 !
                md-after-def continue
            end
            "word" tok= not if
                "[definition-modifier-invalid] 'inline' must be followed by 'word', ':asm', or 'preserve'" fail
            end
            compile-inline md-after-def continue
        end
        "priority" tok= if
            pr-tok dsp @ ! pr-len dsp-len @ ! pr-line dsp-line @ ! pr-file dsp-file @ !
            token parse-number? not if
                ct-tb-n @
                let s in
                    "[parser-priority-invalid] invalid priority '" tb-append tok @ tok-len @ tb-append "' at " tb-append
                    tb-tok-at
                    s tb-take str-text fail
                end
            end
            prio swap ! prio-set 1 !
            continue
        end
        control-override? if
            continue
        end
        find-word dup 0 != if
            dup Entry.kind@ 5 == if
                top-code? and-if mdepth @ mfloor @ <= end if
                    top-call @ dup if lex-drop else drop end
                    lex-keep top-call! nwords @ top-call-words!
                end
                expand-macro continue
            end
            dup Entry.kind@ 6 == if
                # (in the library's eval, in a run word: what it emits is
                # top-level code's)
                top-code? if drop top-run continue end
                "enum" tok= if "enum" decl-note
                elif "bits" tok= if "bits" decl-note
                elif "variant" tok= if "variant" decl-note
                elif "global" tok= if "global" decl-note
                elif "sized_global" tok= if "sized_global" decl-note
                end
                ct-use continue
            end
        end
        drop
        "end" tok= if
            # (a block compile-time code opened here: the end closes it; the
            # operations it places are top-level code's)
            ctl-n @ ctl-base @ > if ctl-fr ctl-n @ 1 - BlockFrame.[] BlockFrame.frame@ else 0 end
            dup if
                "close_ops" map-lookup drop
                over 2 == and-if dup @ 0 != end
                let k l some in
                    some if
                        "[emission-top-level-form] top-level literals or word references are not supported yet" fail-tok
                    end
                end
                close-ctl-frame continue
            end
            drop
            ct-tb-n @
            let s in
                "[parser-unexpected-end] unexpected 'end' at " tb-append tb-tok-at top-end-hint
                s tb-take str-text fail-tok
            end
        end
        top-code? and-if top-eval @ 3 == if effect-ahead? not else 1 end end if kept-n kept-n @ 1 - ! top-run continue end
        top-check
    again
end

# Code outside a definition (the token its first): read as the body of its
# <top> up to the next form, so the parser's errors in it are a definition's;
# its code dropped (the first token an error of the emission, top-form-check).
[*] -> [*]
word top-check
    top-form
    top-entry @ 0 == if
        Entry.size halloc
        let e:Entry in
            e Entry.size 0 fill-bytes
            e "<top>" drop Entry.name! 5 e.name_len! -1 e.label!
            top-entry e !
        end
    end
    cur tok @ ! lineno tok-line @ ! tok-count tok-pc @ !
    on @ cur-def @
    let oon ocd in
        top-lgm lg-mute @ ! top-on on @ !
        lg-mute lg-mute @ 1 + !
        li-enter wdepth 0 ! brk -1 ! floor 0 ! lab-n 0 ! lab-floor 0 ! lab-x 0 ! lst-n 0 !
        cur-def top-entry @ !
        top-ctl ctl-n @ 1 + !
        -1 0 0 block-body
        top-ctl 0 !
        dup 0 == if
            ct-tb-n @
            let s in
                "[parser-unexpected-end] unexpected 'end' at " tb-append tb-tok-at top-end-hint
                s tb-take str-text fail-tok
            end
        end
        4 expect
        li-leave
        top-entry @ lab-check
        lg-mute lg-mute @ 1 - !
        cur-def ocd !
        on oon !
    end
end

# White space and comments, nothing else (as skip).
[*, a:ptr | n:int] -> [* | bool]
word only-comments?
    let a n in
        while n 0 > do
            a u8@ '#' == if
                while n 0 > and-if a u8@ '\n' != end do 1 a+! -1 n+! end
            else
                a u8@ is_space? not if 0 ret end
                1 a+! -1 n+!
            end
        end
    end
    1
end

# Something was read after the macro texts that have ended since mdepth was
# that.
[* | depth:int] -> [* | bool]
word top-past?
    let d in
        while d 47 shr mdepth @ 47 shr > do
            d 0x7fffffffffff band as InputFrame
            let m:InputFrame in
                m.cur@ m.depth@ 47 shr mdepth @ 47 shr > if m.end@ else cur @ end over - only-comments? not if 1 ret end
                m.depth@ d!
            end
        end
    end
    0
end

# Top-level code in the library's eval (the token its first): a run
# word, as compile-word compiles a word, its body read up to the next form.
[*] -> [*]
word top-run
    # (the first token of a macro's text, whose code may go on after the call:
    # the word calls the macro)
    mdepth @ mfloor @ > top-call @ 0 != and nwords @ top-call-words @ == and if
        tok-count @
        top-call @ lex-back 0 top-call!
        cur tok @ ! lineno tok-line @ ! tok-count tok-count @ 1 - !
        # (the expansion is not put in again with it)
        tok-count @ swap pl-forget token
    end
    cur tok @ ! lineno tok-line @ ! tok-count tok-pc @ !
    top-n top-n @ 1 + !
    ct-tb-n @
    let s in
        "__l2s_top_" tb-append top-n @ tb-dec
        s tb-take str-text
    end
    tok-line @ mdepth @ src-end @ cur @
    let na nn tl depth send from in
        top-line tl !
        tok na ! tok-len nn !
        kw-addr tok @ !
        wordno nwords @ !
        last-on on @ !
        last-nrefs nrefs @ !
        add-word last-entry over ! last-def over !
        dup "regular" publish-def
        dup ct-record
        put-def-label
        last-entry @ checks-enter
        li-enter wdepth 0 ! brk -1 ! floor 0 ! lab-n 0 ! lab-floor 0 ! lab-x 0 ! lst-n 0 !
        cur-def @
        cur-def last-entry @ !
        in-rword 1 ! ct-taint 0 !
        last-entry @ lg-begin
        top-ctl ctl-n @ 1 + !
        -1 0 0 block-body
        top-ctl 0 !
        dup 0 == if
            ct-tb-n @
            let s in
                "[parser-unexpected-end] unexpected 'end' at " tb-append tb-tok-at top-end-hint
                s tb-take str-text fail-tok
            end
        end
        4 expect
        last-entry @ swap lg-end
        cur-def swap !
        last-entry @ lab-check
        last-entry @ Entry.ct@ cur @ CtBody.until!
        # (a library that has asked for it may show it)
        top-eval @ 3 == if last-entry @ from cur @ ds-note end
        # (the REPL runs its text, which is one piece)
        top-eval @ 2 == and-if mdepth @ 47 shr depth 47 shr < end if
            depth top-past? if
                "[emission-top-level-form] a macro that makes a definition and then code: its code cannot go on after the macro (call it from a word)" fail-tok
            end
            last-entry @ Entry.ct@ send CtBody.until!
        end
        in-rword 0 !
        rc-st? if 15 0 0 rc-put else
            checks-ret
            "    ret" say
        end
        last-entry @ checks-leave
        li-leave
        rc-end
        # (a compile-only word it uses: an error once the text is read)
        ct-taint @ if
            taints last-entry @ dict - Entry.size / Taint.[]
            let t:Taint in
                taint-name @ t.name! taint-len @ t.name_len! taint-file @ t.file!
                taint-line @ t.line! taint-col @ t.col! 1 t.has! taint-via @ t.via!
            end
        end
        "regular" wce-n swap ! wce-a swap !
        last-entry @ 0 pv-form
        last-entry @ publish
        top-list @ top-cnt @ 8 * + last-entry @ !
        top-cnt top-cnt @ 1 + !
        last-entry 0 !
    end
end

# "LINE:COLUMN" of the token.
[*] -> [*]
word tb-tok-at tok-at swap tb-dec ":" tb-append tb-dec end

# And of the token dispatched.
[*] -> [*]
word tb-dsp-at dsp-at swap tb-dec ":" tb-append tb-dec end

# A token outside a definition that is no form, an error of the emission (the
# first, reported once the input is read)
[*] -> [*]
word top-form
    tl-file @ 0 == if
        tl-tok tok @ ! tl-len tok-len @ ! tl-line tok-line @ ! tl-file file @ ! tl-col tok-column !
        xi-used @ if tok-place let l c f in f if tl-line l ! tl-col c 1 + ! tl-file f ! end end end
    end
end

# The error of a token outside a definition, if one was read.
[*] -> [*]
word top-form-check
    tl-file @ 0 != dg-errs @ 0 == and if
        ct-tb-n @
        let s in
            tok tl-tok @ ! tok-len tl-len @ !
            "[emission-top-level-form] " tb-append
            tok @ u8@ '`' == and-if bq-tok? end if
                # (at its first $( when it has one: the code there)
                tl-tok @ 1 +
                let q in
                    while q 1 + tl-tok @ tl-len @ + < and-if q u8@ '$' == q 1 + u8@ '(' == and q 1 - u8@ '\\' != and not end do 1 q+! end
                    q 1 + tl-tok @ tl-len @ + < if tl-col q col-of ! end
                end
            end
            # (`here` too: a literal of its place)
            tok @ u8@ '"' == tok @ u8@ '`' == or tl-op @ or parse-number nip or parse-float nip or "here" tok= or if
                "top-level literals or word references are not supported yet" tb-append
                hab-constant
            else
                find-word 0 != if "word '" else "unknown word '" end tb-append tl-tok @ tl-len @ tb-append
                find-word 0 != if "' used outside a definition" else "' outside a definition" end tb-append
            end
            tl-op @ find-word 0 != or if 0 else
                tok @ tok-len @ hab-form tl-line @ tl-col @ tok @ tok-len @ cp-count hab-tell
                dup 0 == if drop tok @ tok-len @ std-hint end
            end if
            else
                "only definitions (word, :asm, ...) may appear at the top level" note+
                "[" tok= if "an effect above a word is written `[*, int | int] -> [* | int]`, with `[*]` for nothing" help+ end
            end
            # (the input's last token came from expansions: as deep)
            ltok-depth @ 47 shr dup 0 > if
                ct-tb-n @
                let d t in
                    "during macro expansion depth " tb-append d tb-dec
                    t tb-take str-text note+
                end
            else
                drop
            end
            dg-col tl-col @ ! dg-len 1 ! dg-line tl-line @ ! dg-noctx 1 !
            s tb-take str-text 0 0 tl-file @ tl-line @ fail-at
        end
    end
end

# "word 'NAME' is IS and WHAT"
# (WHAT "cannot be " for the modifier read): an error.
[*, what-addr:ptr, what-n:int, entry:Entry, is-addr:ptr | is-n:int] -> [*]
word modifier-conflict
    ct-tb-n @
    let wa wn e:Entry ia in2 s in
        # (a runtime-only word made immediate or compile-only: the message has
        # no code, its code the one "is runtime-only" gives)
        ia in2 "runtime-only" s= if "[ct-runtime-only-target]" else "[definition-modifier-invalid]" end tb-append
        " word '" tb-append e.name@ e.name_len@ tb-append "' is " tb-append
        ia in2 tb-append " and " tb-append wa wn tb-append
        wn 10 == if
            tok @ tok-len @ tb-append
        end
        s tb-take str-text fail-tok
    end
end
