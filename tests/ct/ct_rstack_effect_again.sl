import stdlib.sl

# An R: effect compile-time code declares again replaces the one before
# in --check-rstack's check of the word (its code written already).
word g2 7 >r 5 >r end
word declare
    "g2" 0 3 ct-definition-set-rstack-effect drop
    "g2" 0 2 ct-definition-set-rstack-effect drop
end compile-only
compile-time declare
word main g2 rdrop rdrop "ok" puts 0 end
