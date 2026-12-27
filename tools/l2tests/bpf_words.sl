# bpf_words - random words of what a BPF program can use, for test_bpf.sl
#
#   seed n bpf_words         # a program's text: n such words, and a main that runs
#                            # each as a word and as BPF (bpf_run.sl) and compares
#
# A word takes the address of 8 cells and leaves a number.  Divisors are never 0
# and no quotient is too large: there a word stops the program and BPF does not.

import ../../stdlib/stdlib.sl
import ../../stdlib/rand.sl
import ../../stdlib/str.sl
import ../../stdlib/strbuf.sl
import ../../stdlib/fmt.sl
import short_circuit.sl

global bw-rng
global bw-out
global bw-loops                     # the fors that are open here
global bw-names                     # how many names were made

#+ [*, text:str] -> [*]
word say let s:str in bw-out@ s strbuf_append drop end end

#below [* | n:int] -> [* | x:int]
word below bw-rng@ swap rng_below end

#one-of [* | words:str] -> [*]
# Says one of the words, separated by spaces.
word one-of
    let s:str in
        1 s.len for i in s.ptr i + u8@ ' ' == if 1 + end end below let k in
            0 0 let at n in
                s.len 1 + for i in
                    i s.len == or-if s.ptr i + u8@ ' ' == end if
                        n k == if s.ptr at + i at - say " " say ret end
                        1 n+! i 1 + at!
                    end
                end
            end
        end
    end
end

#a-number [*] -> [*]
word a-number
    3 below 0 == if
        "0 1 -1 2 3 7 31 32 33 63 64 65 255 256 65535 65536 2147483647 2147483648 4294967295 4294967296 -2147483648 -2147483649 9223372036854775807 -9223372036854775808" one-of
    else
        bw-rng@ rng_next 63 below sar int>str say " " say
    end
end

#an-expr [* | deep:int] -> [*]
# Code that leaves one cell.
word an-expr
    1 - let d in
        d 0 < if 5 else 21 end below match
            [0] => a-number
            [1] => "p " say 8 below 8 * int>str say " + @ " say
            [2] => "a b c" one-of
            [3] => "p " say 56 below int>str say " + " say "u32@ i32@ u16@ i16@ u8@ i8@ be16@ be32@ be64@ @" one-of
            [4] => bw-loops@ if "i" say bw-names@ int>str say " " say else "m 8 + @ " say end
            [5 | 6 | 7 | 8] => d an-expr d an-expr "+ - * band bor bxor + - *" one-of
            [9] => d an-expr d an-expr "shl shr sar sal" one-of
            [10 | 11] => d an-expr d an-expr "== != < > <= >= u< u> u<= u>=" one-of
            [12] => d an-expr d an-expr "and or min max umin umax" one-of
            [13] => d an-expr "neg bnot not inc dec abs zext32 sext32 sext16 sext8 cells" one-of
            [14] => d an-expr "if " say d an-expr "else " say d an-expr "end " say
            [15] => d an-expr d an-expr "15 band 2 + " say 3 below 0 == if "neg " say end "/ % u/ u%" one-of
            [16] => d an-expr d an-expr "swap -|over + bxor|dup 0 > if nip else drop end|tuck - +|2dup < if + else - end|nip|2dup 2drop drop" a-part
            [17] => d an-expr d an-expr d an-expr "rot - +|-rot + bxor|3dup drop < if drop else nip end +|rot rot drop -|over + swap - bor" a-part
            [18] => d an-expr ">r " say d an-expr "r@ + r> bxor " say
            [19] => d an-expr "dup 5 < if drop 3 elif dup 1000 < if 2 * elif dup 70000 < if 1 sar else 9 + end " say
            [_] => d an-expr 3 below int>str say " half " say
        end
    end
end

#a-part [* | parts:str] -> [*]
# Says one of the parts, separated by |.
word a-part
    let s:str in
        1 s.len for i in s.ptr i + u8@ '|' == if 1 + end end below let k in
            0 0 let at n in
                s.len 1 + for i in
                    i s.len == or-if s.ptr i + u8@ '|' == end if
                        n k == if s.ptr at + i at - say " " say ret end
                        1 n+! i 1 + at!
                    end
                end
            end
        end
    end
end

#a-line [* | deep:int] -> [*]
# Code that leaves nothing and changes a, b, c or the memory at m.
word a-line
    let d in
        "\n        " say
        d 0 > if 9 else 4 end below match
            [0 | 1] => 3 an-expr "a! b! c!" one-of
            [2] => "m " say 4 below 8 * int>str say " + " say 2 an-expr "! +!" one-of
            [3] => "m " say 8 below 4 * int>str say " + " say 2 an-expr "u32!" say
                "\n        m " say 8 below 4 * int>str say " + " say "u32@ i32@ u16@ u8@" one-of "a! b! c!" one-of
            [4] => 2 an-expr "if " say d 1 - a-line 2 below if "else " say d 1 - a-line end "end " say
            [5 | 6 | 7] =>
                bw-loops@ bw-names@ let loops names in
                    2 below if 6 below int>str say " " say else 2 an-expr "7 band " say end
                    names 1 + bw-names! 1 bw-loops!
                    "for i" say bw-names@ int>str say " in " say
                    d 1 - a-line
                    3 below 0 == if "a 3 band 1 == if " say "break continue" one-of "end " say end
                    d 1 - a-line
                    "end " say
                    names bw-names! loops bw-loops!
                end
            [_] => "0 let k in while k 4 < do 1 k+! " say d 1 - a-line "end end " say
        end
    end
end

#bpf_words [*, seed:int | n:int] -> [* | text:str]
word bpf_words
    let seed n in
        32 alloc seed 1 pcg32_init bw-rng! 65536 strbuf_new bw-out!
        "#half [*, x | how:int] -> [* | y]\nword half let x how in how 0 == if x 1 sar ret end how 1 == if x 1 shr else x 2 / end end end\n" say
        n for i in
            0 bw-loops! 0 bw-names!
            "word f" say i int>str say "\n    let p in 1 2 3 32 alloc let a b c m in\n        m 0 ! m 8 + 0 ! m 16 + 0 ! m 24 + 0 !" say
            1 4 below + for 2 a-line end
            "\n        " say 4 an-expr "\n        m 32 free\n    end end\nend bpf-program \"raw_tracepoint/x\"\n" say
        end
        "word main\n    0 let bad in\n" say
        n for i in i int>str "    &f" say say " f" say i int>str say "_bpf " say i int>str say " compared bad + bad!\n" say end
        "    bad if 1 else 0 end end\nend\n" say
        bw-out@ strbuf_detach
    end
end
