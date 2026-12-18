import stdlib.sl

# One word per peephole rule over words (the rule is in the word's name);
# the .asm.golden file pins what each compiles to, so turning a rule off
# (L2_OPT_DISABLE, tools/l2tests/test_optimizer_mutation.sl) shows up.  The
# inputs come from argc, so nothing folds to a constant.  Built with
# --no-auto-inline (the meta file): the stack cache, which makes most
# shuffles free anyway, is off then.

word w-dup-drop dup drop end noinline
word w-swap-swap swap swap - end noinline
word w-over-drop over drop - end noinline
word w-dup-nip dup nip end noinline
word w-2dup-2drop 2dup 2drop - end noinline
word w-2swap-2swap 2swap 2swap - - - end noinline
word w-rot-rot-rot rot rot rot - - end noinline
word w-rot--rot rot -rot - - end noinline
word w--rot-rot -rot rot - - end noinline
word w-drop-drop drop drop end noinline
word w-over-over over over - - - end noinline
word w-inc-dec inc dec end noinline
word w-dec-inc dec inc end noinline
word w-neg-neg neg neg end noinline
word w-bitnot-bitnot bitnot bitnot end noinline
word w-bnot-bnot bnot bnot end noinline
word w-abs-abs abs abs end noinline
word w-swap-drop swap drop end noinline
word w-swap-over swap over - - end noinline
word w-swap-nip swap nip end noinline
word w-nip-drop nip drop end noinline
word w-tuck-drop tuck drop - end noinline
word w-swap-+ swap + end noinline
word w-swap-* swap * end noinline
word w-swap-== swap == end noinline
word w-swap-!= swap != end noinline
word w-swap-band swap band end noinline
word w-swap-bor swap bor end noinline
word w-swap-bxor swap bxor end noinline
word w-swap-and swap and end noinline
word w-swap-or swap or end noinline
word w-swap-min swap min end noinline
word w-swap-max swap max end noinline
word w-dup-bor dup bor end noinline
word w-dup-band dup band end noinline
word w-dup-bxor dup bxor end noinline
word w-dup-== dup == end noinline
word w-dup-- dup - end noinline

word a argc 6 + end     # 7
word b argc 2 + end     # 3
word c argc 10 + end    # 11

word show puti 32 putc end

word main
    a w-dup-drop show
    a b w-swap-swap show
    a b w-over-drop show
    a w-dup-nip show
    a b w-2dup-2drop show
    a b c a w-2swap-2swap show
    a b c w-rot-rot-rot show
    a b c w-rot--rot show
    a b c w--rot-rot show
    a b c w-drop-drop show
    a b w-over-over show
    cr
    a w-inc-dec show
    a w-dec-inc show
    a w-neg-neg show
    a w-bitnot-bitnot show
    a w-bnot-bnot show
    a neg w-abs-abs show
    a b w-swap-drop show
    a b w-swap-over show
    a b w-swap-nip show
    a b c w-nip-drop show
    a b w-tuck-drop show
    cr
    a b w-swap-+ show
    a b w-swap-* show
    a b w-swap-== show
    a b w-swap-!= show
    a b w-swap-band show
    a b w-swap-bor show
    a b w-swap-bxor show
    a b w-swap-and show
    a b w-swap-or show
    a b w-swap-min show
    a b w-swap-max show
    cr
    a w-dup-bor show
    a w-dup-band show
    a w-dup-bxor show
    a w-dup-== show
    a w-dup-- show
    cr
    0
end
