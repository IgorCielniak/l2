import ../../stdlib/stdlib.sl
import ../../stdlib/arena.sl

# --check-memory: arena_alloc's blocks have guards too; they are checked
# when the arena gives them back: arena_release (the blocks since the
# mark), arena_reset and arena_free.
# (The writes out of bounds are those of an :asm word, which --check-memory=full
# does not check as they happen: the report is the same there.)

#put-byte [*, addr:ptr | byte] -> [*]
:asm put-byte [*, addr:ptr:rax | byte:rcx] -> [*] { mov [rax], cl } ;

#scribble [*, addr | n] -> [*]
# Writes byte n of the block.
word scribble + 1 put-byte end

#round [* | arena] -> [* | chunks]
# A block written one past its end, released: the arena's chunks then.
word round
    dup arena_mark
    let a m in
        a 40 arena_alloc 40 scribble       # past the end
        a 16 arena_alloc 15 scribble       # in bounds
        a m arena_release
        a arena_chunks
    end
end noinline

word main
    4096 arena_new
    dup 100 arena_alloc drop
    dup round puti cr                       # 1
    dup 3000 arena_alloc 100 scribble
    dup 5000 arena_alloc drop               # a chunk of its own
    dup 24 8 arena_alloc_aligned -1 scribble
    arena_reset
    arena_free
    "done" puts
    0
end
