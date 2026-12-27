# bpf_code - words written as BPF, the machine code the kernel runs for a program
#
# The compile-time half of bpf.sl (import that one; it says how programs are
# written).  A word marked `bpf-program "SECTION"` is read once its stack effects
# are checked: ct-def-ops gives what it does as operations on a stack, and each
# is written here as BPF.  What a BPF program cannot do is an error at its place
# in the source.
#
# How it is written.  The compiler keeps a list of what is on the stack, and
# makes code for a value when it is used:
#
#   ["k" n]        the number n             ["f" off]    the address r10 + off
#   ["m" name]     a map                    ["r" n]      in register n (0 to 5)
#   ["h" i]        at the home of cell i    ["s" off]    kept at r10 + off
#   ["o" d n]      d + n, an address        ["c" op a b] whether `a op b` holds
#
# Cell i's home is register 6 + i for the first four, else 8 bytes at r10.  Where
# ways meet (a label) every value is at home, and at the call of a helper all but
# numbers, for a helper overwrites r0 to r5.  The locals of a let, a for's index
# and limit, and what `N alloc` gives lie at r10 too: 512 bytes in all.  Words
# that are called are written in place.
#
# The state of one program's compile is a map: "lo" and "hi" the two halves of
# each instruction, "pos" the place of each, "stack" and "held" (the values an
# operation works on), "frames" (the lets, fors and >r that are open), "labels",
# "jumps", "top" and "floor" (the bytes used at r10, and those not to be used
# again), "live" (whether the code here is ever reached).

import core.sl
import ct_store.sl
import gvars.sl

# ---- Small things -------------------------------------------------------------

#__bg [*, map | key] -> [* | value]
word __bg map-get drop end
compile-only

#__bs [*, map, key | value] -> [*]
word __bs map-set drop end
compile-only

#__bl2 [*, a | b] -> [* | list]
word __bl2 let a b in list-new a list-append b list-append end end
compile-only

#__bl3 [*, a, b | c] -> [* | list]
word __bl3 let a b c in list-new a list-append b list-append c list-append end end
compile-only

#__bd-is? [*, d | kind] -> [* | flag]
word __bd-is? swap 0 list-get string-equal? end
compile-only

#__b1 [* | d] -> [* | item]
word __b1 1 list-get end
compile-only

#__b-int32? [* | n] -> [* | flag]
word __b-int32? dup -2147483648 >= swap 2147483647 <= and end
compile-only

# ---- Errors ---------------------------------------------------------------------

#__b-origin [*, def | op] -> [* | origin]
# Where the operation is in the word's source: the token at its line and column,
# else the word's name.
word __b-origin
    let d op in
        op nil? if d ct-def-place ret end
        d ct-def-tokens dup nil? if drop d ct-def-place ret end
        syntax>list let ts in
            ts list-length for i in
                ts i list-get token-origin dup nil? if drop continue end
                let o in
                    o source-origin-start-line op "line" __bg == if
                        o source-origin-start-column op "column" __bg == if o ret end
                    end
                end
            end
        end
        d ct-def-place
    end
end
compile-only

#__b-shown [* | g] -> [* | call]
# The call to name for what is written now, a map with "def" and "op": the
# innermost, but in a word of a library, or one that a struct made, it is the call of
# that word in the program's own code.
word __b-shown
    "calls" __bg dup list-length 1 - let calls at in
        while at 0 > if calls at list-get "def" __bg dup ct-def-own? not swap ct-def-made-by nil? not or else 0 end do at 1 - at! end
        calls at list-get
    end
end
compile-only

#_bpf-fail [*, g | message] -> [*]
# The error, at the operation being written.
word _bpf-fail
    let g msg in
        g __b-shown g "calls" __bg list-last let c last in
            c "def" __bg ct-def-name last "def" __bg ct-def-name string-equal? not if
                msg " (in '" string-append last "def" __bg ct-def-name string-append "', which this calls)" string-append msg!
            end
            "error" "bpf-not-allowed" "ct_diagnostic" nil
            "the BPF program '" g "name" __bg string-append "': " string-append msg string-append
            c "def" __bg c "op" __bg __b-origin
            list-new diagnostic-new ct-diagnostic-raise
        end
    end
end
compile-only

# ---- Instructions ---------------------------------------------------------------

#__b-place [* | g] -> [* | n]
# The number of the place, file, line and word, of the operation being written.
word __b-place
    let g in
        g __b-shown let c in
            c "op" __bg dup nil? if drop "" 0 else dup "file" __bg swap "line" __bg end let file line in
                # (without its folder: a program tells nothing of where it was built)
                file nil? if "" else file "/" string-split list-last end file!
                file "\t" string-append line int>string string-append "\t" string-append c "def" __bg ct-def-name string-append let key in
                    g "places" __bg let ps in
                        ps key map-get if ret end
                        drop ps key ps map-length __bs
                        ps map-length 1 -
                    end
                end
            end
        end
    end
end
compile-only

#__b-emit [*, g, opcode, dst, src, off | imm] -> [*]
word __b-emit
    let g code dst src off imm in
        g "live" __bg not if ret end
        g "lo" __bg code dst 8 shl bor src 12 shl bor off 0xffff band 16 shl bor list-append drop
        g "hi" __bg imm 0xffffffff band list-append drop
        g "pos" __bg g __b-place list-append drop
    end
end
compile-only

#__b-wide [*, g, dst, src, low | high] -> [*]
# The instruction of two parts that loads 64 bits (src 1: a map's descriptor).
word __b-wide
    let g dst src low high in
        g 0x18 dst src 0 low __b-emit
        g 0 0 0 0 high __b-emit
    end
end
compile-only

# ---- Room at r10 -----------------------------------------------------------------

#__b-room [*, g | bytes] -> [* | off]
# Bytes at r10 + off, free again when the block around ends.
word __b-room
    let g n in
        g "top" __bg n 7 + 8 / 8 * + let top in
            top 512 > if
                g "it needs more than the 512 bytes of stack a program has (its locals, what `alloc` gives, and values that wait)" _bpf-fail
            end
            g "top" top __bs
            0 top -
        end
    end
end
compile-only

#__b-room-kept [*, g | bytes] -> [* | off]
# The same, never used for anything else in this program.
word __b-room-kept
    let g n in
        g n __b-room
        g "floor" g "top" __bg __bs
    end
end
compile-only

#__b-home [*, g | i] -> [* | off]
# Where cell i, the fifth or a later one, is at r10.
word __b-home
    let g i in
        g "homes" __bg let hs in
            hs i map-get if ret end drop
            g 8 __b-room-kept let off in hs i off __bs off end
        end
    end
end
compile-only

# ---- Values ------------------------------------------------------------------------

#__bd-refs [*, d, kind | n] -> [* | count]
# How often d is made of [kind n].
word __bd-refs
    let d kind n in
        d 0 list-get let t in
            t kind string-equal? if d __b1 n == ret end
            t "o" string-equal? if d __b1 kind n __bd-refs ret end
            t "c" string-equal? if d 2 list-get kind n __bd-refs d 3 list-get kind n __bd-refs + ret end
            0
        end
    end
end
compile-only

#__b-refs [*, g, kind | n] -> [* | count]
word __b-refs
    0 let g kind n sum in
        g "stack" __bg let s in s list-length for i in s i list-get kind n __bd-refs sum + sum! end end
        g "held" __bg let s in s list-length for i in s i list-get kind n __bd-refs sum + sum! end end
        sum
    end
end
compile-only

#__bd-moved [*, d, kind, n | new] -> [* | d2]
# d with new in place of [kind n].
word __bd-moved
    let d kind n new in
        d kind n __bd-refs 0 == if d ret end
        d 0 list-get let t in
            t kind string-equal? if new ret end
            t "o" string-equal? if "o" d __b1 kind n new __bd-moved d 2 list-get __bl3 ret end
            "c" d __b1 d 2 list-get kind n new __bd-moved __bl3 d 3 list-get kind n new __bd-moved list-append
        end
    end
end
compile-only

#__b-moved [*, g, kind, n | new] -> [*]
# Every value that was at [kind n] is at new.
word __b-moved
    let g kind n new in
        g "stack" __bg let s in s list-length for i in s i s i list-get kind n new __bd-moved list-set drop end end
        g "held" __bg let s in s list-length for i in s i s i list-get kind n new __bd-moved list-set drop end end
    end
end
compile-only

#__b-spare [* | g] -> [* | off]
# 8 bytes at r10 that keep no value now.
word __b-spare
    let g in
        g "spares" __bg let l in
            l list-length for i in
                l i list-get let off in g "s" off __b-refs 0 == if off ret end end
            end
            g 8 __b-room-kept let off in l off list-append drop off end
        end
    end
end
compile-only

#__b-temp [* | g] -> [* | reg]
# A register of 0 to 5 that holds no value; when all do, one's value goes to r10.
word __b-temp
    let g in
        6 for i in
            g "r" i __b-refs 0 == if i g "kept" __bg != if i ret end end
        end
        # (not one the operation works on)
        6 for i in
            i g "kept" __bg == if continue end
            0 let used in
                g "held" __bg let s in s list-length for k in s k list-get "r" i __bd-refs used + used! end end
                used 0 == if
                    g __b-spare let off in
                        g 0x7b 10 i off 0 __b-emit
                        g "r" i "s" off __bl2 __b-moved
                        i ret
                    end
                end
            end
        end
        g "the expression is too deep: put a part of it in a local" _bpf-fail
        0
    end
end
compile-only

#__b-hold [*, g | d] -> [* | k]
# Keeps d among the values the operation works on; k is its number.
word __b-hold
    let g d in
        g "held" __bg let h in h d list-append drop h list-length 1 - end
    end
end
compile-only

#__b-held [*, g | k] -> [* | d]
word __b-held swap "held" __bg swap list-get end
compile-only

#__b-done [* | g] -> [*]
word __b-done "held" __bg list-clear drop end
compile-only

#__b-cond [* | op] -> [*, code | opposite]
# A comparison's jump, and the comparison that holds when it does not.
word __b-cond
    let op in
        op "==" string-equal? if 0x10 "!=" ret end
        op "!=" string-equal? if 0x50 "==" ret end
        op "<" string-equal? if 0xc0 ">=" ret end
        op ">=" string-equal? if 0x70 "<" ret end
        op ">" string-equal? if 0x60 "<=" ret end
        op "<=" string-equal? if 0xd0 ">" ret end
        op "u<" string-equal? if 0xa0 "u>=" ret end
        op "u>=" string-equal? if 0x30 "u<" ret end
        op "u>" string-equal? if 0x20 "u<=" ret end
        op "u<=" string-equal? if 0xb0 "u>" ret end
        0 nil
    end
end
compile-only

#__b-holds [*, a, b | op] -> [* | flag]
word __b-holds
    let a b op in
        op "u" string-starts-with? if
            # (the sign turned round: unsigned order is the signed one)
            a 1 63 shl bxor a! b 1 63 shl bxor b! op "u" "" string-replace op!
        end
        op "==" string-equal? if a b == ret end
        op "!=" string-equal? if a b != ret end
        op "<" string-equal? if a b < ret end
        op ">" string-equal? if a b > ret end
        op "<=" string-equal? if a b <= ret end
        a b >=
    end
end
compile-only

#__b-mirror [* | op] -> [* | op2]
# The comparison `b op2 a` that is `a op b`.
word __b-mirror
    let op in
        op "<" "" string-replace ">" "" string-replace let rest in
            op "<" string-contains? if op "<" ">" string-replace ret end
            op ">" string-contains? if op ">" "<" string-replace ret end
        end
        op
    end
end
compile-only

#__b-load [*, g, d | reg] -> [*]
# Puts the value in the register, which may be one that d is read from only when
# d is not a comparison.
word __b-load
    let g d reg in
        d 0 list-get let t in
            t "k" string-equal? if
                d __b1 let n in
                    n __b-int32? if g 0xb7 reg 0 0 n __b-emit
                    else g reg 0 n n 32 shr __b-wide end
                end
                ret
            end
            t "f" string-equal? if
                g 0xbf reg 10 0 0 __b-emit
                d __b1 0 != if g 0x07 reg 0 0 d __b1 __b-emit end
                ret
            end
            t "m" string-equal? if
                g "live" __bg if g "maps" __bg g "lo" __bg list-length d __b1 __bl2 list-append drop end
                g reg 1 0 0 __b-wide
                ret
            end
            t "r" string-equal? if
                d __b1 reg != if g 0xbf reg d __b1 0 0 __b-emit end
                ret
            end
            t "s" string-equal? if g 0x79 reg 10 d __b1 0 __b-emit ret end
            t "h" string-equal? if
                d __b1 4 < if
                    d __b1 6 + reg != if g 0xbf reg d __b1 6 + 0 0 __b-emit end
                else g 0x79 reg 10 g d __b1 __b-home 0 __b-emit end
                ret
            end
            t "o" string-equal? if
                g d __b1 reg __b-load
                g 0x07 reg 0 0 d 2 list-get __b-emit
                ret
            end
        end
        # a comparison: 1, and 0 when it does not hold
        g d 2 list-get __b-hold g d 3 list-get __b-hold let ka kb in
            g ka __b-read let ra in
                g kb __b-held "k" __bd-is? if g kb __b-held __b1 __b-int32? else 0 end if
                    g 0xb7 reg 0 0 1 __b-emit
                    g 0x05 d __b1 __b-cond drop bor ra 0 1 g kb __b-held __b1 __b-emit
                else
                    g kb __b-read let rb in
                        g 0xb7 reg 0 0 1 __b-emit
                        g 0x0d d __b1 __b-cond drop bor ra rb 1 0 __b-emit
                    end
                end
                g 0xb7 reg 0 0 0 __b-emit
            end
            g "held" __bg list-pop 2drop list-pop 2drop drop
        end
    end
end
compile-only

#__b-read [*, g | k] -> [* | reg]
# A register with the held value k, to be read only.
word __b-read
    let g k in
        g k __b-held let d in
            d "r" __bd-is? if d __b1 ret end
            d "h" __bd-is? if d __b1 4 < if d __b1 6 + ret end end
        end
        g __b-temp let r in
            # (r is not among the values yet: nothing may take it)
            g "kept" __bg let was in
                g "kept" r __bs
                g g k __b-held r __b-load
                g "kept" was __bs
            end
            g "held" __bg k "r" r __bl2 list-set drop
            r
        end
    end
end
compile-only

#__b-own [*, g | k] -> [* | reg]
# A register with the held value k that may be changed.
word __b-own
    let g k in
        g k __b-held "r" __bd-is? if
            g k __b-held __b1 let r in g "r" r __b-refs 1 == if r ret end end
        end
        g __b-temp let r in
            g "kept" __bg let was in
                g "kept" r __bs
                g g k __b-held r __b-load
                g "kept" was __bs
            end
            g "held" __bg k "r" r __bl2 list-set drop
            r
        end
    end
end
compile-only

#__b-push [*, g | d] -> [*]
word __b-push swap "stack" __bg swap list-append drop end
compile-only

#__b-pop [* | g] -> [* | d]
word __b-pop
    let g in
        g "stack" __bg list-pop not if g "takes a cell that is not on the stack" _bpf-fail end
        nip
    end
end
compile-only

#__b-pops [* | g] -> [* | k]
# Takes the top cell off and holds it.
word __b-pops let g in g g __b-pop __b-hold end end
compile-only

# ---- Every value at home -----------------------------------------------------------

#__b-settled? [*, d, i | all] -> [* | flag]
# Whether cell i can stay as it is.
word __b-settled?
    let d i all in
        d "h" __bd-is? if d __b1 i == ret end
        all if 0 ret end
        d "k" __bd-is? d "f" __bd-is? or d "m" __bd-is? or
    end
end
compile-only

#__b-home! [*, g | i] -> [*]
# Writes cell i at its home, which no other value is read from.
word __b-home!
    let g i in
        g "stack" __bg i list-get let d in
            i 4 < if
                d "c" __bd-is? if
                    # (the home may be one of the values compared)
                    g d __b-hold let k in
                        g k __b-own let r in g 0xbf i 6 + r 0 0 __b-emit end
                    end
                    g "held" __bg list-pop 2drop drop
                else g d i 6 + __b-load end
            else
                g i __b-home let off in
                    d "k" __bd-is? if d __b1 __b-int32? else 0 end if
                        g 0x7a 10 0 off d __b1 __b-emit
                    else
                        g d __b-hold let k in
                            g k __b-read let r in g 0x7b 10 r off 0 __b-emit end
                        end
                        g "held" __bg list-pop 2drop drop
                    end
                end
            end
            g "stack" __bg i "h" i __bl2 list-set drop
        end
    end
end
compile-only

#__b-flush [*, g | all] -> [*]
# Every cell at its home; without all, numbers and fixed addresses stay as they are.
word __b-flush
    let g all in
        g "live" __bg not if ret end
        g "stack" __bg let s in
            begin
                -1 0 let first moved in
                    s list-length for i in
                        s i list-get i all __b-settled? if continue end
                        first 0 < if i first! end
                        # (who reads what is at i's home now, but for i itself?)
                        g "h" i __b-refs s i list-get "h" i __bd-refs - 0 == if
                            g i __b-home!
                            1 moved!
                        end
                    end
                    moved not if
                        first 0 < if ret end
                        # a circle: what is at the first one's home moves out of it
                        g __b-temp let r in
                            g "h" first __bl2 r __b-load
                            g "h" first "r" r __bl2 __b-moved
                        end
                    end
                end
            again
        end
    end
end
compile-only

# ---- Labels and jumps ----------------------------------------------------------------

#__b-label-name [*, g | name] -> [* | name2]
# A word written in two places has its labels twice.
word __b-label-name
    let g name in name "@" string-append g "calls" __bg list-last "id" __bg int>string string-append end
end
compile-only

#__b-reach [*, g | label] -> [*]
# The label is reached from here, with the stack as it is.
word __b-reach
    let g label in
        g "live" __bg not if ret end
        g "labels" __bg label map-get if
            "cells" __bg g "stack" __bg list-length != if
                g "the ways that meet here leave different numbers of cells" _bpf-fail
            end
        else
            drop
            map-new "cells" g "stack" __bg list-length map-set
            "frames" g "frames" __bg list-clone map-set
            "top" g "top" __bg map-set
            let st in g "labels" __bg label st __bs end
        end
    end
end
compile-only

#__b-jump [*, g, opcode, dst, src, imm | label] -> [*]
# A jump to the label, every value being at home.
word __b-jump
    let g code dst src imm label in
        g "live" __bg not if ret end
        g label __b-reach
        g "jumps" __bg g "lo" __bg list-length label __bl2 list-append drop
        g code dst src 0 imm __b-emit
    end
end
compile-only

#__b-goto [*, g | label] -> [*]
word __b-goto
    let g label in
        g 1 __b-flush
        g 0x05 0 0 0 label __b-jump
        g "live" 0 __bs
    end
end
compile-only

#__b-label [*, g | label] -> [*]
word __b-label
    let g label in
        g "live" __bg if g 1 __b-flush g label __b-reach end
        g "labels" __bg label map-get if
            let st in
                g "live" 1 __bs
                g "stack" __bg list-clear let s in
                    st "cells" __bg for i in s "h" i __bl2 list-append drop end
                end
                g "frames" st "frames" __bg list-clone __bs
                g "top" st "top" __bg g "floor" __bg max __bs
                st "at" g "lo" __bg list-length __bs
            end
        else drop end
    end
end
compile-only

#__b-if-zero [*, g | label] -> [*]
# Takes a cell, and goes to the label when it is 0.
word __b-if-zero
    let g label in
        g "live" __bg not if ret end
        g __b-pops let k in
            g k __b-held "k" __bd-is? if
                g k __b-held __b1 let n in
                    g __b-done
                    n 0 == if g label __b-goto end
                end
                ret
            end
            g 1 __b-flush
            g k __b-held let d in
                d "c" __bd-is? if
                    g d 2 list-get __b-hold g d 3 list-get __b-hold d __b1 __b-cond nip __b-cond drop
                else g d __b-hold g "k" 0 __bl2 __b-hold 0x10 end
            end
            let ka kb code in
                # (the first is not read any more: its registers are free)
                g "held" __bg k "k" 0 __bl2 list-set drop
                g ka __b-read let ra in
                    g kb __b-held "k" __bd-is? if g kb __b-held __b1 __b-int32? else 0 end if
                        g 0x05 code bor ra 0 g kb __b-held __b1 label __b-jump
                    else
                        g kb __b-read let rb in g 0x0d code bor ra rb 0 label __b-jump end
                    end
                end
            end
            g __b-done
        end
    end
end
compile-only

# ---- Arithmetic ------------------------------------------------------------------------

#__b-alu [* | word] -> [*, code | commutes]
# The operation of a word of two numbers, 0 when it is none; code 0x130 and
# 0x190 are the signed `/` and `%`.
word __b-alu
    let w in
        w "+" string-equal? if 0x100 1 ret end
        w "-" string-equal? if 0x10 0 ret end
        w "*" string-equal? if 0x20 1 ret end
        w "u/" string-equal? if 0x30 0 ret end
        w "bor" string-equal? if 0x40 1 ret end
        w "band" string-equal? if 0x50 1 ret end
        w "shl" string-equal? w "sal" string-equal? or if 0x60 0 ret end
        w "shr" string-equal? if 0x70 0 ret end
        w "u%" string-equal? if 0x90 0 ret end
        w "bxor" string-equal? if 0xa0 1 ret end
        w "sar" string-equal? if 0xc0 0 ret end
        w "/" string-equal? if 0x130 0 ret end
        w "%" string-equal? if 0x190 0 ret end
        0 0
    end
end
compile-only

#__b-folded [*, a, b | word] -> [*, value | known]
# The result for two numbers known now.
word __b-folded
    let a b w in
        w "+" string-equal? if a b + 1 ret end
        w "-" string-equal? if a b - 1 ret end
        w "*" string-equal? if a b * 1 ret end
        w "band" string-equal? if a b band 1 ret end
        w "bor" string-equal? if a b bor 1 ret end
        w "bxor" string-equal? if a b bxor 1 ret end
        w "shl" string-equal? w "sal" string-equal? or if a b 63 band shl 1 ret end
        w "shr" string-equal? if a b 63 band shr 1 ret end
        w "sar" string-equal? if a b 63 band sar 1 ret end
        0 0
    end
end
compile-only

#__b-binary [*, g, word, code | commutes] -> [*]
word __b-binary
    let g w code commutes in
        g __b-pops g __b-pops let kb ka in
            g ka __b-held g kb __b-held let a b in
                a "k" __bd-is? b "k" __bd-is? and if
                    a __b1 b __b1 w __b-folded if
                        let n in g __b-done g "k" n __bl2 __b-push end ret
                    end drop
                end
                a "k" __bd-is? commutes and if ka kb ka! kb! b a a! b! end
                # an address and a number: the number goes into what uses it
                w "+" string-equal? w "-" string-equal? or b "k" __bd-is? and if
                    b __b1 w "-" string-equal? if neg end let n in
                        a "f" __bd-is? n abs 4096 < and if g __b-done g "f" a __b1 n + __bl2 __b-push ret end
                        a "o" __bd-is? if a 2 list-get n + a __b1 let sum base in
                            sum __b-int32? if g __b-done g "o" base sum __bl3 __b-push ret end
                        end end
                        a "r" __bd-is? a "h" __bd-is? or a "s" __bd-is? or n __b-int32? and if
                            g __b-done g "o" a n __bl3 __b-push ret
                        end
                    end
                end
            end
            code 0x100 == if 0 code! end
            # (`/` and `%` with a sign are `u/` and `u%` with 1 in the offset)
            code 0xff band code 0x100 band 0 != let c signed in
                w "shl" string-equal? w "sal" string-equal? or w "shr" string-equal? or w "sar" string-equal? or let shift in
                    g kb __b-held "k" __bd-is? if g kb __b-held __b1 dup __b-int32? swap 0 != c 0x30 != c 0x90 != and or and else 0 end if
                        g ka __b-own let r in
                            g 0x07 c bor r 0 signed g kb __b-held __b1 shift if 63 band end __b-emit
                        end
                    else
                        g kb __b-read drop
                        g ka __b-own let r in
                            g 0x0f c bor r g kb __b-read signed 0 __b-emit
                        end
                    end
                end
            end
            g ka __b-held g __b-done g swap __b-push
        end
    end
end
compile-only

#__b-compare [*, g | op] -> [*]
word __b-compare
    let g op in
        g __b-pop g __b-pop let b a in
            a "k" __bd-is? b "k" __bd-is? not and if a b a! b! op __b-mirror op! end
            # `c 0 ==` is c the other way round, `c 0 !=` is c
            a "c" __bd-is? b "k" __bd-is? and if b __b1 0 == else 0 end if
                op "!=" string-equal? if g a __b-push ret end
                op "==" string-equal? if
                    g "c" a __b1 __b-cond nip a 2 list-get __bl3 a 3 list-get list-append __b-push ret
                end
            end
            # (one inside another is made now, so that they do not nest)
            g a __b-hold g b __b-hold let ka kb in
                a "c" __bd-is? if g ka __b-own drop end
                b "c" __bd-is? if g kb __b-own drop end
                g ka __b-held a! g kb __b-held b!
            end
            g __b-done
            a "k" __bd-is? b "k" __bd-is? and if g "k" a __b1 b __b1 op __b-holds __bl2 __b-push ret end
            g "c" op a __bl3 b list-append __b-push
        end
    end
end
compile-only

#__b-flag [* | g] -> [*]
# The top cell as 0 or 1.
word __b-flag
    let g in
        g "stack" __bg list-last "c" __bd-is? not if g "k" 0 __bl2 __b-push g "!=" __b-compare end
    end
end
compile-only

#__b-unary [*, g, opcode | imm] -> [*]
# An operation on the top cell alone.
word __b-unary
    let g code imm in
        g __b-pops let k in
            g k __b-own let r in g code r 0 0 imm __b-emit end
            g k __b-held g __b-done g swap __b-push
        end
    end
end
compile-only

#__b-pick-one [*, g | op] -> [*]
# Of the two top cells a b: a when `a op b` holds, else b.
word __b-pick-one
    let g op in
        g __b-pops g __b-pops let kb ka in
            g kb __b-read drop
            g ka __b-own let r in
                g 0x0d op __b-cond drop bor r g kb __b-read 1 0 __b-emit
                g 0xbf r g kb __b-read 0 0 __b-emit
            end
            g ka __b-held g __b-done g swap __b-push
        end
    end
end
compile-only

# ---- Memory --------------------------------------------------------------------------------

#__b-base [*, g, k | size] -> [*, reg | off]
# The held address k as a register and an offset.
word __b-base
    let g k size in
        g k __b-held let d in
            d "k" __bd-is? if g "a fixed address is not the program's memory" _bpf-fail end
            d "m" __bd-is? if g "a map is read with bpf_find, not at its address" _bpf-fail end
            d "f" __bd-is? if
                d __b1 size 1 - band 0 != if
                    g "the field is not at a multiple of its size, and the kernel refuses that on the program's stack: use a cstruct, or move the field" _bpf-fail
                end
                10 d __b1 ret
            end
            d "o" __bd-is? if
                d 2 list-get dup -32768 >= swap 32767 <= and if
                    d 2 list-get let off in
                        g "held" __bg k d __b1 list-set drop
                        g k __b-read off ret
                    end
                end
            end
        end
        g k __b-read 0
    end
end
compile-only

#__b-size [* | bytes] -> [* | code]
word __b-size
    dup 8 == if drop 0x18 ret end
    dup 4 == if drop 0x00 ret end
    2 == if 0x08 ret end
    0x10
end
compile-only

#__b-fetch [*, g, bytes | signed] -> [*]
# The value at the address on top.
word __b-fetch
    let g bytes signed in
        g __b-pops let k in
            g k bytes __b-base let base off in
                g __b-temp let r in
                    g 0x61 bytes __b-size bor r base off 0 __b-emit
                    signed if
                        g 0x67 r 0 0 64 bytes 8 * - __b-emit
                        g 0xc7 r 0 0 64 bytes 8 * - __b-emit
                    end
                    g __b-done
                    g "r" r __bl2 __b-push
                end
            end
        end
    end
end
compile-only

#__b-store [*, g | bytes] -> [*]
# [*, addr | x] -> [*]
word __b-store
    let g bytes in
        g __b-pops g __b-pops let kx ka in
            g ka bytes __b-base let base off in
                g kx __b-held "k" __bd-is? if g kx __b-held __b1 __b-int32? else 0 end if
                    g 0x62 bytes __b-size bor base 0 off g kx __b-held __b1 __b-emit
                else
                    g kx __b-read let r in g 0x63 bytes __b-size bor base r off 0 __b-emit end
                end
            end
        end
        g __b-done
    end
end
compile-only

#__b-atomic [*, g | op] -> [*]
# [*, addr | n] -> [* | old], at once for all processors
word __b-atomic
    let g op in
        g __b-pops g __b-pops let kx ka in
            g ka 8 __b-base let base off in
                g kx __b-own let r in g 0xdb base r off op __b-emit end
            end
            g kx __b-held g __b-done g swap __b-push
        end
    end
end
compile-only

#__b-alloc [* | g] -> [*]
# `N alloc`: N bytes of 0 at r10, N a number known now.
word __b-alloc
    let g in
        g __b-pop let d in
            d "k" __bd-is? not if g "`alloc` needs a number known at compile time: the memory is on the program's stack" _bpf-fail end
            d __b1 let n in
                n 1 < if g "`alloc` of no bytes" _bpf-fail end
                n 512 > if g "`alloc` of more than the 512 bytes of stack a program has" _bpf-fail end
                g n __b-room-kept let off in
                    n 7 + 8 / for i in g 0x7a 10 0 off i 8 * + 0 __b-emit end
                    g "f" off __bl2 __b-push
                end
            end
        end
    end
end
compile-only

# ---- Helpers of the kernel -------------------------------------------------------------------

#__b-helper [* | word] -> [*, number, args, result | gpl]
# The helper a word of bpf.sl is: its number (0: none), for each of its arguments
# the cell it is, counted from the deepest, whether it leaves a cell, and whether
# it is for programs under the GPL only.
word __b-helper
    let w in
        w "bpf_find" string-equal? if 1 "1 0" 1 0 ret end
        w "bpf_update" string-equal? if 2 "2 0 1 3" 1 0 ret end
        w "bpf_delete" string-equal? if 3 "1 0" 1 0 ret end
        w "bpf_ns" string-equal? if 5 "" 1 0 ret end
        w "bpf_cpu" string-equal? if 8 "" 1 0 ret end
        w "bpf_pid_tgid" string-equal? if 14 "" 1 0 ret end
        w "bpf_uid_gid" string-equal? if 15 "" 1 0 ret end
        w "bpf_comm" string-equal? if 16 "0 1" 1 0 ret end
        w "bpf_read_user" string-equal? if 112 "0 1 2" 1 1 ret end
        w "bpf_read_kernel" string-equal? if 113 "0 1 2" 1 1 ret end
        w "bpf_output" string-equal? if 130 "2 0 1 3" 1 0 ret end
        0 "" 0 0
    end
end
compile-only

#__b-call [*, g, number, args | result] -> [*]
word __b-call
    let g number args result in
        args "" string-equal? if list-new else args " " string-split end let order in
            g 0 __b-flush
            g "stack" __bg let s in
                s list-length order list-length < if g "takes a cell that is not on the stack" _bpf-fail end
                s list-length order list-length - let base in
                    order list-length for i in
                        g s base order i list-get try-string>int drop + list-get i 1 + __b-load
                    end
                    order list-length for g __b-pop drop end
                end
            end
            g 0x85 0 0 0 number __b-emit
            result if g "r" 0 __bl2 __b-push end
        end
    end
end
compile-only

#__b-map-of [*, g | word] -> [* | map]
# What bpf-map said of the map on top, which is known at compile time.
word __b-map-of
    let g w in
        g __b-pop let d in
            d "m" __bd-is? not if g w " needs the map's name right before it" string-append _bpf-fail end
            "bpf.map " d __b1 string-append ct-store-get drop
        end
    end
end
compile-only

#__b-at [* | g] -> [*]
# bpf_at [*, key | map] -> [* | value]: the key's value, made of zeros when there
# is none; 0 when there is no room, which is counted.
word __b-at
    let g in
        g "bpf_at" __b-map-of let m in
            m "kind" __bg let kind in
                kind 27 == if g "a ring has no keys" _bpf-fail end
            end
            "m" m "name" __bg __bl2 "at@" g "lo" __bg list-length int>string string-append let md label in
                # (another processor may make it at the same time: it is put only
                #  when it is not there, and looked for again)
                g "dup" _bpf-word g md __b-push g "bpf_find" _bpf-word
                g "dup" _bpf-word g "not" _bpf-word g label __b-if-zero
                g "drop" _bpf-word
                g "dup" _bpf-word
                g "k" m "value" __bg __bl2 __b-push g "alloc" _bpf-word
                g md __b-push g "k" 1 __bl2 __b-push g "bpf_update" _bpf-word g "drop" _bpf-word
                g "dup" _bpf-word g md __b-push g "bpf_find" _bpf-word
                g "dup" _bpf-word g "not" _bpf-word g label __b-if-zero
                # no room
                g "k" 4 __bl2 __b-push g "alloc" _bpf-word
                g "stack" __bg list-last let f in
                    g "k" m "index" __bg __bl2 __b-push g "u32!" _bpf-word
                    g f __b-push g "m" "bpf_lost_counts" __bl2 __b-push g "bpf_find" _bpf-word
                end
                label "x" string-append let none in
                    g "dup" _bpf-word g none __b-if-zero
                    g "dup" _bpf-word g "k" 1 __bl2 __b-push g "atomic_add" _bpf-word g "drop" _bpf-word
                    g none __b-label
                end
                g "drop" _bpf-word
                g label __b-label
                g "nip" _bpf-word
            end
        end
    end
end
compile-only

# ---- The words ------------------------------------------------------------------------------------

#__b-stack-word [*, s | word] -> [* | done]
# The words that only move cells: how many they take, and which of those, counted
# from the deepest, they leave.
word __b-stack-word
    let s w in
        w "dup" string-equal? if 1 "0 0"
        elif w "drop" string-equal? w "ignore" string-equal? or if 1 ""
        elif w "swap" string-equal? if 2 "1 0"
        elif w "over" string-equal? if 2 "0 1 0"
        elif w "nip" string-equal? if 2 "1"
        elif w "tuck" string-equal? if 2 "1 0 1"
        elif w "rot" string-equal? if 3 "1 2 0"
        elif w "-rot" string-equal? if 3 "2 0 1"
        elif w "2dup" string-equal? if 2 "0 1 0 1"
        elif w "2drop" string-equal? w "free" string-equal? or if 2 ""
        elif w "2swap" string-equal? if 4 "2 3 0 1"
        elif w "2over" string-equal? if 4 "0 1 2 3 0 1"
        elif w "3dup" string-equal? if 3 "0 1 2 0 1 2"
        else 0 ret end
        let n out in
            s list-length n < if -1 ret end
            s s list-length n - s list-length list-slice let top in
                n for s list-pop 2drop drop end
                out "" string-equal? not if
                    out " " string-split let l in
                        l list-length for i in s top l i list-get try-string>int drop list-get list-append drop end
                    end
                end
            end
            1
        end
    end
end
compile-only

#__b-memory-word [* | word] -> [*, bytes | how]
# how: 1 reads, 2 reads with the sign, 3 writes, 0 none of these.
word __b-memory-word
    let w in
        w "@" string-equal? if 8 1 ret end
        w "!" string-equal? if 8 3 ret end
        w "u8@" string-equal? w "c@" string-equal? or if 1 1 ret end
        w "u8!" string-equal? w "c!" string-equal? or if 1 3 ret end
        w "u16@" string-equal? if 2 1 ret end
        w "i16@" string-equal? if 2 2 ret end
        w "u16!" string-equal? if 2 3 ret end
        w "u32@" string-equal? if 4 1 ret end
        w "i32@" string-equal? if 4 2 ret end
        w "u32!" string-equal? if 4 3 ret end
        w "i8@" string-equal? if 1 2 ret end
        0 0
    end
end
compile-only

#__b-frame [*, g, kind | n] -> [* | frame]
# The nth open frame of the kind, from the innermost, or nil.
word __b-frame
    let g kind n in
        g "frames" __bg let fs in
            fs list-length for i in
                fs fs list-length 1 - i - list-get let f in
                    f 0 list-get kind string-equal? if
                        n 0 == if f ret end
                        n 1 - n!
                    end
                end
            end
        end
        nil
    end
end
compile-only

#__b-leave [*, g | kind] -> [* | frame]
# The innermost frame, which is to be of the kind, closed.
word __b-leave
    let g kind in
        g "frames" __bg list-pop if
            nip dup 0 list-get kind string-equal? if
                let f in g "top" f list-last g "floor" __bg max __bs f end
                ret
            end drop
        else 2drop end
        g "takes from the return stack what was not put there by it" _bpf-fail
        nil
    end
end
compile-only

#__b-word [*, g | word] -> [* | known]
# Writes what a word of the language does.  (It is called by itself for the parts
# of larger ones.)
word __b-word
    let g w in
        g "stack" __bg w __b-stack-word dup if 0 < if g "takes a cell that is not on the stack" _bpf-fail end 1 ret end drop
        w __b-memory-word let bytes how in
            how 3 == if g bytes __b-store 1 ret end
            how if g bytes how 2 == __b-fetch 1 ret end
        end
        w __b-alu let code commutes in
            code if g w code commutes __b-binary 1 ret end
        end
        w __b-cond nip nil? not if g w __b-compare 1 ret end
        w "not" string-equal? if g "k" 0 __bl2 __b-push g "==" __b-compare 1 ret end
        w "and" string-equal? w "or" string-equal? or if
            g __b-flag g "swap" _bpf-word g __b-flag
            g w "and" string-equal? if "band" else "bor" end _bpf-word
            1 ret
        end
        w "neg" string-equal? if g 0x87 0 __b-unary 1 ret end
        w "bnot" string-equal? if g "k" -1 __bl2 __b-push g "bxor" _bpf-word 1 ret end
        w "bitnot" string-equal? if g "k" 1 __bl2 __b-push g "bxor" _bpf-word 1 ret end
        w "inc" string-equal? if g "k" 1 __bl2 __b-push g "+" _bpf-word 1 ret end
        w "dec" string-equal? if g "k" 1 __bl2 __b-push g "-" _bpf-word 1 ret end
        w "cells" string-equal? if g "k" 3 __bl2 __b-push g "shl" _bpf-word 1 ret end
        w "abs" string-equal? if g "dup" _bpf-word g "neg" _bpf-word g ">" __b-pick-one 1 ret end
        w "min" string-equal? if g "<" __b-pick-one 1 ret end
        w "max" string-equal? if g ">" __b-pick-one 1 ret end
        w "umin" string-equal? if g "u<" __b-pick-one 1 ret end
        w "umax" string-equal? if g "u>" __b-pick-one 1 ret end
        w "zext32" string-equal? if g __b-pops let k in g k __b-own let r in g 0xbc r r 0 0 __b-emit end g k __b-held g __b-done g swap __b-push end 1 ret end
        w "sext32" string-equal? if 32 elif w "sext16" string-equal? if 48 elif w "sext8" string-equal? if 56 else 0 end let n in
            n if g 0x67 n __b-unary g 0xc7 n __b-unary 1 ret end
        end
        w "be16@" string-equal? if 2 elif w "be32@" string-equal? if 4 elif w "be64@" string-equal? if 8 else 0 end let n in
            n if g n 0 __b-fetch g 0xdc n 8 * __b-unary 1 ret end
        end
        w "+!" string-equal? if
            g "over" _bpf-word g "@" _bpf-word g "+" _bpf-word g "!" _bpf-word 1 ret
        end
        w "alloc" string-equal? if g __b-alloc 1 ret end
        w "atomic_add" string-equal? if g 0x01 __b-atomic 1 ret end
        w "atomic_xchg" string-equal? if g 0xe1 __b-atomic 1 ret end
        w "bpf_at" string-equal? if g __b-at 1 ret end
        w __b-helper let number args result gpl in
            number if
                gpl g "gpl" __bg not and if
                    g "`" w string-append "` is for programs under the GPL: say so with `bpf-license \"GPL\"`" string-append _bpf-fail
                end
                g number args result __b-call 1 ret
            end
        end
        "bpf.map " w string-append ct-store-has? if g "m" w __bl2 __b-push 1 ret end
        0
    end
end
compile-only

word _bpf-word __b-word drop end
compile-only

#__b-frame-word [*, g | word] -> [* | known]
# The words of lets, fors and the return stack.
word __b-frame-word
    let g w in
        w "__with_enter_" string-starts-with? if
            w "_" string-split list-last try-string>int drop let n in
                g "top" __bg let was in
                    g n 8 * __b-room let off in g "frames" __bg "with" off was __bl3 list-append drop end
                end
            end
            1 ret
        end
        w "__with_leave" string-equal? if g "with" __b-leave drop 1 ret end
        w "__wl_" string-starts-with? if
            w "_" string-split let p in
                g "with" p p list-length 2 - list-get try-string>int drop __b-frame
                p list-last try-string>int not if g "too many locals" _bpf-fail end
                let f k in
                    f nil? if g "a local outside of its block" _bpf-fail end
                    g "f" f __b1 k 8 * + __bl2 __b-push
                end
            end
            1 ret
        end
        w "__loop_index_" string-starts-with? if
            g "for" w "_" string-split list-last try-string>int drop __b-frame let f in
                f nil? if g "a for's index outside of it" _bpf-fail end
                g "f" f __b1 __bl2 __b-push g "@" _bpf-word
            end
            1 ret
        end
        w ">r" string-equal? if
            g "top" __bg let was in
                g 8 __b-room let off in
                    g "f" off __bl2 __b-push g "swap" _bpf-word g "!" _bpf-word
                    g "frames" __bg "r" off was __bl3 list-append drop
                end
            end
            1 ret
        end
        w "r@" string-equal? w "r>" string-equal? or if
            g "frames" __bg let fs in
                fs list-length 0 > if fs list-last 0 list-get "r" string-equal? else 0 end not if
                    g "`" w string-append "` reads what was not put there by `>r`: a for's index is read by its name (`for i in`)" string-append _bpf-fail
                end
                g "f" fs list-last __b1 __bl2 __b-push g "@" _bpf-word
            end
            w "r>" string-equal? if g "r" __b-leave drop end
            1 ret
        end
        w "rdrop" string-equal? if g "r" __b-leave drop 1 ret end
        0
    end
end
compile-only

#__b-refused [*, g | word] -> [*]
word __b-refused
    let g w in
        "`" w string-append "`" string-append let q in
            w "syscall" string-starts-with? w "_linux_" string-starts-with? or if
                g "that is a system call: a program in the kernel makes none, only the helpers of bpf.sl" _bpf-fail ret
            end
            w "call" string-equal? w "jmp" string-equal? or w "qcall" string-equal? or if
                g q " calls an address: a BPF program calls words by their names only" string-append _bpf-fail ret
            end
            w "pick" string-equal? w "rpick" string-equal? or w "depth" string-equal? or if
                g q " reaches into the stack by a number: name the values with let" string-append _bpf-fail ret
            end
            g q " is written in assembly or in C, which a BPF program cannot run" string-append _bpf-fail
        end
    end
end
compile-only

#_bpf-ops [*, g | def] -> [*]
# Writes a word's operations: the program's own, or those of one it calls.
word _bpf-ops
    let g d in
        d ct-def-name let name in
            g "calls" __bg let calls in
                calls list-length for i in
                    calls i list-get "def" __bg ct-def-name name string-equal? if
                        g "`" name string-append "` calls itself, and a BPF program has no recursion: write a for" string-append _bpf-fail
                    end
                end
                calls list-length 30 > if g "words call words more than 30 deep" _bpf-fail end
                g "ids" g "ids" __bg 1 + __bs
                map-new "def" d map-set "op" nil map-set "id" g "ids" __bg map-set let c in
                    calls c list-append drop
                    d ct-def-ops let ops in
                        ops nil? if calls list-pop 2drop drop g name __b-refused ret end
                        ops list-length for i in
                            c "op" ops i list-get __bs
                            g ops i list-get __b-op
                        end
                    end
                end
                g "ret" __b-label-name let label in
                    # (with no `ret` in it there is nothing to meet: a constant stays one)
                    g "labels" __bg label map-has? if g label __b-label end
                end
                calls list-pop 2drop drop
            end
        end
    end
end
compile-only

#__b-call-word [*, g | word] -> [*]
word __b-call-word
    let g w in
        g w __b-frame-word if ret end
        g w _bpf-word? if ret end
        w ct-definition-get-by-name if "handle" __bg else drop nil end let h in
            h nil? if g w __b-refused ret end
            g h _bpf-ops
        end
    end
end
compile-only

word _bpf-word? __b-word end
compile-only

#__b-op [*, g | op] -> [*]
word __b-op
    let g op in
        # (code nothing reaches is not written, nor looked at)
        op "op" __bg op "data" __bg let what data in
            what "label" string-equal? if g g data __b-label-name __b-label ret end
            g "live" __bg not if
                # but the frames it opens and closes hold no code
                what "for_end" string-equal? if g g data "end" __bg __b-label-name __b-label end
                ret
            end
            what "word" string-equal? if g data __b-call-word ret end
            what "literal" string-equal? if
                data repr try-string>int nip not if g "a text or a float: a BPF program has whole numbers only" _bpf-fail ret end
                g "k" data __bl2 __b-push ret
            end
            what "branch_zero" string-equal? if g g data __b-label-name __b-if-zero ret end
            what "jump" string-equal? if g g data __b-label-name __b-goto ret end
            what "ret" string-equal? if g g "ret" __b-label-name __b-goto ret end
            what "for_begin" string-equal? if g data __b-for ret end
            what "for_end" string-equal? if g data __b-for-end ret end
            what "for_drop" string-equal? if g "for" __b-leave drop ret end
            what "match_select" string-equal? if g "`match` is not known here: write if and elif" _bpf-fail ret end
            what "word_ptr" string-equal? if g "the address of a word: a BPF program calls words by their names only" _bpf-fail ret end
            what "list_begin" string-equal? if g "a list is the program's data, which the kernel does not have: use a map" _bpf-fail ret end
            g "this (" what string-append ") is not known here" string-append _bpf-fail
        end
    end
end
compile-only

#__b-for [*, g | labels] -> [*]
# The index is at r10, and the limit too when it is not a number known now.
word __b-for
    let g labels in
        g labels "end" __bg __b-label-name g "top" __bg let ends was in
            g "stack" __bg list-length 0 == if g "takes a cell that is not on the stack" _bpf-fail end
            g "stack" __bg list-last dup "k" __bd-is? if __b1 __b-int32? else drop 0 end let known in
                g 16 __b-room let off in
                    known if g __b-pop else
                        g "dup" _bpf-word
                        g "f" off 8 + __bl2 __b-push g "swap" _bpf-word g "!" _bpf-word
                        g "k" 0 __bl2 __b-push g ">" _bpf-word
                        nil
                    end
                    let limit in
                        limit nil? if g ends __b-if-zero
                        elif limit __b1 1 < if g ends __b-goto ret end
                        g 1 __b-flush
                        g 0x7a 10 0 off 0 __b-emit
                        g "frames" __bg "for" off limit __bl3 was list-append list-append drop
                    end
                end
            end
        end
        g g labels "loop" __bg __b-label-name __b-label
    end
end
compile-only

#__b-for-end [*, g | labels] -> [*]
word __b-for-end
    let g labels in
        g 1 __b-flush
        g labels "loop" __bg __b-label-name g "for" 0 __b-frame let loop f in
            f nil? if g "a for that ends inside another block" _bpf-fail end
            f __b1 f 2 list-get let off limit in
                g 0x79 1 10 off 0 __b-emit
                g 0x07 1 0 0 1 __b-emit
                g 0x7b 10 1 off 0 __b-emit
                limit nil? if
                    g 0x79 2 10 off 8 + 0 __b-emit
                    g 0xcd 1 2 0 loop __b-jump
                else
                    g 0xc5 1 0 limit __b1 loop __b-jump
                end
            end
        end
        g "for" __b-leave drop
        g g labels "end" __bg __b-label-name __b-label
    end
end
compile-only

# ---- Whole programs ----------------------------------------------------------------------------------

#_bpf-compile [*, name | def] -> [* | g]
# The word def as a program: a map with its instructions.
word _bpf-compile
    let name def in
        map-new let g in
            g "name" name __bs
            g "def" def __bs
            "lo hi pos stack held frames jumps maps spares calls" " " string-split let ks in
                ks list-length for i in g ks i list-get list-new __bs end
            end
            "labels places homes" " " string-split let ks in
                ks list-length for i in g ks i list-get map-new __bs end
            end
            g "top" 0 __bs g "floor" 0 __bs g "ids" 0 __bs g "kept" -1 __bs g "live" 1 __bs
            "bpf.license" "" ct-store-get-or let l in
                g "gpl" l "GPL" string-contains? __bs
            end
            # the context comes in r1
            g "r" 1 __bl2 __b-push
            g def _bpf-ops
            # (for what is said of the program's end)
            g "calls" __bg map-new "def" def map-set "op" def ct-def-ops list-last map-set "id" 0 map-set list-append drop
            g "live" __bg not if g "it never ends" _bpf-fail end
            g "stack" __bg list-length let n in
                n 1 != if
                    g "it leaves " n int>string string-append " cells, and a program leaves one, what it returns to the kernel ([* | ctx] -> [* | n])" string-append _bpf-fail
                end
            end
            g __b-pops let k in g k __b-own let r in r 0 != if g 0xbf 0 r 0 0 __b-emit end end end
            g 0x95 0 0 0 0 __b-emit
            g "jumps" __bg let js in
                js list-length for i in
                    js i list-get dup 0 list-get swap 1 list-get let at label in
                        g "labels" __bg label __bg "at" __bg at - 1 - let far in
                            far 32767 > far -32768 < or if g "it is too long: a jump of more than 32767 instructions" _bpf-fail end
                            g "lo" __bg at g "lo" __bg at list-get far 0xffff band 16 shl bor list-set drop
                        end
                    end
                end
            end
            g
        end
    end
end
compile-only

#__b-text [* | s] -> [* | asm]
# A text as nasm's db takes it, with a 0 after it.
word __b-text
    "db `" swap "\\" "\\\\" string-replace "`" "\\`" string-replace string-append "`, 0\n" string-append
end
compile-only

#__b-numbers [*, list | per] -> [* | asm]
# Lines of `dd` with the numbers.
word __b-numbers
    let l per in
        list-new let out in
            l list-length for i in
                i per % 0 == if out i 0 > if "\n    dd " else "    dd " end list-append drop else out ", " list-append drop end
                out l i list-get int>string list-append drop
            end
            out "\n" list-append "" string-join
        end
    end
end
compile-only

#__b-data [* | g] -> [*]
# The program's description and its code, in the program's data (BpfProg in
# bpf.sl has the cells).
word __b-data
    let g in
        g "name" __bg gvars-label "_bpf" string-append let label in
            list-new let out in
                out "align 8\n" list-append
                label list-append ":\n    dq " list-append
                label list-append ".name, " list-append
                g "name" __bg string-utf8-length int>string list-append ", " list-append
                label list-append ".code, " list-append
                g "lo" __bg list-length int>string list-append ", " list-append
                label list-append ".section, " list-append
                g "section" __bg string-utf8-length int>string list-append ", " list-append
                label list-append ".license, " list-append
                label list-append ".maps, " list-append
                g "maps" __bg list-length int>string list-append ", " list-append
                label list-append ".places, " list-append
                label list-append ".pos, -1, -1\n" list-append
                # which instruction names which map
                label list-append ".maps:\n" list-append drop
                g "maps" __bg let ms in
                    ms list-length for i in
                        ms i list-get let m in
                            out "    dq " list-append m 0 list-get int>string list-append ", " list-append
                            m 1 list-get gvars-label list-append "_map\n" list-append drop
                        end
                    end
                end
                list-new let ds in
                    g "lo" __bg list-length for i in
                        ds g "lo" __bg i list-get list-append g "hi" __bg i list-get list-append drop
                    end
                    out label list-append ".code:\n" list-append ds 16 __b-numbers list-append
                    label list-append ".pos:\n" list-append g "pos" __bg 32 __b-numbers list-append drop
                end
                g "places" __bg map-keys let ps in
                    out label list-append ".places:\n" list-append drop
                    ps list-length for i in
                        out "    dq " list-append label list-append ".p" list-append i int>string list-append "\n" list-append drop
                    end
                    ps list-length for i in
                        out label list-append ".p" list-append i int>string list-append ": " list-append ps i list-get __b-text list-append drop
                    end
                end
                out label list-append ".name: " list-append g "name" __bg __b-text list-append
                label list-append ".section: " list-append g "section" __bg __b-text list-append
                label list-append ".license: " list-append "bpf.license" "" ct-store-get-or __b-text list-append drop
                out "" string-join ct-output-append-data
            end
        end
    end
end
compile-only

#_bpf-checked [* | event] -> [*]
# Writes the programs, once the stack effects are checked.
word _bpf-checked
    drop
    "bpf.written" ct-store-has? if ret end
    "bpf.written" 1 ct-store-set
    "bpf" ct-defs-tagged let ps in
        ps list-length for i in
            ps i list-get let h in
                h ct-def-name h _bpf-compile let g in
                    g "section" h ct-tags-of "bpf" __bg __bs
                    # (what the program never loads is checked, but not in it)
                    h ct-def-name "_bpf" string-append ct-definition-get-by-name if "handle" __bg ct-def-reached? else drop 1 end
                    "main" ct-definition-exists? not or if g __b-data else
                        "align 8\n" h ct-def-name gvars-label string-append "_bpf:\n" string-append ct-output-append-data
                    end
                end
            end
        end
    end
end
on-event "program.checked"

# ---- What a source file says --------------------------------------------------------------------------

#__b-wrong [*, message | token] -> [*]
word __b-wrong
    let msg tok in
        "error" "bpf-invalid" "ct_diagnostic" nil msg tok token-origin list-new diagnostic-new ct-diagnostic-raise
    end
end
compile-only

#__b-quoted [* | token] -> [* | text]
# What a string literal holds.
word __b-quoted
    dup token-lexeme let tok s in
        s "\"" string-starts-with? s string-length 2 > and not if "a text in quotes is expected here" tok __b-wrong end
        tok 1 s string-length 1 - token-slice token-lexeme
    end
end
compile-only

#__b-section? [* | s] -> [* | flag]
word __b-section?
    let s in
        "tracepoint/ raw_tracepoint/ kprobe/ kretprobe/" " " string-split let ks in
            ks list-length for i in
                s ks i list-get string-starts-with? if
                    s string-length ks i list-get string-length > ret
                end
            end
        end
        s "cgroup/ingress" string-equal? s "cgroup/egress" string-equal? or
    end
end
compile-only

#_bpf-program [* | h] -> [*]
# `bpf-program "SECTION"` after a word: NAME_bpf is its description.
word _bpf-program
    ct-parser-consume dup __b-quoted let h tok section in
        section __b-section? not if
            "a BPF program is run at \"tracepoint/GROUP/NAME\", \"raw_tracepoint/NAME\", \"kprobe/FUNCTION\", \"kretprobe/FUNCTION\", \"cgroup/ingress\" or \"cgroup/egress\"" tok __b-wrong
        end
        ct-program-events? not if "a BPF program needs a program that is compiled, not an eval" tok __b-wrong end
        h "bpf" section ct-def-tag
        h ct-def-name let name in
            ":asm " name string-append "_bpf [*] -> [* | p:BpfProg:rax] { lea rax, [rel " string-append
            name gvars-label string-append "_bpf] } ;" string-append
            "<bpf.sl>" ct-tokenizer-run list-new let toks new in
                toks list-length for i in new tok toks i list-get token-lexeme token-with-lexeme list-append drop end
                new ct-parser-inject
            end
        end
    end
end
compile-only

#bpf-license [*] -> [*]
# `bpf-license "GPL"`: the licence of this file's BPF programs, which the kernel
# asks for.  Some helpers are for programs under the GPL only.
word bpf-license
    "bpf.license" ct-parser-consume __b-quoted ct-store-set
end
immediate
compile-only

#__b-kind [* | name] -> [* | number]
# The kernel's number for a kind of map, 0 when there is none of that name.
word __b-kind
    let k in
        k "hash" string-equal? if 1 ret end
        k "array" string-equal? if 2 ret end
        k "percpu-hash" string-equal? if 5 ret end
        k "percpu-array" string-equal? if 6 ret end
        k "lru-hash" string-equal? if 9 ret end
        k "ring" string-equal? if 27 ret end
        0
    end
end
compile-only

#__b-bytes [* | token] -> [* | n]
# The bytes of a type: a number, u8 to u64, int, or a struct read before.
word __b-bytes
    dup token-lexeme let tok name in
        name try-string>int if dup 1 < if "a type of no bytes" tok __b-wrong end ret end drop
        "i8 u8" " " string-split name list-contains? if 1 ret end
        "i16 u16" " " string-split name list-contains? if 2 ret end
        "i32 u32" " " string-split name list-contains? if 4 ret end
        "i64 u64 int ptr" " " string-split name list-contains? if 8 ret end
        ct-program-types let ts in
            ts list-length for i in
                ts i list-get let t in t "name" __bg name string-equal? if t "size" __bg ret end end
            end
        end
        "'" name string-append "' is no type of a map: write a number of bytes, u8 to u64, int, or a struct defined before" string-append tok __b-wrong
        0
    end
end
compile-only

#bpf-map [*] -> [*]
# `bpf-map NAME hash KEY VALUE ENTRIES` (lru-hash and percpu-hash too),
# `bpf-map NAME array VALUE ENTRIES` (percpu-array too), `bpf-map NAME ring BYTES`.
word bpf-map
    ct-parser-consume ct-parser-consume dup token-lexeme __b-kind let nt kt kind in
        kind 0 == if
            "'" kt token-lexeme string-append "' is no kind of map: hash, lru-hash, percpu-hash, array, percpu-array or ring" string-append kt __b-wrong
        end
        kind 27 == if 0 0
        elif kind 2 == kind 6 == or if 4 ct-parser-consume __b-bytes
        else ct-parser-consume __b-bytes ct-parser-consume __b-bytes end
        ct-parser-consume dup token-lexeme try-string>int not if drop 0 end
        let key value et n in
            n 1 < if "how many entries (for a ring, bytes) is a number of 1 or more" et __b-wrong end
            kind 27 == if
                n 4096 < n n 1 - band 0 != or if "a ring's bytes are a power of 2, 4096 or more" et __b-wrong end
            end
            "bpf.maps" 0 ct-store-get-or let index in
                index 63 > if "more than 64 maps" nt __b-wrong end
                "bpf.maps" index 1 + ct-store-set
                nt token-lexeme let name in
                    "bpf.map " name string-append
                    map-new "name" name map-set "kind" kind map-set "key" key map-set "value" value map-set
                    "entries" n map-set "index" index map-set
                    ct-store-set
                    name gvars-label "_map" string-append let label in
                        "align 8\n" label string-append ": dq " string-append
                        kind int>string string-append ", " string-append
                        key int>string string-append ", " string-append
                        value int>string string-append ", " string-append
                        n int>string string-append ", " string-append
                        index int>string string-append ", " string-append
                        label string-append ".name, -1, 0, 0, 0, 0\n" string-append
                        label string-append ".name: " string-append name __b-text string-append
                        ct-output-append-data
                        ":asm " name string-append " [*] -> [* | m:BpfMap:rax] { lea rax, [rel " string-append
                        label string-append "] } ;" string-append
                        "<bpf.sl>" ct-tokenizer-run list-new let toks new in
                            toks list-length for i in new nt toks i list-get token-lexeme token-with-lexeme list-append drop end
                            new ct-parser-inject
                        end
                    end
                end
            end
        end
    end
end
immediate
compile-only

#__bpf-forms [*] -> [*]
word __bpf-forms
    "bpf-map NAME" ct-parser-register-definition-form
    "bpf-program" "_bpf-program" "suffix" list-new "word" list-append ct-modifier-define
end
compile-only
compile-time __bpf-forms
