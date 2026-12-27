# A system call whose arguments are locals of outer blocks and what is
# computed from them: the count and the number are known where they are
# written, and no code picks the arguments by the count.
import stdlib.sl

word put
    1 "xxabcd\n" let fd a n in
        2 let from in
            n 1 > if from fd a from + n from - syscall.write + puti cr end
        end
    end
end

word main put 0 end
