import stdlib.sl

# A C function called by its address at compile time (dlsym gives the
# address in the process that runs C functions for the compiler).
extern void* dlsym(void* handle, const char* name)
extern long (*length)(const char* s)
extern int (*compare)(const char* a, const char* b, size_t n)

word ct-check
    "hello" 0 "strlen" dlsym length 5 == static-assert
    "abcd" "abxx" 2 0 "strncmp" dlsym compare 0 == static-assert
    "abcd" "abxx" 3 0 "strncmp" dlsym compare 0 < static-assert
end compile-only
compile-time ct-check

word main
    "hello!" drop 0 "strlen" drop dlsym length puti cr
    0
end
