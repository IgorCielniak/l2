import stdlib.sl

# ct-expansion-set-depth-limit bounds rewrites too: a5 -> a4 -> ... nests
# one expansion per rewrite.
word r list-new swap list-append list-new rot list-append "grammar" nil ct-rewrite-add drop end
word setup
  3 ct-expansion-set-depth-limit
  "a4" "a5" r "a3" "a4" r "a2" "a3" r "a1" "a2" r "7" "a1" r
end
compile-time setup

word main a5 puti cr 0 end
