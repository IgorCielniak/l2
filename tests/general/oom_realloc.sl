import ../../stdlib/stdlib.sl

word main
    4096 alloc dup 5 !
    4096 4611686018427387904 realloc
    "not reached" puts
end
