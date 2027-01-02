import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl

# --profile with --check-memory=full: the samples' handler runs in any word, and its
# system call is none of the program's.

[*] -> [* | n:int]
word work
    0 90000 for
        r@ 200 band 8 + halloc dup r@ ! dup @ rot + swap hfree
    end
end

[*] -> [* | int]
word main
    work 0 > puti cr
    "l2prof.out" drop syscall.unlink puti cr
    0
end
