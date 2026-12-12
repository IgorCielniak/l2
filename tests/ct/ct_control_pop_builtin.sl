import stdlib.sl

# The compiler's own blocks taken off the control stack and pushed back
# are the blocks again.
word p ct-control-pop ct-control-push end
immediate compile-only

word main
    0 if p 2 puti end 3 puti
    1 if p 4 puti else p 5 puti end
    0 if 6 puti else p 7 puti end cr
    3 for p 1 puti end cr
    0 while p dup 2 < do p 1 + end puti cr
    begin p 8 puti break again cr
    0
end
