# A body read later (an inline word's, a compile-time word's) is read with
# the rewriting rules, the token hooks and the language packs as they were
# at its definition, however they change after it.
import stdlib.sl

# (a hook that gives an operation, not a token)
word hk dup token-lexeme "zz" string-equal? if drop "literal" 5 ct-op-emit 1 else drop 0 end end compile-only
word hk9 dup token-lexeme "zz" string-equal? if drop "literal" 9 ct-op-emit 1 else drop 0 end end compile-only
# (a pack for each hook)
word hooked
    let h in
        h ct-lang-exists? not if h ct-lang-create drop h h ct-lang-add-token-hook drop end
        h ct-lang-activate drop
    end
end compile-only
word unhook dup ct-lang-exists? if ct-lang-deactivate drop else drop end end compile-only
word on "hk" hooked end compile-only
word on9 "hk" unhook "hk9" hooked end compile-only
word off "hk" unhook "hk9" unhook end compile-only

# The number, read next.
[* | n:int] -> [*]
word as-int int>string ct-parser-current swap token-with-lexeme list-new swap list-append ct-parser-inject end compile-only

compile-time on
inline word f zz 1 + end
word g zz 2 + end
word ctf zz 3 + as-int end immediate compile-only
compile-time on9
inline word f9 zz f + end
word ctf9 zz 1 + as-int end immediate compile-only
compile-time off

# (rules: one added, one removed, one switched off, one of another order)
word rule-a list-new "aa" list-append list-new "10" list-append "grammar" nil ct-rewrite-add drop end compile-only
word rule-b list-new "aa" list-append list-new "20" list-append "grammar" nil ct-rewrite-add drop end compile-only
word rules-off "grammar" ct-rewrite-clear drop end compile-only
compile-time rule-a
inline word ra aa 1 + end
word cta aa 2 + as-int end immediate compile-only
compile-time rules-off
compile-time rule-b
inline word rb aa ra + end
compile-time rules-off

# (a pack's macro and rule)
macro pm () `100` emit ;
word pack-on
    "p" ct-lang-create drop "p" "pm" ct-lang-register-macro drop "p" ct-lang-activate drop
end compile-only
word pack-off "p" ct-lang-deactivate drop end compile-only
word pack-gone "p" ct-lang-remove drop end compile-only
compile-time pack-on
inline word pi pm 1 + end
word cpi pm 2 + as-int end immediate compile-only
compile-time pack-off

# (the rules change in the body: the rest of it with the new ones)
word use-b rules-off rule-b end immediate compile-only
compile-time rule-a
inline word both aa use-b aa + end
compile-time rules-off

word main
    f puti cr g puti cr ctf puti cr
    f9 puti cr ctf9 puti cr
    ra puti cr cta puti cr rb puti cr
    pi puti cr cpi puti cr
    both puti cr both puti cr
    # (none is in force here)
    1 let zz in zz puti cr end
    0
end
compile-time pack-gone
word again-pi pi puti cr end
