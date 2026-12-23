# Native code at compile time sees the memory compile-time code maps, as in
# a program: C functions read and write a buffer `alloc` made (qsort sorts
# one with a callback comparing its cells, which C calls back while it
# sorts; strcpy writes into one), mremap moves a mapping with its contents, a
# process forked at compile time has a copy of its own (what it writes and
# frees is not the parent's), a thread spawned at compile time runs, and
# `call w_NAME` in compile-time asm calls the word.  Each result is put in
# the program as a literal (l2c runs C in its own process; l2s in a helper
# that maps its memory, and the compile-time mappings are shared with it).
import stdlib.sl
import threads.sl

extern void qsort(void* base, long n, long size, void* cmp)
extern char* strcpy(char* dst, const char* src)

#by-cell [*, a | b] -> [* | order]
# qsort's comparison of two cells.
word by-cell @ swap @ swap - end
callback int by-cell(const void* a, const void* b)

#literal [* | n] -> [*]
# n put in the program where the immediate word calling it stands.
word literal
    ct-parser-current swap int>string token-with-lexeme
    list-new swap list-append ct-parser-inject
end compile-only

#SORTED [*] -> [*]
# 3 1 4 2 sorted by qsort: 1234.
word SORTED
    32 alloc
    with p in
        p @ 3 ! p @ 8 + 1 ! p @ 16 + 4 ! p @ 24 + 2 !
        p @ 4 8 by-cell.cb qsort
        p @ @ 1000 * p @ 8 + @ 100 * + p @ 16 + @ 10 * + p @ 24 + @ +
        p @ 32 free
    end
    literal
end
immediate compile-only

#FILLED [*] -> [*]
# The fifth byte strcpy wrote in a buffer: 'n' (110).
word FILLED
    64 alloc
    with p in
        p @ "seven" strcpy drop
        p @ 4 + c@
        p @ 64 free
    end
    literal
end
immediate compile-only

#MOVED [*] -> [*]
# A page grown to a MiB by mremap (moved: another mapping follows it).
word MOVED
    4096 alloc dup 42 ! 4096 alloc
    with p q in
        p @ 4096 1048576 1 0 5 25 syscall
        dup @ swap 1048576 free
        q @ 4096 free
    end
    literal
end
immediate compile-only

#FORKED [*] -> [*]
# A child changes its copy of a buffer, maps and frees memory, frees the
# buffer and exits; the parent's buffer is as it was, and what it maps
# next is zeros: 11 * 100 + 0.
word FORKED
    4096 alloc dup 11 !
    with p in
        0 57 syscall
        dup 0 == if
            drop
            p @ 99 ! 4096 alloc dup 5 ! 4096 free p @ 4096 free
            0 1 60 syscall
        end
        0 0 0 4 61 syscall drop
        p @ @ 100 * 4096 alloc dup @ swap 4096 free +
        p @ 4096 free
    end
    literal
end
immediate compile-only

#twice [* | n] -> [* | m]
word twice 2 * end

#THREAD [*] -> [*]
# twice run by a thread spawned at compile time.
word THREAD &twice 21 thread_spawn thread_join literal end
immediate compile-only

#fortyone [*] -> [* | n]
word fortyone 41 end

#call-fortyone [*] -> [* | n]
# Calls the word from asm.
:asm call-fortyone { call w_fortyone } ;

#CALLED [*] -> [*]
word CALLED call-fortyone literal end
immediate compile-only

word main
    SORTED puti cr
    FILLED puti cr
    MOVED puti cr
    FORKED puti cr
    THREAD puti cr
    CALLED puti cr
    0
end
