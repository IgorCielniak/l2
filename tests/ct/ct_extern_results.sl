import stdlib.sl

# C functions called at compile time: a NULL pointer result is 0 (it was
# no value at all), a char or short result is a number of its type.
extern void* memchr(void* s, int c, long n)
extern char* getenv(char* name)
extern int toupper(int c)
extern char strtol(char* s, char** end, int base)
extern short atoi(char* s)

# (a string at compile time is one value, passed as a C string)
word ct-check
    "abc" 122 3 memchr 0 == static-assert
    "abc" 99 3 memchr 0 > static-assert
    "L2_NO_SUCH_VARIABLE_ANYWHERE" getenv 0 == static-assert
    97 toupper 65 == static-assert
    "-5" 0 10 strtol -5 == static-assert
    "65531" atoi -5 == static-assert
end compile-only
compile-time ct-check

word main
    "abc" drop 122 3 memchr as int puti cr
    "-5" drop 0 10 strtol puti cr
    "65531" drop atoi puti cr
    0
end
