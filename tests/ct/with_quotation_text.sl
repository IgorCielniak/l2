import stdlib.sl

# Quotations inside a `with` block are text: the blocks in them (word, if,
# end) are none of the block's, and a name in them is not its local.
word a "the word a" puts end

word gen
  1 with a in
    `word shw` emit
    `dup 1 band if "odd" puts else "even" puts end` emit
    `drop a end` emit
    a @ drop
  end
end
immediate compile-only

gen

word main 3 shw 4 shw 0 end
