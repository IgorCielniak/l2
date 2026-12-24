import stdlib.sl

# A compile-time error 30 calls deep: its note names the first 10 and the
# last 10 words running and how many are left out between them.
word down dup 0 == if drop drop drop end 1 - down end
word start 30 down end
compile-time start

word main 0 end
