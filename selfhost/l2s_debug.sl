# Of l2s.sl, the compiler, which imports this file in its place: the frame table, DWARF,
# --dump-cfg.

# ---- The frame table (--profile, --crash-handler, --debug) ----------------
#
# How far rsp is below the return address at each point of the program's
# code, read from the assembly as written: a word's label (w_ or wr_, a
# global one, any label a call names) is reached with the return address at
# [rsp]; push and pop, and add, sub and lea of rsp by a constant, move it; a
# jump carries the distance to its label, as does an indirect jump to the
# labels of the table after it (a match's).  A label reached with two
# distances, or rsp set any other way, leaves it unknown (-1): the
# profiler's and the crash handler's walks stop there.  mov REG, rsp ...
# mov rsp, REG (around a C call, which aligns rsp) brings it back while REG
# is kept.  _start's code is the root (-2).  Each point where the frame
# changes gets a label (..@l2pf_N, which leaves nasm's local labels to the
# label before it), and __l2_frames lists them in the code's order: their
# count, then (address, distance) pairs.
#
# The same points become DWARF call frame information in .debug_frame, for
# gdb, perf, valgrind and other unwinders: the canonical frame address
# (CFA) is rsp + distance + 8 and the return address is at CFA - 8.  Where
# the distance is unknown but a register still holds rsp as it was (mov
# REG, rsp before a C call), the CFA is that register plus its distance + 8
# (a C function keeps rbx, rbp and r12-r15); otherwise the return address
# is undefined (the walk ends).  The registers a word pushes first thing
# (push rbx, push r14 of -O3's register bodies) are the caller's: while
# they are on the stack their slots are given (DW_CFA_offset).
#

# An item of a line.
struct PfItem
    field kind int      # 0 a label, 1 data, 2 an instruction, 3 a call, 4 a jmp,
                        # 5 another jump, 6 a return
    field flags int     # 1 rsp set in a way not followed, 2 a call of a C function,
                        # which keeps rbx, rbp and r12-r15; the register of mov REG,
                        # rsp plus 1 << 8, of mov rsp, REG plus 1 << 16; the registers
                        # written << 32; the register of push REG, a 64-bit one, plus
                        # 1 << 48
    field push int      # the bytes pushed
    field name int      # a label's, a jump's or a call's target's id (-1 none: an
                        # indirect one)
    field first int     # the first of a data line's names (in pf-dnames)
    field cnt int       # and how many
    field line int
end

# A name in the code.
struct PfName
    field at int        # where it is in pf-ntext
    field len int
    field hash int
    field flags int     # 1 global, 2 extern, 4 a macro's (16: its body moves rsp);
                        # its word's number in pf-dwn + 1, << 8
end

# What the pass knows of the registers, and while the lines are read, where
# they are (pf-saved).
struct PfState
    field kept int 16   # the distance each register keeps (mov REG, rsp)
    field depth int     # how deep in macro bodies
    field macro int     # the macro being defined (its name's id, -1: none)
    field macros int    # how many there are
    field rcheck int    # the word has -O3's return stack check
end

# A row of the frame table.
struct PfRow
    field dist int      # rsp's distance (-1 unknown)
    field alt int       # where unknown, a register's that holds rsp as it was, * 16
                        # + the register (else -1)
    field pro int       # its word's prologue (the item of its label, -1: none)
    field pushed int    # how many of the prologue's registers are pushed
    field frames int    # how many let frames are open (--debug)
end

# A frame of the CFI (pf-cfi-change).
struct PfCfa
    field reg int       # the CFA's DWARF register
    field off int       # and offset
    field undef int     # the return address is undefined (the walk ends)
    field pro int       # the prologue (pf-pro-reg)
    field pushed int    # how many of its registers are on the stack
    field frames int    # how many let frames are open (--debug)
end

# A word's code.
struct PfSub
    field label int     # its label's id
    field word int      # its name's number (in pf-dwn)
    field end int       # the id of the label it ends at (-1: none yet; -2 ..@l2pf_end)
end

# A row of lines.
struct PfLine
    field file int      # its number in pf-files (-1: none)
    field line int
end

[*] -> [* | b:OaBuf:rax]
inline :asm pf-items { lea rax, [rel l2s_vars + 0x1f40] } ;       # the items (a buffer of PfItem)
[*] -> [* | b:OaBuf:rax]
inline :asm pf-names { lea rax, [rel l2s_vars + 0x1f58] } ;       # the names, by id (a buffer of PfName)
[*] -> [* | b:OaBuf:rax]
inline :asm pf-ntext { lea rax, [rel l2s_vars + 0x1f70] } ;       # their text (a buffer)
[*] -> [* | b:OaBuf:rax]
inline :asm pf-dnames { lea rax, [rel l2s_vars + 0x1f88] } ;       # the names data lines give (a buffer of ids)
[*] -> [* | p:ptr:rax]
inline :asm pf-hash { lea rax, [rel l2s_vars + 0x1fa0] } ;       # the names' hash table (id + 1, 0: free)
[*] -> [* | p:ptr:rax]
inline :asm pf-hmask { lea rax, [rel l2s_vars + 0x1fa8] } ;
[*] -> [* | p:ptr:rax]
inline :asm pf-scope-a { lea rax, [rel l2s_vars + 0x1fb0] } ;       # the last non-local label
[*] -> [* | p:ptr:rax]
inline :asm pf-scope-n { lea rax, [rel l2s_vars + 0x1fb8] } ;
[*] -> [* | p:ptr:rax]
inline :asm pf-intext { lea rax, [rel l2s_vars + 0x1fc0] } ;       # the lines are in .text
[*] -> [* | p:ptr:rax]
inline :asm pf-rax { lea rax, [rel l2s_vars + 0x1fc8] } ;       # the constant in rax (-1: none known)
[*] -> [* | p:ptr:rax]
inline :asm pf-line { lea rax, [rel l2s_vars + 0x1fd0] } ;       # the line read
[*] -> [* | p:ptr:rax]
inline :asm pf-tab { lea rax, [rel l2s_vars + 0x1fd8] } ;       # the mnemonics and directives it tells apart (see pf-class)
[*] -> [* | p:ptr:rax]
inline :asm pf-saved { lea rax, [rel l2s_vars + 0x1fe0] } ;       # (PfState)
[*] -> [* | p:ptr:rax]
inline :asm pf-cfi-out { lea rax, [rel l2s_vars + 0x4008] } ;       # the CFI's bytes are written (else only counted)
[*] -> [* | p:ptr:rax]
inline :asm pf-cfi-size { lea rax, [rel l2s_vars + 0x4010] } ;       # the bytes of the FDE's instructions so far
[*] -> [* | p:ptr:rax]
inline :asm pf-cfi-pend { lea rax, [rel l2s_vars + 0x4018] } ;       # the bytes on the db line being written
[*] -> [* | p:ptr:rax]
inline :asm pf-rows { lea rax, [rel l2s_vars + 0x4020] } ;       # the rows (PfRow)
[*] -> [* | b:OaBuf:rax]
inline :asm pf-dwn { lea rax, [rel l2s_vars + 0x4100] } ;       # the crash handler's names of the words, by number: their
                                        # bytes as a db gives them (a buffer of Text)
[*] -> [* | b:OaBuf:rax]
inline :asm pf-subs { lea rax, [rel l2s_vars + 0x4118] } ;       # the words' code (a buffer of PfSub)
[*] -> [* | b:OaBuf:rax]
inline :asm pf-files { lea rax, [rel l2s_vars + 0x4130] } ;       # the source files of %line: their paths as written
                                        # (a buffer of Text)
[*] -> [* | b:OaBuf:rax]
inline :asm pf-lrows { lea rax, [rel l2s_vars + 0x4148] } ;       # the rows of lines (a buffer of PfLine)
[*] -> [* | p:ptr:rax]
inline :asm pf-dw { lea rax, [rel l2s_vars + 0x4160] } ;       # the DWARF information is made (the words are named)
[*] -> [* | p:ptr:rax]
inline :asm pf-cfile { lea rax, [rel l2s_vars + 0x4168] } ;       # the file and line the code is at
[*] -> [* | p:ptr:rax]
inline :asm pf-cline { lea rax, [rel l2s_vars + 0x4170] } ;
[*] -> [* | p:ptr:rax]
inline :asm pf-lfile { lea rax, [rel l2s_vars + 0x4178] } ;       # those of the last row
[*] -> [* | p:ptr:rax]
inline :asm pf-lline { lea rax, [rel l2s_vars + 0x4180] } ;

# The i-th item.
[* | i:int] -> [* | e:PfItem]
inline word pf-item pf-items OaBuf.a@ as PfItem swap PfItem.[] end

# The name with the id.
[* | id:int] -> [* | r:PfName]
inline word pf-label pf-names OaBuf.a@ as PfName swap PfName.[] end

# The table of mnemonics (once) and the buffers empty.
[*] -> [*]
word pf-init
    oa-init
    pf-tab @ 0 == if
        16384 halloc dup 16384 0 memset_bytes pf-tab swap !
        PfState.size halloc pf-saved swap !
        "align" 1 pf-class! "alignb" 1 pf-class! "default" 1 pf-class! "bits" 1 pf-class!
        "cpu" 1 pf-class! "%define" 1 pf-class! "%xdefine" 1 pf-class! "%assign" 1 pf-class!
        "%undef" 1 pf-class! "%line" 1 pf-class! "static" 1 pf-class! "common" 1 pf-class!
        "section" 2 pf-class! "segment" 2 pf-class! "global" 3 pf-class! "extern" 4 pf-class!
        "db" 5 pf-class! "dw" 5 pf-class! "dd" 6 pf-class! "dq" 6 pf-class! "dt" 5 pf-class!
        "do" 5 pf-class! "dy" 5 pf-class! "dz" 5 pf-class! "resb" 5 pf-class! "resw" 5 pf-class!
        "resd" 5 pf-class! "resq" 5 pf-class! "rest" 5 pf-class! "reso" 5 pf-class!
        "resy" 5 pf-class! "resz" 5 pf-class! "incbin" 5 pf-class! "times" 7 pf-class!
        "ret" 8 pf-class! "retn" 8 pf-class! "retq" 8 pf-class! "retf" 8 pf-class!
        "iret" 8 pf-class! "iretq" 8 pf-class! "sysret" 8 pf-class! "sysretq" 8 pf-class!
        "call" 9 pf-class! "syscall" 10 pf-class! "push" 11 pf-class! "pushq" 11 pf-class!
        "pushfq" 11 pf-class! "pushf" 11 pf-class! "pop" 12 pf-class! "popq" 12 pf-class!
        "popfq" 12 pf-class! "popf" 12 pf-class! "leave" 13 pf-class! "enter" 13 pf-class!
        "xchg" 14 pf-class! "cpuid" 15 pf-class! "cmp" 16 pf-class! "test" 16 pf-class!
        "bt" 16 pf-class! "sub" 17 pf-class! "add" 18 pf-class! "lea" 19 pf-class!
        "mov" 20 pf-class! "jmp" 21 pf-class!
        "%macro" 22 pf-class! "%imacro" 22 pf-class! "%rmacro" 22 pf-class! "%irmacro" 22 pf-class!
        "%endmacro" 23 pf-class! "%rep" 24 pf-class! "%endrep" 25 pf-class!
    end
    pf-saved @
    let st:PfState in 0 st.depth! -1 st.macro! 0 st.macros! 0 st.rcheck! end
    pf-items oa-unbuf pf-names oa-unbuf pf-ntext oa-unbuf pf-dnames oa-unbuf
    pf-hash @ dup if hfree else drop end
    8192 halloc dup 8192 0 memset_bytes pf-hash swap !
    pf-hmask 1023 !
    pf-scope-a 0 ! pf-scope-n 0 !
    pf-intext 1 ! pf-rax -1 ! pf-line 0 !
    pf-dwn oa-unbuf pf-subs oa-unbuf pf-files oa-unbuf pf-lrows oa-unbuf
    pf-dw 0 ! pf-cfile -1 ! pf-cline 0 ! pf-lfile -1 ! pf-lline 0 !
end

# A mnemonic's or directive's class: 1 one that does not move rsp, 2
# section, 3 global, 4 extern, 5 data, 6 dd or dq (a jump table's), 7 times,
# 8 a return, 9 call, 10 syscall, 11 push, 12 pop, 13 leave or enter, 14
# xchg, 15 cpuid, 16 one that only reads its operands (cmp, test, bt), 17
# sub, 18 add, 19 lea, 20 mov, 21 jmp.
[*, a:ptr, n:int | class:int] -> [*]
word pf-class!
    -rot oa-key swap pf-tab @ oa-tab-put
end

# The buffers freed.
[*] -> [*]
word pf-done
    pf-items oa-unbuf pf-names oa-unbuf pf-ntext oa-unbuf pf-dnames oa-unbuf
    pf-dwn oa-unbuf pf-subs oa-unbuf pf-files oa-unbuf pf-lrows oa-unbuf
    dw-done
    pf-hash @ hfree pf-hash 0 !
end

# C's isspace.
[* | c:int] -> [* | bool]
word pf-space? oa-cls @ + u8@ 4 band 0 != end

# The general register the text names (0-15, in any width; ah is rax's),
# else -1.
[*, a:ptr | n:int] -> [* | r:int]
word pf-reg
    oa-key dup 0 == if drop -1 ret end
    oa-rtab @ oa-tab-get
    dup 255 band
    dup 'r' == if drop 8 shr 255 band ret end
    'h' == if 8 shr 255 band 4 - ret end
    drop -1
end

# The names' hash table, its size doubled, the names put in it again.
[*] -> [*]
word pf-rehash
    pf-hash @ hfree
    pf-hmask @ 1 + 2 *
    dup 8 * halloc dup 0 == if "out of memory" l2s-die end
    dup 2 pick 8 * 0 memset_bytes pf-hash swap !
    1 - pf-hmask swap !
    pf-names OaBuf.n@ PfName.size /
    let n in
        0
        while dup n < do
            dup pf-label PfName.hash@ 0x9e3779b1 * 16 shr pf-hmask @ band
            begin
                dup 8 * pf-hash @ + @ 0 == if break end
                1 + pf-hmask @ band
            again
            8 * pf-hash @ + over 1 + !
            1 +
        end
        drop
    end
end

# The id of the name the two texts make one after the other (a local
# label's scope and name, or nothing and a name), made when new.
[*, a1:ptr, n1:int, a2:ptr | n2:int] -> [* | id:int]
word pf-name
    let a1 n1 a2 n2 in
        5381 a1 n1 oa-strhash a2 n2 oa-strhash
        dup 0x9e3779b1 * 16 shr pf-hmask @ band
        let h i in
            begin
                pf-hash @ i 8 * + @
                dup 0 == if drop break end
                1 -
                dup pf-label
                dup PfName.hash@ h == over PfName.len@ n1 n2 + == and if
                    PfName.at@ pf-ntext OaBuf.a@ +
                    dup a1 n1 memeq swap n1 + a2 n2 memeq and if ret end
                else
                    drop
                end
                drop
                i 1 + pf-hmask @ band i!
            again
            pf-names OaBuf.n@ PfName.size /
            let id in
                pf-names PfName.size oa-room
                id pf-label
                let r:PfName in
                    pf-ntext OaBuf.n@ r.at! n1 n2 + r.len! h r.hash! 0 r.flags!
                end
                pf-ntext a1 n1 oa-put
                pf-ntext a2 n2 oa-put
                pf-names dup OaBuf.n@ PfName.size + OaBuf.n!
                pf-hash @ i 8 * + id 1 + !
                id 1 + 2 * pf-hmask @ > if pf-rehash end
                id
            end
        end
    end
end
wrapping

# The id of a label named in the code (.name: the last non-local label's,
# as nasm's).
[*, a:ptr | n:int] -> [* | id:int]
word pf-qname
    let a n in
        a u8@ '.' == n 1 > and and-if a 1 + u8@ '.' != end if
            pf-scope-a @ pf-scope-n @ a n pf-name
        else
            0 0 a n pf-name
        end
    end
end

# An item of the line read.
[*, name:int, kind:int, flags:int, delta:int, first:int | count:int] -> [*]
word pf-push
    pf-items PfItem.size oa-room
    pf-items OaBuf.a@ pf-items OaBuf.n@ +
    let nm k f d fi c e:PfItem in
        k e.kind! f e.flags! d e.push! nm e.name!
        fi e.first! c e.cnt! pf-line @ e.line!
    end
    pf-items dup OaBuf.n@ PfItem.size + OaBuf.n!
end

# A jump's or call's target: its label's id, or -1 (a register or
# memory); external: named `wrt ..plt` or `wrt ..got` (a C function).
[*, a:ptr | n:int] -> [*, id:int | external:bool]
word pf-target
    let a n in
        a n " wrt " has-text?
        a n "short " starts? if 6 a+! -6 n+! end
        a n "near " starts? if 5 a+! -5 n+! end
        a n "qword " starts? if 6 a+! -6 n+! end
        a n "far " starts? if 4 a+! -4 n+! end
        while n 0 > and-if a u8@ 32 == end do 1 a+! -1 n+! end
        n 0 > if a u8@ '$' == if 1 a+! -1 n+! end end
        a n oa-identlen
        let k in
            k 0 == if -1 else
                a k pf-reg 0 >= if -1 else a k pf-qname end
            end
        end
        swap
    end
end

# The names a global or extern line gives, marked so.
[*, a:ptr, n:int | bool] -> [*]
word pf-global
    let a n f in
        0
        let i in
            begin
                while i n < and-if a i + u8@ is? [32 | ','] end do 1 i+! end
                i n >= if break end
                a i + n i - oa-identlen
                dup 0 == if drop break end
                let m in
                    0 0 a i + m pf-name pf-label
                    dup PfName.flags@ f bor PfName.flags!
                    m i+!
                end
                while i n < and-if a i + u8@ ',' != end do 1 i+! end
            again
        end
    end
end

# The labels a dd or dq line names (a jump table's), in pf-dnames.
[*, a:ptr | n:int] -> [*]
word pf-dnames-of
    let a n in
        0
        let i in
            while i n < do
                a i + u8@
                let c in
                    c is? [34 | 39 | 96] if
                        1 i+!
                        while i n < and-if a i + u8@ c != end do 1 i+! end
                        i n < if 1 i+! end
                    elif oa-cls @ c + u8@ 1 band 0 != c '$' != and if
                        a i + n i - oa-identlen
                        let m in
                            pf-dnames 8 oa-room
                            pf-dnames OaBuf.a@ pf-dnames OaBuf.n@ + a i + m pf-qname !
                            pf-dnames dup OaBuf.n@ 8 + OaBuf.n!
                            m i+!
                        end
                    elif c is? ['a'..'z' | 'A'..'Z' | '0'..'9'] if
                        while i n < and-if oa-cls @ a i + u8@ + u8@ 2 band 0 != end do 1 i+! end
                    else
                        1 i+!
                    end
                end
            end
        end
    end
end

# lea rsp, [rsp + N]: the text after [rsp (to the ]) as the bytes it
# pops, or rsp unknown (1).
[*, a:ptr | n:int] -> [*, delta:int | flags:int]
word pf-lea-rsp
    64 halloc
    let a n buf in
        0 0
        let m i in
            while i n < and-if a i + u8@ ']' != m 63 < and end do
                a i + u8@ dup pf-space? if drop else buf m + swap u8! 1 m+! end
                1 i+!
            end
            m 0 == if 0 0 else
                buf m oa-int if neg 0 else drop 0 1 end
            end
        end
        buf hfree
    end
end

# An instruction's item: its mnemonic, the mnemonic's class (pf-class!)
# and its operands.
[*, ma:ptr, mn:int, class:int, a:ptr | n:int] -> [*]
word pf-insn
    let ma mn cl a n in
        # (the first two operands)
        0 n 0 -1 0
        let depth n1 a2 n2 i in
            begin
                i n >= if break end
                a i + u8@
                dup '[' == if 1 depth+! end
                dup ']' == if -1 depth+! end
                ',' == depth 0 == and if
                    i n1! a i + 1 + a2! n i - 1 - n2!
                    break
                end
                1 i+!
            again
            while n1 0 > and-if a n1 + 1 - u8@ pf-space? end do -1 n1+! end
            n2 0 >= if
                while n2 0 > and-if a2 u8@ pf-space? end do 1 a2+! -1 n2+! end
                a2 n2 ',' oa-chr dup 0 >= if n2! else drop end
                while n2 0 > and-if a2 n2 + 1 - u8@ pf-space? end do -1 n2+! end
            end
            a n1 pf-reg
            n2 0 >= if a2 n2 pf-reg else -1 end
            -1 2 0 0
            let r1 r2 nm k f d in
                cl 8 == if
                    6 k!
                elif ma u8@ 32 bor 'j' == mn 4 >= and-if ma 4 oa-key "loop" oa-key == end or if
                    cl 21 == if 4 else 5 end k!
                    a n pf-target drop nm!
                    # (a tail call of a word that has -O3's return stack
                    # check: the called word's return address is the check's)
                    pf-saved @ PfState.rcheck@ a n "w" starts? and if -16 d! end
                elif cl 9 == if
                    3 k!
                    a n pf-target if 2 f! end nm!
                    pf-rax -1 !
                elif cl 10 == if
                    # (exit and exit_group do not return)
                    pf-rax @ 60 == pf-rax @ 231 == or if 6 k! end
                    pf-rax -1 !
                elif cl 11 == if
                    8 d!
                    a n1 "word" starts? if 1 f! end
                    r1 0 >= r1 4 != and if
                        a u8@ 32 bor 'r' ==
                        a n1 + 1 - u8@ 32 bor dup 'd' != over 'w' != and swap 'b' != and
                        and if f r1 1 + 48 shl bor f! end
                    end
                elif cl 12 == if
                    -8 d!
                    r1 4 == if 1 f! elif r1 0 >= if 1 r1 shl 32 shl f! end
                elif cl 13 == if
                    1 f!
                elif cl 14 == if
                    r1 4 == r2 4 == or if 1 f! end
                    r1 0 >= if f 1 r1 shl 32 shl bor f! end
                    r2 0 >= if f 1 r2 shl 32 shl bor f! end
                elif cl 15 == if
                    0xf 32 shl f!
                elif r1 4 == if
                    cl 16 == if
                    else cl is? [17 | 18] n2 0 >= and if a2 n2 oa-int else 0 0 end if
                        cl 17 == if else neg end d!
                    elif drop cl 19 == n2 0 >= and and-if a2 n2 "[rsp" starts? end if
                        a2 4 + n2 4 - pf-lea-rsp f! d!
                    elif cl 20 == r2 0 >= and and-if a2 u8@ 'r' == end if
                        r2 1 + 16 shl f!
                    else
                        1 f!
                    end end
                else
                    r1 0 >= cl 16 != and if 1 r1 shl 32 shl f! end
                    cl 19 == if a n "r11, [rel L2RC" starts? if pf-saved @ 1 PfState.rcheck! end end
                    cl 20 == r2 4 == and r1 0 >= and and-if a u8@ 'r' == end if
                        f r1 1 + 8 shl bor f!
                    end
                end
                f 32 shr 1 band if
                    cl 20 == r1 0 == and n2 0 >= and if a2 n2 oa-int else 0 0 end
                    if pf-rax swap ! else drop pf-rax -1 ! end
                end
                nm k f d 0 0 pf-push
            end
        end
    end
end

# A line of nasm's macros or repetitions: a definition's body is not
# code where it stands, nor are a %rep's lines once each (a label put
# there would be defined at each use, or never); a use of a macro that
# moves rsp, or a %rep, leaves it unknown; a macro's name gets flag 4
# (and 16 when its body moves rsp).
[*, a:ptr | n:int] -> [* | taken:int]
word pf-macro-line
    let a n in
        0
        let m in
            while m n < and-if a m + u8@ pf-space? not end do 1 m+! end
            a m oa-key dup if pf-tab @ oa-tab-get end
            pf-saved @
            let cl st:PfState in
                st.depth@ 0 > if
                    cl is? [22 | 24] if 1 st.depth+! end
                    cl is? [23 | 25] if -1 st.depth+! end
                    st.macro@ dup 0 >= if
                        a n "push" has-text? a n "pop" has-text? or a n "rsp" has-text? or
                        a n "leave" has-text? or a n "enter" has-text? or if
                            pf-label dup PfName.flags@ 16 bor PfName.flags!
                        else drop end
                    else drop end
                    st.depth@ 0 == if -1 st.macro! end
                    1 ret
                end
                cl 24 == if
                    pf-intext @ if -1 2 1 0 0 0 pf-push end
                    1 st.depth!
                    1 ret
                end
                cl 22 == if
                    1 st.depth!
                    a m + n m -
                    let p q in
                        while q 0 > and-if p u8@ pf-space? end do 1 p+! -1 q+! end
                        p q oa-identlen
                        let k in
                            k if
                                0 0 p k pf-name
                                dup pf-label dup PfName.flags@ 4 bor PfName.flags!
                                st.macro!
                                1 st.macros+!
                            end
                        end
                    end
                    1 ret
                end
                # (a macro used: what it does unknown when its body moves rsp)
                cl 0 == m 0 > and st.macros@ 0 > and pf-intext @ and if
                    a m + 1 - u8@ ':' != if
                        0 0 a m pf-name pf-label PfName.flags@
                        dup 4 band if
                            16 band if -1 2 1 0 0 0 pf-push end
                            1 ret
                        end
                        drop
                    end
                end
                0
            end
        end
    end
end

# The items of a line (its comment and the space around it left out):
# its labels, then its instruction (or a data line's labels).
[*, a:ptr | n:int] -> [*]
word pf-parse
    let a n in
        a n pf-macro-line if ret end
        # (the labels)
        begin
            a n oa-identlen
            dup 0 == over n >= or if drop break end
            dup a + u8@ ':' != if drop break end
            let k in
                pf-intext @ if
                    a u8@ '$' == if a 1 + k 1 - else a k end pf-qname
                    0 0 0 0 0 pf-push
                end
                a u8@ '.' != if pf-scope-a a ! pf-scope-n k ! end
                a u8@ 'w' == if pf-saved @ 0 PfState.rcheck! end
                pf-rax -1 !
                k 1 + a+! n k - 1 - n!
                while n 0 > and-if a u8@ pf-space? end do 1 a+! -1 n+! end
            end
        again
        n 0 == if ret end
        # (the mnemonic and the operands)
        0
        let m in
            while m n < and-if a m + u8@ pf-space? not end do 1 m+! end
            a m + n m -
            let pa pn in
                while pn 0 > and-if pa u8@ pf-space? end do 1 pa+! -1 pn+! end
                a m oa-key dup if pf-tab @ oa-tab-get end
                let cl in
                    cl 1 == a u8@ '[' == or pa pn "equ " starts? or if
                    elif cl 2 == if
                        pa pn ".text" starts? and-if
                            pn 5 == or-if pa 5 + u8@ pf-space? end
                        end
                        pf-intext swap !
                    elif cl is? [3 | 4] if
                        pa pn cl 2 - pf-global
                    elif pf-intext @ 0 == if
                    # (a je over the next instruction, see put-list-begin and
                    # rc-c-stacks: rsp the same both ways)
                    elif cl 5 == and-if a n "db 0x74, 0x09" s= end if
                    elif cl is? [5 | 6] if
                        pf-dnames OaBuf.n@ 8 /
                        let first in
                            cl 6 == if pa pn pf-dnames-of end
                            -1 1 0 0 first pf-dnames OaBuf.n@ 8 / first - pf-push
                        end
                    elif a u8@ '%' == cl 7 == or if
                        # (nasm's preprocessor, or an instruction repeated)
                        a u8@ '%' == pa pn "push" has-text? or pa pn "pop" has-text? or
                        pa pn "rsp" has-text? or if
                            -1 2 1 0 0 0 pf-push
                        end
                    else
                        a m cl pa pn pf-insn
                    end
                end
            end
        end
    end
end

# Two distances a label is reached with (-3 none, -1 unknown).
[*, a:any | b:int] -> [* | m:any]
word pf-merge
    over -3 == if nip ret end
    dup -3 == 2 pick 2 pick == or if drop ret end
    2drop -1
end

# at[id] merged with the value.
[*, at:ptr, id:int | value:int] -> [* | changed:int]
word pf-reach
    -rot 8 * +
    dup @ rot pf-merge
    over @ over == if 2drop 0 else ! 1 end
end

# One pass over the items: the distances at the labels (at, by id) from
# the jumps and the code before them; with states, each item's distance
# before it, and in alts where it is unknown the first register that holds
# rsp as it was (its distance * 16 + the register; else -1).
[*, at:ptr, entry:ptr, states:ptr | alts:ptr] -> [* | changed:int]
word pf-pass
    pf-items OaBuf.a@ pf-items OaBuf.n@ PfItem.size / pf-saved @
    let at entry st al base:PfItem cnt sv in
        0 -3 -3 0 0
        let changed cur ind any i in
            while i cnt < do
                base i PfItem.[]
                let e:PfItem in
                    st if
                        st i 8 * + cur !
                        -1
                        cur -1 == any and if
                            0
                            while dup 16 < do
                                over 0 < if
                                    dup 8 * sv + @
                                    dup 0 >= if 16 * over + rot drop swap else drop end
                                end
                                1 +
                            end
                            drop
                        end
                        al i 8 * + swap !
                    end
                    e.kind@
                    let k in
                        k 0 == if
                            e.name@
                            let nm in
                                entry nm 8 * + @ 2 == if
                                    at nm 8 * + @ -2 != if 1 changed! end
                                    at nm 8 * + -2 !
                                elif entry nm 8 * + @ 1 == if
                                    # (a word's start: the code before it ends in a
                                    # call that does not return, or as it is called)
                                    at nm 0 pf-reach if 1 changed! end
                                else
                                    at nm cur pf-reach if 1 changed! end
                                end
                                at nm 8 * + @ cur!
                            end
                            0 any!
                        elif k 1 == if
                            # (code does not run into data: what follows a call
                            # that does not return, a check's failure's, is the
                            # name it reports)
                            ind -3 != if
                                e.first@ 8 * pf-dnames OaBuf.a@ +
                                e.cnt@
                                let p c in
                                    0
                                    while dup c < do
                                        at over 8 * p + @ ind pf-reach if 1 changed! end
                                        1 +
                                    end
                                    drop
                                end
                            end
                            -3 cur!
                        elif k 2 == if
                            cur -3 != cur -2 != and if
                                e.flags@
                                let f in
                                    any f 32 shr 0 != and if
                                        16 for
                                            f 32 shr 16 r@ - shr 1 band if sv 16 r@ - 8 * + -3 ! end
                                        end
                                    end
                                    f 1 band if
                                        -1 cur!
                                    elif f 16 shr 255 band if
                                        any if sv f 16 shr 255 band 1 - 8 * + @ else -3 end
                                        dup 0 < if drop -1 end
                                        cur!
                                    elif cur 0 >= if
                                        e.push@ cur+!
                                        cur 0 < if -1 cur! end
                                    end
                                    f 8 shr 255 band if
                                        any 0 == if
                                            16 for sv 16 r@ - 8 * + -3 ! end
                                            1 any!
                                        end
                                        sv f 8 shr 255 band 1 - 8 * + cur !
                                    end
                                end
                            end
                        elif k 3 == if
                            e.flags@ 2 band 0 == if 0 any! end
                        elif k is? [4 | 5] if
                            cur -3 != if
                                e.name@ dup 0 >= if
                                    at swap cur dup 0 >= if e.push@ + end pf-reach if 1 changed! end
                                else
                                    drop cur ind!
                                end
                            end
                            k 4 == if -3 cur! end
                        else
                            -3 cur!
                        end
                    end
                end
                1 i+!
            end
            changed
        end
    end
end

# The bytes appended to the output.
[*, a:ptr | n:int] -> [*]
word pf-emit
    let a n in
        obuf @ on @ + a n memcpy 2drop
        on on @ n + !
    end
end

# A register's DWARF number (rax, rcx, rdx, rbx, rsp, rbp, rsi, rdi are
# 0, 2, 1, 3, 7, 6, 4, 5 there; r8-r15 their own).
[* | r:int] -> [* | d:int]
word pf-dwarf dup 8 < if 4 * 0x54673120 swap shr 15 band end end

# The k-th register a prologue pushes (pro: the item of its word's label,
# its pushes the items after it).
[*, pro:int | k:int] -> [* | r:int]
word pf-pro-reg + 1 + pf-item PfItem.flags@ 48 shr 255 band 1 - end

# A byte of an FDE's instructions: counted, and with pf-cfi-out written
# (on the db line being written).
[* | b:int] -> [*]
word pf-cfi-byte
    pf-cfi-size dup @ 1 + !
    pf-cfi-out @ if
        pf-cfi-pend @ if ", " else "    db " end put
        255 band put-dec
        pf-cfi-pend dup @ 1 + !
    else
        drop
    end
end

# A number as ULEB128.
[* | v:int] -> [*]
word pf-cfi-uleb
    begin
        dup 127 band over 7 shr
        dup if swap 128 bor else swap end pf-cfi-byte
        nip
        dup 0 == if drop ret end
    again
end

# The db line being written ended.
[*] -> [*]
word pf-cfi-flush
    pf-cfi-pend @ if nl pf-cfi-pend 0 ! end
end

# The instructions that take a frame to another: each is the CFA's DWARF
# register and offset, whether the return address is undefined (the walk
# ends), the prologue (pf-pro-reg) and how many of its registers are on the
# stack.
[*, from:PfCfa | to:PfCfa] -> [*]
word pf-cfi-change
    let fr:PfCfa to:PfCfa in
        to.undef@ fr.undef@ not and if
            # (DW_CFA_undefined r16)
            7 pf-cfi-byte 16 pf-cfi-byte
        end
        to.undef@ not if
            # (DW_CFA_restore r16)
            fr.undef@ if 0xd0 pf-cfi-byte end
            to.reg@ fr.reg@ != if
                # (DW_CFA_def_cfa)
                12 pf-cfi-byte to.reg@ pf-cfi-uleb to.off@ pf-cfi-uleb
            elif to.off@ fr.off@ != if
                # (DW_CFA_def_cfa_offset)
                14 pf-cfi-byte to.off@ pf-cfi-uleb
            end
        end
        0
        let k in
            # (DW_CFA_restore of the registers popped or not the same)
            while k fr.pushed@ < do
                fr.pro@ k pf-pro-reg
                k to.pushed@ >= or-if dup to.pro@ k pf-pro-reg != end
                if pf-dwarf 0xc0 bor pf-cfi-byte else drop end
                1 k+!
            end
            # (DW_CFA_offset of those pushed: at CFA - 8 (k + 2))
            0 k!
            while k to.pushed@ < do
                to.pro@ k pf-pro-reg
                k fr.pushed@ < and-if dup fr.pro@ k pf-pro-reg == end
                if drop else pf-dwarf 0x80 bor pf-cfi-byte k 2 + pf-cfi-uleb end
                1 k+!
            end
        end
        fr.frames@ to.frames@ dw-cfa-frames
    end
end

# An FDE's instructions for the rows from first to last (not included):
# each row's change after a DW_CFA_advance_loc4 from the last one that
# changed the frame.
[*, first:int | last:int] -> [*]
word pf-cfi-rows
    dw-cfas as PfCfa dup 1 PfCfa.[]
    let first last cur:PfCfa to:PfCfa in
        7 cur.reg! 8 cur.off! 0 cur.undef! -1 cur.pro! 0 cur.pushed! 0 cur.frames!
        first first
        let r loc in
            while r last < do
                pf-rows @ as PfRow r PfRow.[]
                let row:PfRow in
                    to cur PfCfa.size memcpy 2drop
                    row.dist@ 0 < row.alt@ 0 < and if 1 else 0 end
                    let undef in
                        undef to.undef!
                        row.dist@ 0 >= if
                            7 to.reg! row.dist@ 8 + to.off!
                        elif row.alt@ 0 >= if
                            row.alt@ 15 band pf-dwarf to.reg!
                            row.alt@ 4 shr 8 + to.off!
                        end
                        undef if
                            -1 to.pro! 0 to.pushed!
                        else
                            row.pro@ to.pro! row.pushed@ to.pushed!
                        end
                        row.frames@ to.frames!
                    end
                    # (the change counted first: a row that changes nothing
                    # is left out)
                    pf-cfi-out @ pf-cfi-size @
                    pf-cfi-out 0 ! pf-cfi-size 0 !
                    cur to pf-cfi-change
                    pf-cfi-size @
                    let out0 size0 csize in
                        pf-cfi-out out0 ! pf-cfi-size size0 !
                        csize 0 != r first == or if
                            r first > if
                                # (DW_CFA_advance_loc4)
                                4 pf-cfi-byte pf-cfi-flush
                                pf-cfi-out @ if
                                    "    dd ..@l2pf_" put r put-dec " - ..@l2pf_" put loc put-dec nl
                                end
                                pf-cfi-size dup @ 4 + !
                            end
                            csize if cur to pf-cfi-change end
                            r loc!
                            cur to PfCfa.size memcpy 2drop
                        end
                    end
                end
                1 r+!
            end
        end
    end
end

# .debug_frame from the frame table's rows (pf-rows): a CIE (CFA = rsp +
# 8, the return address at CFA - 8), then an FDE for each 16 rows, from the
# first one's label to the next FDE's (or ..@l2pf_end).
[* | count:int] -> [*]
word pf-cfi
    let count in
        count 0 == if ret end
        "section .debug_frame progbits noalloc noexec nowrite align=8" say
        "..@l2cfi_cie:" say
        "    dd 20, 0xffffffff" say
        # (version 1, no augmentation, code alignment 1, data alignment -8,
        # return address r16; DW_CFA_def_cfa rsp 8, DW_CFA_offset r16 1)
        "    db 1, 0, 1, 120, 16, 12, 7, 8, 144, 1, 0, 0, 0, 0, 0, 0" say
        0
        let first in
            while first count < do
                first 16 + count min
                let last in
                    pf-cfi-out 0 ! pf-cfi-size 0 !
                    first last pf-cfi-rows
                    # (the length: the CIE pointer, the range and the
                    # instructions, padded with DW_CFA_nop so that the FDE
                    # ends at a multiple of 8)
                    pf-cfi-size @ 20 +
                    8 over 4 + 8 % - 8 %
                    let len pad in
                        "    dd " put len pad + put-dec ", ..@l2cfi_cie" say
                        "    dq ..@l2pf_" put first put-dec ", ..@l2pf_" put
                        last count < if last put-dec else "end" put end
                        " - ..@l2pf_" put first put-dec nl
                        pf-cfi-out 1 ! pf-cfi-pend 0 !
                        first last pf-cfi-rows
                        pad 0 > if pad for 0 pf-cfi-byte end end
                        pf-cfi-flush
                        pf-cfi-out 0 !
                    end
                end
                16 first+!
            end
        end
    end
end

# ---- DWARF debugging information (--debug, --crash-handler) -----------
#
# .debug_info's compile unit covers the code (..@l2dw_text to ..@l2pf_end)
# and has a subprogram for each word (its name as written in the source,
# from the crash handler's table; from its label (w_, -O3's wr_) to the next
# word's or routine's), so that gdb names the frames by the words and
# `break WORD` finds the code; .debug_line (with --debug's %line) gives each
# row (..@l2ln_N) its source line, from that row to the next, so that `break
# FILE.sl:LINE`, `list`, `step` and `next` go by the source.  The language is
# assembly's (gdb sets a word's breakpoint at its first instruction).

# The decimal number at the text's start, and how many digits it has.
[*, a:ptr | n:int] -> [*, value:int | digits:any]
word pf-dw-num
    let a n in
        0 0
        let v i in
            while i n < and-if a i + u8@ is? ['0'..'9'] end do
                v 10 * a i + u8@ '0' - + v!
                1 i+!
            end
            v i
        end
    end
end

# A line of the crash handler's table of the words (    dq LABEL,
# __l2_crash_nK, LENGTH: the label's word is the K-th name, K + 1 kept in
# its name's flags from bit 8) or of their names (__l2_crash_nK: db BYTES,
# in pf-dwn).
[*, a:ptr | n:int] -> [*]
word pf-dw-names
    let a n in
        a n "dq " starts? if
            a n ',' oa-chr
            let c in
                c 3 >= if
                    a c + n c - ", __l2_crash_n" starts? n c 14 + > and and-if
                        a c + 14 + u8@ is? ['0'..'9']
                    end
                    if
                        a c + 14 + n c - 14 - pf-dw-num drop
                        0 0 a 3 + c 3 - pf-name pf-label
                        dup PfName.flags@ 0xff band rot 1 + 8 shl bor PfName.flags!
                    end
                end
            end
            ret
        end
        a n "__l2_crash_n" starts? n 12 > and if
            a 12 + n 12 - pf-dw-num
            let k d in
                d 0 > and-if a 12 + d + n 12 - d - ": db " starts? end if
                    while pf-dwn OaBuf.n@ k 1 + Text.size * < do pf-dwn Text.size oa-zeros end
                    pf-dwn OaBuf.a@ as Text k Text.[]
                    let t:Text in a 17 + d + t.at! n 17 - d - t.len! end
                    pf-dw 1 !
                end
            end
        end
    end
end

# The path's number in pf-files (from 0), added when it is not there.
[*, path:ptr | path-n:int] -> [* | n:int]
word pf-file-no
    let pa pn in
        0
        while dup Text.size * pf-files OaBuf.n@ < and-if
            pf-files OaBuf.a@ as Text over Text.[] text-of pa pn s= not
        end do 1 + end
        dup Text.size * pf-files OaBuf.n@ >= if
            pf-files Text.size oa-room
            pf-files OaBuf.a@ pf-files OaBuf.n@ +
            let t:Text in pa t.at! pn t.len! end
            pf-files dup OaBuf.n@ Text.size + OaBuf.n!
        end
    end
end

# A %line N+K "PATH": the code after it is PATH's line N (its file the
# number of PATH in pf-files), or the compiler's ("<generated>": -1).
[*, a:ptr | n:int] -> [*]
word pf-dw-line
    let a n in
        pf-dw @ 0 == if ret end
        a n "%line " starts? not if ret end
        0 dw-at! 0 dw-see-at!
        a n '"' oa-chr
        let q in
            q 0 < if ret end
            -1 n 1 -
            let close j in
                begin
                    j q <= if break end
                    a j + u8@ '"' == if j close! break end
                    -1 j+!
                again
                close 0 < if ret end
                a q + 1 + close q - 1 -
                let pa pn in
                    pf-cfile -1 !
                    pa pn "<generated>" s= not if
                        pa pn pf-file-no pf-cfile swap !
                        pf-cline a 6 + n 6 - pf-dw-num drop !
                    end
                end
            end
        end
    end
end

# A note of an -O3 --profile build's code (    ;@ KEY): the code after it
# is the line's with the key.  (ct-program-call-lines': KEY is the file and
# the line themselves.)
[*, p:ptr | end:ptr] -> [*]
word pf-key-line
    over - dup 7 > and-if over 7 "    ;@ " s= end not if 2drop ret end
    drop dup 7 + 20 pf-dw-num drop nip
    opt-annot @ 4 band if
        # (the file's number and the line, see ssa-annot-text)
        dup 32 shr files entry dw-path pf-file-no pf-cfile swap !
        0xffffffff band
    else
        pf-cfile 0 !
    end
    pf-cline swap !
end

# A label of the code (entry: words are called at it): one that starts a
# word or a routine (not a local one; one words are called at, or the
# runtime's __l2_) ends the code before it, starts a word's code when the
# table names it (-O3's wr_NAME as w_NAME), and its place is no line's.
[*, id:int | entry:any] -> [*]
word pf-dw-label
    let id ent in
        pf-dw @ 0 == if ret end
        id pf-label
        dup PfName.at@ pf-ntext OaBuf.a@ + over PfName.len@
        let e:PfName a n in
            a n '.' oa-chr 0 >= if ret end
            ent 0 == if a n "__l2_" starts? not if ret end end
            pf-subs OaBuf.n@ if
                pf-subs OaBuf.a@ pf-subs OaBuf.n@ + PfSub.size - as PfSub
                dup PfSub.end@ -1 == if id PfSub.end! else drop end
            end
            e.flags@ 8 shr
            dup 0 == if
                drop
                a n "wr_" starts? if
                    "w_" a 3 + n 3 - pf-name pf-label PfName.flags@ 8 shr
                else 0 end
            end
            let k in
                k Text.size * pf-dwn OaBuf.n@ <= k 0 > and and-if pf-dwn OaBuf.a@ as Text k 1 - Text.[] Text.at@ 0 != end if
                    pf-subs PfSub.size oa-room
                    pf-subs OaBuf.a@ pf-subs OaBuf.n@ +
                    let sub:PfSub in id sub.label! k 1 - sub.word! -1 sub.end! end
                    pf-subs dup OaBuf.n@ PfSub.size + OaBuf.n!
                end
            end
            pf-cfile -1 ! 0 dw-at! 0 dw-see-at!
            pf-subs OaBuf.n@ if
                pf-subs OaBuf.a@ pf-subs OaBuf.n@ + PfSub.size - as PfSub
                let sub:PfSub in sub.label@ id == if sub.word@ crl-word end end
            end
        end
    end
end

# The code here is at another line than the last row's (a row is made).
[*] -> [* | bool]
word pf-dw-row?
    pf-dw @ and-if
        pf-cfile @ pf-lfile @ != pf-cfile @ 0 >= pf-cline @ pf-lline @ != and or
        dw-at @ dw-last @ != or
    end
end

# A row of lines here: its label, and its file and line.
[*] -> [*]
word pf-dw-row
    "..@l2ln_" put pf-lrows OaBuf.n@ PfLine.size / put-dec ":" say
    pf-lrows PfLine.size oa-room
    pf-lrows OaBuf.a@ pf-lrows OaBuf.n@ +
    let r:PfLine in pf-cfile @ r.file! pf-cline @ r.line! end
    pf-lrows dup OaBuf.n@ PfLine.size + OaBuf.n!
    pf-lfile pf-cfile @ ! pf-lline pf-cline @ !
    dw-row
end

# A label's name.
[* | id:int] -> [*, a:ptr | n:int]
word pf-id-name pf-label dup PfName.at@ pf-ntext OaBuf.a@ + swap PfName.len@ end

# A number as SLEB128.
[* | v:int] -> [*]
word pf-dw-sleb
    begin
        dup 127 band over 7 sar
        let v b w in
            w 0 == b 64 band 0 == and w -1 == b 64 band 0 != and or
            dup if b else b 128 bor end pf-cfi-byte
            w swap
        end
        if drop ret end
    again
end

# The DWARF sections: .debug_info (the unit and the words' subprograms),
# .debug_abbrev and, with rows of lines, .debug_line.
[*] -> [*]
word pf-dw-out
    pf-lrows OaBuf.n@ 0 != opt-annot @ 10 band 0 == and
    pf-subs OaBuf.n@ if
        pf-subs OaBuf.a@ pf-subs OaBuf.n@ + PfSub.size - as PfSub
        dup PfSub.end@ -1 == if -2 PfSub.end! else drop end
    elif dup not if
        drop ret
    end
    let lines in
        "section .debug_info progbits noalloc noexec nowrite align=1" say
        "..@l2dw_info:" say
        "    dd ..@l2dw_info_end - ..@l2dw_info_ver" say
        "..@l2dw_info_ver:" say
        # (version 4, its abbreviations, 8-byte addresses; the unit
        # (producer "L2", DW_LANG_Mips_Assembler, the code's range, its
        # lines))
        "    dw 4" say
        "    dd ..@l2dw_abbrev" say
        "    db 8, " put lines if 1 else 2 end put-dec ", 76, 50, 0" say
        "    dw 0x8001" say
        "    dq ..@l2dw_text, ..@l2pf_end - ..@l2dw_text" say
        lines if "    dd ..@l2dw_line" say end
        0
        let s in
            while s pf-subs OaBuf.n@ < do
                pf-subs OaBuf.a@ s +
                let e:PfSub in
                    lines and-if s PfSub.size / 1 + dup dw-inlines? swap dw-sees? or end
                    let inl in
                    "    db " put inl if 6 else 3 end put-dec ", " put pf-dwn OaBuf.a@ as Text e.word@ Text.[] text-of put ", 0" say
                    "    dq " put e.label@ pf-id-name put ", " put
                    e.end@ dup 0 < if drop "..@l2pf_end" else pf-id-name end put
                    " - " put e.label@ pf-id-name say
                    inl if s PfSub.size / 1 + dw-children end
                    end
                end
                PfSub.size s+!
            end
        end
        lines if dw-functions dw-types end
        "    db 0" say
        "..@l2dw_info_end:" say
        # (1: the unit with lines, 2: without (producer, language, low_pc,
        # high_pc as a length, stmt_list); 3: a subprogram (name, low_pc,
        # high_pc, external))
        "section .debug_abbrev progbits noalloc noexec nowrite align=1" say
        "..@l2dw_abbrev:" say
        "    db 1, 17, 1, 37, 8, 19, 5, 17, 1, 18, 7, 16, 23, 0, 0" say
        "    db 2, 17, 1, 37, 8, 19, 5, 17, 1, 18, 7, 0, 0" say
        "    db 3, 46, 0, 3, 8, 17, 1, 18, 7, 63, 25, 0, 0" put
        # (then the inlined macros', see dw-abbrevs)
        dw-fns @ dw-nspans or if nl dw-abbrevs "    db 0" say else ", 0" say end
        lines not if ret end
        "section .debug_line progbits noalloc noexec nowrite align=1" say
        "..@l2dw_line:" say
        "    dd ..@l2dw_line_end - ..@l2dw_line_ver" say
        "..@l2dw_line_ver:" say
        "    dw 4" say
        "    dd ..@l2dw_line_prog - ..@l2dw_line_hdr" say
        "..@l2dw_line_hdr:" say
        # (an instruction's length 1, one operation each, rows are
        # statements, line_base -5, line_range 14, opcode_base 13 and the
        # standard opcodes' operands; no directories; the files (no
        # directory, time or size), their \ and " unescaped)
        "    db 1, 1, 1, 251, 14, 13, 0, 1, 1, 1, 1, 0, 0, 0, 1, 0, 0, 1, 0" say
        0
        let f in
            while f pf-files OaBuf.n@ < do
                pf-files OaBuf.a@ f + as Text text-of
                let a n in
                    pf-cfi-out 1 ! pf-cfi-pend 0 !
                    0
                    let k in
                        while k n < do
                            a k + u8@
                            dup '\\' == k 1 + n < and if drop 1 k+! a k + u8@ end
                            pf-cfi-byte
                            1 k+!
                        end
                    end
                    0 pf-cfi-byte 0 pf-cfi-byte 0 pf-cfi-byte 0 pf-cfi-byte
                    pf-cfi-flush pf-cfi-out 0 !
                end
                Text.size f+!
            end
        end
        "    db 0" say
        "..@l2dw_line_prog:" say
        # (each row at its label (DW_LNE_set_address), its file and line
        # (see dw-advance); code the compiler made ends the sequence
        # (DW_LNE_end_sequence: no line there), as does the code's end)
        pf-lrows OaBuf.n@ PfLine.size /
        0 dw-out-file!
        0 0
        let nrows open r in
            while r nrows <= do
                r nrows < if pf-lrows OaBuf.a@ as PfLine r PfLine.[] PfLine.file@ else -1 end
                let fl in
                    fl 0 >= open or if
                        "    db 0, 9, 2" say
                        r nrows < if "    dq ..@l2ln_" put r put-dec nl else "    dq ..@l2pf_end" say end
                        fl 0 < if
                            "    db 0, 1, 1" say
                            0 dw-out-file! 0 open!
                        else
                            fl 1 + pf-lrows OaBuf.a@ as PfLine r PfLine.[] PfLine.line@ dw-advance
                            1 open!
                        end
                    end
                end
                1 r+!
            end
        end
        "..@l2dw_line_end:" say
    end
end

# The program's assembly with the frame table's labels, and after it the
# table (in .data), its CFI (.debug_frame) and, with the crash handler's
# table of the words, the DWARF information (pf-dw-out).
[*] -> [*]
word frame-table
    pf-init
    # (the code's lines, for __l2_prof_lines)
    opt-annot @ 14 band if pf-dw 1 ! end
    # (--check-memory: malloc and the like, the program's own (put-mc-c),
    # keep the registers C keeps, as externs do)
    mc-on? if "malloc, free, calloc, realloc" 2 pf-global end
    on @ dup halloc
    let size src in
        src obuf @ size memcpy 2drop
        # (the items of each line)
        src
        while dup src size + < do
            src size + oa-next-line pf-parse
            pf-line pf-line @ 1 + !
        end
        drop
        # (the words' names)
        src
        while dup src size + < do
            src size + oa-next-line pf-dw-names
        end
        drop
        # (the labels words are called at (1: a word's, not one of nasm's
        # local labels in it, w_NAME.x), and the root (2))
        pf-names OaBuf.n@ PfName.size /
        pf-items OaBuf.n@ PfItem.size /
        let nn ni in
            nn 8 * 8 + halloc nn 8 * 8 + halloc ni 8 * 8 + halloc ni 8 * 8 + halloc
            let at entry st al in
                nn for
                    nn r@ -
                    let id in
                        at id 8 * + -3 !
                        id pf-label
                        dup PfName.at@ pf-ntext OaBuf.a@ + over PfName.len@
                        let r:PfName a n in
                            a n "_start" s= if 2 else
                                a n "w_" starts? a n "wr_" starts? or a n '.' oa-chr 0 < and
                                r.flags@ 1 band 0 != or if 1 else 0 end
                            end
                            entry id 8 * + swap !
                        end
                    end
                end
                ni for
                    ni r@ - pf-item
                    let e:PfItem in
                        e.kind@ 3 == e.name@ 0 >= and if
                            e.name@
                            let nm in
                                entry nm 8 * + dup @ 0 == if 1 ! else drop end
                                nm pf-label PfName.flags@ 2 band if
                                    e.flags@ 2 bor e.flags!
                                end
                            end
                        end
                    end
                end
                begin at entry 0 0 pf-pass 0 == if break end again
                at entry st al pf-pass drop
                # (each item's word's first pushes: its prologue, the item
                # of the word's label (-1: none), whose pushes follow it,
                # and in pcnt by that item how many)
                ni 8 * 8 + halloc ni 8 * 8 + halloc
                let proof pcnt in
                    -1 0 0
                    let pro pushing i in
                        while i ni < do
                            i pf-item
                            let e:PfItem in
                                e.kind@ 0 == and-if entry e.name@ 8 * + @ 0 != end if
                                    i pro! pcnt i 8 * + 0 ! 1 pushing!
                                else pushing e.kind@ 2 == and and-if
                                    e.flags@ 48 shr 255 band 0 != e.flags@ 1 band 0 == and
                                end if
                                    pcnt pro 8 * + dup @ 1 + !
                                else
                                    0 pushing!
                                end end
                                proof i 8 * + pro !
                            end
                            1 i+!
                        end
                    end
                    # (a label before each line where the frame changes: a
                    # row (its distance, its alt, its word's prologue and how
                    # many of its registers are pushed there); the code ends
                    # after its last line)
                    on 0 !
                    ni 1 + PfRow.size * halloc pf-rows swap !
                    ni if ni 1 - pf-item PfItem.line@ 1 + else 0 end
                    0 0 -3 -1 -1 0 0 src src
                    let tend nx count last lalt lpro lpushed lframes from p in
                        0
                        let i in
                            while p src size + < do
                                opt-annot @ 6 band if p src size + pf-key-line end
                                crl-on? if p src size + crl-line end
                                p src size + dw-at-line
                                p src size + oa-next-line pf-dw-line
                                -3 -1 -1 0 0
                                let next state alt lp lpu code in
                                    # (the code's start, for the DWARF information)
                                    pf-dw @ nx 0 == and ni 0 > and and-if 0 pf-item PfItem.line@ i == end if
                                        from p from - pf-emit
                                        p from!
                                        "..@l2dw_text:" say
                                    end
                                    while nx ni < and-if nx pf-item PfItem.line@ i == end do
                                        nx pf-item PfItem.kind@ 0 == if
                                            nx pf-item PfItem.name@ dup 8 * entry + @ pf-dw-label
                                        end
                                        code 0 == nx pf-item PfItem.kind@ 2 >= and if
                                            1 code!
                                            st nx 8 * + @ dup -3 == if drop -1 end state!
                                            al nx 8 * + @ alt!
                                            proof nx 8 * + @ lp!
                                            lp 0 >= if
                                                state 0 >= if state elif alt 0 >= if alt 4 shr else 0 end
                                                8 / pcnt lp 8 * + @ min lpu!
                                            end
                                            lpu 0 == if -1 lp! end
                                        end
                                        1 nx+!
                                    end
                                    code and-if
                                        state last != alt lalt != or lp lpro != or lpu lpushed != or
                                        dw-frames lframes != or
                                    end
                                    if
                                        from p from - pf-emit
                                        p from!
                                        "..@l2pf_" put count put-dec ":" say
                                        pf-rows @ as PfRow count PfRow.[]
                                        let row:PfRow in
                                            state row.dist! alt row.alt! lp row.pro! lpu row.pushed!
                                            dw-frames dup row.frames! lframes!
                                        end
                                        1 count+!
                                        state last! alt lalt! lp lpro! lpu lpushed!
                                    end
                                    code and-if dw-span? end if
                                        from p from - pf-emit
                                        p from!
                                        dw-span-here 1 dw-span-new!
                                    end
                                    code and-if pf-dw-row? end if
                                        from p from - pf-emit
                                        p from!
                                        pf-dw-row
                                    end
                                    0 dw-span-new!
                                    next p!
                                    i 1 + tend == if
                                        from p from - pf-emit
                                        p from!
                                        "..@l2pf_end:" say
                                    end
                                end
                                1 i+!
                            end
                        end
                        from src size + from - pf-emit
                        on @ 0 > if obuf @ on @ + 1 - u8@ '\n' != if nl end end
                        "section .data" say
                        "align 8" say
                        "__l2_frames:" say
                        "    dq " put count put-dec nl
                        count for
                            count r@ -
                            let k in
                                "    dq ..@l2pf_" put k put-dec ", " put pf-rows @ as PfRow k PfRow.[] PfRow.dist@ put-sdec nl
                            end
                        end
                        # (each line's code and its key, 0 for none)
                        opt-annot @ 2 band if
                            pf-lrows OaBuf.n@ PfLine.size /
                            let rows in
                                "__l2_prof_lines:" say
                                "    dq " put rows put-dec nl
                                rows for
                                    rows r@ -
                                    let k in
                                        "    dq ..@l2ln_" put k put-dec ", " put
                                        pf-lrows OaBuf.a@ as PfLine k PfLine.[] dup PfLine.file@ 0 < if drop 0 else PfLine.line@ end put-dec nl
                                    end
                                end
                            end
                        else
                            opt-prof @ if "__l2_prof_lines: dq 0" say end
                        end
                        opt-ch @ if crl-out end
                        count pf-cfi
                        pf-dw-out
                        pf-rows @ hfree
                    end
                    proof hfree pcnt hfree
                end
                at hfree entry hfree st hfree al hfree
            end
        end
        src hfree
    end
    pf-done
end

# ---- --dump-cfg: each emitted definition's control flow graph ------------
#
# A Graphviz rendering of the definitions emitted, their ops once optimized:
# basic blocks (split at labels, branches, jumps and for loops) as HTML
# tables, the edges between them, a legend.

# An edge between two blocks (by their numbers).
struct CfgEdge
    field from int
    field to int
    field label int     # see cfg-edge-text
end

# The definition written:
global cfg-ops          # its ops (their addresses)
global cfg-n
global cfg-block        # the block each one is in
global cfg-edges        # the edges (CfgEdge)
global cfg-ne

# Where the places of the definition's ops are kept.
[* | entry:Entry] -> [* | addr:ptr]
word rc-dl-slot
    dict - Entry.size /
    let i in
        i rc-dlcap @ >= if
            i 1024 + rc-dlcap @ 2 * max
            let c in
                rc-dl rc-dl @ c 8 * hrealloc !
                rc-dl @ rc-dlcap @ 8 * + c rc-dlcap @ - 8 * 0 fill-bytes
                rc-dlcap c !
            end
        end
        rc-dl @ i 8 * +
    end
end

# The place of a label, jump or branch read near the one the pass copied
# last that is the same as op (-1: none).
[* | op:CodeOp] -> [* | place:any]
word cfg-same-place
    let o:CodeOp in
        o.kind@ 8 - 3 u< not if -1 ret end
        rc-lln @ 4 - 0 max
        let i in
            while i rc-wn @ < i rc-lln @ 8 + < and do
                rc-wp @ as CodeOp i CodeOp.[]
                let w:CodeOp in
                    w.kind@ o.kind@ == w.x@ o.x@ == and w.y@ o.y@ == and if
                        rc-wl @ i 8 * + @ ret
                    end
                end
                1 i+!
            end
        end
        -1
    end
end

# The ops made from now on are that in the graph (the text so far an op of its
# own).
[* | mark:any] -> [*]
word cfg-mark!
    opt-cfg @ rc-st? and rc-mute @ 0 == and if rc-flush cfg-mark swap ! else drop end
end

# The place of the token read (an expansion's: its origin's).
[*] -> [* | place:any]
word cfg-place
    cfg-at @ dup if ret end drop
    tok-place
    let l c f in l 47 shl f bor end
end

[* | n:int] -> [*]
word tb-hexd dup 10 < if '0' + else 87 + end tb-byte end

# Python's repr() of the text.
[*, addr:ptr | n:int] -> [*]
word tb-py-str
    let a n in
        a n "'" has-text? a n "\"" has-text? not and if 34 else 39 end
        0
        let q i in
            q tb-byte
            while i n < do
                a i + u8@
                let c in
                    c 92 == if
                        92 tb-byte 92 tb-byte
                    elif c q == if
                        92 tb-byte q tb-byte
                    elif c 10 == if
                        92 tb-byte 'n' tb-byte
                    elif c 13 == if
                        92 tb-byte 'r' tb-byte
                    elif c 9 == if
                        92 tb-byte 't' tb-byte
                    elif c 0 == if
                        # (a NUL in a string is shown as FF)
                        255 tb-byte
                    elif c 32 < c 127 == or if
                        92 tb-byte 'x' tb-byte c 4 shr tb-hexd c 15 band tb-hexd
                    else
                        c tb-byte
                    end
                end
                1 i+!
            end
            q tb-byte
        end
    end
end

# The text in an HTML label (& < > " escaped).
[*, addr:ptr | n:int] -> [*]
word tb-dot-esc
    let a n in
        n for
            a n + r@ - u8@
            dup '&' == if drop "&amp;" tb-append else
            dup '<' == if drop "&lt;" tb-append else
            dup '>' == if drop "&gt;" tb-append else
            dup 34 == if drop "&quot;" tb-append else
                tb-byte
            end end end end
        end
    end
end

# A letter, a digit or _.
[* | byte:int] -> [* | bool]
word id-byte?
    let c in
        c is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '_']
    end
end

# The text as a DOT identifier (bytes other than letters, digits and _: _).
[*, addr:ptr | n:int] -> [*]
word tb-dot-id
    let a n in
        n for
            a n + r@ - u8@
            dup id-byte? not if drop '_' end
            tb-byte
        end
    end
end

# A label's name (rc-lname's).
[* | n:int] -> [*]
word tb-lname
    dup rc-lcap @ < if
        dup rc-lsfx @ as CopyLabel swap CopyLabel.[] dup CopyLabel.of@ if
            let n r:CopyLabel in
                r.of@ 1 - tb-lname "__unr" tb-append r.loop@ tb-dec "_" tb-append r.copy@ tb-dec
            end
            ret
        end
        drop
    end
    rc-st @ cel-n @ 0 > and if
        dup 1 cl-name dup if rot drop tb-append ret end drop drop
    end
    rc-st @ if
        dup pv-lmc @ < if
            dup 8 * pv-lm @ + @
            dup 32 shr 13 - 2 u< if
                nip
                "L_list_" tb-append dup 0xffffffff band tb-dec
                32 shr 13 == if "_copy_loop" else "_copy_done" end tb-append
                ret
            end
            32 shr
            dup if
                "L_" tb-append pv-prefix tb-append "_" tb-append dup tb-dec
                label-renamed? if "_b" tb-append end
                ret
            end
            drop
        end
    end
    "L_" tb-append tb-dec
end

# A signed integer (a sign only when negative).
[* | n:int] -> [*]
word tb-idec
    dup 0x8000000000000000 == if drop "-9223372036854775808" tb-append ret end
    dup 0 < if '-' tb-byte 0 swap - end tb-dec
end

# The op, as the graph shows it.
[* | op:CodeOp] -> [*]
word tb-cfg-op
    dup CodeOp.kind@
    let o:CodeOp k in
        k 3 == if
            o.z@ 3 == if o.y@ str-text tb-append ret end
            o.z@ 2 == if
                "push " tb-append o.y@ dup if str-text tb-append else drop "<float>" tb-append end ret
            end
            "push " tb-append o.x@ tb-idec ret
        end
        k 7 == if o.x@ o.y@ tb-append ret end
        k 8 == if "branch_zero" tb-append ret end
        k 9 == if "jump" tb-append ret end
        k 10 == if '.' tb-byte o.x@ tb-lname ':' tb-byte ret end
        k 11 == if "for" tb-append ret end
        k 12 == if "end  (for)" tb-append ret end
        k 13 == if "for_drop" tb-append ret end
        k 14 == if "ret" tb-append ret end
        k 16 == if "push " tb-append o.x@ strings entry as Text text-of tb-py-str ret end
        k 17 == if "__wl_" tb-append o.x@ tb-dec "_" tb-append o.y@ tb-dec ret end
        k 18 == if "__with_enter_" tb-append o.x@ tb-dec ret end
        k 19 == if "__with_leave" tb-append ret end
        k 20 == if "push " tb-append o.y@ tb-idec ret end
        k 0 == o.z@ 1 == and if "list_begin" tb-append ret end
        k 0 == o.z@ 2 == and if "list_end" tb-append ret end
        k 0 == o.z@ 4096 u>= and if o.z@ str-text tb-append ret end
        k 22 == o.x@ 1 == and o.y@ 0 != and if '&' tb-byte o.y@ str-text tb-append ret end
        k 22 == o.x@ 2 == and if o.y@ as Text text-of tb-append ret end
        "op" tb-append k tb-dec
    end
end

# An edge's attributes (its labels in this order: empty, enter, exit, jmp,
# loop, next, nonzero, zero).
[* | label:int] -> [*, addr:ptr | n:int]
word cfg-edge-text
    match
        [0] => "color=\"#c62828\", fontcolor=\"#c62828\", label=\"empty\", style=\"dashed\", penwidth=\"1.5\""
        [1] => "color=\"#2e7d32\", fontcolor=\"#2e7d32\", label=\"enter\", penwidth=\"2\""
        [2] => "color=\"#ef6c00\", fontcolor=\"#ef6c00\", label=\"exit\", penwidth=\"1.5\""
        [3] => "color=\"#1565c0\", fontcolor=\"#1565c0\", label=\"jmp\", penwidth=\"1.5\""
        [4] => "color=\"#6a1b9a\", fontcolor=\"#6a1b9a\", label=\"loop\", style=\"bold\", penwidth=\"2\""
        [5] => "color=\"#616161\", fontcolor=\"#616161\", label=\"\""
        [6] => "color=\"#2e7d32\", fontcolor=\"#2e7d32\", label=\"T\", penwidth=\"2\""
        [_] => "color=\"#c62828\", fontcolor=\"#c62828\", label=\"F\", style=\"dashed\", penwidth=\"2\""
    end
end

# The index of the label's op (-1: none).
[* | label:any] -> [* | i:int]
word cfg-lab-ix
    let l in
        0
        let i in
            while i cfg-n @ < do
                cfg-ops @ i 8 * + @ as CodeOp
                dup CodeOp.kind@ 10 == swap CodeOp.x@ l == and if i ret end
                1 i+!
            end
        end
        -1
    end
end

# An edge from the block to the block op ip is in (none past the ops).
[*, from:int, ip:int | label:int] -> [*]
word cfg-edge+
    let b ip lab in
        ip 0 >= ip cfg-n @ < and if
            cfg-edges @ as CfgEdge cfg-ne @ CfgEdge.[]
            let g:CfgEdge in b g.from! cfg-block @ ip 8 * + @ g.to! lab g.label! end
            1 cfg-ne+!
        end
    end
end

# Edge a sorts after edge b (by from, to, label).
[*, a:CfgEdge | b:CfgEdge] -> [* | bool]
word cfg-edge>
    let a:CfgEdge b:CfgEdge in
        a.from@ b.from@ != if a.from@ b.from@ > ret end
        a.to@ b.to@ != if a.to@ b.to@ > ret end
        a.label@ b.label@ >
    end
end

[*, a:CfgEdge | b:CfgEdge] -> [*]
word cfg-edge-swap
    let a:CfgEdge b:CfgEdge in
        a.from@ a.to@ a.label@ b.from@ b.to@ b.label@
        a.label! a.to! a.from! b.label! b.to! b.from!
    end
end

# The definition's name as an identifier.
[* | entry:Entry] -> [*]
word tb-cfg-name dup Entry.name@ swap Entry.name_len@ tb-dot-id end

# A block's title (HTML-escaped).
[*, block:any, entry?:bool, exit?:bool, loop?:bool | place:int] -> [*]
word tb-cfg-header
    ct-tb-n @
    let b en ex lp pc s in
        "BB" tb-append b tb-dec
        en if " (entry)" tb-append end
        ex if " (exit)" tb-append end
        lp if " (loop)" tb-append end
        pc 0x7fffffffffff band as File
        let f:File in
            f if
                "  [" tb-append f.path@ f.path_len@
                let fa fn in
                    fn
                    let k in
                        while k 0 > and-if fa k + 1 - u8@ '/' != end do -1 k+! end
                        fa k + fn k - tb-append
                    end
                end
                ":" tb-append pc 47 shr tb-dec "]" tb-append
            end
        end
        ct-tb s + ct-tb-n @ s - ct-str
        ct-tb-n s !
        str-text tb-dot-esc
    end
end

# An op's row.
[*, i:int | op:CodeOp] -> [*]
word tb-cfg-row
    let i o:CodeOp in
        o.kind@
        dup is? [8 | 9 | 11 | 12] if
            drop "<TR><TD ALIGN=\"LEFT\" BGCOLOR=\"#fff9c4\"><FONT COLOR=\"#f57f17\" FACE=\"Courier New\">" tb-append
        elif 10 == if
            "<TR><TD ALIGN=\"LEFT\" BGCOLOR=\"#f5f5f5\"><FONT COLOR=\"#9e9e9e\" FACE=\"Courier New\">" tb-append
        else
            "<TR><TD ALIGN=\"LEFT\"><FONT FACE=\"Courier New\">" tb-append
        end
        ct-tb-n @
        let rs in
            "  " tb-append
            i 100 < if ' ' tb-byte end
            i 10 < if ' ' tb-byte end
            i tb-dec "  " tb-append
            o tb-cfg-op
            ct-tb rs + ct-tb-n @ rs - ct-str
            ct-tb-n rs !
            str-text tb-dot-esc
        end
        "</FONT></TD></TR>" tb-append
    end
end

# The definition's cluster.
[* | entry:Entry] -> [*]
word tb-cfg-def
    dup rc-rec dup CodeOps.at@ swap CodeOps.count@
    2 pick opt-cfg @ if rc-dl-slot @ else drop 0 end
    let e:Entry p:CodeOp n0 pl in
        # (the ops shown: not the definition's label, its end, or one read
        # inside it)
        n0 2 * 8 * 8 + halloc cfg-ops! 0 cfg-n!
        n0 2 * 8 * 8 + halloc n0 2 + CodeOp.size * halloc
        let lns vops:CodeOp in
            # (match_select and match_leave; the calls of inline words whose
            # ops are copied, after them)
            vops n0 2 + CodeOp.size * 0 fill-bytes
            "match_select" ct-str vops.z! "match_leave" ct-str vops 1 CodeOp.[] swap CodeOp.z!
            0
            let i in
                while i n0 < do
                    pl if pl i 8 * + @ 7 band else 0 end
                    let mk in
                        mk 1 == if 1 i+! continue end
                        mk 4 == if
                            pl i 8 * + @ -8 band
                            vops i 2 + CodeOp.[]
                            let ie:Entry vo:CodeOp in
                                7 vo.kind! ie.name@ vo.x! ie.name_len@ vo.y!
                                cfg-ops @ cfg-n @ 8 * + vo !
                                lns cfg-n @ 8 * + 0 !
                                1 cfg-n+!
                            end
                            1 i+! continue
                        end
                        mk 1 > if
                            cfg-ops @ cfg-n @ 8 * + vops mk 2 - CodeOp.[] !
                            lns cfg-n @ 8 * + pl i 8 * + @ -8 band !
                            1 cfg-n+!
                            mk 2 == if 1 i+! continue end
                        end
                    end
                    p i CodeOp.[]
                    # (a list's end: its copy loop and push one op; a C
                    # call or a word's address one, to its op 23)
                    dup CodeOp.kind@ 0 == over CodeOp.z@ 2 == and over CodeOp.kind@ 22 == or if
                        cfg-ops @ cfg-n @ 8 * + over !
                        lns cfg-n @ 8 * + pl if pl i 8 * + @ else 0 end !
                        1 cfg-n+!
                        CodeOp.kind@ 22 == if 23 else 1 end
                        let stop in
                            while i 1 + n0 < and-if p i CodeOp.[] CodeOp.kind@ stop != end do 1 i+! end
                        end
                        1 i+!
                        continue
                    end
                    dup CodeOp.kind@ is? [4 | 15 | 5 | 21 | 23] if
                        drop
                    else
                        cfg-ops @ cfg-n @ 8 * + swap !
                        lns cfg-n @ 8 * + pl if pl i 8 * + @ else 0 end !
                        1 cfg-n+!
                    end
                    1 i+!
                end
            end
            "    subgraph cluster_" tb-append e tb-cfg-name
            " {\n        label=<<B>" tb-append e.name@ e.name_len@ tb-dot-esc
            "</B>>;\n        labeljust=l;\n        style=dashed; color=\"#9e9e9e\";\n        fontname=\"Helvetica\"; fontsize=12;\n" tb-append
            cfg-n @ 0 == if
                "        " tb-append e tb-cfg-name "_empty [shape=box, label=\"(empty)\"];\n    }\n" tb-append
                cfg-ops @ hfree lns hfree vops hfree
                ret
            end
            cfg-n @ 8 * 8 + halloc cfg-block!
            cfg-n @ 1 + 2 * CfgEdge.size * halloc cfg-edges! 0 cfg-ne!
            cfg-n @ 8 * 8 + halloc cfg-n @ 8 * 8 + halloc cfg-n @ 8 + halloc cfg-n @ 8 * 16 + halloc 0 0
            let pair stk lead start nb sp in
                # (each for and its end paired)
                0
                let i in
                    while i cfg-n @ < do
                        pair i 8 * + -1 !
                        cfg-ops @ i 8 * + @ CodeOp.kind@
                        dup 11 == if stk sp 8 * + i ! 1 sp+! end
                        12 == sp 0 > and if
                            -1 sp+!
                            stk sp 8 * + @
                            let b in pair b 8 * + i ! pair i 8 * + b ! end
                        end
                        1 i+!
                    end
                end
                # (the blocks' leaders)
                lead cfg-n @ 1 + 0 fill-bytes
                lead 1 u8!
                0
                let i in
                    while i cfg-n @ < do
                        cfg-ops @ i 8 * + @
                        dup CodeOp.kind@
                        let o:CodeOp k in
                            k 10 == if lead i + 1 u8! end
                            k is? [8 | 9] if
                                o.x@ cfg-lab-ix dup 0 >= if lead + 1 u8! else drop end
                                lead i 1 + + 1 u8!
                            end
                            k is? [11 | 12] if
                                pair i 8 * + @ dup 0 >= if lead + 1 + 1 u8! else drop end
                                lead i 1 + + 1 u8!
                            end
                        end
                        1 i+!
                    end
                end
                0
                let i in
                    while i cfg-n @ < do
                        lead i + u8@ if start nb 8 * + i ! 1 nb+! end
                        1 i+!
                    end
                end
                start nb 8 * + cfg-n @ !
                0
                let b in
                    while b nb < do
                        start b 8 * + @
                        let i in
                            while i start b 1 + 8 * + @ < do
                                cfg-block @ i 8 * + b !
                                1 i+!
                            end
                        end
                        1 b+!
                    end
                end
                # (the edges: from, to, label)
                0
                let b in
                    while b nb < do
                        start b 1 + 8 * + @ 1 -
                        dup cfg-ops @ swap 8 * + @
                        dup CodeOp.kind@
                        let last o:CodeOp k in
                            k 8 == if
                                o.x@ cfg-lab-ix b swap 7 cfg-edge+
                                b last 1 + 6 cfg-edge+
                            elif k 9 == if
                                o.x@ cfg-lab-ix b swap 3 cfg-edge+
                            elif k 11 == if
                                b last 1 + 1 cfg-edge+
                                pair last 8 * + @ dup 0 >= if
                                    b swap 1 + 0 cfg-edge+
                                else drop end
                            elif k 12 == if
                                pair last 8 * + @ dup 0 >= if
                                    b swap 1 + 4 cfg-edge+
                                else drop end
                                b last 1 + 2 cfg-edge+
                            else
                                b last 1 + 5 cfg-edge+
                            end
                        end
                        1 b+!
                    end
                end
                # (sorted by from, to and label)
                1
                let i in
                    while i cfg-ne @ < do
                        i
                        let j in
                            while j 0 > and-if cfg-edges @ as CfgEdge j 1 - CfgEdge.[] cfg-edges @ as CfgEdge j CfgEdge.[] cfg-edge> end do
                                cfg-edges @ as CfgEdge j 1 - CfgEdge.[] cfg-edges @ as CfgEdge j CfgEdge.[] cfg-edge-swap
                                -1 j+!
                            end
                        end
                        1 i+!
                    end
                end
                nb 8 + halloc nb 8 + halloc
                let back succ in
                    back nb 8 + 0 fill-bytes succ nb 8 + 0 fill-bytes
                    0
                    let i in
                        while i cfg-ne @ < do
                            cfg-edges @ as CfgEdge i CfgEdge.[]
                            let g:CfgEdge in
                                g.label@ 4 == g.label@ 3 == g.to@ g.from@ <= and or if back g.to@ + 1 u8! end
                                succ g.from@ + 1 u8!
                            end
                            1 i+!
                        end
                    end
                    0
                    let b in
                        while b nb < do
                            b 0 == succ b + u8@ 0 == back b + u8@ 0 !=
                            let en ex lp in
                                "        " tb-append e tb-cfg-name "_b" tb-append b tb-dec
                                " [label=<<TABLE BORDER=\"1\" CELLBORDER=\"0\" CELLSPACING=\"0\" CELLPADDING=\"4\"><TR><TD BGCOLOR=\"" tb-append
                                en if "#c8e6c9" elif ex if "#ffcdd2" elif lp if "#bbdefb" else "#e0e0e0" end tb-append
                                "\" ALIGN=\"LEFT\"><FONT COLOR=\"" tb-append
                                en if "#1b5e20" elif ex if "#b71c1c" elif lp if "#0d47a1" else "#212121" end tb-append
                                "\"><B>" tb-append
                                # (the place of its first op not a label)
                                0 start b 8 * + @
                                let pc i in
                                    while pc 0 == i start b 1 + 8 * + @ < and do
                                        cfg-ops @ i 8 * + @ CodeOp.kind@ 10 != if lns i 8 * + @ pc! end
                                        1 i+!
                                    end
                                    pc 0 == if lns start b 8 * + @ 8 * + @ pc! end
                                    b en ex lp pc -8 band tb-cfg-header
                                end
                                "</B></FONT></TD></TR>" tb-append
                                start b 8 * + @
                                let i in
                                    while i start b 1 + 8 * + @ < do
                                        i cfg-ops @ i 8 * + @ tb-cfg-row
                                        1 i+!
                                    end
                                end
                                "</TABLE>>];\n" tb-append
                            end
                            1 b+!
                        end
                    end
                    back hfree succ hfree
                end
                0
                let i in
                    while i cfg-ne @ < do
                        cfg-edges @ as CfgEdge i CfgEdge.[]
                        let g:CfgEdge in
                            "        " tb-append e tb-cfg-name "_b" tb-append g.from@ tb-dec " -> " tb-append
                            e tb-cfg-name "_b" tb-append g.to@ tb-dec " [" tb-append
                            g.label@ cfg-edge-text tb-append "];\n" tb-append
                        end
                        1 i+!
                    end
                end
                "    }\n" tb-append
                pair hfree stk hfree lead hfree start hfree cfg-block @ hfree cfg-edges @ hfree
            end
            cfg-ops @ hfree lns hfree vops hfree
        end
    end
end

# A definition the graph shows: a word the program reaches, not :asm, not
# inline unless kept whole (preserve).
[* | entry:Entry] -> [* | bool]
word cfg-emitted?
    let e:Entry in
        e.flags@ 16 band if 0 ret end
        # (a callback's entry: an :asm word)
        e.flags@ 0x200000 band if 0 ret end
        e.kind@
        dup 0 == swap 2 == e.flags@ 0x800200 band 0 != and or not if 0 ret end
        e rc-rec CodeOps.count@ 0 == if 0 ret end
        reached e dict - Entry.size / + u8@ 0 !=
    end
end

# The definitions read while it was (each before the one it is in), then it;
# whether one is shown.
[* | entry:Entry] -> [* | any:bool]
word cfg-def-tree
    0
    let e:Entry any in
        e rc-rec dup CodeOps.at@ swap CodeOps.count@
        let p:CodeOp n in
            n for
                p n r@ - CodeOp.[]
                dup CodeOp.kind@ 5 == if CodeOp.x@ cfg-def-tree if 1 any! end else drop end
            end
        end
        e cfg-emitted? if e tb-cfg-def 1 any! end
        any
    end
end

# --dump-cfg's file (a C string; its directories made).
[*] -> [* | path:ptr]
word cfg-target
    cfg-path @ dup if dup u8@ 0 == if drop 0 end end
    dup 0 == if
        drop
        opt-tmp @ dup 0 == if drop "build" c-string drop end
        dup strlen pool-free @
        let ta tn start in
            ta tn pool-append "/" pool-str input-stem pool-str ".cfg.dot" pool-str 0 pool-byte
            start
        end
    end
    dup oa-mkdirs
end

# The graph, to --dump-cfg's file.
[*] -> [*]
word cfg-write
    ct-tb-n @
    let s in
        "digraph l2_cfg {\n    rankdir=TB;\n    newrank=true;\n    compound=true;\n    fontname=\"Helvetica\";\n    node [shape=plaintext, fontname=\"Courier New\", fontsize=10];\n    edge [fontname=\"Helvetica\", fontsize=9];\n" tb-append
        0 0
        let any i in
            while i rc-ns @ < do
                rc-slots @ as CodeSlot i CodeSlot.[] CodeSlot.entry@ cfg-def-tree if 1 any! end
                1 i+!
            end
            any if
                "    subgraph cluster_legend {\n        label=<<B>Legend</B>>;\n        fontname=\"Helvetica\"; fontsize=10;\n        style=solid; color=\"#bdbdbd\";\n        node [shape=box, fontname=\"Helvetica\", fontsize=9, width=1.3, height=0.3];\n        edge [style=invis];\n        leg_entry [label=\"entry\", style=filled, fillcolor=\"#c8e6c9\", fontcolor=\"#1b5e20\"];\n        leg_exit  [label=\"exit\",  style=filled, fillcolor=\"#ffcdd2\", fontcolor=\"#b71c1c\"];\n        leg_loop  [label=\"loop header\", style=filled, fillcolor=\"#bbdefb\", fontcolor=\"#0d47a1\"];\n        leg_norm  [label=\"basic block\", style=filled, fillcolor=\"#e0e0e0\", fontcolor=\"#212121\"];\n        leg_entry -> leg_exit -> leg_loop -> leg_norm;\n    }\n}" tb-append
            else
                "    empty [shape=box, label=\"(no definitions)\"];\n}" tb-append
            end
        end
        cfg-target
        let pa in
            pa 0x241 420 syscall.open
            dup 0 < if drop "cannot write the --dump-cfg file" l2s-die end
            let fd in
                fd ct-tb s + ct-tb-n @ s - write-all
                fd syscall.close drop
            end
            "wrote " pa dup strlen info-line
        end
        ct-tb-n s !
    end
end

# The line for an output built, now or (--ct-run-main) once the program has
# run.
[*] -> [*]
word info-built-line
    v1-total
    "built " out-path @ dup strlen info-line
end

# -v 1's "[v1] LABEL: Xms" on stderr.
[*, label-addr:ptr, label-n:int | ns:int] -> [*]
word v1-line
    opt-verbose @ 1 < if drop 2drop ret end
    ct-tb-n @
    let a n t s in
        "[v1] " tb-append a n tb-append ": " tb-append t oa-tb-ms '\n' tb-byte
        2 ct-tb s + ct-tb-n @ s - write-all
        ct-tb-n s !
    end
end

# -v 1's total, from l2s's start.
[*] -> [*]
word v1-total
    opt-verbose @ 1 < if ret end
    "total" now-ns t-start @ - v1-line
end

# -v 1's line when the program's assembly is written: its size.
[*] -> [*]
word v1-emitted
    opt-verbose @ 1 < if ret end
    ct-tb-n @
    let s in
        "[v1] assembly size: " tb-append on @ tb-dec " bytes\n" tb-append
        2 ct-tb s + ct-tb-n @ s - write-all
        ct-tb-n s !
    end
end

[*] -> [* | p:ptr:rax]
inline :asm t-start { lea rax, [rel l2s_vars + 0x3640] } ;    # when l2s started (ns)
[*] -> [* | p:ptr:rax]
inline :asm t-parsed { lea rax, [rel l2s_vars + 0x4728] } ;    # and when its parse ended (with -v)

# -v's lines of the compile's steps (see "-v: what the passes and the
# emission did").

# -v's state made (with -v 1 or more).
[*] -> [*]
word vb-init
    opt-verbose @ 1 < if ret end
    vb @ if ret end
    Verbose.size halloc dup Verbose.size 0 fill-bytes dup opt-verbose @ Verbose.level! vb swap !
end

# A definition of the program -v counts: a word, an inline or compile-time one
# or an :asm one, the one of its name seen.
[* | entry:Entry] -> [* | bool]
word vb-def?
    let e:Entry in
        e.seen@ 0 == if 0 ret end
        # (a macro, compiled as a compile-time word: not a definition)
        e.flags@ 2 band if 0 ret end
        e.kind@
        let k in
            k is? [0 | 2 | 6]
        end
    end
end

# The definition is compile-only for -v's count (a word compile-only only by
# the compile-time words it uses is not).
[* | entry:Entry] -> [* | bool]
word vb-ct?
    Entry.flags@ dup 4 band 0 != swap 0x8000000 band 0 == and
end

# -v 2's line of a definition.
[* | entry:Entry] -> [*]
word vb-def-line
    ct-tb-n @
    let e:Entry s in
        e.flags@ 0x200010 band if
            "[v2] asm '" tb-append e.name@ e.name_len@ tb-append "'\n" tb-append
        else
            "[v2] def '" tb-append e.name@ e.name_len@ tb-append "': " tb-append
            e lw-rec dup Def.logged@ if dup Def.ops_end@ swap Def.ops@ - LogOp.size / else drop 0 end tb-dec
            " ops, inline=" tb-append e.kind@ 2 == if "True" else "False" end tb-append
            ", compile_only=" tb-append e vb-ct? if "True" else "False" end tb-append
            '\n' tb-byte
        end
        s vb-say
    end
end

# -v 2's line of each definition, in the order of their definitions (one
# compile-time code registered at the place its name was first used, as
# the emission's, see emit-word-walk).
[*] -> [*]
word vb-def-lines
    nwords @ 1 + halloc dup nwords @ 1 + 0 fill-bytes
    1
    let done i in
        while i nwords @ < do
            dict i Entry.[]
            let e:Entry in
                e vb-def? done i + u8@ 0 == and if e vb-def-line end
                e.seen@ 0 == e.flags@ 0x10000 band 0 != and if
                    e.name@ e.name_len@ find-name
                    let x in
                        x e > and-if x vb-def? end if
                            x dict - Entry.size / done + 1 u8!
                            x vb-def-line
                        end
                    end
                end
            end
            1 i+!
        end
        done hfree
    end
end

# -v's lines as the passes begin: the definitions, the optimizations on
# (and with 2 each definition).
[*] -> [*]
word vb-start
    opt-verbose @ 1 < if ret end
    vb-init
    vb @ now-ns Verbose.start!
    0 0 1
    let nd na i in
        while i nwords @ < do
            dict i Entry.[]
            dup vb-def? if
                Entry.flags@ 0x200010 band if 1 na+! else 1 nd+! end
            else
                drop
            end
            1 i+!
        end
        ct-tb-n @
        let s in
            "[v1] definitions: " tb-append nd tb-dec " high-level, " tb-append na tb-dec " asm\n" tb-append
            s vb-say
            "[v1] optimizations: " tb-append
            opt-nopass @ 1 band 0 == if "loop-unroll(threshold=8), " tb-append end
            opt-nopass @ 2 band 0 == if "peephole, " tb-append end
            opt-nopass @ 4 band 0 == if "constant-folding, " tb-append end
            opt-noai @ not if "auto-inline, " tb-append end
            opt-nodedup @ if "string-no-dedup" else "string-dedup" end tb-append
            opt-noext @ not if ", extern-type-check" tb-append end
            opt-nofx @ not if ", stack-check" tb-append end
            '\n' tb-byte
            s vb-say
        end
    end
    opt-verbose @ 2 >= if vb-def-lines end
end

# -v's DCE line: how many runtime definitions there are and how many
# main does not reach (with 2 their names).
[*] -> [*]
word vb-dce
    opt-verbose @ 1 < if ret end
    dce-on? not opt-lib @ or if ret end
    # (a definition reading CT keeps the calls of both its branches: CT is not
    # a constant to the optimizer)
    rch-raw 1 ! mark-reached rch-raw 0 !
    ct-tb-n @ 0 0
    let s nrt ngone in
        "[v2] DCE eliminated: " tb-append
        1
        let i in
            while i nwords @ < do
                dict i Entry.[]
                let e:Entry in
                    e.kind@
                    let k in
                        k 1 != k 4 != and k 5 != and k 6 != and k 7 != and
                        e.flags@ 0x20004 band 0 == and
                        taints i Taint.[] Taint.has@ 1 == k 6 == and or
                        k 6 == e.flags@ 0x20005 band 1 == and or
                        e.flags@ 0x4000000 band 0 != or
                        e.seen@ 0 != and
                        if
                            1 nrt+!
                            reached i + u8@ 0 == e.name@ e.name_len@ "main" s= not and if
                                ngone if ", " tb-append end
                                e.name@ e.name_len@ tb-append
                                1 ngone+!
                            end
                        end
                    end
                end
                1 i+!
            end
        end
        '\n' tb-byte
        ngone if
            ct-tb-n @
            let t in
                "[v1] DCE: " tb-append nrt tb-dec " -> " tb-append nrt ngone - tb-dec " definitions (" tb-append
                ngone tb-dec " eliminated)\n" tb-append
                t vb-say
            end
            opt-verbose @ 2 >= if s vb-say end
        end
        ct-tb-n s !
    end
    mark-reached
end

# -v's line of how many definitions are emitted (those whose
# word.compile.end the emission publishes), and with 3 their ops.
[*] -> [*]
word vb-emitting
    opt-verbose @ 1 < if ret end
    vb @ nwords @ 2 * 8 * 8 + halloc Verbose.defs!
    vb @ 0 Verbose.ndefs!
    vb @ 1 Verbose.emitting!
    vb @ 0 Verbose.failed!
    emit-word-walk
    vb @ 0 Verbose.emitting!
    ct-tb-n @
    let s in
        "[v1] emitting " tb-append vb @ Verbose.ndefs@ tb-dec " runtime definitions\n" tb-append
        s vb-say
    end
    opt-verbose @ 3 >= if
        0
        let x in
            vb @ Verbose.failed@ dup 0 == if drop vb @ Verbose.ndefs@ end
            let lim in
            while x lim < do
                vb @ Verbose.defs@ x 8 * + @ vb-emit-ops
                1 x+!
            end
            end
        end
    end
    vb @ Verbose.defs@ hfree
    vb @ now-ns Verbose.emit_start!
end

# -v's lines once the definitions' code is written: the emission's time,
# the passes' and emission's together, the parse's and what came after it,
# the compile's to here (in ms with one decimal).
[*] -> [*]
word vb-emitted
    opt-verbose @ 1 < if ret end
    # (a definition that cannot be emitted: the emission stops there)
    vb @ Verbose.failed@ if ret end
    "code emission" vb @ Verbose.emit_start@ vb-time
    "total emit" vb @ Verbose.start@ vb-time
    "parse" t-parsed @ t-start @ - v1-line
    "checks, optimization and code emission" now-ns t-parsed @ - v1-line
    ct-tb-n @
    let s in
        "[v1] compilation: " tb-append now-ns t-start @ - 100000 / dup 10 / tb-dec '.' tb-byte 10 % tb-dec "ms\n" tb-append
        s vb-say
    end
end

[* | k:int] -> [*, addr:ptr | n:int]
word vb-ao-name
    match
        [0] => "collapsed_blank_runs" [1] => "forwarded_stack_loads" [2] => "inverted_conditional_branches"
        [3] => "removed_dead_stack_stores" [4] => "removed_jump_to_next_label" [5] => "removed_nops"
        [6] => "removed_redundant_labels" [7] => "removed_self_moves" [8] => "removed_trivial_arith"
        [9] => "removed_unreachable_after_terminator" [_] => "threaded_jump_targets"
    end
end

[* | pass:int] -> [*, addr:ptr | n:int]
word vb-ao-pass-name
    match
        [0] => "A/local-cleanup" [1] => "B/jump-threading" [2] => "C/unreachable-prune"
        [3] => "D/branch-invert" [4] => "E/label-collapse" [5] => "F/forward-loads"
        [_] => "G/dead-stores"
    end
end

# -v's asm post-opt lines: the rewrites (with 2 by kind, with 4 by
# round and pass).
[*] -> [*]
word vb-ao-report
    opt-verbose @ 1 < vb @ 0 == or if ret end
    opt-o0 @ opt-noasm @ or if ret end
    vb @ Verbose.failed@ if ret end
    ct-tb-n @
    let s in
        0
        11 for i in vb @ i Verbose.kinds@[] + end
        "[v1] asm post-opt: " tb-append tb-dec " rewrite(s)\n" tb-append
        s vb-say
        opt-verbose @ 2 >= if
            11 for
                11 r@ -
                let k in
                    vb @ k Verbose.kinds@[] if
                        "[v2] asm post-opt " tb-append k vb-ao-name tb-append ": " tb-append
                        vb @ k Verbose.kinds@[] tb-dec '\n' tb-byte
                        s vb-say
                    end
                end
            end
        end
        opt-verbose @ 4 >= if
            0
            let r in
                while r vb @ Verbose.rounds@ < do
                    7 for
                        r 7 * 7 r@ - +
                        let rp in
                            vb @ rp Verbose.ran@[] if
                                "[v4] asm post-opt round " tb-append r 1 + tb-dec ' ' tb-byte
                                rp 7 % vb-ao-pass-name tb-append ": " tb-append
                                0
                                let any in
                                    11 for
                                        vb @ rp 11 * 11 r@ - + Verbose.passkinds@[]
                                        dup if
                                            any if ", " tb-append end
                                            11 r@ - vb-ao-name tb-append "=+" tb-append tb-dec
                                            1 any!
                                        else
                                            drop
                                        end
                                    end
                                    any not if "no changes" tb-append end
                                end
                                '\n' tb-byte
                                s vb-say
                            end
                        end
                    end
                    1 r+!
                end
            end
            "[v4] asm post-opt rounds_run=" tb-append vb @ Verbose.rounds@ tb-dec '\n' tb-byte
            s vb-say
        end
    end
end


# The line of --no-artifact (not --script's, nor --check's: they make
# none by what they are).
[*] -> [*]
word info-skipped
    opt-script @ "--check" given? or not if
        "skipped artifact generation (--no-artifact)" 0 0 info-line
    end
end
