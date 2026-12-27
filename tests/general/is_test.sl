# is? (is.sl): numbers, characters, ranges, names and strings, against the
# comparisons written out.
import stdlib.sl
import enum.sl
import is.sl

const LIMIT 200
enum Kind number string list end

word blank? is? [' ' | '\t' | '\r' | '\n'] end
word word-char? is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '_'] end
word dots? is? [','|';'|'.'|':'|'!'|'?'] end
word far? is? [-9223372036854775808 | 9223372036854775807 | -5..-1 | 0x100..0x1ff | LIMIT] end
word simple? is? [Kind.number | Kind.string] end
word keyword? is? ["if" | "while" | "for" | ""] end

word blank-w? let c in c ' ' == c '\t' == or c '\r' == or c '\n' == or end end
word word-w? let c in c 'a' >= c 'z' <= and c 'A' >= c 'Z' <= and or c '0' >= c '9' <= and or c '_' == or end end
word dots-w? let c in c ',' == c ';' == or c '.' == or c ':' == or c '!' == or c '?' == or end end

word main
    # each byte and what is around, by both
    0 let wrong in
        400 for i in
            i 70 - let c in
                c blank? c blank-w? != if 1 wrong+! end
                c word-char? c word-w? != if 1 wrong+! end
                c dots? c dots-w? != if 1 wrong+! end
            end
        end
        wrong puti cr
    end
    -9223372036854775808 far? puti 9223372036854775807 far? puti -6 far? puti -5 far? puti -1 far? puti 0 far? puti
    255 far? puti 256 far? puti 511 far? puti 512 far? puti 200 far? puti cr
    Kind.number simple? puti Kind.string simple? puti Kind.list simple? puti cr
    "if" keyword? puti "fo" keyword? puti "" keyword? puti "while" keyword? puti cr
    # a local's value, the value kept, the stack below it, in a condition
    7 8 let low high in
        8 is? [low | high | 1..3] puti 9 is? [low | high | 1..3] puti cr
    end
    5 'x' dup is? ['a'..'z'] if putc else drop end puti cr
    "yes" let s:str in s is? ["yes" | "no"] if s puts end end
    0 while dup is? [0..4] do 1 + end puti cr
    1 is? [
        1 |   # one
        2
    ] puti cr
    0
end
