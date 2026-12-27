import stdlib/mem.sl

# The program break (where the heap would start): an address, so the test
# checks its form only; main returns 0.
word main
    brk_current as int puti cr
    0
end
