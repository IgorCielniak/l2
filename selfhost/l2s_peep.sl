# Of l2s.sl, the compiler: the pass over the code written.

# A label's line in the region read (ao-labs).
struct AsmLabel
    field name ptr
    field name_len int
    field line int
end

# A label that maps to another (see ao-alias).
struct AsmAlias
    field name ptr
    field name_len int
    field to ptr
    field to_len int
end

# A cell of the data stack the pass follows (ao-cells).
struct AsmCell
    field cell int
    field count int         # the registers that hold it
    field regs u8 16        # (rule G: the line of the last store to it, a cell)
end

# What memory an operand names (see ao-mem-kind).
struct AsmMem
    field cell int
    field kind int          # 0 none, 1 not a cell of the data stack, 2 a cell
end

# What a line of the code is (ao-line-rec), its text before it.
struct AsmLine
    field class int         # 1 a label alone, 2 an instruction, 3 other code, 4
                            # blank or a comment
    field len int           # the mnemonic's length and it, in lower case
    field mnem u8 32
    field facts int         # (see ao-facts)
    field fam0 int          # the first operand's register, and 64-bit register
    field g0 int
    field g1 int            # the second's 64-bit register
    field mems AsmMem 2     # the memory the two name
    field imm1 int          # the second's value
    field more int          # of an instruction 1 when it goes (A), 2 when an
                            # operand may name a definition's own label; 1 for a
                            # line with nothing on it
    field text ptr          # the line
    field text_len int
    field nops int          # its operands (as many as there are; of a label its name)
    field ops Text 8
end

# ---- The pass over the code written ----------------------------------------
#
# Over each definition's code once it is written (not -O0, --fast-build or
# --no-asm-opt), up to ten rounds until nothing changes: (A) no-ops, self
# moves and trivial arithmetic go; (B) jumps to a jmp go to its target, and
# a jmp to the next label goes; (C) code after jmp, ret or ud2 up to the
# next label goes (an align stays); (D) `jcc L1; jmp L2; L1:` becomes
# `jncc L2; L1:`; (E) of adjacent labels, one nothing names goes and its
# users take the next; (F) a load of a data stack cell a register holds
# becomes a move from it (or goes); (G) a store to a cell stored again
# before anything reads it goes.  Runs of blank lines become one.
# L2_OPT_DISABLE names the rules to leave out ("asm nop", ...). Only a
# definition's own labels (L_..., .name) may go: a word's label stays.

var ao-l                        # the lines' records (a cell each), how many, the room
var ao-ln
var ao-lcap
var ao-mem                      # the records, how much of the room for them is used
var ao-mn-used
var ao-mcount                   # how many are in the table at its start (AO_MEMO)
var ao-cur:AsmLine              # the record of the line read (ao-rec)
var ao-cell-k                   # a data stack cell's offset read
var ao-asks                     # what a line of the region has for a rule (see ao-ask)
var ao-chg                      # the changes the rules made to lines, and the regions begun
var ao-ran 56                   # by rule: that count after it last ran and changed nothing
var ao-labs:AsmLabel            # the labels, how many, the room
var ao-labn
var ao-labcap
var ao-cells:AsmCell            # the data stack cells registers hold
var ao-celln                    # (F) or that were stored to (G)
var ao-offs                     # the rules off (bits; 1 << 62: read)
var ao-off                      # r12's offset from where the run began
[*] -> [* | ptr]
inline word ao-mn ao-cur@ AsmLine.len.addr end
[*] -> [* | ptr]
inline word ao-mb ao-cur@ AsmLine.mnem.addr end
[*] -> [* | ptr]
inline word ao-nops ao-cur@ AsmLine.nops.addr end
[*] -> [* | Text]
inline word ao-ops ao-cur@ AsmLine.ops.addr end

# The rule is on (1 nop, 2 self-move, 4 trivial-arith, 8
# thread-jumps, 16 jump-to-next, 32 unreachable, 64 invert-branch, 128
# label-collapse, 256 forward-loads, 512 dead-stores, 1024 blank-runs).
[* | bit:int] -> [* | bool]
word ao-on?
    ao-offs @ 0x4000000000000000 band 0 == if
        0x4000000000000000
        "asm nop" rc-rule-off? if 1 bor end
        "asm self-move" rc-rule-off? if 2 bor end
        "asm trivial-arith" rc-rule-off? if 4 bor end
        "asm thread-jumps" rc-rule-off? if 8 bor end
        "asm jump-to-next" rc-rule-off? if 16 bor end
        "asm unreachable" rc-rule-off? if 32 bor end
        "asm invert-branch" rc-rule-off? if 64 bor end
        "asm label-collapse" rc-rule-off? if 128 bor end
        "asm forward-loads" rc-rule-off? if 256 bor end
        "asm dead-stores" rc-rule-off? if 512 bor end
        "asm blank-runs" rc-rule-off? if 1024 bor end
        ao-offs swap !
    end
    ao-offs @ band 0 ==
end

[* | c:int] -> [* | bool]
word ao-space? dup 32 == over 9 >= rot 13 <= band bor end
# Lower case.
[* | c:int] -> [* | c:int]
word ao-lc dup 'A' >= over 'Z' <= band if 32 + end end
# How many of the characters from addr on can stand in a label's name (letters, digits, _ . $ @).
[*, addr:ptr:rsi | n:int:rcx] -> [* | count:int:rax]
:asm ao-label-run {
    xor eax, eax
    test rcx, rcx
    jle .done
    mov r9, 288019338638655488
    mov r10, 576460745995190271
.loop:
    movzx r8d, byte [rsi + rax]
    test r8b, r8b
    js .done
    mov r11, r9
    test r8b, 64
    cmovnz r11, r10
    bt r11, r8
    jnc .done
    inc rax
    cmp rax, rcx
    jl .loop
.done:
}
;

# Without the blanks around.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word ao-trim
    let a n in
        while n 0 > and-if a u8@ ao-space? end do 1 a+! -1 n+! end
        while n 0 > and-if a n + 1 - u8@ ao-space? end do -1 n+! end
        a n
    end
end

# A label's name.
[*, addr:ptr | n:int] -> [* | bool]
word ao-label-name?
    let a n in
        n 0 > a n ao-label-run n == and
    end
end

# A label alone on the line.
[*, addr:ptr | n:int] -> [*, la:ptr, ln:int | bool]
word ao-label-only
    ao-trim
    let a n in
        n 2 < if 0 0 0 ret end
        a n + 1 - u8@ ':' != if 0 0 0 ret end
        a n 1 - ao-label-name? not if 0 0 0 ret end
        a n 1 - 1
    end
end

# Line i's record.
[* | i:int] -> [* | rec:AsmLine]
inline word ao-rec ao-l @ swap 8 * + @ as AsmLine end

# Line i.
[* | i:int] -> [*, addr:ptr | n:int]
word ao-line ao-rec dup AsmLine.text@ swap AsmLine.text_len@ end

# What line i is.
[* | i:int] -> [* | k:int]
inline word ao-class ao-rec AsmLine.class@ end

# Line i is a label alone.
[* | i:int] -> [* | bool]
word ao-label? ao-class 1 == end

# Line i is code (not blank, not a comment).
[* | i:int] -> [* | bool]
word ao-code-line? ao-class 4 != end

[*] -> [* | int]
inline word AO_MEMO 8192 end       # the table's slots (4 bytes each: a record's place, 0 none)

# The text's hash, 8 bytes at a time (the last ones may be read twice).
[*, addr:ptr:rsi | n:int:rcx] -> [* | h:int:rax]
:asm line-hash {
    mov rax, rcx
    mov r8, 0x9e3779b97f4a7c15
    cmp rcx, 8
    jl .short
    lea r9, [rsi + rcx - 8]
.cell:
    xor rax, [rsi]
    imul rax, r8
    mov rdx, rax
    shr rdx, 29
    xor rax, rdx
    add rsi, 8
    cmp rsi, r9
    jb .cell
    xor rax, [r9]
    jmp .last
.short:
    xor edx, edx
.byte:
    test rcx, rcx
    jle .in
    shl rdx, 8
    movzx r9d, byte [rsi]
    or rdx, r9
    inc rsi
    dec rcx
    jmp .byte
.in:
    xor rax, rdx
.last:
    imul rax, r8
    mov rdx, rax
    shr rdx, 32
    xor rax, rdx
}
;

# What the rules ask of a region's lines, each line's together in ao-asks: 1 one that
# goes (A), 2 a jump (B, D), 4 a label, 8 more labels than one (E).
[* | rec:AsmLine] -> [*]
word ao-ask
    let r:AsmLine in
        r.class@ 2 == if
            r.more@ 1 band r.facts@ 9 shr 2 band bor r.mnem.addr u8@ 'j' == 1 shl bor
        elif r.class@ 1 == if
            ao-asks @ 1 shl 8 band 4 bor
        else ret end
        ao-asks @ bor ao-asks swap !
    end
end

# The record of a line with that text that was read before (0: none), and its place
# in the table.
[*, addr:ptr | n:int] -> [*, rec:AsmLine|0 | h:int]
word ao-line-known
    2dup line-hash
    let a n h in
        begin
            h AO_MEMO 1 - band h!
            ao-mem @ h 4 * + u32@
            dup 0 == if h ret end
            ao-mem @ + as AsmLine
            dup AsmLine.text@ over AsmLine.text_len@ a n s= if h ret end
            drop
            1 h+!
        again
    end
end

# A new one for the text, kept at that place.
[*, addr:ptr, n:int | h:int] -> [* | rec:AsmLine]
word ao-line-kept
    -rot ao-line-new
    let h rec:AsmLine in
        # (a full table finds what it has)
        ao-mcount @ AO_MEMO 3 * 4 / < if
            ao-mcount ao-mcount @ 1 + !
            ao-mem @ h 4 * + rec ao-mem @ - u32!
        end
        rec
    end
end

# The line starts with a blank, or has nothing: no label.
[*, addr:ptr | n:int] -> [* | bool]
inline word ao-indented? 0 > if u8@ 33 < else drop 1 end end

# The record of a line with that text.  Code has the same lines over and
# over: one that starts with a blank (not a label) is found in a table by
# its text, read once; ao-memo-trim empties it.
[*, addr:ptr | n:int] -> [* | rec:AsmLine]
word ao-line-rec
    let a n in
        a n ao-indented? not if a n ao-line-new ret end
        a n ao-line-known
        let r:AsmLine h in
            r if r else a n h ao-line-kept end
        end
    end
end

# The records forgotten when they take more than 1 MiB (a definition's code
# is done: none is used).
[*] -> [*]
word ao-memo-trim
    ao-mem @ 0 == if
        ao-mem "ao-mem" grow-table !
        ao-mn-used AO_MEMO 4 * !
        ret
    end
    ao-mn-used @ 0x100000 < if ret end
    ao-mem @ AO_MEMO 4 * 0 fill-bytes
    ao-mn-used AO_MEMO 4 * ! ao-mcount 0 !
end

# A new record for the text, copied before it: what the line is, its
# mnemonic and operands and what the rules ask of them.
[*, addr:ptr | n:int] -> [* | rec:AsmLine]
word ao-line-new
    ao-mem @ ao-mn-used @ +
    let a0 n a in
        a0 a n copy-bytes
        a n + 7 + -8 band as AsmLine
        ao-cur@
        let r:AsmLine cur in
            ao-cur r !
            a r.text! n r.text_len! 0 r.more! 0 r.nops!
            a n ao-label-only
            let la ln ok in
                ok if
                    1 r.nops! 0 r.ops[] dup la Text.at! ln Text.len!
                    1
                else
                    a n ao-parse if
                        ao-facts
                        ao-a-drop? if 1 r.more! end
                        r.nops@ for
                            r@ 1 - ao-op ao-own-named? if r.more@ 2 bor r.more! end
                        end
                        2
                    else
                        0 r.nops!
                        a n ao-code? if 3 else a n ao-trim nip 0 == r.more! 4 end
                    end
                end
            end
            r.class!
            r.nops@ r.ops[] ao-mem @ - ao-mn-used swap !
            ao-cur cur !
            r
        end
    end
end

# The operand may name a label of the definition's own (see ao-own-label?).
[*, addr:ptr | n:int] -> [* | bool]
word ao-own-named?
    let a n in
        n for
            a r@ 1 - + u8@ dup '.' == if drop 1 ret end
            'L' == if r@ n < if a r@ + u8@ '_' == if 1 ret end end end
        end
        0
    end
end

# Code (not blank, not a comment).
[*, addr:ptr | n:int] -> [* | bool]
word ao-code?
    let a n in
        while n 0 > and-if a u8@ ao-space? end do 1 a+! -1 n+! end
        n 0 > and-if a u8@ ';' != end
    end
end

# Line i's text.
[*, i:int, addr:ptr | n:int] -> [*]
word ao-set
    ao-line-rec dup ao-ask ao-l @ rot 8 * + swap !
    ao-chg ao-chg @ 1 + !
end

# Line i blank.
[* | i:int] -> [*]
word ao-blank "" ao-set end

# Text onto ct-tb (the caller takes ct-tb-n back).
[*, addr:ptr | n:int] -> [*]
word ao-hold
    let a n in
        ct-tb ct-tb-n @ + a n memmove
        ct-tb-n ct-tb-n @ n + !
    end
end

# A cell onto ct-tb.
[* | any] -> [*]
word tb-qword
    ct-tb ct-tb-n @ + swap !
    ct-tb-n ct-tb-n @ 8 + !
end

# Operand i of the instruction read.
[* | i:int] -> [*, addr:ptr | n:int]
word ao-op ao-ops swap Text.[] dup Text.at@ swap Text.len@ end

# The mnemonic read is that.
[*, addr:ptr | n:int] -> [* | bool]
word ao-m? ao-mb ao-mn @ s= end

# Operand i is that.
[*, i:int, addr:ptr | n:int] -> [* | bool]
word ao-op? let i a n in i ao-op a n s= end end

# The text starts with the word (in any case).
[*, addr:ptr, n:int, word:ptr | wn:int] -> [* | bool]
word ao-prefix?
    let a n w wn in
        n wn < if 0 ret end
        wn for a wn + r@ - u8@ ao-lc w wn + r@ - u8@ != if 0 ret end end
        1
    end
end



# An instruction (not a directive, label or comment): its
# mnemonic and operands read.
[*, addr:ptr | n:int] -> [* | bool]
word ao-parse
    let a n in
        0
        let k in
            while k n < and-if a k + u8@ ';' != end do 1 k+! end
            k 512 >= if 0 ret end
            a k ao-trim n! a!
        end
        n 0 == if 0 ret end
        a u8@ '%' == if 0 ret end
        a n "section " ao-prefix? if 0 ret end
        a n "global " ao-prefix? if 0 ret end
        a n "extern " ao-prefix? if 0 ret end
        a n + 1 - u8@ ':' == if a n 1 - ao-label-name? if 0 ret end end
        0
        let m in
            while m n < and-if a m + u8@ dup 32 != swap 9 != band end do 1 m+! end
            m 32 >= if 0 ret end
            m for
                ao-mb m + r@ - a m + r@ - u8@ ao-lc u8!
            end
            ao-mn m !
            ao-nops 0 !
            a m + n m -
            let p l in
                begin
                    while l 0 > and-if p u8@ dup 32 == over 9 == bor swap ',' == bor end do 1 p+! -1 l+! end
                    l 0 == if break end
                    0
                    let e in
                        while e l < and-if p e + u8@ ',' != end do 1 e+! end
                        e
                        let t in
                            while t 0 > and-if p t + 1 - u8@ ao-space? end do -1 t+! end
                            t 0 > if
                                ao-nops @ 8 >= t 128 >= or if 0 ret end
                                ao-ops ao-nops @ Text.[] dup p Text.at! t Text.len!
                                ao-nops ao-nops @ 1 + !
                            end
                        end
                        e p+! l e - l!
                    end
                again
            end
        end
        1
    end
end

# Line i is an instruction (the current one).
[* | i:int] -> [* | bool]
inline word ao-parse-line ao-rec dup ao-cur! AsmLine.class@ 2 == end

# Line i as `mnemonic operand`, its indent kept.
[*, ma:ptr, mn:int, oa:ptr, on:bool | i:int] -> [*]
word ao-render
    let ma mn oa on i in
        i ao-line drop 0
        let la ind in
            while la ind + u8@ is? [32 | 9] do 1 ind+! end
            ct-tb-n @
            let s in
                ind 0 == if "    " ao-hold else la ind ao-hold end
                ma mn ao-hold " " ao-hold oa on ao-hold
                i ct-tb s + ct-tb-n @ s - ao-set
                ct-tb-n s !
            end
        end
    end
end

# The first line of code from i on (-1: none).
[* | i:int] -> [* | j:int]
word ao-next-code
    let i in
        while i ao-ln @ < do
            i ao-code-line? if i ret end
            1 i+!
        end
        -1
    end
end

# A 64-bit register's name (0 rax ... 15 r15).
[* | r:int] -> [*, addr:ptr | n:int]
word ao-reg-name
    match
        [0] => "rax" [1] => "rbx" [2] => "rcx" [3] => "rdx" [4] => "rsi" [5] => "rdi"
        [6] => "rbp" [7] => "rsp" [8] => "r8" [9] => "r9" [10] => "r10" [11] => "r11"
        [12] => "r12" [13] => "r13" [14] => "r14" [_] => "r15"
    end
end

# The bytes of a name of at most 8, in lower case when lc
# is 1, as a number (0: a longer name).
[*, addr:ptr, n:int | lc:int] -> [* | k:int]
word ao-key
    let a n lc in
        n 8 > n 0 == or if 0 ret end
        0
        n for
            8 shl a r@ 1 - + u8@ lc if ao-lc end bor
        end
    end
end

# The facts of a mnemonic of at most 8 letters, by its bytes (as
# ao-facts has them: its id, 256 when it only writes its first operand's
# register, 512 when it writes none).
[* | k:int] -> [* | v:int]
word ao-mnem-facts
    match
        [29794] => 512 [29295] => 261 [6513761] => 256 [6579297] => 259
        [6581857] => 256 [6714210] => 256 [7500642] => 256 [7368035] => 512
        [6514020] => 256 [6516329] => 256 [7368042] => 14 [6382956] => 258
        [7761773] => 257 [7107949] => 11 [6776174] => 256 [7368558] => 524
        [7630702] => 256 [7368560] => 256 [7628146] => 15 [7106418] => 256
        [7499634] => 256 [7102835] => 256 [7496051] => 265 [6447731] => 256
        [7104627] => 263 [7497843] => 264 [6452595] => 260 [3302517] => 16
        [7499640] => 262 [1819635049] => 10 [1752397168] => 512
        [1635018099] => 256 [1651795315] => 256 [1668572531] => 256
        [1702126963] => 256 [1735681395] => 256 [1819567475] => 256
        [1869899123] => 256 [1937007987] => 256 [2054448499] => 256
        [1953719668] => 512 [1734894456] => 13 [474181364833] => 17
        [482671555426] => 256 [418598841699] => 256 [422893808995] => 256
        [435778710883] => 256 [444368645475] => 256 [465843481955] => 256
        [495908253027] => 256 [525973024099] => 256 [500068219500] => 256
        [517333217133] => 256 [517450657645] => 256 [435426714995] => 256
        [435443492211] => 256 [435527378291] => 256 [435611264371] => 256
        [427054884211] => 256 [435644818803] => 256 [478594491763] => 256
        [495774360947] => 256 [525839132019] => 256 [500068219508] => 256
        [108226320886881] => 18 [111469273247075] => 256
        [111473568214371] => 256 [111495043050851] => 256
        [111516517887331] => 256 [111525107821923] => 256
        [126918270610787] => 256 [134614852005219] => 256
        [110468495994733] => 256 [128017463537520] => 256
        [_] => 0
    end
end

# The 64-bit register (0 rax ... 15 r15) of a register's name of
# any size, by its bytes in lower case (-1: none).
[* | k:int] -> [* | r:int]
word ao-reg-family
    match
        [26721] => 0 [27745] => 0 [30817] => 0 [7889253] => 0 [7889266] => 0
        [26722] => 1 [27746] => 1 [30818] => 1 [7889509] => 1 [7889522] => 1
        [26723] => 2 [27747] => 2 [30819] => 2 [7889765] => 2 [7889778] => 2
        [26724] => 3 [27748] => 3 [30820] => 3 [7890021] => 3 [7890034] => 3
        [26995] => 4 [6910821] => 4 [6910834] => 4 [7104883] => 4 [26980] => 5
        [7104868] => 5 [6906981] => 5 [6906994] => 5 [28770] => 6
        [7106658] => 6 [7365221] => 6 [7365234] => 6 [28787] => 7
        [7369573] => 7 [7369586] => 7 [7106675] => 7 [14450] => 8
        [6436978] => 8 [6568050] => 8 [7813234] => 8 [14706] => 9
        [6437234] => 9 [6568306] => 9 [7813490] => 9 [3158386] => 10
        [1647325554] => 10 [1680879986] => 10 [1999647090] => 10
        [3223922] => 11 [1647391090] => 11 [1680945522] => 11
        [1999712626] => 11 [3289458] => 12 [1647456626] => 12
        [1681011058] => 12 [1999778162] => 12 [3354994] => 13
        [1647522162] => 13 [1681076594] => 13 [1999843698] => 13
        [3420530] => 14 [1647587698] => 14 [1681142130] => 14
        [1999909234] => 14 [3486066] => 15 [1647653234] => 15
        [1681207666] => 15 [1999974770] => 15
        [_] => -1
    end
end

# The register of a 64-bit register's name, by its bytes (-1:
# none).
[* | k:int] -> [* | r:int]
word ao-reg64
    match
        [7889266] => 0 [7889522] => 1 [7889778] => 2 [7890034] => 3
        [6910834] => 4 [6906994] => 5 [7365234] => 6 [7369586] => 7
        [14450] => 8 [14706] => 9 [3158386] => 10 [3223922] => 11
        [3289458] => 12 [3354994] => 13 [3420530] => 14 [3486066] => 15
        [_] => -1
    end
end

# A 32-bit register's name, by its bytes (a write clears the
# upper half).
[* | k:int] -> [* | bool]
word ao-reg32?
    match
        [7889253] => 1 [7889509] => 1 [7889765] => 1 [7890021] => 1
        [6910821] => 1 [6906981] => 1 [7365221] => 1 [7369573] => 1
        [6568050] => 1 [6568306] => 1 [1680879986] => 1 [1680945522] => 1
        [1681011058] => 1 [1681076594] => 1 [1681142130] => 1
        [1681207666] => 1
        [_] => 0
    end
end


# The register of a 64-bit register's name (lower case), -1
# for none.
[*, addr:ptr | n:int] -> [* | r:int]
word ao-gpr64 0 ao-key ao-reg64 end

# A 32-bit register's name (a write clears the upper half).
[*, addr:ptr | n:int] -> [* | bool]
word ao-gpr32? 0 ao-key ao-reg32? end

# The 64-bit register (0 rax ... 15 r15) of a register's name
# of any size and case, -1 for none.
[*, addr:ptr | n:int] -> [* | r:int]
word ao-family dup 4 > if 2drop -1 ret end 1 ao-key ao-reg-family end

# The byte is in the text.
[*, addr:ptr, n:int | c:int] -> [* | bool]
word ao-has?
    let a n c in
        n for a n + r@ - u8@ c == if 1 ret end end
        0
    end
end

# Without the blanks before.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word ao-ltrim
    let a n in
        while n 0 > and-if a u8@ ao-space? end do 1 a+! -1 n+! end
        a n
    end
end

# [r12], [r12 + k] or [r12 - k] (qword or no size).
[*, addr:ptr | n:int] -> [*, k:int | bool]
word ao-stack-cell
    let a n in
        a n "qword" ao-prefix? and-if n 6 >= and-if a 5 + u8@ ao-space? end end if
            a 5 + n 5 - ao-ltrim n! a!
        end
        n 1 < if 0 0 ret end
        a u8@ '[' != if 0 0 ret end
        a 1 + n 1 - ao-ltrim n! a!
        a n "r12" ao-prefix? not if 0 0 ret end
        a 3 + n 3 - ao-ltrim n! a!
        0
        let k in
            n 0 > and-if a u8@ is? ['+' | '-'] end if
                a u8@
                let sign in
                    a 1 + n 1 - ao-ltrim n! a!
                    n 0 == if 0 0 ret end
                    a u8@ dup '0' < swap '9' > or if 0 0 ret end
                    while n 0 > and-if a u8@ is? ['0'..'9'] end do
                        k 10 * a u8@ '0' - + k! 1 a+! -1 n+!
                    end
                    sign '-' == if 0 k - k! end
                end
            end
            a n ao-ltrim n! a!
            n 1 != if 0 0 ret end
            a u8@ ']' != if 0 0 ret end
            k 1
        end
    end
end

# 0 no memory operand, 1 one not a data stack cell, 2 a cell
# (its offset: ao-cell-k).
[*, addr:ptr | n:int] -> [* | s:int]
word ao-mem-kind
    over over '[' ao-has? not if 2drop 0 ret end
    ao-stack-cell if ao-cell-k swap ! 2 else drop 1 end
end

# The digits' value (-1: not digits only).
[*, addr:ptr | n:int] -> [* | v:int]
word ao-digits
    0
    let a n v in
        n 0 == if -1 ret end
        n for
            a n + r@ - u8@
            dup '0' < over '9' > or if drop -1 ret end
            '0' - v 10 * + v!
        end
        v
    end
end

# The facts the rules ask of the instruction read (into its record): the
# mnemonic's id (1 mov, 2 lea, 3 add, 4 sub, 5 or, 6 xor, 7 shl, 8 shr, 9
# sar, 10 imul, 11 mul, 12 nop, 13 xchg, 14 jmp, 15 ret, 16 ud2, 17 align,
# 18 alignb; 256: it only writes its first operand's register, 512: it
# writes none, 1024: a jump, 2048: a lea naming r12), the first operand's
# register (and 64-bit register), the second's 64-bit register, what
# memory the first two name, the second's value (digits only).
[*] -> [*]
word ao-facts
    ao-mn @ 8 <= if
        ao-mb ao-mn @ 0 ao-key ao-mnem-facts
    else
        "prefetcht0" ao-m? "prefetchnta" ao-m? bor if 512 else 0 end
    end
    ao-jump-mnem? if 1024 bor end
    dup 255 band 2 == ao-nops @ 1 > and if
        0
        ao-nops @ 1 - for ao-nops @ r@ - ao-op ao-names-r12? bor end
        if 2048 bor end
    end
    ao-cur@ swap AsmLine.facts!
    ao-cur@
    let r:AsmLine in
        ao-nops @ 0 > if 0 ao-op ao-family 0 ao-op ao-gpr64 0 ao-op ao-mem-kind else -1 -1 0 end
        0 r.mems[] swap AsmMem.kind! r.g0! r.fam0!
        0 r.mems[] ao-cell-k @ AsmMem.cell!
        ao-nops @ 1 > if 1 ao-op ao-gpr64 1 ao-op ao-mem-kind 1 ao-op ao-digits else -1 0 -1 end
        r.imm1! 1 r.mems[] swap AsmMem.kind! r.g1!
        1 r.mems[] ao-cell-k @ AsmMem.cell!
    end
end

# The instruction's facts (as ao-facts has them).
[*] -> [* | v:int]
word ao-mid ao-cur@ AsmLine.facts@ end
[*] -> [* | int]
word ao-id ao-mid 255 band end
[*] -> [* | bool]
word ao-dw? ao-mid 256 band 0 != end
[*] -> [* | bool]
word ao-nw? ao-mid 512 band 0 != end
[*] -> [* | int]
word ao-fam0 ao-cur@ AsmLine.fam0@ end
[*] -> [* | int]
word ao-g0 ao-cur@ AsmLine.g0@ end
[*] -> [* | int]
word ao-g1 ao-cur@ AsmLine.g1@ end
# What memory operand i (0 or 1) names (see ao-mem-kind).
[* | i:int] -> [* | s:int]
word ao-mk ao-cur@ swap AsmLine.mems[] AsmMem.kind@ end
# The data stack cell operand i (0 or 1) names.
[* | i:int] -> [* | cell:int]
word ao-cell ao-cur@ swap AsmLine.mems[] AsmMem.cell@ ao-off @ + end
[*] -> [* | int]
word ao-imm1 ao-cur@ AsmLine.imm1@ end

# `add r12, K` or `sub r12, K` read: r12's offset moved by it.
[*] -> [* | bool]
word ao-r12-move?
    ao-id is? [3 | 4] ao-nops @ 2 == and not if 0 ret end
    ao-g0 12 != ao-imm1 0 < or if 0 ret end
    ao-id 3 == if ao-off ao-off @ ao-imm1 + ! else ao-off ao-off @ ao-imm1 - ! end
    1
end

# The label alone on line i.
[* | i:int] -> [*, la:ptr | ln:int]
inline word ao-label-name ao-rec 0 AsmLine.ops[] dup Text.at@ swap Text.len@ end

# The labels of the lines (for B).
[*] -> [*]
word ao-label-table
    ao-labn 0 !
    0
    let i in
        while i ao-ln @ < do
            i ao-label? if
                ao-labn @ ao-labcap @ >= if
                    ao-labcap ao-labcap @ 2 * 64 max !
                    ao-labs@ if ao-labs@ ao-labcap @ AsmLabel.size * hrealloc else ao-labcap @ AsmLabel.size * halloc end
                    ao-labs!
                end
                i ao-label-name ao-labs@ ao-labn @ AsmLabel.[]
                let na nn r:AsmLabel in na r.name! nn r.name_len! i r.line! end
                ao-labn ao-labn @ 1 + !
            end
            1 i+!
        end
    end
    ao-label-index
end

# The text's FNV-1a hash.
[*, addr:ptr:rsi | n:int:rcx] -> [* | h:int:rax]
:asm ao-lhash {
    mov rax, 1469598103934665603
    mov rdx, 1099511628211
    test rcx, rcx
    jle .done
.loop:
    movzx r8d, byte [rsi]
    xor rax, r8
    imul rax, rdx
    inc rsi
    dec rcx
    jnz .loop
.done:
}
;

# The labels' hash table (the first of a name kept, as a search from the
# first line finds).
[*] -> [*]
word ao-label-index
    16 while dup ao-labn @ 2 * < do 2 * end
    dup ao-lhcap @ > if
        ao-lht @ if ao-lht @ hfree end
        dup 8 * halloc ao-lht swap !
    end
    ao-lhcap swap !
    ao-lht @ ao-lhcap @ 8 * 0 fill-bytes
    0
    let i in
        while i ao-labn @ < do
            ao-labs@ i AsmLabel.[]
            let e:AsmLabel in
                e.name@ e.name_len@ ao-lhash ao-lhcap @ 1 - band
                begin
                    ao-lht @ over 8 * + @
                    dup 0 == if drop ao-lht @ swap 8 * + i 1 + ! break end
                    ao-labs@ swap 1 - AsmLabel.[]
                    dup AsmLabel.name_len@ e.name_len@ == and-if dup AsmLabel.name@ over AsmLabel.name_len@ e.name@ e.name_len@ s= end
                    nip if drop break end
                    1 + ao-lhcap @ 1 - band
                again
            end
            1 i+!
        end
    end
end

# The line of that label (-1: none).
[*, addr:ptr | n:int] -> [* | i:int]
word ao-label-at
    let a n in
        ao-labn @ 0 == if -1 ret end
        a n ao-lhash ao-lhcap @ 1 - band
        begin
            ao-lht @ over 8 * + @
            dup 0 == if 2drop -1 ret end
            ao-labs@ swap 1 - AsmLabel.[]
            dup AsmLabel.name_len@ n == if dup AsmLabel.name@ n a n s= if AsmLabel.line@ nip ret end end
            drop
            1 + ao-lhcap @ 1 - band
        again
    end
end

# Where a jump to that label ends up, through jmps (a
# chain that comes round again: the label as it was).
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word ao-resolve
    let ta tn in
        ta tn 0
        let ca cn hops in
            begin
                hops 64 >= if ta tn ret end
                1 hops+!
                ca cn ao-label-at
                dup 0 < if drop break end
                1 + ao-next-code
                dup 0 < if drop break end
                ao-parse-line not if break end
                ao-id 14 == ao-nops @ 1 == and not if break end
                0 ao-op ao-label-name? not if break end
                ao-g0 0 >= if break end
                0 ao-op cn! ca!
                ca cn ta tn s= if break end
            again
            ca cn
        end
    end
end

# A conditional jump's opposite (0 0: none).
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word ao-invert
    let a n in
        a n "je" s= if "jne" ret end a n "jne" s= if "je" ret end
        a n "jz" s= if "jnz" ret end a n "jnz" s= if "jz" ret end
        a n "jg" s= if "jle" ret end a n "jge" s= if "jl" ret end
        a n "jl" s= if "jge" ret end a n "jle" s= if "jg" ret end
        a n "ja" s= if "jbe" ret end a n "jae" s= if "jb" ret end
        a n "jb" s= if "jae" ret end a n "jbe" s= if "ja" ret end
        a n "jo" s= if "jno" ret end a n "jno" s= if "jo" ret end
        a n "js" s= if "jns" ret end a n "jns" s= if "js" ret end
        a n "jp" s= if "jnp" ret end a n "jnp" s= if "jp" ret end
        0 0
    end
end

# The mnemonic read is a jump (j and letters).
[*] -> [* | bool]
word ao-jump-mnem?
    ao-mn @ 2 < if 0 ret end
    ao-mb u8@ 'j' != if 0 ret end
    ao-mn @ 1 - for
        ao-mb ao-mn @ + r@ - u8@ ao-lc dup 'a' < swap 'z' > or if 0 ret end
    end
    1
end



# The instruction read is `lea r, [r]`.
[*] -> [* | bool]
word ao-lea-self?
    1 ao-op 1 - swap 1 + swap ao-ltrim
    let ia ilen in
        ia ilen ao-label-run
        let l in
            l 0 == if 0 ret end
            ia l + ilen l - ao-ltrim "]" s=
            0 ao-op ia l s= and
        end
    end
end

# The instruction read goes (A).
[*] -> [* | bool]
word ao-a-drop?
    ao-id
    let id in
        id 1 < id 13 > or if 0 ret end
        id 12 == if 1 ao-on? ret end
        ao-nops @ 1 >= if 0 ao-op ao-gpr32? if 0 ret end end
        id is? [1 | 13] ao-nops @ 2 == and if
            0 ao-op 1 ao-op s= if 2 ao-on? ret end
        end
        id 2 == ao-nops @ 2 == and if
            1 ao-op drop u8@ '[' == if
                2 ao-on? if ao-lea-self? ret end
                0 ret
            end
        end
        id is? [3..9] ao-nops @ 2 == and if
            1 "0" ao-op? 1 "0x0" ao-op? or if 4 ao-on? ret end
        end
        id is? [10 | 11] ao-nops @ 2 == and if
            1 "1" ao-op? 1 "0x1" ao-op? or if 4 ao-on? ret end
        end
        0
    end
end

# A: no-ops, self moves, trivial arithmetic (their lines go).
[*] -> [*]
word ao-rule-a
    0 0
    let i k in
        while i ao-ln @ < do
            i ao-parse-line and-if ao-cur@ AsmLine.more@ 1 band end
            if
                ao-chg ao-chg @ 1 + !
                # (-v's count: a nop, a self move or trivial arithmetic)
                ao-id
                let id in
                    8
                    id is? [1 | 2 | 13] if drop 7 end
                    id 12 == if drop 5 end
                    vb-ao+
                end
            else
                k i != if
                    ao-l @ k 8 * + i ao-rec !
                end
                1 k+!
            end
            1 i+!
        end
        ao-ln k !
    end
end

# B: jumps threaded through jmps, a jmp to the next label gone.
[*] -> [*]
word ao-rule-b
    ao-label-table
    0
    let i in
        while i ao-ln @ < do
            i ao-parse-line and-if ao-mid 1024 band 0 != ao-nops @ 1 == and end
            and-if 0 ao-op ao-label-name? end
            if
                ao-id 14 ==
                ct-tb-n @
                let isj s in
                    # (the mnemonic and target kept: a parse reads over them)
                    ao-mb ao-mn @ ao-hold 0 ao-op ao-hold
                    ct-tb s + ao-mn @ ct-tb s + ao-mn @ + 0 ao-op nip
                    let ma mn oa on in
                        8 ao-on? if oa on ao-resolve else oa on end
                        let ta tn in
                            ta tn oa on s= not if
                                ma mn ta tn i ao-render
                                10 vb-ao+
                            end
                            isj and-if 16 ao-on? end if
                                i 1 + ao-next-code
                                dup 0 >= if
                                    ao-line ao-label-only if ta tn s= if i ao-blank 4 vb-ao+ end else 2drop end
                                else
                                    drop
                                end
                            end
                        end
                    end
                    ct-tb-n s !
                end
            end
            1 i+!
        end
    end
end

# The line may be reached, or be data that is read, whatever is before it:
# a label, also with something after it on the line, or another section.
[* | i:int] -> [* | bool]
word ao-reached?
    dup ao-label? if drop 1 ret end
    ao-line ao-trim
    let a n in
        a n "section" starts? a n "segment" starts? or if 1 ret end
        a n ao-label-run let l in l n < and-if a l + u8@ ':' == end end
    end
end

# C: code after jmp, ret or ud2, up to the next label or section.
[*] -> [*]
word ao-rule-c
    0 0
    let i dead in
        while i ao-ln @ < do
            dead if i ao-reached? if 0 dead! end end
            i ao-code-line? if
                i ao-parse-line
                let parsed in
                    dead parsed and and-if 32 ao-on? ao-id 17 < and end if
                        i ao-blank
                        9 vb-ao+
                    else
                        parsed if ao-id is? [14..16] if 1 dead! end end
                    end
                end
            end
            1 i+!
        end
    end
end

# D: `jcc L1; jmp L2; L1:` as `jncc L2; L1:`.
[*] -> [*]
word ao-rule-d
    64 ao-on? not if ret end
    0
    let i in
        while i ao-ln @ < do
            i ao-parse-line and-if ao-mb u8@ 'j' == ao-id 14 != and end
            and-if ao-mb ao-mn @ ao-invert nip 0 > ao-nops @ 1 == and end
            and-if 0 ao-op ao-label-name? end
            if
                ct-tb-n @
                let s in
                    ao-mb ao-mn @ ao-invert ao-hold 0 ao-op ao-hold
                    ao-mb ao-mn @ ao-invert nip 0 ao-op nip
                    let vn ln in
                        ct-tb s + ct-tb s + vn +
                        let va la in
                            i 1 + ao-next-code
                            let j in
                                j 0 >= and-if j ao-parse-line end
                                and-if ao-id 14 == ao-nops @ 1 == and end
                                # (no jcc through memory or a register)
                                and-if 0 ao-op 2dup ao-label-name? -rot ao-gpr64 0 < and end
                                if
                                    j 1 + ao-next-code
                                    let k2 in
                                        k2 0 >= and-if k2 ao-line ao-label-only if la ln s= else 2drop 0 end end
                                        if
                                            va vn 0 ao-op i ao-render
                                            j ao-blank
                                            2 vb-ao+
                                            k2 i!
                                        end
                                    end
                                end
                            end
                        end
                    end
                    ct-tb-n s !
                end
            end
            1 i+!
        end
    end
end

# A label of the definition's own (L_..., or a local
# .name), which only its code names.
[*, addr:ptr | n:int] -> [* | bool]
word ao-own-label?
    let a n in
        n 1 > a u8@ '.' == and if 1 ret end
        n 2 > and-if a u8@ 'L' == a 1 + u8@ '_' == and end
    end
end

# A name onto ct-tb: its address and length.
[*, addr:ptr | n:int] -> [*]
word ao-hold-name swap tb-qword tb-qword end

# The name is among them (a Text each).
[*, addr:ptr, n:int, names:Text | count:int] -> [* | bool]
word ao-named?
    let a n r c in
        c for
            r c r@ - Text.[]
            dup Text.len@ n == if dup Text.at@ n a n s= if drop 1 ret end end
            drop
        end
        0
    end
end

# The label an alias maps to (0 0: none).
[*, addr:ptr, n:int, aliases:AsmAlias | count:int] -> [*, addr:ptr | n:int]
word ao-alias
    let a n t c in
        c for
            t c r@ - AsmAlias.[]
            dup AsmAlias.name_len@ n == if dup AsmAlias.name@ n a n s= if dup AsmAlias.to@ swap AsmAlias.to_len@ ret end end
            drop
        end
        0 0
    end
end

# The labels an operand names (it, or after rel or rip +)
# onto ct-tb.
[*, oa:ptr | on:bool] -> [* | count:int]
word ao-refs-of
    let oa on in
        oa on ao-label-name? if oa on ao-hold-name 1 ret end
        # (a jump table's entry, `L - T`: L)
        oa on " - " index_of
        dup 0 > and-if oa over ao-label-name? end
        if oa swap ao-hold-name 1 ret else drop end
        0 0
        let q cnt in
            while q 3 + on <= do
                oa q + u8@ ao-lc 'r' ==
                and-if q 0 == or-if oa q + 1 - u8@ is_alnum? not end end
                if
                    0
                    oa q + on q - "rel" ao-prefix?
                    and-if q 3 + on < and-if oa q + 3 + u8@ ao-space? end end
                    if drop q 3 + 1 + end
                    dup 0 == if
                        oa q + on q - "rip" ao-prefix? if
                            q 3 +
                            let r in
                                while r on < and-if oa r + u8@ ao-space? end do 1 r+! end
                                r on < and-if oa r + u8@ '+' == end if drop r 1 + 1 + end
                            end
                        end
                    end
                    dup if
                        1 -
                        let st in
                            while st on < and-if oa st + u8@ ao-space? end do 1 st+! end
                            oa st + on st - ao-label-run
                            let l in
                                l if oa st + l ao-hold-name 1 cnt+! end
                            end
                        end
                    else
                        drop
                    end
                end
                1 q+!
            end
            cnt
        end
    end
end

# E: of adjacent labels, one nothing names goes (its users take the next).
[*] -> [*]
word ao-rule-e
    0 0 0
    let i adj pend in
        while i ao-ln @ < adj 0 == and do
            # (the first one a label of the definition's own)
            i ao-label? if
                pend if 1 adj! end i ao-label-name ao-own-label? pend!
            else
                i ao-code-line? if 0 pend! end
            end
            1 i+!
        end
        adj and-if 128 ao-on? end not if ret end
    end
    ct-tb-n @ 0
    let s nref in
        # (the labels named)
        0
        let i in
            while i ao-ln @ < do
                i ao-parse-line and-if ao-cur@ AsmLine.more@ 2 band end if
                    ao-nops @ for
                        ao-nops @ r@ - ao-op ao-refs-of nref+!
                    end
                end
                1 i+!
            end
        end
        # (an alias for each label that goes: its name, the next's)
        ct-tb-n @ 0
        let as na in
            0
            let i in
                while i ao-ln @ < do
                    i ao-line ao-label-only
                    let sa sn ok in
                        ok if
                            i 1 +
                            let j in
                                while j ao-ln @ < and-if j ao-code-line? not end do 1 j+! end
                                j ao-ln @ < if
                                    j ao-line ao-label-only
                                    let da dn dok in
                                        dok if
                                            sa sn ao-own-label? and-if
                                                sa sn ct-tb s + nref ao-named? not
                                            end
                                            if
                                                sa sn ao-hold-name da dn ao-hold-name 1 na+!
                                                i ao-blank
                                                6 vb-ao+
                                            end
                                        end
                                    end
                                end
                                j i!
                            end
                        else
                            1 i+!
                        end
                    end
                end
            end
            na if
                0
                let i in
                    while i ao-ln @ < do
                        i ao-parse-line if
                            ao-nops @ 1 == and-if 0 ao-op ao-label-name? end if
                                0 ao-op 0
                                let ma mn hops in
                                    begin
                                        hops 64 >= if break end
                                        ma mn ct-tb as + na ao-alias
                                        let xa xn in
                                            xa 0 == if break end
                                            xa ma! xn mn!
                                        end
                                        1 hops+!
                                    again
                                    ma mn 0 ao-op s= not if
                                        ct-tb-n @
                                        let s2 in
                                            ao-mb ao-mn @ ao-hold
                                            ct-tb s2 + ao-mn @ ma mn i ao-render
                                            10 vb-ao+
                                            ct-tb-n s2 !
                                        end
                                    end
                                end
                            end
                        end
                        1 i+!
                    end
                end
            end
        end
        ct-tb-n s !
    end
end

# The cells held forgotten, r12's offset 0 again.
[*] -> [*]
word ao-cells-reset ao-off 0 ! ao-celln 0 ! end

# rec, or 0: the cell's record.
[* | cell:int] -> [* | rec:AsmCell]
word ao-cell-find
    let c in
        ao-celln @ for
            ao-cells@ ao-celln @ r@ - AsmCell.[]
            dup AsmCell.cell@ c == if ret end
            drop
        end
        0
    end
end

# A cell's record gone.
[* | rec:AsmCell] -> [*]
word ao-cell-remove
    dup dup AsmCell.size + ao-cells@ ao-celln @ AsmCell.[] 2 pick AsmCell.size + - memmove
    drop
    ao-celln ao-celln @ 1 - !
end

# No register holds it.
[* | cell:int] -> [*]
word ao-cell-drop ao-cell-find dup if ao-cell-remove else drop end end

# The cell's record, made when there is none (0: no room).
[* | cell:int] -> [* | rec:AsmCell]
word ao-cell-rec
    let c in
        c ao-cell-find dup if ret end
        drop
        ao-celln @ 256 >= if 0 ret end
        ao-cells@ ao-celln @ AsmCell.[] dup c AsmCell.cell! dup 0 AsmCell.count!
        ao-celln ao-celln @ 1 + !
    end
end

# Only that register holds it.
[*, cell:int | reg:int] -> [*]
word ao-cell-set
    let cell r in
        cell ao-cell-rec
        dup if dup 1 AsmCell.count! 0 r AsmCell.regs![] else drop end
    end
end

# What it held forgotten.
[* | reg:int] -> [*]
word ao-forget
    let r in
        0
        let i in
            while i ao-celln @ < do
                ao-cells@ i AsmCell.[]
                let rec:AsmCell in
                    0 0
                    let k j in
                        while j rec.count@ < do
                            j rec.regs@[]
                            dup r != if k swap rec.regs![] 1 k+! else drop end
                            1 j+!
                        end
                        k rec.count!
                        k 0 == if rec ao-cell-remove else 1 i+! end
                    end
                end
            end
        end
    end
end

# A load of the cell into dst (line i), the cell held by a
# register: a move from it, or nothing when dst holds it.
[*, rec:AsmCell, dst:int | i:int] -> [*]
word ao-forward
    1 vb-ao+
    let rec:AsmCell dst i in
        0 0
        let same j in
            while j rec.count@ < do
                j rec.regs@[] dst == if 1 same! end
                1 j+!
            end
            same if i ao-blank ret end
        end
        rec.cell@
        ct-tb-n @
        let cell s in
            dst ao-reg-name ao-hold ", " ao-hold 0 rec.regs@[] ao-reg-name ao-hold
            "mov" ct-tb s + ct-tb-n @ s - i ao-render
            ct-tb-n s !
            dst ao-forget
            cell ao-cell-find
            dup if
                dup AsmCell.count@ 16 < if
                    dup dup AsmCell.count@ dst AsmCell.regs![]
                    dup dup AsmCell.count@ 1 + AsmCell.count!
                end
            end
            drop
        end
    end
end

# F's view of line i.
[* | i:int] -> [*]
word ao-f-line
    let i in
        i ao-parse-line not if
            i ao-code-line? if ao-cells-reset end ret
        end
        ao-r12-move? if ret end
        ao-id 1 == ao-nops @ 2 == and if ao-g0 dup is? [12 | 7] if drop -1 end else -1 end
        dup 0 >= and-if 1 ao-mk 2 == end
        let dst ok in
            ok if
                1 ao-cell
                let cell in
                    cell ao-cell-find
                    dup and-if dup AsmCell.count@ 0 > end if dst i ao-forward ret end
                    drop
                    dst ao-forget
                    cell dst ao-cell-set
                    ret
                end
            end
        end
        ao-dw? not if ao-nw? not if ao-cells-reset end ret end
        ao-fam0
        let fam in
            fam 0 >= if
                fam 12 == if ao-cells-reset ret end
                fam ao-forget ret
            end
        end
        0 ao-mk
        let mk in
            mk 0 == if ao-cells-reset ret end
            mk 1 == if ao-celln 0 ! ret end
        end
        0 ao-cell
        ao-id 1 == ao-nops @ 2 == and if ao-g1 dup is? [12 | 7] if drop -1 end else -1 end
        dup 0 >= if ao-cell-set else drop ao-cell-drop end
    end
end

# F: loads of data stack cells a register holds.
[*] -> [*]
word ao-rule-f
    256 ao-on? not if ret end
    ao-cells-reset
    0
    let i in
        while i ao-ln @ < do
            i ao-f-line
            1 i+!
        end
    end
end

# An operand naming r12 (in any case).
[*, addr:ptr | n:int] -> [* | bool]
word ao-names-r12?
    let oa on in
        0
        let q in
            while q 3 + on <= do
                oa q + on q - "r12" ao-prefix? if 1 ret end
                1 q+!
            end
        end
        0
    end
end

# G's view of line i.
[* | i:int] -> [*]
word ao-g-line
    let i in
        i ao-parse-line not if
            i ao-code-line? if ao-cells-reset end ret
        end
        ao-r12-move? if ret end
        ao-dw? not ao-nw? not and if ao-cells-reset ret end
        ao-dw? ao-nops @ 0 > and if ao-fam0 12 == if ao-cells-reset ret end end
        ao-id 1 == ao-nops @ 2 == and and-if
            1 ao-mk 0 == and-if ao-g1 0 >= 0 ao-op "qword" ao-prefix? or end
        end
        and-if 0 ao-mk 2 == end
        if
            0 ao-cell
            let cell in
                cell ao-cell-find
                dup if
                    dup AsmCell.regs.addr @ ao-blank
                    3 vb-ao+
                    AsmCell.regs.addr i !
                else
                    drop
                    cell ao-cell-rec dup if AsmCell.regs.addr i ! else drop end
                end
            end
            ret
        end
        ao-id 2 == if
            ao-mid 2048 band if ao-celln 0 ! end
            ret
        end
        ao-nops @ for
            ao-nops @ r@ -
            let o in
                o 2 < if
                    o ao-mk
                    dup 2 == if drop o ao-cell ao-cell-drop elif 1 == if ao-celln 0 ! end
                else
                    o ao-op ao-mem-kind
                    dup 2 == if drop ao-cell-k @ ao-off @ + ao-cell-drop elif 1 == if ao-celln 0 ! end
                end
            end
        end
    end
end

# G: stores to data stack cells stored again before anything reads them.
[*] -> [*]
word ao-rule-g
    512 ao-on? not if ret end
    ao-cells-reset
    0
    let i in
        while i ao-ln @ < do
            i ao-g-line
            1 i+!
        end
    end
end

# The first word is a data directive (db, resq, equ, ...),
# which stays on its label's line.
[*, addr:ptr | n:int] -> [* | bool]
word ao-data-word?
    let a n in
        0
        let k in
            while k n < and-if a k + u8@ ao-space? not end do 1 k+! end
            k 0 == k 6 > or if 0 ret end
            ct-tb-n @
            let s in
                k for a k + r@ - u8@ ao-lc tb-byte end
                ct-tb s + k
                ct-tb-n s !
            end
        end
        let w m in
            w m "db" s= w m "dw" s= or w m "dd" s= or w m "dq" s= or w m "dt" s= or
            w m "do" s= or w m "dy" s= or w m "dz" s= or w m "resb" s= or w m "resw" s= or
            w m "resd" s= or w m "resq" s= or w m "rest" s= or w m "reso" s= or
            w m "resy" s= or w m "resz" s= or w m "equ" s= or w m "times" s= or
            w m "incbin" s= or
        end
    end
end

# A line read (ao-l has room for it).
[*, addr:ptr | n:int] -> [*]
word ao-push-line ao-line-rec ao-push-rec end

[* | rec:AsmLine] -> [*]
word ao-push-rec
    dup ao-ask
    ao-l @ ao-ln @ 8 * + swap !
    ao-ln ao-ln @ 1 + !
end

# `label: code` (or `label: ; comment`) as two lines, the
# label alone on the first (0: not such a line).
[*, addr:ptr | n:int] -> [* | bool]
word ao-split-line
    let a n in
        0
        let st in
            while st n < and-if a st + u8@ ao-space? end do 1 st+! end
            st a st + n st - ao-label-run +
            let e in
                e st > e n < and and-if a e + u8@ ':' == end not if 0 ret end
                e 1 +
                let r in
                    while r n < and-if a r + u8@ ao-space? end do 1 r+! end
                    r n >= if 0 ret end
                    a r + u8@ ';' != if a r + n r - ao-data-word? if 0 ret end end
                    n
                    let t in
                        while t r > and-if a t + 1 - u8@ ao-space? end do -1 t+! end
                        ct-tb-n @
                        let s in
                            "    " ao-hold a r + t r - ao-hold
                            a e 1 + ao-push-line
                            ct-tb s + ct-tb-n @ s - ao-push-line
                            ct-tb-n s !
                            1
                        end
                    end
                end
            end
        end
    end
end

# A line of the region.
[*, addr:ptr | n:int] -> [*]
word ao-add-line
    ao-ln @ 2 + ao-lcap @ > if
        ao-lcap ao-lcap @ 2 * 1024 max !
        ao-l @ if ao-l @ ao-lcap @ 8 * hrealloc else ao-lcap @ 8 * halloc end
        ao-l swap !
    end
    let a n in
        a n ao-indented? if
            # (one that was read before is no `label: code`)
            a n ao-line-known
            let r:AsmLine h in
                r if r ao-push-rec ret end
                a n ao-split-line not if a n h ao-line-kept ao-push-rec end
            end
        elif a n ao-split-line not if
            a n ao-line-new ao-push-rec
        end
    end
end

# A rule (A to G: 0 to 6) over the region; nothing where no line is for it, or none
# changed since it last found nothing to do.
[* | rule:int] -> [*]
word ao-rule
    let k in
        k match [0] => 1 [1] => 2 [3] => 2 [4] => 8 [_] => -1 end
        ao-asks @ band 0 == if ret end
        ao-ran k 8 * + @ ao-chg @ == if ret end
        ao-chg @
        k match
            [0] => ao-rule-a [1] => ao-rule-b [2] => ao-rule-c [3] => ao-rule-d
            [4] => ao-rule-e [5] => ao-rule-f [_] => ao-rule-g
        end
        ao-chg @ == if ao-ran k 8 * + ao-chg @ ! end
    end
end

# The pass over the output from start to its end (a definition's
# code), its time counted for the time report.
[* | start:int] -> [*]
word ao-region
    tr@ 0 == if ao-region-run ret end
    tr-tsc swap ao-region-run tr-tsc swap - tr@ TimeState.asm_t.addr dup @ rot + !
end

# The code's end is no jump or return: it runs on into the next definition, which nothing
# may name any more (the last line's its label).
[* | next:Entry] -> [*]
word ao-runs-on
    dce-cur @ 0 == if drop ret end
    ao-ln @ 1 - let next:Entry i in
        while i 0 > do
            -1 i+!
            i ao-code-line? if
                i ao-parse-line and-if ao-id is? [14..16] end if ret end
                break
            end
        end
        dce-blk@ dce-cur @ 1 - CodeBlock.[] next CodeBlock.on!
    end
end

[* | start:int] -> [*]
word ao-region-run
    ao-next @ ao-next 0 !
    let nx in
        opt-o0 @ opt-noasm @ or if drop ret end
        dup on @ < not if drop ret end
        # (the next definition's label after it: a jump to it goes, a label of
        # its own before it is it; not written back)
        nx if nx Entry.name@ nx Entry.name_len@ put-name ":" say end
        obuf @ swap + obuf @ on @ +
        let p e in
            p e >= if ret end
            ao-ln 0 ! ao-asks 0 !
            ao-memo-trim
            ao-cells@ 0 == if ao-cells 256 AsmCell.size * halloc ! end
            p
            let q in
                while q e < do
                    q e line-end
                    let t in
                        q t q - ao-add-line
                        t 1 + q!
                    end
                end
            end
            vb-ao-snap
            0
            let round in
                # (what the rules last saw was another region)
                ao-chg ao-chg @ 1 + !
                while round 10 < do
                    ao-chg @
                    7 for k in
                        k match [5] => 256 ao-on? [6] => 512 ao-on? [_] => 1 end
                        if k ao-rule round k vb-ao-pass end
                    end
                    ao-chg @ == if break end
                    1 round+!
                end
                round 1 + 10 min vb-ao-rounds
            end
            nx if nx ao-runs-on end
            # (written back, a run of blank lines one)
            p obuf @ -
            let dst in
                0 0
                let i blank in
                    # (the lines are the records', none in the output)
                    ao-ln @ nx if 1 - end
                    let ln in
                        while i ln < do
                            i ao-rec
                            let r:AsmLine in
                                r.class@ 4 == and-if r.more@ end if
                                    1 blank+!
                                    blank 1 > and-if 1024 ao-on? end
                                    dup if 0 vb-ao+ -1 0 1 vb-ao-log end
                                else
                                    0 blank! 0
                                end
                                not if
                                    r.text@ obuf @ dst + r.text_len@ copy-bytes
                                    r.text_len@ dst+!
                                    obuf @ dst + '\n' u8! 1 dst+!
                                end
                            end
                            1 i+!
                        end
                        on dst !
                    end
                end
            end
        end
    end
end
