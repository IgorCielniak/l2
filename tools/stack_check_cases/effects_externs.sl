import stdlib.sl

extern long lmax(long a, long b)

# ext [*] -> [*]
word ext 1 lmax drop end

# A list literal is one value; a string two cells.
# listy [*] -> [* | n]
word listy [ 1 2 3 ] drop "ab" + end

# loops [* | n] -> [*]
word loops for 1 drop end end

word main ext listy drop 2 loops 0 end
