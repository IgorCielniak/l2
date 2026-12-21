import stdlib.sl

# List literals in compile-time code, as in a program's: [ ... ] leaves
# the address of its count and then its values; a list may be one of
# another's values, r@ in one reads a for's count, a word that returns
# with a list of its own open leaves its caller's as it was, and a
# macro's body of code makes them too, in a match clause's body as well.

word lit
    int>string ct-parser-current swap token-with-lexeme list-new swap list-append ct-parser-inject
end compile-only

word sum
    dup @ 0 swap for over r@ 8 * + @ + end nip
end compile-only

word open-and-return [ 100 ret ] end compile-only

word count-of [ 1 2 3 ] @ lit end immediate
word empty [ ] @ lit end immediate
word nested [ 1 [ 2 3 ] 4 ] 16 + @ sum lit end immediate
word counts 0 3 for [ r@ r@ ] sum + end lit end immediate
word around [ 5 open-and-return 6 ] dup @ 1000 * swap sum + lit end immediate
macro listed () [ 7 8 9 ] sum lit ;
macro clause-listed () match [ $x ] => [ 1 2 3 ] sum lit [ $x , $y ] => [ ] @ lit end ;

word main
    count-of puti cr
    empty puti cr
    nested puti cr
    counts puti cr
    around puti cr
    listed puti cr
    clause-listed one puti cr
    0
end
