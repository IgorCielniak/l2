# pyrandom - the draws of CPython's random.Random that stdlib/mt.sl (its
# Mersenne Twister, seeded and drawn as Python's) leaves out: choice (of
# the words of a text, or the cells of a { } block) and sample, as
# random.py makes them from _randbelow, so a generator ported from Python
# makes the programs Python's makes for a seed.  The suites' recorded
# results (tools/l2tests/data/goldens) depend on it.
#
#   12345 mt_new                   # random.Random(12345)
#   dup "a b c" py-choice puts     # rng.choice(["a", "b", "c"])
#   dup 6 2 py-sample              # rng.sample(range(6), 2), as 2 cells
#   mt_free
#
# The draws on "the generator in use" (py-use sets it: a program's
# generators share one, as Python's pass theirs around) are shorter:
# g-rnd, g-chance, g-int, g-below, g-pick, g-pick-by, g-pick-cell.

import stdlib.sl
import lang/gvars.sl
import float.sl
import mt.sl

# The number of items of the text separated by the byte SEP.
[*, addr:ptr, len:int | sep:int] -> [* | n:int]
word items-count
    let a n s in
        1
        n for a n r@ - + u8@ s == if 1 + end end
    end
end

# Item i (from 0) of the text separated by the byte SEP: a part of it.
[*, addr:ptr, len:int, sep:int | i:int] -> [*, addr:ptr | len:int]
word item-at
    let a n s i in
        0 0
        let start k in
            0
            while dup n < do
                a over + u8@ s == if
                    k i == if a start + swap start - ret end
                    1 k+!
                    dup 1 + start!
                end
                1 +
            end
            drop
            a start + n start -
        end
    end
end

# rng.choice of the items of the text separated by the byte SEP.
[*, rng:ptr, addr:ptr, len:int | sep:int] -> [*, addr:ptr | len:int]
word py-choice-by
    let r a n s in
        a n s
        r a n s items-count mt_randbelow
        item-at
    end
end

# rng.choice of the words of the text (separated by single spaces).
[*, rng:ptr, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word py-choice 32 py-choice-by end

# rng.choice of the cells of a block of { } (its count, then the cells).
[*, rng:ptr | block:ptr] -> [* | any]
word py-choice-cell
    dup @ rot swap mt_randbelow 1 + 8 * + @
end

# rng.sample(range(n), k) for a population that fits Python's pool (n <= 21
# when k <= 5): the indexes chosen, in order, as k cells of a new block
# (free it with k 8 * free).
[*, rng:ptr, n:int | k:int] -> [* | arr:ptr]
word py-sample
    let r n k in
        n 8 * alloc
        k 8 * alloc
        let pool res in
            n for n r@ - pool over 8 * + swap ! end
            0
            while dup k < do
                let i in
                    r n i - mt_randbelow
                    let j in
                        res i 8 * + pool j 8 * + @ !
                        pool j 8 * + pool n i - 1 - 8 * + @ !
                    end
                    i 1 +
                end
            end
            drop
            pool n 8 * free
            res
        end
    end
end

# ---------------------------------------------------------------------------
#  The generator in use
# ---------------------------------------------------------------------------

global _py_rng

# Makes the generator the one the short words below draw from.
[* | rng:ptr] -> [*]
word py-use _py_rng! end

# random() of the generator in use (a double's bits).
[*] -> [* | float]
word g-rnd _py_rng @ mt_random end

# Whether random() < p (p a double): a draw of the generator in use.
[* | p:float] -> [* | bool]
word g-chance g-rnd swap f< end

# randint(a, b) of the generator in use.
[*, a:int | b:int] -> [* | int]
word g-int _py_rng @ -rot mt_randint end

# randrange(n) of the generator in use (n > 0).
[* | n:int] -> [* | int]
word g-below _py_rng @ swap mt_randbelow end

# choice of the words of the text (single spaces between them), from the
# generator in use.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word g-pick _py_rng @ -rot py-choice end

# choice of the items of the text separated by the byte SEP, from the
# generator in use.
[*, addr:ptr, len:int | sep:int] -> [*, addr:ptr | len:int]
word g-pick-by >r _py_rng @ -rot r> py-choice-by end

# choice of the cells of a { } block, from the generator in use.
[* | block:ptr] -> [* | any]
word g-pick-cell _py_rng @ swap py-choice-cell end
