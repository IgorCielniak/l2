# atomic - single cells that several threads read and write (threads.sl imports it)
#
#   global hits
#   hits 1 atomic_add drop          # no thread's 1 is lost
#   hits atomic_load
#
# A cell that is written for other threads to find what was written before it is written
# with atomic_store (or atomic_cas) and read with atomic_load: --check-threads then knows
# that the one comes before the other.  For more than a cell: threads.sl's mutexes.

import stdlib.sl

# Reads the cell at addr (an aligned load: atomic, and not reordered with
# later loads and stores).
[* | addr:ptr:rax] -> [* | any:rax]
:asm atomic_load { mov rax, [rax] }
;

# Writes x to the cell at addr, ordered with every load and store around
# it (xchg).
[*, addr:ptr:rdi | x:any:rax] -> [*]
:asm atomic_store { xchg [rdi], rax }
;

# Adds n to the cell at addr (lock xadd); the value before.
[*, addr:ptr:rdi | n:int:rax] -> [* | old:int:rax]
:asm atomic_add { lock xadd [rdi], rax }
;

# Subtracts n from the cell at addr; the value before.
[*, addr:ptr:rdi | n:int:rax] -> [* | old:int:rax]
:asm atomic_sub {
    neg rax
    lock xadd [rdi], rax
}
;

# Stores x in the cell at addr; the value it replaced.
[*, addr:ptr:rdi | n:int:rax] -> [* | old:any:rax]
:asm atomic_xchg { xchg [rdi], rax }
;

# When the cell at addr holds expected, stores new there and leaves 1;
# else leaves 0 and the cell unchanged (lock cmpxchg).
[*, addr:ptr:rdi, expected:any:rax | new:any:rcx] -> [* | bool:rax]
:asm atomic_cas {
    lock cmpxchg [rdi], rcx
    sete al
    movzx eax, al
}
;

# atomic_cas that leaves the value the cell held: expected when new was
# stored.
[*, addr:ptr:rdi, expected:a:rax | new:any:rcx] -> [* | expected:a]
:asm atomic_cmpxchg {
    lock cmpxchg [rdi], rcx
}
;

# A full memory barrier (mfence): no load or store moves across it.
[*] -> [*]
:asm atomic_fence { mfence }
;

# A hint for spin-wait loops (pause).
[*] -> [*]
:asm cpu_pause { pause }
;
