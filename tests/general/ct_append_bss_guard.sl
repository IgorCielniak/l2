import stdlib.sl
# Compile-time code adding to the BSS keeps the stack guards of --stack-guard.
word addbss "xbuf: resb 8" ct-output-append-bss end immediate compile-only
addbss
word main 0 end
