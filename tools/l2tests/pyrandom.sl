# pyrandom - the draws of CPython's random.Random that stdlib/mt.sl (its
# Mersenne Twister, seeded and drawn as Python's) leaves out: choice (of
# the words of a text, or the cells of a { } block) and sample, as
# random.py makes them from _randbelow, so a generator ported from Python
# makes the programs Python's makes for a seed.  The suites' recorded
# results (tools/goldens) depend on it.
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
import gvars.sl
import float.sl
import mt.sl

#items-count [*, addr, len | sep] -> [* | n]
# The number of items of the text separated by the byte SEP.
word items-count
    with a n s in
        1
        n @ for a @ n @ r@ - + c@ s @ == if 1 + end end
    end
end

#item-at [*, addr, len, sep | i] -> [*, addr | len]
# Item i (from 0) of the text separated by the byte SEP: a part of it.
word item-at
    with a n s i in
        0 0
        with start k in
            0
            while dup n @ < do
                a @ over + c@ s @ == if
                    k @ i @ == if a @ start @ + swap start @ - ret end
                    k @ 1 + k swap !
                    dup 1 + start swap !
                end
                1 +
            end
            drop
            a @ start @ + n @ start @ -
        end
    end
end

#py-choice-by [*, rng, addr, len | sep] -> [*, addr | len]
# rng.choice of the items of the text separated by the byte SEP.
word py-choice-by
    with r a n s in
        a @ n @ s @
        r @ a @ n @ s @ items-count mt_randbelow
        item-at
    end
end

#py-choice [*, rng, addr | len] -> [*, addr | len]
# rng.choice of the words of the text (separated by single spaces).
word py-choice 32 py-choice-by end

#py-choice-cell [*, rng | block] -> [* | x]
# rng.choice of the cells of a block of { } (its count, then the cells).
word py-choice-cell
    dup @ rot swap mt_randbelow 1 + 8 * + @
end

#py-sample [*, rng, n | k] -> [* | arr]
# rng.sample(range(n), k) for a population that fits Python's pool (n <= 21
# when k <= 5): the indexes chosen, in order, as k cells of a new block
# (free it with k 8 * free).
word py-sample
    with r n k in
        n @ 8 * alloc
        k @ 8 * alloc
        with pool res in
            n @ for n @ r@ - pool @ over 8 * + swap ! end
            0
            while dup k @ < do
                with i in
                    r @ n @ i @ - mt_randbelow
                    with j in
                        res @ i @ 8 * + pool @ j @ 8 * + @ !
                        pool @ j @ 8 * + pool @ n @ i @ - 1 - 8 * + @ !
                    end
                    i @ 1 +
                end
            end
            drop
            pool @ n @ 8 * free
            res @
        end
    end
end

# ---------------------------------------------------------------------------
#  The generator in use
# ---------------------------------------------------------------------------

global __py_rng

#py-use [* | rng] -> [*]
# Makes the generator the one the short words below draw from.
word py-use __py_rng swap ! end

#g-rnd [*] -> [* | x]
# random() of the generator in use (a double's bits).
word g-rnd __py_rng @ mt_random end

#g-chance [* | p] -> [* | flag]
# Whether random() < p (p a double): a draw of the generator in use.
word g-chance g-rnd swap f< end

#g-int [*, a | b] -> [* | x]
# randint(a, b) of the generator in use.
word g-int __py_rng @ -rot mt_randint end

#g-below [* | n] -> [* | x]
# randrange(n) of the generator in use (n > 0).
word g-below __py_rng @ swap mt_randbelow end

#g-pick [*, addr | len] -> [*, addr | len]
# choice of the words of the text (single spaces between them), from the
# generator in use.
word g-pick __py_rng @ -rot py-choice end

#g-pick-by [*, addr, len | sep] -> [*, addr | len]
# choice of the items of the text separated by the byte SEP, from the
# generator in use.
word g-pick-by >r __py_rng @ -rot r> py-choice-by end

#g-pick-cell [* | block] -> [* | x]
# choice of the cells of a { } block, from the generator in use.
word g-pick-cell __py_rng @ swap py-choice-cell end
