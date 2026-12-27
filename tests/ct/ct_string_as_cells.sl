# Compile-time code has a string as one value.  A word that works on cells,
# its comment naming the address and the length (addr:ptr, len:int), gets the
# two, written in L2 or :asm, at any place of its inputs; another word gets
# the value.
import stdlib.sl
import fs.sl

#pair [*, a:ptr, n:int, x:int, b:ptr | m:int] -> [* | r:int]
word pair let a n x b m in n 100 * x 10 * + m + a u8@ 1000 * + b u8@ 0 * + end end

#both [*, x | y] -> [*, x | y]
# (no kinds: the values as they are)
word both swap swap end

#checks [*] -> [* | text]
word checks
    ""
    "/proc/self/comm" exists? int>string string-append
    "/nonexistent" exists? int>string string-append
    "/" is_dir? int>string string-append
    "/proc/self/comm" file_read let a n ok in a n str_free ok end int>string string-append
    7 "/" is_dir? + int>string string-append
    "," string-append
    # two strings, one that a compile-time word made, a value between them
    "a/b" "a/" "b" string-append streq int>string string-append
    "ab" 7 "cde" pair int>string string-append
    "," string-append
    # what a word leaves is cells
    "a" "b" path_join cells>string string-append
    "," string-append
    "a/b.c" path_base cells>string string-append
    "," string-append
    "x" "y" both string-append string-append
end
compile-only

macro at-compile-time () `$( checks repr )` emit ;

word main at-compile-time puts 0 end
