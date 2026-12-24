# stdlib/scopes_builtin.sl, let, defer and arena-scope written with the
# compile-time words: a program with the forms' uses does the same at each
# -O level as with the native ones, wrong uses give the same errors, and
# with stdlib.sl importing it every program the corpus, the tools and the
# stdlib have builds to the same assembly, with the same messages
# (build/asm_same --messages).  Both sides import it (so both have its
# definitions, and number their labels alike); on the native side the line
# giving the names to its words is a comment, so the one difference is
# --preview's trace of that line (tests/general/flags_preview.sl).  Slow:
# it builds every program twice.  Skipped when selfhost/l2s is not built.
#
#   tools/l2tests/run.sh tools/l2tests/test_scopes_builtin.sl

import ./tools_support.sl

#sh-tree [*, script | script_len] -> [*]
# Runs the shell script in the scratch directory (ROOT in it the root):
# a failure fails the test.
word sh-tree
    let s sn in
        "" "sh" _sup_command "-c" cmd_arg s sn cmd_arg scratch cmd_cwd
        "ROOT" root cmd_env 300000 cmd_timeout run
        code 0 != if "the setup failed:\n" report str_cat fail-test end
    end
end

#side [* | active] -> [*, addr | len]
# The directory "native" or "module" (ACTIVE).
word side if "module" else "native" end end

#lib [* | active] -> [*]
# SIDE/lib/scopes.sl in the scratch directory: the module, the line
# running _scp-defs a comment unless ACTIVE.
word lib
    let act in
        "mkdir -p " act side str_cat "/lib && cp \"$ROOT/stdlib/scopes_builtin.sl\" " str_cat act side str_cat "/lib/scopes.sl" str_cat
        act not if " && sed -i 's/^compile-time _scp-defs$/# ompile-time _scp-defs/' native/lib/scopes.sl" str_cat end
        sh-tree
    end
end

#both-in [*, src, src_len, flags, flags_len | active] -> [*, addr | len]
# The program compiled with the flags on a side (after imports of the
# stdlib, arena.sl, except.sl, quot.sl and the module) and run: the compiler's
# output, without the notes of the compile-time code that raised an error,
# then the program's.
word both-in
    let s sn f fn act in
        act side "/p.sl" str_cat
        "import stdlib.sl\nimport arena.sl\nimport except.sl\nimport quot.sl\nimport lib/scopes.sl\n" s sn str_cat
        write-scratch 2drop
        "" "sh" _sup_command "-c" cmd_arg
        "cd " act side str_cat " && rm -f p && { \"$CC\" p.sl --no-cache -o p " str_cat f fn str_cat
        " 2>&1 | grep -v 'raised by compile-time code\\|compile-time stack'; [ ! -x p ] || ./p; echo \"exit $?\"; } | sed \"s,$PWD,,\"" str_cat cmd_arg
        scratch cmd_cwd "CC" "selfhost/l2s" root-path cmd_env 120000 cmd_timeout run
        out "" str_cat
    end
end

#same [*, src, src_len, flags | flags_len] -> [*, addr | len]
# both-in on the two sides, which must be equal: its text.
word same
    let s sn f fn in
        s sn f fn 0 both-in s sn f fn 1 both-in
        let a an b bn in b bn a an assert-str= b bn end
    end
end

#program [*] -> [*, addr | len]
# Each way out of the forms' scopes, nested, shadowed and in quotations.
word program
    "word f
  let a b in
    defer \"bye\" puts a puti cr end
    a 0 > if defer \"cond\" puts end end
    b a!
    a 3 == if 2drop drop 7 ret end
    let s:str c in s puts s.len puti c puti cr end
    a b +
  end
end
word loop
  5 for
    r@ let i in
      defer i puti \" out\" puts end
      i 4 == if continue end
      i 2 == if break end
      arena-scope
        100 arena_current swap arena_alloc drop
        defer arena-scope 1 let one in one puti end end \" in\" puts end
        i 3 == if 99 throw end
      end
    end
  end
end
word negs let n in defer \"negs\" puts end n 0 < if n ret end n 1 - negs ?ret end end
word main
  \"hello\" 1 2 9 f puti cr
  \"hello\" 1 2 3 f puti cr
  try loop catch puti cr end
  1 negs puti cr
  1 2 let a b in
    7 let a in a a + a! a puti cr end
    a b + b! b puti cr
    9 with c in c @ puti cr end
    q( defer \"quot\" puts end 6 let n in n puti cr end ) qcall
    arena-scope defer \"last\" puts end 0 ret end
  end
end
"
end

test "the forms do what the native ones do"
    "selfhost/l2s" root-path "the compiler (tools/build_l2_lib.sh)" require
    0 lib 1 lib
    program "" same "99\n" assert-contains
    program "-O0" same "exit 0" assert-contains
    program "-O3" same "exit 0" assert-contains
end

#wrong [*, src, src_len, message | message_len] -> [*]
# The program fails on both sides alike, with the message.
word wrong
    let s sn m mn in s sn "" same m mn assert-contains end
end

test "their errors are the native ones"
    "selfhost/l2s" root-path "the compiler (tools/build_l2_lib.sh)" require
    0 lib 1 lib
    "word main 1 let a b: in a end 0 end" "error[parser-let-invalid]: a 'let' name's kind is missing" wrong
    "word main 1 let a a in a end 0 end" "error[parser-let-invalid]: duplicate variable name in 'let'" wrong
    "word main 1 let a if in a end 0 end" "error[parser-let-invalid]: invalid variable name in 'let'" wrong
    "word main 1 let in a end 0 end" "error[parser-let-invalid]: 'let' without names" wrong
    "word main 1 let a b" "error[parser-let-invalid]: 'let' without 'in'" wrong
    "word main 1 let a in a puti" "error[parser-control-unclosed]" wrong
    "word main 1 let a in a else end 0 end" "'else' needs an open 'if', but the innermost open block is 'let'" wrong
    "word main 1 let a in end a 0 end" "a" wrong
    "word main defer 1 end 0 end" "error[parser-defer-effect]" wrong
    "word main defer drop\n end 0 end" "error[parser-defer-effect]" wrong
    "word main defer ret end 0 end" "error[parser-defer-invalid]: 'ret' in a defer's body" wrong
    "word main defer 3 for r@ 2 == if break end end end 0 end" "'break' in a defer's body" wrong
    "word main defer \"x\" puts" "error[parser-defer-invalid]: 'defer' without 'end'" wrong
    "word main defer nosuch end 0 end" "nosuch" wrong
    "macro m `defer 1 drop end` emit ;\nword main m 0 end" "'defer' in a macro's expansion" wrong
    "macro m `arena-scope 1 drop end` emit ;\nword main m 0 end" "'arena-scope' in a macro's expansion" wrong
    "word x arena-scope end end\ncompile-time x\nword main 0 end" "'arena-scope' in compile-time code" wrong
end

#compiled [*, src, src_len, wanted | wanted_len] -> [*]
# The program, after the stdlib's and the module's imports, builds and
# prints WANTED; or does not build, with an error that has WANTED.
word compiled
    let s sn w wn in
        "p.sl" "import stdlib.sl\nimport scopes_builtin.sl\n" s sn str_cat write-scratch 2drop
        "p.sl --no-cache -o p" comp
        code if err w wn assert-contains else "p" exe-out w wn assert-str= end
    end
end

test "words of a program's own"
    "word my-defer \"my-defer\" scope-body ct-scope-on-exit end immediate compile-only
word closing
  \"closing\" ct-control-frame-new \"exits\" 1 ct-control-set ct-control-push
  list-new ct-parser-current \"bye\" token-with-lexeme list-append ct-scope-on-exit
end immediate compile-only
word bye \"bye\" puts end
word main closing my-defer \"mine\" puts end \"in\" puts 0 ret end end" "in\nmine\nbye\n" compiled
    "word my-defer \"my-defer\" scope-body ct-scope-on-exit end immediate compile-only
word main my-defer \"mine\" puts end 0 end" "error[parser-defer-invalid]: 'my-defer' in a scope with no 'defer' in its text" compiled
    "word pop-let 5 let x in ct-control-pop drop end end immediate compile-only
word main 5 let x in pop-let end 0 end" "error[parser-control-frame-invalid]: ct-control-pop: a block with locals or a scope" compiled
    "word odd \"odd\" ct-control-frame-new \"locals\" 3 ct-control-set ct-control-push end immediate compile-only
word main 5 odd end 0 end" "error[parser-control-frame-invalid]: control frame field 'locals' must be a list of tokens or nil" compiled
end

test "the reference's defer that says when it runs"
    "awk '/^### .let., .defer. and .arena-scope. written in L2/ { on = 1 } /^```/ { if (f != \"\") f = \"\"; else if (on && $0 == \"```l2\") f = \"p.sl\"; else if (on && $0 == \"```output\") { f = \"want\"; last = 1 } if (f == \"\" && last) exit; next } f != \"\" { print > f }' \"$ROOT/docs/reference.md\"" sh-tree
    "p.sl --no-cache -o p" comp ok
    "want" scratch-path file_read drop "p" exe-out 2swap assert-str=
end

test "a defer in control.sl's loops"
    "import control.sl
word main
  4 for
    r@ let i in
      defer \"d\" puts end
      i 3 == if continue end
      i 2 == if break end
      i puti cr
    end
  end
  3 for r@ let i in defer \"e\" puts end i 2 == if break end end end
  0 while dup 3 < do 1 + defer \"w\" puts end dup 2 == if continue end \"t\" puts end drop
  0
end" "4\nd\nd\nd\ne\ne\nt\nw\nw\nt\nw\n" compiled
end

@timeout 900000
test "the corpus builds as with the native forms"
    "selfhost/l2s" root-path "the trees' compiler (tools/build_l2_lib.sh)" require
    "for n in old new; do mkdir -p $n; (cd $n; for d in tests examples extra_tests tools libs selfhost docs; do [ -e \"$ROOT/$d\" ] && ln -s \"$ROOT/$d\" $d; done; cp -r \"$ROOT/stdlib\" stdlib; sed -i '1i import scopes_builtin.sl' stdlib/stdlib.sl); done; sed -i 's/^compile-time _scp-defs$/# ompile-time _scp-defs/' old/stdlib/scopes_builtin.sl" sh-tree
    "asm_same" scratch-path
    let p pn in
        l2s "tools/asm_same.sl" root-path cmd_arg "--no-cache" cmd_arg
        "--temp-dir" cmd_arg "tool-build" scratch-path cmd_arg "-o" cmd_arg p pn cmd_arg
        300000 cmd_timeout run
        code 0 != if "building tools/asm_same.sl failed:\n" report str_cat fail-test end
        p pn cmd_new
    end
    scratch cmd_cwd "TMPDIR" scratch cmd_env
    "--old" cmd_arg "old" cmd_arg "--new" cmd_arg "new" cmd_arg
    "--old-cc" cmd_arg "selfhost/l2s" root-path cmd_arg "--new-cc" cmd_arg "selfhost/l2s" root-path cmd_arg
    "--messages" cmd_arg 1800000 cmd_timeout run
    out " 1 differ, " assert-contains
    out "DIFF tests/general/flags_preview.sl: the same assembly, different messages" assert-contains
    out "+ 1. compile-time _scp-defs @<root>/stdlib/scopes_builtin.sl" assert-contains
end
