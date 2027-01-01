# Rewrite rules with a guard: a general word made cheaper where it can be.
#
#   l2 run examples/powers.sl
#
# `pow` multiplies in a loop.  For some uses the compiler can do better: a
# power of two is one shift, a number that is squared one multiplication.  A
# rewrite rule finds such a use by its tokens and writes the better code in its
# place.  A guard is a word of ours that sees each match first and may refuse
# it.  The priorities say which rule is asked first.  What no rule takes stays
# the call of `pow` it was.
#
# (For a rule that says that two pieces of code do the same, and that is to be
# tested with many values, see `law` in docs/reference/laws.md.)

import stdlib.sl

# The number to the power of n, n not negative.
[*, x:int | n:int] -> [* | int]
word pow
    let x n in 1 n for x * end end
end

# ---- The rules ---------------------------------------------------------------

# Compile time: the guard of the rule for powers of two.  1 << n fits a
# number of 64 bits, with its sign, for these n only.
[* | match:any] -> [* | bool]
word shift-fits?
    "captures" map-get drop "n" map-get drop token-lexeme try-string>int drop
    dup 0 >= swap 62 <= and
end
compile-only

[*] -> [*]
word make-rules
    # 2 N pow: 1 N shl
    list-new "2" list-append "$n:int" list-append "pow" list-append
    list-new "1" list-append "$n" list-append "shl" list-append
    "grammar" "power of two" ct-rewrite-add
    dup "shift-fits?" ct-rewrite-rule-set-guard drop
    2 ct-rewrite-rule-set-priority drop
    # 2 pow: dup *
    list-new "2" list-append "pow" list-append
    list-new "dup" list-append "*" list-append
    "grammar" "square" ct-rewrite-add
    1 ct-rewrite-rule-set-priority drop
end
compile-only
compile-time make-rules

# ---- What they do ------------------------------------------------------------

# Compile time: what the rules make of some code, without compiling it: the
# code after them, and which rule did it.
[* | code:any] -> [* | text:any]
word after-rules
    let code in
        list-new code syntax>list let out tokens in
            tokens list-length for i in out tokens i list-get token-lexeme list-append drop end
            "grammar" out 10 ct-rewrite-dry-run
            let after patches in
                out " " string-join " -> " string-append after " " string-join string-append
                patches list-length 0 == if "   (no rule)" else
                    "   (" patches 0 list-get "rule" map-get drop string-append ")" string-append
                end
                string-append
            end
        end
    end
end
compile-only

# Puts the text into the word it is used in, as a string.
[*] -> [*]
word show-rules
    list-new
    `2 10 pow` after-rules list-append
    `2 80 pow` after-rules list-append
    `x 2 pow` after-rules list-append
    `x 3 pow` after-rules list-append
    "\n" string-join
    "literal" swap ct-op-emit
end
immediate compile-only

[*] -> [* | int]
word main
    show-rules puts
    2 10 pow puti cr
    # (not 2 80 pow: that number has no place in 64 bits)
    7 let x in x 2 pow puti cr x 3 pow puti cr end
    0
end
