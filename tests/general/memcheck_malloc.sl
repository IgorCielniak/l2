import stdlib.sl

# --check-memory checks the C library's malloc, free, calloc and realloc in
# a program that calls C functions, the libraries' own calls (strdup's)
# too, without an import of the allocators.

extern void* malloc(size_t n)
extern void* calloc(size_t n, size_t size)
extern void* realloc(void* p, size_t n)
extern void free(void* p)
extern void* strdup(char* s)
extern void* aligned_alloc(size_t align, size_t n)

#past_dup [*] -> [*]
word past_dup "four" drop strdup dup 5 + 0 u8! free end noinline

#before [*] -> [*]
word before 3 8 calloc dup 1 - 0 u8! free end noinline

#late [*] -> [*]
word late 24 malloc dup 100 realloc dup 7 ! dup free 8 + 9 ! drop end noinline

word main
    20 malloc dup 5 ! 40 realloc dup @ puti cr free
    0 malloc free 0 free
    # (its own block, which only free sees)
    64 128 aligned_alloc dup 63 band puti cr free
    past_dup
    before
    late
    # (more than the quarantine holds)
    2000 for 100000 malloc free end
    0
end
