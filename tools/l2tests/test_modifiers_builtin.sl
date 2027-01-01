# modifier_forms.sl and scope_forms.sl (here), the language's
# modifiers and let, defer and arena-scope written with the compile-time
# words: with stdlib.sl importing both, every program the corpus, the
# tools and the stdlib have builds to the same assembly, with the same
# messages (build/asm_same --messages), as with the native ones.  Both
# trees import them (so both have their definitions, and number their
# labels alike); on the old side the lines defining their words are
# comments, so the one difference is --preview's trace of those lines
# (tests/general/flags_preview.sl).  One comparison for the two modules, as
# it builds every program twice; what a use of scope_forms.sl does by
# itself is test_scopes_builtin.sl's, one of modifier_forms.sl the test below.  With L2_CHANGED=1 (the matrix's
# --changed) the test suites (tools/l2tests) and most tools, half of the
# work, are left out.  Skipped when selfhost/l2s is not built.
#
#   tools/l2tests/run.sh tools/l2tests/test_modifiers_builtin.sl

import ./tools_support.sl

# tools/asm_same.sl built by the compiler under test in the scratch
# directory.
[*] -> [*, addr:ptr | len:int]
word tool
    "asm_same" scratch-path
    let p pn in
        l2s "tools/asm_same.sl" root-path cmd_arg "--no-cache" cmd_arg
        "--temp-dir" cmd_arg "tool-build" scratch-path cmd_arg "-o" cmd_arg p pn cmd_arg
        300000 cmd_timeout run
        code 0 != if "building tools/asm_same.sl failed:\n" report str_cat fail-test end
        p pn
    end
end

# The trees old and new in the scratch directory: the root's sources
# linked, its stdlib copied, with stdlib.sl importing the two modules first
# (in old the lines running _mbi-defs and _scp-defs comments).
[*] -> [*]
word mb-trees
    "" "sh" _sup_command "-c" cmd_arg "for n in old new; do
  mkdir -p $n && cd $n || exit 1
  for d in tests examples extra_tests tools selfhost docs; do [ -e \"$ROOT/$d\" ] && ln -s \"$ROOT/$d\" $d; done
  cp -r \"$ROOT/stdlib\" stdlib && cp \"$ROOT/tools/l2tests/scope_forms.sl\" \"$ROOT/tools/l2tests/modifier_forms.sl\" stdlib/ && sed -i '1i import modifier_forms.sl\\nimport scope_forms.sl' stdlib/stdlib.sl || exit 1
  cd ..
done
sed -i 's/^compile-time _mbi-defs$/# ompile-time _mbi-defs/' old/stdlib/modifier_forms.sl &&
sed -i 's/^compile-time _scp-defs$/# ompile-time _scp-defs/' old/stdlib/scope_forms.sl" cmd_arg
    scratch cmd_cwd "ROOT" root cmd_env 300000 cmd_timeout run
    code 0 != if "the trees' setup failed:\n" report str_cat fail-test end
end

# How many programs the last asm_same says fail on both sides ("N failing
# on both sides alike").
[*] -> [* | n:int]
word failing-alike
    out split_ws
    let sl in
        0 sl strlist_len 1 range i in
            sl i strlist_get "failing" streq if drop sl i 1 - strlist_get parse_int drop end
        end
    end
end

# The lines of the last asm_same about programs that differ, without those of a
# part of a program (of lev, l2db) that does not compile alone.
[*] -> [*, addr:ptr | len:int]
word differing
    256 strbuf_new out lines let sb sl in
        sl strlist_len for i in
            sl i strlist_get let line:str in
                line "DIFF " starts_with? if line "DIFF tools/" starts_with? line ": fails on both sides (" contains? and not if sb line strbuf_append "\n" strbuf_append drop end end
            end
        end
        sb strbuf_detach
    end
end

@timeout 900000
test "the corpus builds as with the native modifiers, let, defer and arena-scope"
    "selfhost/l2s" root-path "the trees' compiler (tools/scripts/build_l2_lib.sh)" require
    mb-trees
    tool cmd_new scratch cmd_cwd "TMPDIR" scratch cmd_env
    "--old" cmd_arg "old" cmd_arg "--new" cmd_arg "new" cmd_arg
    "--old-cc" cmd_arg "selfhost/l2s" root-path cmd_arg "--new-cc" cmd_arg "selfhost/l2s" root-path cmd_arg
    "--messages" cmd_arg
    "L2_CHANGED" getenv nip nip if "tests examples extra_tests stdlib selfhost/l2s.sl tools/lev/main.sl" args end
    1800000 cmd_timeout run
    # (a part of a tool does not compile alone: natively the first error of a word
    # is followed by the other words', a compile-time word's error is the last)
    # (a let block of compile-time code: its errors have the compile-time stack too)
    # (`let { x y }:T`, a struct's fields among the names: the compiler's own let only)
    # (a block of compile-time code is not among those whose `end` is looked for by where it stands)
    differing "DIFF tests/ct/ct_short_circuit_no_end.sl: fails on both sides (exit 1), with different output
DIFF tests/general/flags_preview.sl: the same assembly, different messages
DIFF tests/general/let_name_struct.sl: fails on both sides (exit 1), with different output
DIFF tests/general/struct_take.sl: fails only on the new side (exit 1)
" assert-str=
    out "+ 1. compile-time _mbi-defs @<root>/stdlib/modifier_forms.sl" assert-contains
    out "+ 2. compile-time _scp-defs @<root>/stdlib/scope_forms.sl" assert-contains
    # (the programs of compile errors, about 200: not a tree that builds
    # nothing)
    failing-alike 300 assert<
end

# (a body's text begins with the word's priority, a modifier here)
test-each "several bodies given one after the other are read, each with its word's priority"
    ( "program.parsed" ) ( "program.checked" )
    let event en in
        "b.sl" "import stdlib.sl
word a 1 end
word b 2 end noinline
priority 3 word c 3 end
word given
    event-payload \"round\" map-get drop let round in
        \"a b c\" \" \" string-split let names in
            names list-length for i in
                names i list-get ct-def-find let h in
                    round 1 == if h \"10 20 +\" ct-def-set-body
                    elif round 2 == if \"priority \" h ct-def-priority int>string string-append ct-diagnostic-note end
                end
            end
        end
    end
end
compile-only
word sub \"EVENT\" \"given\" nil ct-event-subscribe drop end
compile-only
compile-time sub
word main a puti b puti c puti 0 end
" "EVENT" event en replace write-scratch 2drop
        "b.sl --no-cache -o b" comp ok
        err "priority 0" split strlist_len 3 assert=
        err "priority 3" split strlist_len 2 assert=
        "b" exe-out "303030" assert-str=
    end
end
