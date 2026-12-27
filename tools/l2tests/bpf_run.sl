# bpf_run - runs BPF programs of libs/bpf.sl without the kernel, for test_bpf.sl
#
#   ctx f_bpf bpf_run        # what the program leaves
#
# An interpreter of the instructions as the kernel's documents describe them, not as
# bpf_code.sl writes them: what the two do not agree on is an error.  Addresses are
# those of this program; the 512 bytes of stack are filled with rubbish first, and
# so are the registers a helper overwrites.  Maps are tables here (fake_find,
# fake_update, fake_delete), so that no kernel is asked.

import ../../stdlib/stdlib.sl
import ../../stdlib/hash.sl
import ../../libs/bpf.sl

global br-regs                      # r0 to r10
global br-stack
global br-maps                      # the tables: next, the BpfMap, how many, entries

#br_die [*, n:int | what:str] -> [*]
word br_die let n what:str in n what "bpf_run: %s (%d)" sprintf eputs 97 exit end end

# ---- Maps ------------------------------------------------------------------------

#fake_map [* | m:BpfMap] -> [* | t:ptr]
word fake_map
    let m in
        br-maps@ let t in
            while t do t 8 + @ m == if t ret end t @ t! end
        end
        m BpfMap.key@ m BpfMap.value@ + 16 + m BpfMap.entries@ * 24 + let n in
            n alloc let t in
                t n memzero
                t br-maps@ ! t 8 + m !
                t br-maps!
                # (every key of an array is there)
                m BpfMap.kind@ dup 2 == swap 6 == or if
                    t 16 + m BpfMap.entries@ !
                    m BpfMap.entries@ for i in t i fake_entry i u32! end
                end
                t
            end
        end
    end
end

#fake_entry [*, t:ptr | i:int] -> [* | at:ptr]
# Entry i: its key, then at a multiple of 8 its value.
word fake_entry
    let t i in
        t 8 + @ as BpfMap let m in
            t 24 + i m BpfMap.key@ 7 + -8 band m BpfMap.value@ 7 + -8 band + * +
        end
    end
end

#fake_find [*, key:ptr | m:BpfMap] -> [* | value:ptr]
word fake_find
    let key m in
        m fake_map let t in
            t 16 + @ for i in
                t i fake_entry let at in
                    at key m BpfMap.key@ memeq if at m BpfMap.key@ 7 + -8 band + ret end
                end
            end
        end
        0
    end
end

#fake_update [*, m:BpfMap, key:ptr, value:ptr | flags:int] -> [* | res:int]
word fake_update
    let m key value flags in
        key m fake_find let at in
            at flags 1 == and if -17 ret end
            at 0 == flags 2 == and if -2 ret end
            at if at value m BpfMap.value@ memcpy 2drop 0 ret end
        end
        m fake_map let t in
            t 16 + @ m BpfMap.entries@ >= if -7 ret end
            t t 16 + @ fake_entry let at in
                at key m BpfMap.key@ memcpy 2drop
                at m BpfMap.key@ 7 + -8 band + value m BpfMap.value@ memcpy 2drop
            end
            t 16 + dup @ 1 + !
        end
        0
    end
end

#fake_delete [*, m:BpfMap | key:ptr] -> [* | res:int]
word fake_delete
    let m key in
        m fake_map let t in
            t 16 + @ for i in
                t i fake_entry key m BpfMap.key@ memeq if
                    t 16 + dup @ 1 - !
                    t i fake_entry t t 16 + @ fake_entry over t 0 fake_entry t 1 fake_entry - abs memmove drop
                    0 ret
                end
            end
        end
        -2
    end
end

# ---- Instructions --------------------------------------------------------------------

#r [* | n:int] -> [* | x]
word r cells br-regs@ + @ end

#r! [*, n:int | x] -> [*]
word r! let n x in n 9 > if n "a write to the frame's register" br_die end br-regs@ n cells + x ! end end

#br_alu [*, op:int, a, b, signed:int | wide:flag] -> [* | x]
word br_alu
    let op a b signed wide in
        op 0x00 == if a b +
        elif op 0x10 == if a b -
        elif op 0x20 == if a b *
        elif op 0x30 == if b 0 == if 0 elif signed if b -1 == if a neg else a b / end else a b u/ end
        elif op 0x40 == if a b bor
        elif op 0x50 == if a b band
        elif op 0x60 == if a b wide if 63 else 31 end band shl
        elif op 0x70 == if a b wide if 63 else 31 end band shr
        elif op 0x80 == if a neg
        elif op 0x90 == if b 0 == if a elif signed if b -1 == if 0 else a b % end else a b u% end
        elif op 0xa0 == if a b bxor
        elif op 0xb0 == if b
        elif op 0xc0 == if a b wide if 63 else 31 end band sar
        else op "an operation that does not exist" br_die 0 end
    end
end

#br_holds [*, op:int, a | b] -> [* | flag:flag]
word br_holds
    let op a b in
        op 0x00 == if 1
        elif op 0x10 == if a b ==
        elif op 0x20 == if a b u>
        elif op 0x30 == if a b u>=
        elif op 0x40 == if a b band 0 !=
        elif op 0x50 == if a b !=
        elif op 0x60 == if a b >
        elif op 0x70 == if a b >=
        elif op 0xa0 == if a b u<
        elif op 0xb0 == if a b u<=
        elif op 0xc0 == if a b <
        elif op 0xd0 == if a b <=
        else op "a jump that does not exist" br_die 0 end
    end
end

#br_bytes [* | code:int] -> [* | n:int]
word br_bytes
    0x18 band dup 0 == if drop 4 elif dup 8 == if drop 2 elif 0x10 == if 1 else 8 end
end

#br_at [*, base:int, off:int | n:int] -> [* | at:ptr]
# The address of n bytes; on the stack it is inside of the frame and even.
word br_at
    let base off n in
        base r off + let at in
            base 10 == if
                at br-stack@ < at n + br-stack@ 512 + > or if off "outside of the stack" br_die end
                at n % 0 != if off "not at a multiple of its size" br_die end
            end
            at
        end
    end
end

#br_fetch [*, at:ptr | n:int] -> [* | x]
word br_fetch let at n in n 1 == if at u8@ elif n 2 == if at u16@ elif n 4 == if at u32@ else at @ end end end

#br_store [*, at:ptr, n:int | x] -> [*]
word br_store let at n x in n 1 == if at x u8! elif n 2 == if at x u16! elif n 4 == if at x u32! else at x ! end end end

#br_call [* | nr:int] -> [* | x]
word br_call
    let nr in
        nr 1 == if 2 r 1 r as BpfMap fake_find
        elif nr 2 == if 1 r as BpfMap 2 r 3 r 4 r fake_update
        elif nr 3 == if 1 r as BpfMap 2 r fake_delete
        elif nr 5 == if 1000
        elif nr 8 == if 3
        elif nr 14 == if 77 32 shl 78 bor
        elif nr 113 == if 1 r 3 r 2 r memcpy 2drop 0
        else nr "a helper that is not here" br_die 0 end
    end
end

#bpf_run [*, ctx:ptr | p:BpfProg] -> [* | x]
word bpf_run
    0 0 let ctx p pc steps in
        br-stack@ 0 == if 520 alloc 7 + -8 band br-stack! 88 alloc br-regs! end
        br-stack@ 512 0xa5 memset
        11 for i in br-regs@ i cells + 0x5a5a5a5a5a ! end
        1 ctx r!
        br-regs@ 80 + br-stack@ 512 + !
        begin
            pc 0 < pc p BpfProg.count@ >= or if pc "outside of the program" br_die end
            steps 1 + steps! steps 1000000 > if pc "it does not end" br_die end
            p BpfProg.code@ pc cells + let at in
                at u8@ at 1 + u8@ 15 band at 1 + u8@ 4 shr at 2 + i16@ at 4 + i32@
                let code dst src off imm in
                    pc 1 + pc!
                    code 7 band let class in
                        class 7 == class 4 == or if
                            code 0xf0 band let op in
                                op 0xd0 == if
                                    imm 16 == if dst r 0xffff band dup 8 shl swap 8 shr bor 0xffff band
                                    elif imm 32 == if br-regs@ dst cells + be32@ else br-regs@ dst cells + be64@ end
                                    let x in dst x r! end
                                else
                                    op 0x80 == if dst r 0 else dst r code 8 band if src r else imm end end let a b in
                                        class 7 == if op a b off 1 br_alu
                                        else op a zext32 b zext32 0 0 br_alu zext32 end
                                    end
                                    let x in dst x r! end
                                end
                            end
                        elif class 5 == if
                            code 0xf0 band let op in
                                op 0x80 == if
                                    imm br_call let x in
                                        6 for i in i 0x77777777777 r! end
                                        0 x r!
                                    end
                                elif op 0x90 == if 0 r ret
                                else
                                    code 8 band if src r else imm end let b in
                                        op dst r b br_holds if pc off + pc! end
                                    end
                                end
                            end
                        elif code 0x18 == if
                            src 1 == if
                                # the map this instruction names
                                0 p BpfProg.maps_len@ for i in
                                    p BpfProg.maps@ i 16 * + let m in m @ pc 1 - == if drop m 8 + @ end end
                                end
                                dup 0 == if pc "a map that has no name" br_die end
                            else at 4 + u32@ at 12 + u32@ 32 shl bor end
                            let x in dst x r! end
                            pc 1 + pc!
                        elif class 1 == if
                            code br_bytes let n in src off n br_at n br_fetch let x in dst x r! end end
                        elif class 2 == if
                            code br_bytes let n in dst off n br_at n imm br_store end
                        elif class 3 == if
                            code br_bytes let n in
                                dst off n br_at let to in
                                    code 0xe0 band 0xc0 == if
                                        to @ let old in
                                            imm 1 == if to old src r + ! elif imm 0xe1 == if to src r ! else imm "an atomic that is not here" br_die end
                                            src old r!
                                        end
                                    else to n src r br_store end
                                end
                            end
                        else code "a class that is not here" br_die end
                    end
                end
            end
        again
        0
    end
end
