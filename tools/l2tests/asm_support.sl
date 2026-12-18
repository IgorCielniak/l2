# asm_support - what test_own_asm.sl and test_x86_encoder.sl share: random
# instructions of the kinds the compilers write (the hand-written cases),
# for comparing the own assembler's encodings with NASM's
#
#   import ./asm_support.sl
#
#   1 3000 random-instructions          # a string list of 3000 lines, seed 1
#
# The generator is the one of the Python test this replaces
# (tools/test_own_asm.py's random_instructions), with rand.sl's xorshift64*
# in place of Python's random (the instructions are not recorded anywhere,
# so any generator does; the same seed gives the same lines).  "env-int" reads the seeds and counts the suites take from
# the environment.

import ./support.sl
import rand.sl

global __ra_rng
global __ra_size
global __ra_imm
global __ra_r64
global __ra_r32
global __ra_r16
global __ra_r8
global __ra_index

#env-int [*, name, name_len | default] -> [* | n]
# The environment variable as a decimal integer, or the default when it is
# not set (a test fails when it is not a number).
word env-int
    with nm nmn d in
        nm @ nmn @ getenv not over 0 == or if 2drop d @ ret end
        2dup parse_int if nip nip ret end
        drop nm @ nmn @ " is not a number: " str_cat 2swap str_cat fail-test d @
    end
end

#ra-seed [* | seed] -> [*]
# Starts the generator on the seed, and makes the register lists: R64, R32,
# R16, R8, and the index registers (R64 without rsp).
word ra-seed
    RNG_SIZE alloc swap xs64_init __ra_rng swap !
    "rax rcx rdx rbx rsp rbp rsi rdi r8 r9 r10 r11 r12 r13 r14 r15" split_ws __ra_r64 swap !
    "eax ecx edx ebx esp ebp esi edi r8d r9d r10d r11d r12d r13d r14d r15d" split_ws __ra_r32 swap !
    "ax cx dx bx sp bp si di r8w r9w r10w r11w r12w r13w r14w r15w" split_ws __ra_r16 swap !
    "al cl dl bl spl bpl sil dil r8b r9b r10b r11b r12b r13b r14b r15b" split_ws __ra_r8 swap !
    "rax rcx rdx rbx rbp rsi rdi r8 r9 r10 r11 r12 r13 r14 r15" split_ws __ra_index swap !
end

#ra-below [* | n] -> [* | x]
# A random x with 0 <= x < n.
word ra-below __ra_rng @ swap rng_below end

#ra-pick [* | sl] -> [*, addr | len]
# One of the list's strings, at random.
word ra-pick dup strlist_len ra-below strlist_get end

#ra-words [*, addr | len] -> [*, addr | len]
# One of the words of the text (split at white space), at random.
word ra-words split_ws dup ra-pick rot strlist_free end

#ra-regs [* | size] -> [* | sl]
# The registers of the size in bytes (8, 4, 2 or 1).
word ra-regs
    match
        [8] => __ra_r64 @
        [4] => __ra_r32 @
        [2] => __ra_r16 @
        [_] => __ra_r8 @
    end
end

#ra-imms [* | i] -> [* | value]
# IMMS[i]: the immediates the instructions take (16 of them).
word ra-imms
    match
        [0] => 0 [1] => 1 [2] => -1 [3] => 2 [4] => 7 [5] => 127 [6] => 128 [7] => -128
        [8] => -129 [9] => 255 [10] => 256 [11] => 32767 [12] => 32768 [13] => 2147483647
        [14] => -2147483648 [_] => 4294967295
    end
end

#ra-pick-int [*, text | text_len] -> [* | n]
# One of the decimal integers of the text (split at white space), at random.
word ra-pick-int ra-words parse_int drop end

#s+ [*, a, a_len, b | b_len] -> [*, addr | len]
# The two strings one after the other (a new string).
word s+ str_cat end

#op1 [*, op, op_len, a | a_len] -> [*, addr | len]
# "OP A".
word op1 2swap " " s+ 2swap s+ end

#op2 [*, op, op_len, a, a_len, b | b_len] -> [*, addr | len]
# "OP A, B".
word op2 with b bn in op1 ", " s+ b @ bn @ s+ end end

#size-word [* | size] -> [*, addr | len]
# The size's NASM word (qword, dword, word, byte), "" for 0.
word size-word
    match [8] => "qword" [4] => "dword" [2] => "word" [1] => "byte" [_] => "" end
end

#ra-mem [* | size] -> [*, addr | len]
# A random memory operand ("qword [rbx + rsi*4 - 8]"): a base or none, an
# index or none (twice as likely), a displacement; with the size's word
# unless size is 0.
word ra-mem
    with size in
        strlist_new
        17 ra-below dup 16 < if __ra_r64 @ swap strlist_get strlist_push else drop end
        17 ra-below dup 2 >= if
            2 - __ra_index @ swap strlist_get "*" s+ "1 2 4 8" ra-words s+ strlist_push
        else drop end
        "0 0 8 -8 127 -128 128 4096 -74565" ra-pick-int
        with parts disp in
            disp @ 0 != parts @ strlist_len 0 == or if parts @ disp @ int>s strlist_push parts swap ! end
            parts @ " + " join "+ -" "- " replace "[" 2swap s+ "]" s+
            size @ if size @ size-word " " s+ 2swap s+ end
        end
    end
end

#ra-r [*] -> [*, addr | len]
# r(): a random register of the instruction's size.
word ra-r __ra_size @ ra-regs ra-pick end

#ra-m [*] -> [*, addr | len]
# mem(size): a random memory operand of the instruction's size.
word ra-m __ra_size @ ra-mem end

#ra-i [*] -> [*, addr | len]
# The instruction's immediate, in decimal.
word ra-i __ra_imm @ int>s end

#ra-rm [*] -> [*, addr | len]
# A register or a memory operand of the instruction's size.
word ra-rm 2 ra-below if ra-m else ra-r end end

#ra-kind [* | kind] -> [*, addr, len | ok]
# An instruction of the kind (0 .. 19), or ok 0 when the kind does not fit
# the instruction's size.
word ra-kind
    __ra_size @ with kind size in
        kind @ match
            [0] => "mov" ra-r ra-r op2
            [1] =>
                2 ra-below if "mov" ra-m ra-r op2 else "mov" ra-r ra-m op2 end
            [2] =>
                size @ 8 == if 18 ra-below dup 16 < if ra-imms else 16 == if 4886718345 else -4886718345 end end
                else __ra_imm @ end
                with value in
                    2 ra-below if "mov" ra-m ra-i op2 else "mov" ra-r value @ int>s op2 end
                end
            [3 | 4] =>
                "add or adc sbb and sub xor cmp" ra-words
                with o on in
                    5 ra-below match
                        [0] => o @ on @ ra-r ra-r op2
                        [1] => o @ on @ ra-r ra-m op2
                        [2] => o @ on @ ra-m ra-r op2
                        [3] => o @ on @ ra-r ra-i op2
                        [_] => o @ on @ ra-m ra-i op2
                    end
                end
            [5] =>
                3 ra-below match
                    [0] => "test" ra-r ra-r op2
                    [1] => "test" ra-m ra-r op2
                    [_] => "test" ra-r ra-i op2
                end
            [6] =>
                size @ 1 == if "" 0 ret end
                "lea" ra-r 0 ra-mem op2
            [7] => "inc dec neg not mul div idiv" ra-words ra-rm op1
            [8] =>
                size @ 1 == if "" 0 ret end
                5 ra-below match
                    [0] => "imul" ra-r ra-r op2
                    [1] => "imul" ra-r ra-m op2
                    [2] => "imul" ra-r ra-r op2 ", " s+ ra-i s+
                    [3] => "imul" ra-r ra-i op2
                    [_] => "imul" ra-m op1
                end
            [9] =>
                "shl shr sar rol ror sal" ra-words ra-rm
                3 ra-below match
                    [0] => "1"
                    [1] => 61 ra-below 2 + int>s
                    [_] => "cl"
                end
                op2
            [10] =>
                size @ 1 == if "" 0 ret end
                size @ 2 == if 1 else 2 ra-below 1 + end
                with src in
                    "movzx movsx" ra-words ra-r
                    2 ra-below if src @ ra-mem else src @ ra-regs ra-pick end
                    op2
                end
            [11] =>
                "set" "e ne l g le ge b a z nz s ae be" ra-words s+
                2 ra-below if 1 ra-mem else __ra_r8 @ ra-pick end op1
            [12] =>
                size @ 1 == if "" 0 ret end
                "cmov" "e ne l g le ge b a" ra-words s+ ra-r
                2 ra-below if ra-m else ra-r end op2
            [13] =>
                4 ra-below match
                    [0] => "push" __ra_r64 @ ra-pick op1
                    [1] => "pop" __ra_r64 @ ra-pick op1
                    [2] => "push" 8 ra-mem op1
                    [_] => "push" "1 -1 1000" ra-words op1
                end
            [14] =>
                "xmm" 16 ra-below int>s s+ "xmm" 16 ra-below int>s s+
                "addsd subsd mulsd divsd sqrtsd ucomisd xorpd comisd" ra-words
                with x xn y yn o on in
                    8 ra-below match
                        [0] => o @ on @ x @ xn @ y @ yn @ op2
                        [1] => o @ on @ x @ xn @ 0 ra-mem op2
                        [2] => "movq" x @ xn @ __ra_r64 @ ra-pick op2
                        [3] => "movq" __ra_r64 @ ra-pick x @ xn @ op2
                        [4] => "cvtsi2sd" x @ xn @ 2 ra-below if __ra_r32 @ else __ra_r64 @ end ra-pick op2
                        [5] => "cvttsd2si" 2 ra-below if __ra_r32 @ else __ra_r64 @ end ra-pick x @ xn @ op2
                        [6] => "movsd" x @ xn @ 0 ra-mem op2
                        [_] => "movsd" 0 ra-mem x @ xn @ op2
                    end
                end
            [15] =>
                size @ 1 == if "" 0 ret end
                2 ra-below if "xchg" ra-r ra-m op2 else "xchg" ra-r ra-r op2 end
            [16] =>
                10 ra-below match
                    [0] => "ret" [1] => "syscall" [2] => "cqo" [3] => "nop" [4] => "int3"
                    [5] => "rep movsb" [6] => "rep stosb" [7] => "cld" [8] => "leave" [_] => "ud2"
                end
            [17] =>
                size @ 4 < if "" 0 ret end
                6 ra-below match
                    [0] => "bswap" ra-r op1
                    [1] => "bt" ra-r 31 ra-below int>s op2
                    [2] => "bt" ra-r ra-r op2
                    [3] => "bsf" ra-r ra-r op2
                    [4] => "bsr" ra-r ra-m op2
                    [_] => "popcnt" ra-r ra-r op2
                end
            [18] =>
                4 ra-below match
                    [0] => "jmp" __ra_r64 @ ra-pick op1
                    [1] => "call" __ra_r64 @ ra-pick op1
                    [2] => "jmp" 8 ra-mem op1
                    [_] => "call" 8 ra-mem op1
                end
            [_] =>
                "cmpxchg xadd" ra-words
                with o on in
                    6 ra-below match
                        [0] => o @ on @ ra-r ra-r op2
                        [1] => o @ on @ ra-m ra-r op2
                        [2] => "lock " o @ on @ s+ ra-m ra-r op2
                        [3] => "lock " "inc dec" ra-words s+ ra-m op1
                        [4] => "mfence"
                        [_] => "pause"
                    end
                end
        end
        1
    end
end

#random-instructions [*, seed | count] -> [* | sl]
# COUNT random instructions of the kinds the compilers write, from the
# seed: an instruction's size is 8 bytes half the time, else 4, 2 or 1; its
# immediate one of IMMS fitting the size; its kind one of 20 (moves, ALU
# operations, test, lea, unary operations, imul, shifts, movzx and movsx,
# setcc, cmovcc, push and pop, SSE2 scalar doubles, xchg, operand-less
# instructions, bit operations, indirect jumps and calls, cmpxchg, xadd and
# lock), tried again when it does not fit the size.
word random-instructions
    with seed count in
        seed @ ra-seed
        strlist_new
        while dup strlist_len count @ < do
            "8 8 8 4 2 1" ra-pick-int __ra_size swap !
            16 ra-below ra-imms
            __ra_size @ 8 < if
                dup 1 8 __ra_size @ * 1 - shl >= over 4294967295 != and if
                    1 8 __ra_size @ * shl 1 - band
                end
            end
            __ra_size @ 1 == if drop "0 1 -1 127 -128 127 65" ra-pick-int end
            __ra_size @ 2 == if drop "0 1 -1 127 -128 4660 -4660" ra-pick-int end
            __ra_size @ 8 == over 4294967295 == and if drop -1 end
            __ra_imm swap !
            20 ra-below ra-kind if strlist_push else 2drop end
        end
    end
end
