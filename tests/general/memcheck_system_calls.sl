import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl
import ../../stdlib/linux.sl

# --check-memory=full: the memory a system call reads or fills (a buffer, a
# text's bytes up to its 0, a struct, what the pairs of writev name), and what
# memcpy and the like do.  A block is told once.

#cell [*] -> [* | b:ptr]
word cell 8 halloc dup "abcdefg\0" memcpy 2drop end

#gone [*] -> [* | b:ptr]
# (a cell read after the free: a call at a word's end may be a jump, and the word then
# is not among the callers)
word gone cell let b in b hfree b end end

word printed gone let b in -1 b 3 syscall.write drop end end
word filled cell let b in -1 b 20 syscall.read drop end end
word opened gone let b in b 1 syscall.access drop end end
word named 100 halloc cell let v b in v b ! v 8 + 9 ! -1 v 1 syscall.writev drop end end
word polled cell let b in b 0 ! b 2 0 syscall.poll drop end end
word copied cell gone let b g in b g 8 memcpy 2drop end end
word past cell let b in b "0123456789" memcpy 2drop end end
word compared cell gone let b g in b g 8 memeq drop end end
word measured gone strlen drop end
word looked-for gone 8 'x' index_of_byte drop end

# Nothing is told of what is right, nor of an address that is none (the kernel
# gives its error), nor of a search that ends within the block.
word right
    cell let b in
        -1 b 8 syscall.write drop b 1 syscall.access drop b strlen drop
        b 100 'c' index_of_byte puti cr b hfree
    end
    5 0 0 syscall.open puti cr
    1 5 1 syscall.writev puti cr
end

word main
    right printed filled opened named polled copied past compared measured looked-for
    "done" puts
    0
end
