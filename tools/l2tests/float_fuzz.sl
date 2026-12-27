# float_fuzz - random programs on doubles, for test_diff_fuzz: expressions
# of float.sl's words over literals (NaNs with a payload, both zeros,
# infinities, numbers too small to be normal), locals, cells and 4-byte
# floats in memory, bits changed as integers, values that live across
# loops, branches, calls, tries and :asm words that change the xmm
# registers.  The programs print the bits of their values, so a result
# rounded, ordered or signed otherwise shows.
#
# The generator draws from pyrandom.sl's generator in use.

import float.sl
import ./fuzz_support.sl

# The numbers' texts, a space between them (the last ones words of the
# program's).
[*] -> [*, ptr | int]
word ff-literals
    "0.0 -0.0 1.0 -1.0 0.1 -2.5 3.0 1e300 -1e300 1e-300 4.9e-324 2.2250738585072014e-308 1e16 inf ninf nan1 nan2 snan"
end

[*] -> [*, addr:ptr | len:int]
word ff-var "va vb vc vd" g-pick end

# The address of one of the 8 doubles in memory.
[* | sb:ptr] -> [* | sb:ptr]
word ff-cell part "arr " +s 0 7 g-int 8 * +n " +" +s end

# Appends the text, a space for each comma in it.
[*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
word +words
    let a n in
        n for a n r@ - + u8@ dup ',' == if drop 32 end strbuf_append_char end
    end
end

# A flag made from doubles.
[*, sb:ptr, depth:int | args:int] -> [* | sb:ptr]
word ff-cond
    let depth args in
        g-rnd
        let r in
            depth 1 + args ff-expr
            r 0.1 f< if part "fnan?" +s
            elif r 0.2 f< if part "0 <" +s
            else
                depth 1 + args ff-expr part "f< f> f<= f>= f== f!=" g-pick +s
            end
        end
    end
end

# A double; args: not 0 in a word k0..k3, where the let names x and y are
# read, and the number of the words it may call plus 1.
[*, sb:ptr, depth:int | args:int] -> [* | sb:ptr]
word ff-expr
    let depth args in
        g-rnd
        let r in
            depth 4 > r 0.12 f< or if
                part ff-literals g-pick +s
            elif r 0.3 f< if
                part args if "x y" g-pick +s else ff-var +s end
            elif r 0.36 f< args not and if
                ff-cell " @" +s
            elif r 0.4 f< args not and if
                part "arr " +s 0 7 g-int 4 * 64 + +n " + f32@" +s
            elif r 0.66 f< if
                depth 1 + args ff-expr depth 1 + args ff-expr part "f+ f- f* f/ f+ f- f* f/ fmin fmax blend" g-pick +s
            elif r 0.74 f< if
                depth 1 + args ff-expr part "fneg fabs fsqrt dup,f* dup,f+ ffloor float>int,int>float 1,bxor dup,fneg,f- same" g-pick +words
            elif r 0.8 f< if
                depth 1 + args ff-expr depth 1 + args ff-expr depth 1 + args ff-expr
                part "rot,f+,f* swap,f-,f/ over,f*,f+,f- f*,f+" g-pick +words
            elif r 0.9 f< if
                depth 1 + args ff-cond part "if" +s depth 1 + args ff-expr part "else" +s depth 1 + args ff-expr part "end" +s
            elif args not if
                depth 1 + args ff-expr
                0.3 g-chance if
                    part 0 5 g-int +n depth 1 + args ff-expr part "m0 int>float f+" +s
                else
                    depth 1 + args ff-expr part "k0 k1 k2 k3" g-pick +s
                end
            elif args 1 > r 0.96 f< and if
                depth 1 + args ff-expr depth 1 + args ff-expr part "k" +s 0 args 2 - g-int +n
            else
                part -9 9 g-int +n " int>float" +s
            end
        end
    end
end

# 1 to 3 statements that leave the stack as they find it.
[*, sb:ptr, depth:int | loops:int] -> [* | sb:ptr]
word ff-block
    let depth loops in
        1 3 g-int for
            10 strbuf_append_char
            g-rnd
            let r in
                depth 2 > r 0.35 f< or if
                    1 0 ff-expr part ff-var +s "!" +s
                elif r 0.45 f< if
                    ff-cell 1 0 ff-expr part "!" +s
                elif r 0.5 f< if
                    part "arr " +s 0 7 g-int 4 * 64 + +n " +" +s 1 0 ff-expr part "f32!" +s
                elif r 0.58 f< if
                    part "spoil getpid,drop 17,puti,cr spoil,spoil" g-pick +words
                elif r 0.64 f< if
                    1 0 ff-expr part "as int puti cr" +s
                elif r 0.76 f< if
                    0 0 ff-cond part "if" +s depth 1 + loops ff-block
                    0.5 g-chance if part "else" +s depth 1 + loops ff-block end
                    part "end" +s
                elif r 0.84 f< loops 2 < and if
                    part "0 while dup " +s 1 9 g-int +n " < do 1 +" +s
                    depth 1 + loops 1 + ff-block
                    0.3 g-chance if part "dup 5 == if break end" +s end
                    part "end drop" +s
                elif r 0.93 f< loops 2 < and if
                    # (two doubles on the stack across a loop, the last one read
                    # after it)
                    part "&" +s ff-var +s 2 0 ff-expr 2 0 ff-expr part "0 while dup " +s 1 9 g-int +n " < do >r" +s
                    part "swap,over,f+ over,f*,swap f+,dup,0.5,f* swap f-,dup,f*,1.0" g-pick +words
                    0.4 g-chance if part ff-var +s " f+" +s end
                    0.3 g-chance if part "spoil" +s end
                    part "r> 1 + end drop f- !" +s
                else
                    part "try" +s depth 1 + loops ff-block
                    0 0 ff-cond part "if 5 throw end" +s
                    depth 1 + loops ff-block part "catch puti cr end" +s
                end
            end
        end
    end
end

# A program on doubles (a new string).
[*] -> [*, addr:ptr | len:int]
word float-program
    2048 strbuf_new
    "import stdlib.sl\nimport float.sl\nimport except.sl\n" +s
    "[*] -> [*]\n:asm spoil {\n" +s
    16 for r@ 16 swap - let i in "    pcmpeqd xmm" +s i +n ", xmm" +s i +n "\n" +s end end
    "} ;\n" +s
    "inline word inf 0x7ff0000000000000 as float end\ninline word ninf 0xfff0000000000000 as float end\n" +s
    "inline word nan1 0x7ff8000000000001 as float end\ninline word nan2 0xfff8000000000123 as float end\n" +s
    "inline word snan 0x7ff0000000000007 as float end\n" +s
    # (words of the program's own that declare xmm operands)
    "[*, a:float:xmm3 | b:float:xmm2] -> [* | c:float:xmm3]\n:asm blend {\n    mulsd xmm3, xmm2\n    subsd xmm3, xmm2\n} ;\n" +s
    "[* | a:float:xmm7] -> [* | b:float:xmm9]\n:asm same { movapd xmm9, xmm7 } ;\n" +s
    "word getpid 39 0 swap syscall drop 1 end\n" +s
    4 for
        "#k" +s 4 r@ - +n " [*, float | y:float] -> [* | r:float]\nword k" +s 4 r@ - +n " let x y in" +s
        # (a return before the end: what follows has the calls)
        0.4 g-chance if 1 5 r@ - ff-cond part "if" +s 1 5 r@ - ff-expr part "ret end" +s end
        0 5 r@ - ff-expr " end end" +s 0.6 g-chance if " noinline" +s end
        10 strbuf_append_char
    end
    # (calls itself, a number between its doubles)
    "[*, float, n:int | y:float] -> [*, r:float | m:any]\nword m0 let x n y in n 0 == if" +s
    0 1 ff-expr part "n ret end" +s
    1 5 ff-expr part "n 1 -" +s 1 5 ff-expr part "m0 n + swap" +s 1 5 ff-expr part "f+ swap end end noinline\n" +s
    "word main\n128 alloc let arr in\n0 while dup 16 < do arr over 8 * + 0 ! 1 + end drop\n" +s
    8 for ff-cell part ff-literals g-pick +s " !\n" +s end
    4 for part ff-literals g-pick +s end
    " let va vb vc vd in" +s
    0 0 ff-block 0 0 ff-block
    "\nva as int puti cr vb as int puti cr vc as int puti cr vd as int puti cr\n" +s
    "0 while dup 16 < do arr over 8 * + @ puti cr 1 + end drop\nend end 0 end\n" +s
    strbuf_detach
end
