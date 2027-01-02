# What the code generator of the compiler under test (support.sl's
# compiler-path) does with small words, by -O level: small words are inlined
# (not with -O0, --fast-build, --no-auto-inline or `noinline`), -O2 inlines
# larger ones and copies a word for a constant argument, a branch's tail
# call is a jump, --strip and --small make smaller executables, and the
# program's output stays the same.
#
#   selfhost/l2s tools/l2tests/test_codegen.sl -o build/l2tests/test_codegen
#   build/l2tests/test_codegen

import ./support.sl
import regex.sl
import lang/short_circuit.sl

# Fails the test (with WHAT and the run's output) unless the last run
# exited with 0.
[*, what:ptr | what_len:int] -> [*]
word ok
    code 0 == if 2drop ret end
    " failed (exit " str_cat code int>s str_cat "):\n" str_cat out+err str_cat fail-test
end

# Compiles SRC to OUT with --no-cache and the flags (split at spaces), in
# the root; the test fails when the compiler does.
[*, src:ptr, src_len:int, out:ptr, out_len:int, flags:ptr | flags_len:int] -> [*]
word compile
    let s sn o on f fn in
        l2s s sn cmd_arg "-o" cmd_arg o on cmd_arg "--no-cache" cmd_arg f fn args run
        "compiling with '" f fn str_cat "'" str_cat ok
    end
end

# What the program writes to stdout.
[*, exe:ptr | exe_len:int] -> [*, addr:ptr | len:int]
word stdout-of cmd_new run out end

# The assembly from after "\nLABEL:" up to the next "\nEND" (to its end
# when there is none).
[*, asm:ptr, asm_len:int, label:ptr, label_len:int, end:ptr | end_len:int] -> [*, addr:ptr | len:int]
word body
    let a an l ln e en in
        "\n" l ln str_cat ":" str_cat
        let p pn in
            a an p pn index_of
            dup 0 < if drop "no " p pn str_cat " in the assembly" str_cat fail-test 0 end
            pn +
        end
        let from in
            a from + an from -
            2dup "\n" e en str_cat index_of
            dup 0 < if drop else nip end
        end
    end
end

# A word's own code at -O3: its register entry's (wr_NAME) when it has one,
# as w_NAME then only loads the arguments and calls it, or is dropped with
# no call left; else w_NAME's.
[*, asm:ptr, asm_len:int, name:ptr, name_len:int, end:ptr | end_len:int] -> [*, addr:ptr | len:int]
word word-body
    let a an w wn en enn in
        "wr_" w wn str_cat
        let r rn in
            a an "\n" r rn str_cat ":" str_cat index_of 0 < if a an "w_" w wn str_cat
            else a an r rn end
            en enn body
        end
    end
end

# main's code: from w_main: to its first ret.
[*, asm:ptr | asm_len:int] -> [*, addr:ptr | len:int]
word main-body "w_main" "ret" body end

const SOURCE "import stdlib.sl

word sq dup * end
word cube dup sq * end
word kept dup * end noinline
word longer dup 1 + dup 2 + dup 3 + + + + 4 - end

word main
    argc 2 + sq puti cr
    argc 1 + cube puti cr
    argc 3 + kept puti cr
    argc longer puti cr
    0
end
"

# Builds SOURCE with the flags, checks the program's output, and gives
# main's code from its assembly (--emit-asm with the same flags).
[*, flags:ptr | flags_len:int] -> [*, addr:ptr | len:int]
word levels-asm
    let f fn in
        "p.sl" SOURCE write-scratch
        let src srcn in
            src srcn "p" scratch-path f fn compile
            "p" scratch-path stdout-of "9\n8\n16\n10\n" assert-str=
            src srcn "p.asm" scratch-path f fn " --emit-asm" str_cat compile
            "p.asm" read-scratch main-body
        end
    end
end

test "small words are inlined by default"
    "" levels-asm
    2dup "call w_sq" assert-not-contains
    2dup "call w_cube" assert-not-contains
    2dup "call w_kept" assert-contains           # noinline
    "call w_longer" assert-contains              # 14 ops: -O2 only
end

test "-O2 inlines larger words"
    "-O2" levels-asm
    2dup "call w_longer" assert-not-contains
    "call w_kept" assert-contains
end

# The program without what the crash handler (--check-memory's) knows of it:
# the notes of the lines, and the table, which names the word `total@`.
[*, asm:ptr | len:int] -> [*, asm:ptr | len:int]
word code-of
    lines strlist_new
    let all kept in
        all strlist_len for i in
            all i strlist_get let a n in
                a n "__l2_lines:" streq if break end
                a n "l2ln" contains? not if kept a n strlist_push kept! end
            end
        end
        kept "\n" join
    end
end

test-each "a global's NAME@ is NAME @" ( "-O0" ) ( "-O1" ) ( "-O2" ) ( "-O3" ) ( "--check-memory" ) ( "--small" )
    let f fn in
        "import stdlib.sl
import lang/gvars.sl
global total
sized_global buf 24
word below total VAL + 1 + end
word upto 0 begin dup total VAL < if 1 + else break end again buf VAL + end noinline
word main 7 total! 3 buf! 2 below upto + puti cr 0 end
"
        let s sn in
            "g.sl" s sn " VAL" " @" replace write-scratch "g.asm" scratch-path "--emit-asm " f fn str_cat compile
            "g.asm" read-scratch code-of
            "g.sl" s sn " VAL" "@" replace write-scratch "g.asm" scratch-path "--emit-asm " f fn str_cat compile
            "g.asm" read-scratch code-of assert-str=
        end
    end
end

test-each "no inlining" ( "-O0" ) ( "--fast-build" ) ( "--no-auto-inline" )
    levels-asm "call w_sq" assert-contains
end

const SCALE "import stdlib.sl
word scale dup 2 * swap 3 * + dup 7 % swap 5 / + 1 + dup 2 * + 3 - end
word main 10 scale puti cr argc 9 + scale puti cr 0 end
"

# Builds SCALE with the flags (an executable and its assembly), checks the
# output and gives main's code.
[*, flags:ptr | flags_len:int] -> [*, addr:ptr | len:int]
word scale-body
    let f fn in
        "c.sl" SCALE write-scratch
        let src srcn in
            src srcn "c.asm" scratch-path f fn " --emit-asm" str_cat compile
            src srcn "c" scratch-path f fn compile
            "c" scratch-path stdout-of "33\n33\n" assert-str=
            "c.asm" read-scratch main-body
        end
    end
end

test "-O2 copies a word for a constant"
    # 17 ops: called at -O1; at -O2 the call with 10 is folded away.
    "" scale-body "call w_scale" count_of 2 assert=
    "-O2" scale-body
    2dup "call w_scale" count_of 1 assert=
    "mov qword [r12 - 8], 33" assert-contains
end

test "a branch's tail calls jump"
    "t.sl" "import stdlib.sl
word g 1 + end noinline
word h 2 + end noinline
word f 0 > if 10 g else 20 h end end
word main argc f puti cr 0 end
" write-scratch "t.asm" scratch-path "--emit-asm" compile
    "t.asm" read-scratch "w_f" "w_main:" body
    2dup "jmp w_g" assert-contains
    2dup "jmp w_h" assert-contains
    "call w_" assert-not-contains
end

test "the last call of an inline word copied at a body's end is a jump"
    "ti.sl" "import stdlib.sl
word g 1 + dup 3 * swap 7 % + end noinline
inline word last g end
inline word deep last end
inline word framed let x in x g end end
inline word early dup 0 > if ret end g end
word a 2 * deep end noinline
word b framed end noinline
word c early end noinline
word d deep 1 + end noinline
word main argc a puti argc b puti argc 1 - c puti argc d puti cr 0 end
" write-scratch
    2dup "ti" scratch-path "" compile
    "ti" scratch-path stdout-of "12849\n" assert-str=
    "ti.asm" scratch-path "--emit-asm" compile
    "ti.asm" read-scratch "w_a" "w_b:" body
    2dup "jmp w_g" assert-contains
    "call w_" assert-not-contains
    # (its frame is taken down after the call, its result is used after it)
    "ti.asm" read-scratch "w_b" "w_c:" body "call w_g" assert-contains
    "ti.asm" read-scratch "w_d" "w_main:" body "call w_g" assert-contains
end

test "a word that only calls itself overflows the stack"
    "self.sl" "import stdlib.sl\nword ff ff end\nword main ff 0 end\n" write-scratch "self" scratch-path "" compile
    "self" scratch-path cmd_new 20000 cmd_timeout run
    signal 11 assert=
    "self2.sl" "import stdlib.sl\nword ff 1 + ff end\nword main 0 ff 0 end\n" write-scratch "self2" scratch-path "" compile
    "self2" scratch-path cmd_new 20000 cmd_timeout run
    signal 11 assert=
    "self2.sl" scratch-path "self2" scratch-path "-O2" compile
    "self2" scratch-path cmd_new 20000 cmd_timeout run
    signal 11 assert=
end

# Whether readelf -S lists a .symtab section in the file.
[*, exe:ptr | exe_len:int] -> [* | bool]
word has-symtab?
    "readelf" cmd_new -rot cmd_arg "-S" cmd_arg run out ".symtab" contains?
end

test "--strip and --small"
    "h.sl" "import stdlib.sl\nword main 65 putc 10 putc 0 end\n" write-scratch
    let src srcn in
        0 0 0
        let plain stripped small in
            "" "--strip" "--small"
            3 for
                let f fn in
                    "h" f fn str_cat scratch-path
                    let exe exen in
                        src srcn exe exen f fn compile
                        exe exen stdout-of "A\n" assert-str=
                        # the symbols only without a flag
                        exe exen has-symtab? fn 0 == assert=
                        exe exen file_size 0 assert=
                        f fn "--strip" streq if stripped!
                        elif f fn "--small" streq if small!
                        else plain!
                        end
                    end
                end
            end
            stripped plain assert<
            small 2048 assert<
        end
    end
end

test "a jump to the word written next goes, with the label before it"
    "j.sl" "import stdlib.sl
word f dup 0 < if neg ret end g end
word g 100 + end noinline
word main argc f puti cr argc neg f puti cr 0 end
" write-scratch
    let src srcn in
        src srcn "j" scratch-path "" compile
        "j" scratch-path stdout-of "101\n1\n" assert-str=
        src srcn "j.asm" scratch-path "--emit-asm" compile
        "j.asm" read-scratch "w_f" "w_g:" body
        2dup "jmp w_g" assert-not-contains
        "L_if_false" assert-not-contains
    end
end

# The -O3 code of a word whose else holds the chain (an if nested in it,
# or an elif) in the scratch file NAME, and that the program prints
# what it should.
[*, name:ptr, name_len:int, chain:ptr | chain_len:int] -> [*, addr:ptr | len:int]
word nest-body
    let nm nmn c cn in
        "import stdlib.sl
word dyn pick nip nip end noinline
word sq dup * end noinline
word ways
    dup 0 > if 2dup + 0 dyn nip " c cn str_cat "
end noinline
word main 1 2 ways puti cr 20 0 ways puti cr 3 0 ways puti cr 0 end
" str_cat
        let t tn in
            nm nmn ".sl" str_cat t tn write-scratch
            let src srcn in
                src srcn nm nmn scratch-path "-O3" compile
                nm nmn scratch-path stdout-of "3\n0\n3\n" assert-str=
                src srcn nm nmn ".asm" str_cat scratch-path "-O3 --emit-asm" compile
                nm nmn ".asm" str_cat read-scratch "ways" "w_main:" word-body
            end
        end
    end
end

# (r12's moves made later leave the nested if's join one that only jumps
# on, then one that only returns: each way returns, as the elif's do)
test "-O3: an if nested in an else is compiled as an elif"
    "nested" "else over 10 < if sq 1 dyn else nip end end" nest-body
    "flat" "elif over 10 < if sq 1 dyn else nip end" nest-body
    assert-str=
end

# (a text's address and a sum only the rare side reads: after the test and its jump)
test "-O3: what one side of an if reads is made there"
    "cold.sl" "import stdlib.sl
[*, text:ptr, len:int | n:int] -> [*]
word rare puti cr puts end noinline
[*, n:int | k:int] -> [* | s:int]
word often let n k in 0 let s in n for i in \"a rare text\" i k * 77 bxor let t:str x in i 1000000 > if t x rare else i s+! end end end s end end end noinline
word main 10 3 often puti cr 0 end
" write-scratch
    let src srcn in
        src srcn "cold" scratch-path "-O3" compile
        "cold" scratch-path stdout-of "45\n" assert-str=
        src srcn "cold.asm" scratch-path "-O3 --emit-asm" compile
        "cold.asm" read-scratch "often" "w_main:" word-body
        2dup "cmp " index_of let a n jump in
            jump 0 assert>
            a jump "[rel S" assert-not-contains a jump ", 77" assert-not-contains
            a n "[rel S" assert-contains a n ", 77" assert-contains
        end
    end
end

# (a sign's bias added and taken off again, an and, a negation: no idiv)
test "-O3: % and / by a power of 2 or its negation"
    "p2.sl" "import stdlib.sl
word m 8 % end noinline
word mn -8 % end noinline
word dn -8 / end noinline
word main -13 m puti cr -13 mn puti cr -13 dn puti cr 13 dn puti cr 0 end
" write-scratch
    let src srcn in
        src srcn "p2" scratch-path "-O3" compile
        "p2" scratch-path stdout-of "-5\n-5\n1\n-1\n" assert-str=
        src srcn "p2.asm" scratch-path "-O3 --emit-asm" compile
        "p2.asm" read-scratch "wr_m" "wr_main:" body
        2dup "idiv" assert-not-contains
        2dup "and rax, 7" assert-contains
        "neg rax" assert-contains
    end
end

# (nothing calls itself any more; an effect after the call keeps it)
test "-O3: a recursion that only adds to its result is a loop"
    "rs.sl" "import stdlib.sl
[* | n:int] -> [* | r:int]
word total dup 0 == if else dup 1 - total + end end
[* | n:int] -> [* | r:int]
word kept dup 0 == if else dup 1 - kept + end end noinline
[* | n:int] -> [* | r:int]
word told dup 0 == if else dup 1 - told over puti cr + end end
word main 3000000 total puti cr 4 kept puti cr 2 told puti cr 0 end
" write-scratch
    let src srcn in
        src srcn "rs" scratch-path "-O3" compile
        "rs" scratch-path stdout-of "4500001500000\n10\n1\n2\n3\n" assert-str=
        src srcn "rs.asm" scratch-path "-O3 --emit-asm" compile
        "rs.asm" read-scratch "wr_total" "wr_kept:" body "call wr_total" assert-not-contains
        "rs.asm" read-scratch "wr_kept" "wr_told:" body "call wr_kept" assert-contains
        "rs.asm" read-scratch "wr_told" "wr_main:" body "call wr_told" assert-contains
    end
end

# (exit's syscall, then the next block: no move of the value the join
# would have taken)
test "-O3: nothing after a call that does not return"
    "nr.sl" "import stdlib.sl
word check dup 0 < if drop 3 exit end 2 * end noinline
word main 5 check puti cr -1 check puti cr 0 end
" write-scratch
    let src srcn in
        src srcn "nr" scratch-path "-O3" compile
        "nr" scratch-path cmd_new run
        out "10\n" assert-str= code 3 assert=
        src srcn "nr.asm" scratch-path "-O3 --emit-asm" compile
        "nr.asm" read-scratch "wr_check" "wr_main:" body
        "syscall\nw_main:" assert-contains
    end
end

# (a match of 7 values from -3 to 6, an elif chain of 5 tests of one
# value, a match in a loop; 5 values 10 times apart stay a chain)
# (the string is written when -O3 names only a place in it)
test "-O3: a string literal read at an offset only"
    "at.sl" "import stdlib.sl\nword at \"abcdefgh\" drop + u8@ end\nword main \"abcdefgh\" drop 2 + u8@ puti cr argc 4 + \"xyzuvwst\" drop + u8@ puti cr 0 end\n" write-scratch
    let src srcn in
        src srcn "at" scratch-path "-O3" compile
        "at" scratch-path stdout-of "99\n119\n" assert-str=
    end
end

# (its text and NUL: what is outside them is read as it is)
test "-O3: a load of a string literal's bytes is the constant"
    "lit.sl" "import stdlib.sl
word first \"abcdefgh\" drop u8@ end noinline
word cell \"abcdefgh\" drop @ end noinline
word nul \"abcdefgh\" drop 1 + @ end noinline
word last \"zy\" drop dup u8@ swap 2 + u8@ end noinline
word past \"q1w2e3r4\" drop 2 + @ drop end noinline
word after \"q\" drop 2 + u8@ end noinline
word at \"abcdefgh\" drop + u8@ end noinline
word digit? let s n in s u8@ '7' == if n else 0 n - end end end
word seven \"7up\" digit? end noinline
word main first puti cr cell puti cr nul puti cr last puti cr puti cr past after drop 3 at puti cr seven puti cr 0 end
" write-scratch
    let src srcn in
        src srcn "lit" scratch-path "-O3" compile
        "lit" scratch-path stdout-of
        src srcn "lit0" scratch-path "-O0" compile
        2dup "lit0" scratch-path stdout-of assert-str=
        "97\n7523094288207667809\n29387087063311202\n0\n122\n100\n3\n" assert-str=
        src srcn "lit.asm" scratch-path "-O3 --emit-asm" compile
        "lit.asm" read-scratch
        let a an in
            a an "first" "    ret" word-body "[rel S" assert-not-contains
            a an "cell" "    ret" word-body "[rel S" assert-not-contains
            a an "nul" "    ret" word-body "[rel S" assert-not-contains
            a an "seven" "    ret" word-body "[rel S" assert-not-contains
            a an "after" "    ret" word-body "[rel S" assert-contains
            a an "at" "    ret" word-body "[rel S" assert-contains
        end
    end
end

# (SIGSEGV at the store, at each level and in a library)
test-each "a store into a string literal faults" ( "-O0" ) ( "-O2" ) ( "-O3" ) ( "-O2 --small" ) ( "-O2 --debug" )
    let o on in
        "wl.sl" "import stdlib.sl\nword main \"abc\" drop argc 1 > if dup 65 u8! end 3 puts 1.5 drop 0 end\n" write-scratch
        let src srcn in
            src srcn "wl" scratch-path o on compile
            "wl" scratch-path stdout-of "abc\n" assert-str=
            "wl" scratch-path cmd_new "x" cmd_arg run code 139 assert=
        end
    end
end

# (the SSA form knows core.sl's bodies by their text, registers too: `and`
# written with others was copied in, seven instructions for one)
test "-O3: core's and, or, min, max and comparisons are the form's own operations"
    "kn.sl" "import stdlib.sl
word f let a b in a 3 > b 5 < and a b == or a b <= or end end noinline
word g let a b in a b min a 3 max + a b umin + end end noinline
word main 4 2 f puti cr 1 2 g puti cr 0 end
" write-scratch
    let src srcn in
        src srcn "kn" scratch-path "-O3" compile
        "kn" scratch-path stdout-of "1\n5\n" assert-str=
        src srcn "kn.asm" scratch-path "-O3 --emit-asm" compile
        "kn.asm" read-scratch
        let a an in
            a an "f" "w_main:" word-body
            2dup "setnz" assert-not-contains "[r12" assert-not-contains
            a an "g" "w_main:" word-body "[r12" assert-not-contains
        end
    end
end

# (the doubles come and go in xmm registers, the loop's are in them alone,
# the constant is read in the operation)
test "-O3: doubles stay in xmm registers from one operation to the next"
    "fl.sl" "import stdlib.sl
import float.sl

word mad f* f+ end noinline

word sum
    let a n in
        0.0 let acc in
            n for
                a r@ 1 - 8 * + @ acc f+ acc!
            end
            acc 0.5 f*
        end
    end
end noinline

word main
    1.0 2.0 3.0 mad fputln
    32 alloc
    let a in
        4 for a r@ 1 - 8 * + r@ int>float ! end
        a 4 sum fputln
    end
    0
end
" write-scratch
    let src srcn in
        src srcn "fl" scratch-path "-O3" compile
        "fl" scratch-path stdout-of "7.000000\n5.000000\n" assert-str=
        src srcn "fl.asm" scratch-path "-O3 --emit-asm" compile
        "fl.asm" read-scratch
        let a an in
            a an "mad" "w_" word-body
            2dup "mulsd xmm1, xmm0\n    addsd xmm2, xmm1\n    movapd xmm0, xmm2\n    ret" assert-contains
            "[r12" assert-not-contains
            a an "sum" "w_" word-body
            2dup "movq" assert-not-contains
            2dup "[r12" assert-not-contains
            2dup "[rsp" assert-not-contains
            "mulsd xmm1, [rel " assert-contains
        end
    end
end

# (a body with a label is not copied: called at wr_NAME, or at w_NAME when
# it looks at the native stack above its own room)
test "int>float clears the register it writes at every level"
    "ci.sl" "import stdlib.sl
import float.sl
[* | n:int] -> [* | float]
word half int>float 2.0 f/ end noinline
word main 7 half fputln 0 end
" write-scratch
    let src srcn in
        "-O0" "-O1" "-O2" "-O3" 4 for let o:str in
            src srcn "ci.asm" scratch-path o " --emit-asm" str_cat compile
            # (cvtsi2sd alone waits for the register's old value: with those
            # taken out that a cleared one has, none is left)
            "xorps (xmm\\d+), \\1[^\n]*\n +cvtsi2sd \\1, " 0 regex_compile "ci.asm" read-scratch "CLEARED " regex_replace
            2dup "CLEARED r" assert-contains
            "cvtsi2sd xmm" assert-not-contains
        end end
    end
end

test "-O3: an :asm word with room of its own on the native stack has a register entry"
    "room.sl" "import stdlib.sl
[*, a:any:rdi | b:any:rsi] -> [* | c:any:rax]
:asm own {
    sub rsp, 32
    mov [rsp], rdi
    mov [rsp + 24], rsi
    lea rcx, [rsp + 32]
    mov rdx, rsp
    sub rcx, rdx
    test rdi, rdi
    jz .z
    add rcx, [rdx]
.z:
    mov rax, [rsp + 24]
    lea rax, [rax + rcx]
    add rsp, 32
} ;
[* | a:any:rdi] -> [* | c:any:rax]
:asm above {
    sub rsp, 8
    mov rax, [rsp + 8]
    test rdi, rdi
    jz .z
    mov rax, rdi
.z:
    add rsp, 8
} ;
[* | a:any:rdi] -> [* | c:any:rax]
:asm bare {
    mov rax, [rsp]
    test rdi, rdi
    jz .z
    mov rax, rdi
.z:
} ;
[* | a:any:rdi] -> [* | c:any:rax]
:asm moved {
    sub rsp, 8
    mov rcx, rsp
    and rsp, -64
    mov rax, rdi
    test rdi, rdi
    jz .z
    inc rax
.z:
    mov rsp, rcx
    add rsp, 8
} ;
word use over over own swap above + swap bare + dup moved + end noinline
word main 5 7 use puti cr 0 7 own puti cr 0 end
" write-scratch
    let src srcn in
        src srcn "room" scratch-path "-O3" compile
        "room" scratch-path stdout-of
        src srcn "room0" scratch-path "-O0" compile
        2dup "room0" scratch-path stdout-of assert-str=
        "113\n39\n" assert-str=
        src srcn "room.asm" scratch-path "-O3 --emit-asm" compile
        "room.asm" read-scratch
        let a an in
            a an "call wr_own" assert-contains
            a an "call w_own" assert-not-contains
            a an "call w_above" assert-contains
            a an "call w_bare" assert-contains
            a an "call w_moved" assert-contains
            a an "call wr_putc" assert-contains
            a an "call w_putc" assert-not-contains
        end
    end
end

test "-O3: a dense match or elif chain is a jump table"
    "jt.sl" "import stdlib.sl
word cls
    match [-3] => 1 [-1] => 2 [0] => 3 [2] => 4 [3] => 5 [5] => 6 [6] => 7 [_] => 99 end
end noinline
word chain
    dup 10 == if drop 100
    elif dup 11 == if drop 110
    elif dup 12 == if 7 +
    elif dup 14 == if 2 *
    elif dup 13 == if drop 130
    elif dup 15 == if 3 -
    elif dup 16 == if drop 160
    else 1000 + end
end noinline
word loopy
    0 swap for i in
        r@ 6 % match [0] => 1 + [1] => 2 + [2] => 3 + [3] => 4 - [4] => 1 - [5] => 5 + end
    end
end noinline
word sparse
    match [1] => 1 [10] => 2 [100] => 3 [1000] => 4 [10000] => 5 [_] => drop 0 end
end noinline
word main
    -5 13 for i in i -5 + cls puti 32 putc end cr
    8 9 for i in i 8 + chain puti 32 putc end cr
    10 loopy puti cr 37 loopy puti cr
    1 sparse puti 10000 sparse puti 7 sparse puti cr
    0
end
" write-scratch
    let src srcn in
        src srcn "jt" scratch-path "-O3" compile
        "jt" scratch-path stdout-of
        src srcn "jt0" scratch-path "-O0" compile
        "jt0" scratch-path stdout-of assert-str=
        src srcn "jt.asm" scratch-path "-O3 --emit-asm" compile
        "jt.asm" read-scratch
        let a an in
            a an "wr_cls" "wr_chain:" body "jmp r11" assert-contains
            a an "wr_chain" "wr_loopy:" body "jmp r11" assert-contains
            a an "wr_loopy" "w_sparse:" body "jmp r11" assert-contains
            a an "w_sparse" "w_main:" body "jmp r11" assert-not-contains
        end
    end
end

# (reads of the innermost and outer loops, by name and by number, past
# cells of the return stack and in a let; ret, break and continue in them)
test "-O3: words that read a loop's index go through the SSA form"
    "li.sl" "import stdlib.sl
word sumsq let n in 0 n for i in i i * + end end end noinline
word nest 0 swap for i in 5 for j in i j * + 1 loop-index 0 loop-index - + end end end noinline
word mix 0 swap for r@ + r@ 2 % if r@ >r 3 for k in k + end r> + end end end noinline
word find let a n x in n for i in a i 8 * + @ x == if i ret end end -1 end end noinline
word brk 0 swap for i in i 5 == if break end i 2 % if continue end i + end end noinline
word iret 0 swap for i in dup 20 > if i 100 * + ret end i + 4 for dup 1000 > if ret end end end end noinline
word two for i in i 3 == if i ret end end -1 end
word calls 0 swap for i in i two + i 1 + for j in j + end end end noinline
word stringy let a n in 0 n for i in a i + u8@ '0' - i 1 + * + end end end noinline
word main
    10 sumsq puti cr 6 nest puti cr 7 mix puti cr
    [ 4 8 15 16 23 42 ] dup 8 + 6 16 find puti cr dup 8 + 6 17 find puti cr drop
    20 brk puti cr 30 iret puti cr 3 iret puti cr 6 calls puti cr
    \"12345\" stringy puti cr
    0 sumsq puti cr
    0
end
" write-scratch
    let src srcn in
        l2s src srcn cmd_arg "-O3 --ir-report --no-cache -o" args "li" scratch-path cmd_arg run
        "compiling with -O3 --ir-report" ok
        err "not compiled" assert-not-contains
        "li" scratch-path stdout-of
        "285\n165\n56\n3\n-1\n6\n721\n3\n37\n55\n0\n" assert-str=
    end
end

test "-O3 --o3-fallbacks lists the words compiled as at -O2"
    "fb.sl" "import stdlib.sl
word sq dup * end
[*, fd:any, addr:ptr, len:int | nr:any] -> [* | result:any]
word raw 3 swap syscall end
word main 1 \"hi\\n\" 1 raw drop 3 sq puti cr 0 end
" write-scratch
    let src srcn in
        l2s src srcn cmd_arg "-O3 --o3-fallbacks --no-cache -o" args "fb" scratch-path cmd_arg run
        "compiling with -O3 --o3-fallbacks" ok
        err "fb.sl:4: 'raw' is compiled as at -O2: a syscall whose number or count is not known\n" assert-contains
        err "[info] -O3: 1 of 3 words compiled as at -O2\n" assert-contains
        err "'sq'" assert-not-contains
        "fb" scratch-path stdout-of "hi\n9\n" assert-str=
        # (a plain build is quiet)
        l2s src srcn cmd_arg "-O3 --no-cache -o" args "fb" scratch-path cmd_arg run
        "compiling with -O3" ok
        out+err "as at -O2" assert-not-contains
        l2s src srcn cmd_arg "-O3 --o3-fallbacks --no-peephole --no-cache -o" args "fb" scratch-path cmd_arg run
        "compiling with --no-peephole" ok
        err "[info] -O3: this build's options compile every word as at -O2\n" assert-contains
        l2s src srcn cmd_arg "-O2 --o3-fallbacks -o" args "fb" scratch-path cmd_arg run
        code 2 assert=
        err "[error] --o3-fallbacks needs -O3" assert-contains
    end
    "ok.sl" "import stdlib.sl\nword main 3 puti cr 0 end\n" write-scratch
    let src srcn in
        l2s src srcn cmd_arg "-O3 --o3-fallbacks --no-cache -o" args "fb" scratch-path cmd_arg run
        "a program without any" ok
        err "[info] -O3: none of 1 words is compiled as at -O2\n" assert-contains
    end
end

# A program with one thing at each line for --opt-notes to say.
const NOTED "import stdlib.sl
import float.sl
import lang/law.sl
law $a $b + $b - => $a
[* | n:int] -> [* | r:int]
word sq let n in n n * end end
[* | n:int] -> [* | r:int]
word steps
    0 let n k in
        while n 1 > do
            n 2 % if n 3 * 1 + else n 2 / end n! 1 k+!
        end
        k
    end
end pure
[*, a:ptr | n:int] -> [* | s:int]
word sum
    0 let a n s in
        n for i in a i 8 * + @ s + s! end
        s
    end
end
[*, a:ptr | n:int] -> [* | s:float]
word fsum
    0.0 let a n s:float in
        n for i in a i 8 * + @ as float s f+ s! end
        s
    end
end
[*, a:ptr | n:int] -> [* | s:int]
word work
    0 let a n s in
        n for i in
            n steps s + s!
            a i 8 * + dup @ i 1 + / swap !
        end
        n for i in a i 24 * + 5 ! end
        n for i in a i 8 * + dup @ sq ! end
        n sq n + n - s + s!
        n for i in i n + kept s + s! end
        s
    end
end
[* | n:int] -> [* | r:int]
word kept 1 + end noinline
word main
    800 alloc let a in
        100 for i in a i 8 * + i ! end
        a 20 sum puti a 20 fsum float>int puti a 9 work puti cr
        a 800 free
    end
    0
end
"

const STEPPED "import stdlib.sl
STEPS
[* | n:int] -> [* | r:int]
word pure-one 3 * 1 + end pure noinline
[* | n:int] -> [* | r:int]
word sum
    0 let n s in
        n for i in n pure-one s + s! end
        s
    end
end
word main 10 sum puti cr 0 end
"

# STEPPED with the text for STEPS, built at -O3 as NAME.
[*, steps:ptr, steps_n:int, name:ptr | name_n:int] -> [*]
word stepped
    let s sn p pn in
        "st.sl" STEPPED "STEPS" s sn replace write-scratch
        let src srcn in
            l2s src srcn cmd_arg "-O3 --opt-notes --no-cache -o" args p pn scratch-path cmd_arg run
        end
    end
end

test "the optimizer's steps: one left out, one of the program's, all gone, and what is wrong"
    "" "st0" stepped "its build" ok
    err "st.sl:8: once: `pure-one` is called once, before the loop" assert-contains
    "word off ct-optimizer-steps dup \"ir_hoist_pure\" list-find if list-remove drop else drop end ct-optimizer-set-steps end
compile-only compile-time off" "st1" stepped "its build" ok
    err "st.sl" assert-contains
    err "is called once" assert-not-contains
    # (one of its own, in a list that goes around three times)
    "[* | form:ptr] -> [*] word seen drop \"seen\" puts end compile-only
word own list-new list-new \"seen\" list-append list-append ct-optimizer-set-steps end compile-only compile-time own" "st2" stepped "its build" ok
    out "seen\nseen\nseen\nseen\nseen\nseen\n" assert-contains
    "word none list-new ct-optimizer-set-steps end compile-only compile-time none" "st3" stepped "its build" ok
    4 for i in
        "st" i int>s str_cat scratch-path cmd_new run "its run" ok
        out "310\n" assert-str=
    end
    "[* | form:ptr] -> [* | p:ptr] word left end compile-only
word own ct-optimizer-steps \"left\" list-append ct-optimizer-set-steps end compile-only compile-time own" "st4" stepped
    code 1 assert=
    err "error[ct-argument-invalid]: the optimizer's step 'left' takes the word's form, one cell, and leaves nothing" assert-contains
    "word own list-new \"nosuch\" list-append ct-optimizer-set-steps end compile-only compile-time own" "st4" stepped
    code 1 assert=
    err "'nosuch' is no step of the optimizer and no word" assert-contains
    "word own 5 ct-optimizer-set-steps end compile-only compile-time own" "st4" stepped
    code 1 assert=
    err "error[ct-argument-type]: ct-optimizer-set-steps expects a list of names" assert-contains
end

test "--opt-notes: what -O3 did at each line, and what not and why; the code is the same"
    "on.sl" NOTED write-scratch
    let src srcn in
        l2s src srcn cmd_arg "-O3 --no-cache -o" args "on1" scratch-path cmd_arg run "without notes" ok
        l2s src srcn cmd_arg "-O3 --opt-notes --no-cache -o" args "on2" scratch-path cmd_arg run "with notes" ok
        "on1" read-scratch "on2" read-scratch assert-str=
        err lines let ls in
            64 strbuf_new let sb in
                ls strlist_len for i in
                    ls i strlist_get 2dup "on.sl:" index_of let at in
                        at 0 >= if at - swap at + swap sb -rot strbuf_append "\n" strbuf_append sb! else 2drop end
                    end
                end
                sb strbuf_str "on.sl:10: vectors: one round after the other: a branch in it
on.sl:19: vectors: 4 rounds at once, in vectors
on.sl:26: vectors: one round after the other: doubles are added up, and another order of adding gives another result
on.sl:32: memory: 1 value has no register, and a place in memory
on.sl:33: vectors: one round after the other: a division (line 35)
on.sl:34: once: `steps` is called once, before the loop
on.sl:37: vectors: one round after the other: what it reads or writes here does not lie one element after the other
on.sl:38: copied: `sq` is copied in here
on.sl:38: vectors: one round after the other: there is no instruction for vectors that multiplies numbers of this size (only 2 bytes) (line 6)
on.sl:39: copied: `sq` is copied in here
on.sl:39: law: $a $b + $b - => $a
on.sl:40: called: `kept` is called in each round: it is marked `noinline`
on.sl:40: vectors: one round after the other: a call in it
on.sl:48: vectors: 4 rounds at once, in vectors
on.sl:49: copied: `fsum` is copied in here
on.sl:49: copied: `sum` is copied in here
" assert-str=
            end
        end
        l2s src srcn cmd_arg "-O2 --opt-notes -o" args "on2" scratch-path cmd_arg run
        code 2 assert=
        err "[error] --opt-notes needs -O3" assert-contains
    end
end

test "a word with a defer or a try is compiled at -O3 like any other"
    "df.sl" "import stdlib.sl
import dyn_arr.sl
import except.sl
[* | n:int] -> [* | s:int]
word kept let n in 8 da_new let d in defer d da_free end
    0 n for i in d i da_push d! i + end
end end end noinline
[* | n:int] -> [* | r:int]
word tried 0 let n r in try n kept r! catch drop -1 r! end r end end noinline
word main 10 tried puti cr 0 end
" write-scratch
    let src srcn in
        l2s src srcn cmd_arg "-O3 --o3-fallbacks --no-cache -o" args "df" scratch-path cmd_arg run
        "compiling with -O3 --o3-fallbacks" ok
        err "[info] -O3: none of" assert-contains
        "df" scratch-path stdout-of "45\n" assert-str=
    end
end

# (gcd2 is small: put in place, but where its call merges with another;
# dm divides: not moved out of a loop that may not make it (maybe: in some
# rounds), or may do something else first (late))
test "-O3: equal calls of a pure word are one, and one a loop repeats goes before it"
    "pu.sl" "import stdlib.sl
import lang/gvars.sl
[*, a:any | b:any] -> [* | c:any]
word gcd while dup 0 != do swap over % end drop end pure noinline
[*, a:any | b:any] -> [* | c:any]
word gcd2 while dup 0 != do swap over % end drop end pure
[*, a:any | b:any] -> [*, q:any | r:any]
word dm 2dup / >r % r> swap end pure noinline
word one let x y in x y gcd2 x y gcd2 + end end noinline
word diff let x y in x y gcd2 y 5 gcd2 + end end noinline
word maybe let x y n in 0 n for r@ 100 == if x y dm + + end end end end noinline
word late let x y n in 0 n for r@ puti cr x y dm + + end end end noinline
word early let x y n p in 0 n for p r@ ! x y dm + + end end end noinline
word nest let x y n in 0 n for 3 for x y dm + + end end end end noinline
word whil let x y n in 0 0 while dup n < do 1 + swap x y dm + + swap end drop end end noinline
word loads let p x y in p @ x y dm + p @ + + x y dm - + end end noinline
global g
word main
    12 18 one puti cr 12 18 diff puti cr
    7 0 5 maybe puti cr
    7 2 0 late puti cr 7 2 2 late puti cr
    7 2 3 g early puti g @ puti cr
    17 5 4 nest puti cr 17 5 4 whil puti cr 17 0 0 whil puti cr
    g 17 5 loads puti cr
    0
end
" write-scratch
    let src srcn in
        src srcn "pu" scratch-path "-O3" compile
        "pu" scratch-path stdout-of
        src srcn "pu0" scratch-path "-O0" compile
        "pu0" scratch-path stdout-of assert-str=
        src srcn "pu.asm" scratch-path "-O3 --emit-asm" compile
        "pu.asm" read-scratch
        let a an in
            a an "wr_one" "wr_diff:" body "call wr_gcd2" count_of 1 assert=
            a an "wr_diff" "wr_maybe:" body "call wr_gcd2" assert-not-contains
            a an "wr_loads" "w_main:" body "call wr_dm" count_of 1 assert=
            # (up to the loop's head)
            a an "wr_early" "    align 16" body "call wr_dm" assert-contains
            a an "wr_nest" "    align 16" body "call wr_dm" assert-contains
            a an "wr_whil" "    align 16" body "call wr_dm" assert-contains
            a an "wr_late" "    align 16" body "call wr_dm" assert-not-contains
            a an "wr_maybe" "    align 16" body "call wr_dm" assert-not-contains
        end
    end
end

test "-O3: a register an :asm word called does not write is kept across the call"
    "am.sl" "import stdlib.sl
word f
    let a n in
        0 n for a r@ + a 1 + n 7 - memmove a r@ + u8@ + end
    end
end noinline
word main 16 alloc dup 16 0 memset dup 10 f puti cr 16 free 0 end
" write-scratch
    let src srcn in
        src srcn "am" scratch-path "-O3" compile
        "am" scratch-path cmd_new run
        out "0\n" assert-str=
        src srcn "am.asm" scratch-path "-O3 --emit-asm" compile
        "am.asm" read-scratch "wr_f" "w_main:" body
        # (memmove declares its operands: called on registers)
        "call wr_memmove\n    mov rcx, [rsp + 8]\n    movzx r10, byte [r10]" assert-contains
    end
end

test "-O3: an :asm word's operand in rbx or r14 leaves the caller's value there alone"
    # (declared, by its body's loads, and moved only: a caller called on
    # registers keeps its sum in one of them)
    "rb.sl" "import stdlib.sl
[*, a:any:rbx | b:any:rax] -> [* | c:any:rax]
:asm da { lea rax, [rax + rbx*2] } ;
[*, a:any:r14 | b:any:rax] -> [* | c:any:rax]
:asm db { lea rax, [rax + r14*2] } ;
[*, a:rcx, b:rbx | c:rax] -> [*, a, b, c, a, b | c]
:asm three { } ;
inline :asm ua {
    mov rax, [r12]
    mov rbx, [r12 + 8]
    add r12, 8
    lea rax, [rax + rbx*2]
    mov [r12], rax
} ;
word fa 0 swap for r@ da 1023 band end end noinline
word fb 0 swap for r@ db 1023 band end end noinline
word fc 0 swap for r@ ua 1023 band end end noinline
word fd 0 swap for 1 2 r@ three + + 2swap drop drop nip + end end noinline
word sums 0 let s in 4 for r@ fa r@ fb + r@ fc + r@ fd + s+! end s end end noinline
word main sums puti cr 0 end
" write-scratch
    let src srcn in
        src srcn "rb0" scratch-path "-O0" compile
        "rb0" scratch-path cmd_new run
        out str_copy
        let want wantn in
            src srcn "rb3" scratch-path "-O3" compile
            "rb3" scratch-path cmd_new run
            out want wantn assert-str=
        end
    end
end

test "-O3: a quotation made and run at once is a call of its word; qcall in place"
    "qc.sl" "import stdlib.sl
import lang/quot.sl
word inc 1 + end noinline
word now 5 q( inc ) qcall end noinline
word run qcall 1 + end noinline
word main now puti cr 5 q( inc ) run puti cr 5 10 q( + ) curry run puti cr 0 end
" write-scratch
    let src srcn in
        src srcn "qc" scratch-path "-O3" compile
        "qc" scratch-path cmd_new run
        out "6\n7\n16\n" assert-str=
        src srcn "qc.asm" scratch-path "-O3 --emit-asm" compile
        "qc.asm" read-scratch 2dup "wr_now" "w_run" body
        2dup "qcall" assert-not-contains "jmp wr_inc" assert-contains
        "w_run" "w_main" body "cmp qword [rax + 8], 0" assert-contains
    end
end

const GLOBALS "import stdlib.sl
import lang/gvars.sl
global g1
global g2
sized_global gbuf 32
word show @ puti cr end noinline
word main
    5 g1 swap !
    g1 @ 2 * g2 swap !
    g2 3 +!
    g1 @ puti cr g2 @ puti cr g2 show
    gbuf 65 u8! gbuf 1 + 66 u8!
    gbuf u8@ puti cr gbuf 1 + u8@ puti cr
    g1 if 1 else 0 end puti cr
    g1 g2 == puti cr g1 g1 == puti cr
    g1 let p in p @ puti cr end
    3 for g1 dup @ 1 + ! end g1 @ puti cr
    0
end
"

test-each "a global's address is a value of the stack cache's" ( "" ) ( "-O2" ) ( "-O0" ) ( "-O3" )
    let f fn in
        "gl.sl" GLOBALS write-scratch
        let src srcn in
            src srcn "gl" scratch-path f fn compile
            "gl" scratch-path stdout-of "5\n13\n13\n65\n66\n1\n0\n1\n5\n8\n" assert-str=
            # (at -O1 and -O2: its reads and writes [rel g1_global], its
            # accessor's body not copied)
            f fn "" streq f fn "-O2" streq or if
                src srcn "gl.asm" scratch-path f fn " --emit-asm" str_cat compile
                "gl.asm" read-scratch main-body
                2dup "mov [rel g1_global], " assert-contains
                "[rel g1_global]\nsub r12, 8" assert-not-contains
            end
        end
    end
end

# The program's exit status.
[*, exe:ptr | exe_len:int] -> [* | status:any]
word exit-of cmd_new run code end

# (no stdlib: + and the other operators are compile-time built-ins only,
# the folding takes them; what is left is an unknown word)
const BARE ":asm exitc { mov rdi, [r12]
 mov rax, 60
 syscall } ;
word main 2 3 + 4 * 1 - 10 == 7 3 % + 20 4 / + 3 5 < + exitc end
"

test-each "the folding takes the operators without the stdlib" ( "" ) ( "-O2" ) ( "-O3" )
    let f fn in
        "b.sl" BARE write-scratch "b" scratch-path f fn compile
        "b" scratch-path exit-of 7 assert=
    end
end

test "an operator without the stdlib is an unknown word at -O0"
    "b.sl" BARE write-scratch
    let src srcn in
        l2s src srcn cmd_arg "-o" cmd_arg "b0" scratch-path cmd_arg "--no-cache" cmd_arg "-O0" cmd_arg run
        code 0 assert!=
        out+err "[emission-unknown-word]" assert-contains
        out+err "unknown word '+'" assert-contains
    end
end

# (no stdlib: the stack words are compile-time built-ins only, the
# peephole takes the uses that cancel; what is left is a compile-only word)
const BARE_STACK ":asm exitc { mov rdi, [r12]
 mov rax, 60
 syscall } ;
word seven 5 7 swap drop end
word main 1 drop 3 4 swap swap 2drop 9 dup drop drop seven exitc end
"

test-each "the peephole takes the stack words without the stdlib" ( "" ) ( "-O2" ) ( "-O3" ) ( "--emit-ir" )
    let f fn in
        "s.sl" BARE_STACK write-scratch "s" scratch-path f fn compile
        f fn "--emit-ir" streq not if "s" scratch-path exit-of 7 assert= end
    end
end

# (jcc over a jmp made one jcc: not when the jmp is through a register or
# memory, which no jcc is)
test-each "a jump through a register or memory after a conditional one" ( "" ) ( "-O0" ) ( "-O3" ) ( "--backend nasm" )
    let f fn in
        "j.sl" "import stdlib.sl
:asm by-reg { lea rax, [rel .out]
 cmp qword [r12], 7
 jne .on
 jmp rax
.on:
 mov qword [r12], 1
.out:
 nop
} ; noinline
:asm by-mem { lea rax, [rel .out]
 push rax
 mov rax, rsp
 cmp qword [r12], 7
 jne .on
 jmp [rax]
.on:
 mov qword [r12], 1
.out:
 pop rax
} ; noinline
word main 7 by-reg 5 by-reg 7 by-mem 5 by-mem + + + 16 != end
" write-scratch "j" scratch-path f fn compile
        "j" scratch-path exit-of 0 assert=
    end
end

test "a stack word without the stdlib is a compile-only word at -O0"
    "s.sl" BARE_STACK write-scratch
    let src srcn in
        l2s src srcn cmd_arg "-o" cmd_arg "s0" scratch-path cmd_arg "--no-cache" cmd_arg "-O0" cmd_arg run
        code 0 assert!=
        out+err "[emission-compile-only-word]" assert-contains
        out+err "word 'swap' is compile-time only" assert-contains
    end
end

test "the strings of the words left out are left out"
    # (a word nothing calls is dropped, and the strings only it names with
    # it: not in the executable)
    "ds.sl" "import stdlib.sl\nword unused \"zq-dead-text-qz\" puts end\nword main \"zq-live-text-qz\" puts 0 end\n" write-scratch
    let src srcn in
        "ds" scratch-path
        let exe exen in
            src srcn exe exen "" compile
            exe exen stdout-of "zq-live-text-qz\n" assert-str=
            exe exen file_read ignore
            let a n in
                a n "zq-live-text-qz" contains? assert-true
                a n "zq-dead-text-qz" contains? assert-false
            end
        end
    end
end

const LOOP_JUMPS "import stdlib.sl
word classes
    0 0 0 let p n a b c in
        while n 0 > do
            -1 n+!
            p n + u8@ let x in
                x 32 == if 1 a+! continue end
                x 48 >= if x 57 <= if x b+! continue end end
                x 97 >= if x 122 <= if c 3 * x + 1000003 % c! else -1 c+! end end
            end
            a b > if b 2 * a + b! end
            c 500 > if a 7 bxor a! end
        end
        a b + c +
    end
end noinline
word main \"some text 123 and More, 45\" classes puti cr 0 end
"

# The address a line of objdump's starts with, -1 for one without.
[*, a:ptr | n:int] -> [* | addr:int]
word line-address
    let a n in
        0 0
        let v i in
            while i n < and-if a i + u8@ 32 == end do 1 i+! end
            while i n < do
                a i + u8@
                dup ':' == if drop v ret end
                dup '0' >= over '9' <= and if '0' - elif dup 'a' >= over 'f' <= and if 'a' - 10 + else drop -1 ret end
                v 16 * + v!
                1 i+!
            end
            -1
        end
    end
end

# The hex number after the spaces a starts with ("  4004c0 <wr_NAME+0x2>").
[*, a:ptr | n:int] -> [* | addr:int]
word jump-target
    let a n in
        0
        while dup n < and-if a over + u8@ 32 == end do 1 + end
        a over + n rot - 2dup " " index_of dup 0 < if drop else nip end
        "0x" 2swap str_cat parse_int drop
    end
end

test "-O3: a tight loop starts at 32 bytes, its jumps are off 32-byte boundaries"
    # (the own assembler places them; the decoders of Intel's processors up to
    # the 9th generation are slow for one that crosses or ends at a boundary)
    "lj.sl" LOOP_JUMPS write-scratch
    let src srcn in
        "lj" scratch-path
        let exe exen in
            src srcn exe exen "-O3" compile
            exe exen stdout-of "359441\n" assert-str=
            "objdump" cmd_new "-d --no-show-raw-insn" args exe exen cmd_arg run
            code 0 != if "objdump does not run" skip-test end
            out over over "<wr_classes>:" index_of dup 0 >= assert-true
            let a n at in
                a at + n at - 10 split_char
                let sl in
                    1 0 1 62 shl
                    let i jumps head in
                        while sl i strlist_get line-address 0 >= do
                            sl i strlist_get "\tj" contains? if
                                # (its target: NAME's hex number after the mnemonic's column)
                                sl i strlist_get 2dup "\tj" index_of
                                let l ln at in
                                    l at + ln at - 2dup " " index_of
                                    let m mn sp in m sp + mn sp - jump-target end
                                    dup sl i strlist_get line-address < if head min head! else drop end
                                end
                                sl i strlist_get line-address sl i 1 + strlist_get line-address
                                let from to in
                                    to 0 >= if
                                        to 32 % 0 assert!=
                                        from 32 / to 32 / assert=
                                    end
                                    sl i 1 - strlist_get "\tcmp " contains? if
                                        sl i 1 - strlist_get line-address 32 / from 32 / assert=
                                    end
                                end
                                1 jumps+!
                            end
                            1 i+!
                        end
                        jumps 8 assert>
                        # (its head: a loop with no call and no loop in it)
                        head 32 % 0 assert=
                    end
                    sl strlist_free
                end
            end
        end
    end
end

# (each given &sq: a copy, sq's code in its loop)
test "-O3: a word that runs another by its address has no call of it in its loop"
    "each.sl" "import stdlib.sl
word sq dup * end
word each let a n f in 0 0 while dup n < do dup 8 * a + @ f call rot + swap 1 + end drop end end noinline
word main 800 alloc let a in a 100 &sq each puti cr a 800 free end 0 end
" write-scratch
    let src srcn in
        src srcn "each.asm" scratch-path "-O3 --emit-asm" compile
        "each.asm" read-scratch
        let a n in
            a n "wr_each_5b_26sq_5d" "w_main:" body 2dup "imul" assert-contains
            "call" count_of 0 assert=
        end
    end
end

# (its table's jump at the end of each case that has no call)
test "-O3: the cases of a match in a loop go on through its table"
    "vm.sl" "import stdlib.sl
word vm let p n in 0 0 while dup n < do dup p + u8@ match
    [0] => swap 1 + swap [1] => swap 2 * swap [2] => swap 3 - swap [3] => swap 7 bxor swap
    [4] => over puti [5] => swap neg swap [_] => 1 + end 1 + end drop end end noinline
word main argc if \"abc\" vm puti cr end 0 end
" write-scratch
    let src srcn in
        src srcn "vm.asm" scratch-path "-O3 --emit-asm" compile
        "vm.asm" read-scratch
        "wr_vm" "w_main:" body "jmp r11" count_of 6 assert>=
    end
end

# (more values in the frame, more moves between places: what few programs
# have with all of them)
# (without an -O, and at -O2: the words with loops alone)
test-each "-O3 with few registers: the corners are right"
    ( "0" "-O3" ) ( "1" "-O3" ) ( "2" "-O3" ) ( "3" "-O3" ) ( "4" "-O3" ) ( "6" "-O3" ) ( "0" "" ) ( "2" "" ) ( "5" "" ) ( "0" "-O2" ) ( "3" "-O2" )
    let n nn o on in
        l2s "tests/optimizer/ir_corners.sl" cmd_arg o on args "--no-cache -o" args "few" scratch-path cmd_arg
        "L2_IR_REGS" n nn cmd_env run
        "compiling" ok
        "few" scratch-path stdout-of "tests/optimizer/ir_corners.expected" root-path file_read ignore assert-str=
    end
end

# (without an -O, and at -O2: the words with loops go through the form while
# their ops fit L2_LOOP_WORDS, the rest are called from them and call them)
test-each "no -O, -O2: any part of a program's words through the SSA form behaves the same" ( "" ) ( "-O2" )
    let o on in 16 for i in
        l2s "tests/optimizer/loop_words.sl" cmd_arg o on args "-l c --no-cache -o" args "part" scratch-path cmd_arg
        "L2_LOOP_WORDS" i i * 3 * i 10 * + int>s cmd_env "L2_IR_VERIFY" "1" cmd_env run
        "compiling" ok
        "part" scratch-path stdout-of "tests/optimizer/loop_words.expected" root-path file_read ignore assert-str=
    end end
end

# (the word itself is not reached any more: only its copy would be written)
test-each "a word with a copy for an address or a quotation: an unknown name in it is an error at its place"
    ( "f call" "&sq" ) ( "f qcall" "q( 3 + )" )
    let r rn a an in
        "unk.sl" "import stdlib.sl\nimport lang/quot.sl\nword sq dup * end\nword b let x f in x " r rn str_cat " nosuch end end\nword main 3 " str_cat
        a an str_cat " b puti 0 end\n" str_cat write-scratch
        let src srcn in
            l2s src srcn cmd_arg "-O2 --no-cache -o" args "unk" scratch-path cmd_arg run
            code 1 assert=
            err "error[emission-unknown-word]: unknown word 'nosuch'" assert-contains
            err "unk.sl:4:" assert-contains
        end
    end
end

test "-O3: a copy of a few bytes is loads and stores, a literal's numbers"
    "cp.sl" "import stdlib.sl
word f let p in p \"abcd\" memmove p 4 + \"ef\" memmove p 8 + p 5 memmove end end noinline
word main 16 alloc dup f dup 13 write_buf cr 16 free 0 end
" write-scratch
    let src srcn in
        src srcn "cp" scratch-path "-O3" compile
        "cp" scratch-path cmd_new run
        out "abcdef\0\0abcde\n" assert-str=
        src srcn "cp.asm" scratch-path "-O3 --emit-asm" compile
        "cp.asm" read-scratch "wr_f" "w_main:" body
        let a n in
            a n "memmove" count_of 0 assert=
            a n "1684234849" assert-contains
        end
    end
end

test "-O3: streq with a short literal compares its bytes in place"
    "se.sl" "import stdlib.sl
word f 2dup \"while\" streq if 2drop 1 ret end \"if\" streq 2 * end noinline
word main \"while\" f puti \"if\" f puti \"whale\" f puti cr 0 end
" write-scratch
    let src srcn in
        src srcn "se" scratch-path "-O3" compile
        "se" scratch-path cmd_new run
        out "120\n" assert-str=
        src srcn "se.asm" scratch-path "-O3 --emit-asm" compile
        "se.asm" read-scratch "wr_f" "w_main:" body
        let a n in
            a n "memeq" count_of 0 assert=
            # (\"whil\" and \"hile\")
            a n "1818847351" assert-contains
        end
    end
end

test "-O3: and so in a loop, where the length is known past the branch on it"
    "sl.sl" "import stdlib.sl
import str.sl
word f let a k n in 0 n for i in a i + k i - \"the \" starts_with? i 1 + * + a k \"the cat\" streq 100 * + end end end noinline
word main \"the cat\" 3 f puti cr \"a the \" 3 f puti cr 0 end
" write-scratch
    let src srcn in
        src srcn "sl" scratch-path "-O3" compile
        "sl" scratch-path cmd_new run
        out "301\n3\n" assert-str=
        src srcn "sl.asm" scratch-path "-O3 --emit-asm" compile
        "sl.asm" read-scratch "wr_f" "w_main:" body
        "memeq" count_of 0 assert=
    end
end

test "-O3: flags are joined in their bytes, a branch's compare is its last work"
    "fl.sl" "import stdlib.sl
word f let a b c in a 1 == b 2 == bor c 3 == bor end end noinline
word g let p n in p u8@ n < p 1 + u8@ let less c in less if c else c 5 + end end end end noinline
word main 1 5 5 f puti 1 5 3 f puti 4 5 6 f puti \"az\" drop dup 98 g puti 97 g puti cr 0 end
" write-scratch
    let src srcn in
        src srcn "fl" scratch-path "-O3" compile
        "fl" scratch-path cmd_new run
        out "110122127\n" assert-str=
        src srcn "fl.asm" scratch-path "-O3 --emit-asm" compile
        "fl.asm" read-scratch 2dup "wr_f" "wr_g" body
        # (three flags, one of them widened: the first)
        "movzx" count_of 1 assert=
        "wr_g" "w_main:" body "set" count_of 0 assert=
    end
end

# (xor: a sum of bytes gets vectors)
test "-O3: a sum in a loop: what does not change in it is made before it"
    "rg.sl" "import stdlib.sl
word f 0 0 let p w y n s i in while i n < do y w * i + p + u8@ s bxor s! 1 i+! end s end end noinline
word main 64 alloc let a in 64 for r@ a r@ 1 - + swap u8! end a 8 3 8 f puti cr a 64 free end 0 end
" write-scratch
    let src srcn in
        src srcn "rg" scratch-path "-O3" compile
        "rg" scratch-path cmd_new run
        out "56\n" assert-str=
        src srcn "rg.asm" scratch-path "-O3 --emit-asm" compile
        # (row + p and the step: no address is made in the loop)
        "rg.asm" read-scratch "wr_f" "w_main:" body
        let a n in
            a n "lea" count_of 0 assert=
            a n "    add" count_of 2 assert=
        end
    end
end

# The loops with vectors: sums of numbers, not of doubles, whose result would be
# another one; not what carries a value from one round to the next.
test "-O3: loops over arrays use vectors"
    "lv.sl" "import stdlib.sl
import float.sl
[*, a:ptr, b:ptr | n:int] -> [*]
word cells let a b n in n for i in a i 8 * + b i 8 * + @ 3 + ! end end end noinline
[*, a:ptr | n:int] -> [* | s:int]
word bytes let a n in 0 n for i in a i + u8@ + end end end noinline
[*, a:ptr | n:int] -> [* | s:float]
word floats let a n in 0.0 n for i in a i 8 * + @ as float f+ end end end noinline
[*, a:ptr | n:int] -> [*]
word carried let a n in n for i in a i 1 + 8 * + a i 8 * + @ 1 + ! end end end noinline
word main 800 alloc let a in
    99 for i in a i 8 * + i ! end a 8 + a 98 cells a 400 bytes puti cr a 50 carried a 50 floats drop a 400 + @ puti cr
    a 800 free end 0 end
" write-scratch
    let src srcn in
        src srcn "lv" scratch-path "-O3" compile
        "lv" scratch-path cmd_new run
        rc 0 assert=
        src srcn "lv.asm" scratch-path "-O3 --emit-asm" compile
        "lv.asm" read-scratch
        2dup "wr_cells" "wr_bytes" body "paddq" count_of 2 assert=
        2dup "wr_bytes" "wr_floats" body "psadbw" count_of 1 assert=
        2dup "wr_floats" "wr_carried" body "addpd" count_of 0 assert=
        "wr_carried" "w_main:" body "paddq" count_of 0 assert=
    end
end

# (its frame, for the values more than the registers hold, ends at the jmp)
test "-O3: a word that jumps back to a get_addr of its own is compiled as at -O2"
    "jb.sl" "import stdlib.sl
import lang/gvars.sl
sized_global g 256
word main
    14 for i in g i 8 * + i 7 * argc + ! end
    5 get_addr
    g @ g 8 + @ g 16 + @ g 24 + @ g 32 + @ g 40 + @ g 48 + @ g 56 + @ g 64 + @ g 72 + @ g 80 + @ g 88 + @ g 96 + @
    12 for i in 2dup * g 200 + swap +! rot end
    + + + + + + + + + + + + puti cr
    swap 1 - dup 0 > if swap dup jmp else drop drop end
    0
end
" write-scratch
    let src srcn in
        src srcn "jb" scratch-path "-O3" compile
        "jb" scratch-path cmd_new run
        "jumping back" ok
        out "559\n559\n559\n559\n559\n" assert-str=
    end
end

test "-O3: a 0 is made with xor in a program that also stores an f32"
    "xz.sl" "import stdlib.sl
import float.sl
word put let p n in n for i in p i 4 * + 0.5 f32! end end end noinline
word zero 0 let n k in n for 3 k+! end k end end noinline
word main 64 alloc let p in p 9 put p i32@ puti 5 zero puti cr p 64 free end 0 end
" write-scratch
    let src srcn in
        src srcn "xz.asm" scratch-path "-O3 --emit-asm" compile
        "xz.asm" read-scratch "wr_zero" "w_main:" body
        let a n in
            a n ", 0\n" count_of 0 assert=
            a n "xor e" count_of 0 != 1 assert=
        end
    end
end

const BYTES "import stdlib.sl
import lang/quot.sl
word sum let p n in 0 n for i in p i + u8@ + end end end
word fill let p n v in n for i in p i + v u8! 1 v+! end end end noinline
word twice q( dup u8@ swap u8@ + ) qcall end
word by &u8@ call end
word ct 8 alloc dup 300 u8! dup u8@ swap 8 free `$(0 +)` emit end immediate
word main 16 alloc let p in p 16 250 fill p 16 sum puti cr p twice puti cr p by puti cr ct puti cr p 16 free end 0 end
"

test-each "u8@ and u8!: at run time, at compile time, in a quotation, by address" ( "" ) ( "-O0" ) ( "-O2" ) ( "-O3" ) ( "--check-memory" ) ( "--check-memory=full" )
    let f fn in
        "by.sl" BYTES write-scratch 2drop
        "by.sl" scratch-path "by" scratch-path f fn compile
        "by" scratch-path stdout-of "1560\n500\n250\n44\n" assert-str=
    end
end
