import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl

# --check-memory: a freed block is filled with 0xfd and kept in the
# quarantine; a write into it afterwards is found at exit (here) or when
# it leaves the quarantine.  (The write is that of an :asm word, which
# --check-memory=full does not check as it happens: the report is the same
# there.)

#put-cell [*, addr:ptr | x] -> [*]
:asm put-cell [*, addr:ptr:rax | x:rcx] -> [*] { mov [rax], rcx } ;

#stale [*] -> [* | addr]
# A block, freed: a pointer into it kept (its 9th byte).
word stale 32 halloc dup hfree 8 + end noinline

word main
    stale
    0x4847464544434241 put-cell         # bytes 8 to 15 of the freed block
    "end of main" puts
    0
end
