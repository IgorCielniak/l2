import stdlib.sl
import threads.sl

# A thread whose data stack is empty in a loop, while the thread mapped
# just above it is freed: optimized code reads a cell above the empty stack,
# which stays inside its own mapping.

#spin [* | n] -> [* | count]
# Counts the multiples of 3 from n down to 1, its stack empty in the loop.
word spin
    0 with n c in
        while n @ 0 > do
            n @ 3 % 0 == if c c @ 1 + ! end
            n n @ 1 - !
        end
        c @
    end
end

word main
    &spin 30 thread_spawn             # done at once
    &spin 30000000 thread_spawn      # runs a while; its block is below the first's
    swap thread_free                  # unmaps the first thread's block
    dup thread_join puti cr
    thread_free
    0
end
