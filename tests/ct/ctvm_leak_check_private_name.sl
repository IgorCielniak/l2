import stdlib/mem.sl

# A leak's trace names a private word whose name has _ and two hex
# letters (_ad) as it is.
word __grab_add 4096 alloc ignore end

word main __grab_add 0 end
