import stdlib.sl

# The ends of compile-time code's if, elif and else blocks: an if after an
# else is a block of its own with its own end, the if after an elif goes on
# with its chain, which one end closes (a word for each case).
word w1
  0 if 1 else 0 if 2 else 3 end end puti cr
end compile-only
compile-time w1
word w2
  0 if 1 elif 0 if 2 else 3 end puti cr
end compile-only
compile-time w2
word w3
  0 if 1 elif 0 if 2 else 0 if 3 else 4 end end puti cr
end compile-only
compile-time w3
word w4
  1 if 0 if 1 else 0 if 2 else 3 end end puti cr end
end compile-only
compile-time w4
word w5
  1 if 2 if 3 if "x" puts cr end end end
end compile-only
compile-time w5
word w6
  3 for r@ 2 == if "two" puts cr end end
end compile-only
compile-time w6
word main 0 end
