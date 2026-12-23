import stdlib.sl

# --check-rstack also checks words run at compile time: `leaky` returns
# with a cell left on the return stack, which stops the compile.
word balanced 3 >r 2 for 1 if rdrop rdrop ret end end rdrop end
compile-only
word leaky 1 >r end
compile-only
word setup balanced leaky end compile-only
compile-time setup

word main 0 end
