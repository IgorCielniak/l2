import stdlib.sl

# `elif <cond> if` continues a chain that one `end` closes; an `if` after an
# `else` is a nested block with its own `end` (on the line or after it).
word chained
  dup 1 == if "one" elif dup 2 == if "two" elif dup 3 == if "three" else "other" end
  puts drop
end

word nested-same-line
  dup 1 == if "one" else dup 2 == if "two" else "other" end end
  puts drop
end

word nested-next-line
  dup 1 == if "one" puts else dup 2 == if "two" puts else "other" puts end
  end
  drop
end

word partly-nested
  dup 1 == if "one" elif dup 2 == if "two" else dup 3 == if "three" else "other" end end
  puts drop
end

# An `if` inside a loop, its `end` and the loop's together, more blocks
# after it in the same definition.
word shorthand-then-loop
  2 for
    dup 0 > if "pos" puts
  end end
  1 for "after" puts end
  drop
end

word two-chains
  dup 1 == if "one" puts elif dup 2 == if "two" puts end
  dup 3 == if "three" puts elif dup 4 == if "four" puts end
  drop
end

word main
  1 chained 2 chained 3 chained 4 chained
  1 nested-same-line 2 nested-same-line 3 nested-same-line
  1 nested-next-line 2 nested-next-line 3 nested-next-line
  1 partly-nested 3 partly-nested 4 partly-nested
  1 shorthand-then-loop 0 shorthand-then-loop
  1 two-chains 2 two-chains 3 two-chains 4 two-chains
end
