# Laws on values (lang/law.sl, l2s_ssa_laws.sl): what the words compute, and not only how
# they are written, is simplified at -O3.
import stdlib.sl
import float.sl
import lang/law.sl

law $a $b + $b - => $a
law $a $b min $a $b max + => $a $b +
law $a $c * $b $c * + => $a $b + $c *
trusted-law twice half =>
trusted-law $a $b f* $a $c f* f+ => $a $b $c f+ f*
[* | n:int] -> [* | n:int]
word twice 2 * end
[* | n:int] -> [* | n:int]
word half 2 / end
[*, a:int | b:int] -> [* | n:int]
word sum let a b in b a + let s in s b - end end end noinline
[*, a:int | b:int] -> [* | n:int]
word ends let a b in a b min let m in b a max m + end end end noinline
[*, a:int, b:int | c:int] -> [* | n:int]
word area let a b c in c a * let p in b c * p + end end end noinline
[* | n:int] -> [* | n:int]
word round let n in n twice let m in n 3 > if m half else 7 end end end end noinline
[*, a:float, b:float | c:float] -> [* | x:float]
word mix let a b c in a b f* let p in a c f* p f+ end end end noinline
[*, a:int | b:int] -> [* | n:int]
word loop let a b in 0 let s in b for i in a i + let t in s t i - + s! end end s end end end noinline
word main
    9 2 sum puti 9 2 ends puti 3 4 5 area puti 5 round puti 1 round puti cr
    1.5 2.0 3.0 mix float>int puti 9 10 loop puti cr
    0
end
