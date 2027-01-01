# let, defer and arena-scope: the language's block words (blocks.sl,
# arena.sl) and the same written as immediate words with control frames
# (scope_forms.sl here): a program with their uses does the same at each
# -O level with either, and wrong uses give the same errors.
# Both sides import scope_forms.sl (so both have its definitions, and number their
# labels alike); on the native side the line giving the names to its words
# is a comment.  (test_modifiers_builtin.sl builds the corpus with it.)
#
#   tools/l2tests/run.sh tools/l2tests/test_scopes_builtin.sl

import ./tools_support.sl

# Runs the shell script in the scratch directory (ROOT in it the root):
# a failure fails the test.
[*, script:ptr | script_len:int] -> [*]
word sh-tree
    let s sn in
        "" "sh" _sup_command "-c" cmd_arg s sn cmd_arg scratch cmd_cwd
        "ROOT" root cmd_env 300000 cmd_timeout run
        code 0 != if "the setup failed:\n" report str_cat fail-test end
    end
end

# The directory "native" or "module" (ACTIVE).
[* | active:int] -> [*, addr:ptr | len:int]
word side if "module" else "native" end end

# SIDE/lib/scopes.sl in the scratch directory: the module, the line
# running _scp-defs a comment unless ACTIVE.
[* | active:int] -> [*]
word lib
    let act in
        "mkdir -p " act side str_cat "/lib && cp \"$ROOT/tools/l2tests/scope_forms.sl\" " str_cat act side str_cat "/lib/scopes.sl" str_cat
        act not if " && sed -i 's/^compile-time _scp-defs$/# ompile-time _scp-defs/' native/lib/scopes.sl" str_cat end
        sh-tree
    end
end

# The program compiled with the flags on a side (after imports of the
# stdlib, arena.sl, except.sl, quot.sl and the module) and run: the compiler's
# output, without the notes of the compile-time code that raised an error and
# of the definition emitted (told of code that compile-time code gives back),
# then the program's.
[*, src:ptr, src_len:int, flags:ptr, flags_len:int | active:int] -> [*, addr:ptr | len:int]
word both-in
    let s sn f fn act in
        act side "/p.sl" str_cat
        "import stdlib.sl\nimport arena.sl\nimport except.sl\nimport lang/quot.sl\nimport lib/scopes.sl\n" s sn str_cat
        write-scratch 2drop
        "" "sh" _sup_command "-c" cmd_arg
        "cd " act side str_cat " && rm -f p && { \"$CC\" p.sl --no-cache -o p " str_cat f fn str_cat
        " 2>&1 | grep -v 'raised by compile-time code\\|compile-time stack\\|note: while emitting'; [ ! -x p ] || ./p; echo \"exit $?\"; } | sed \"s,$PWD,,\"" str_cat cmd_arg
        scratch cmd_cwd "CC" "selfhost/l2s" root-path cmd_env 120000 cmd_timeout run
        out "" str_cat
    end
end

# both-in on the two sides, which must be equal: its text.
[*, src:ptr, src_len:int, flags:ptr | flags_len:int] -> [*, addr:ptr | len:int]
word same
    let s sn f fn in
        s sn f fn 0 both-in s sn f fn 1 both-in
        let a an b bn in b bn a an assert-str= b bn end
    end
end

# Each way out of the forms' scopes, nested, shadowed and in quotations.
[*] -> [*, addr:ptr | len:int]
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
[* | n:int] -> [* | err:Err]
word negs let n in defer \"negs\" puts end n 0 < if n as Err ret end n 1 - negs ?ret 0 as Err end end
word main
  \"hello\" 1 2 9 f puti cr
  \"hello\" 1 2 3 f puti cr
  try loop catch puti cr end
  1 negs as int puti cr
  1 2 let a b in
    7 let a in a a + a! a puti cr end
    a b + b! b puti cr
    9 let c in c puti cr end
    # (an if in a let in an elif's condition is not the elif's)
    a 0 == if 1 elif b let c in c if \"if\" else \"\" end puts c end if 2 else 3 end puti cr
    q( defer \"quot\" puts end 6 let n in n puti cr end ) qcall
    arena-scope defer \"last\" puts end 0 ret end
  end
end
"
end

test "the forms do what the native ones do"
    "selfhost/l2s" root-path "the compiler (tools/scripts/build_l2_lib.sh)" require
    0 lib 1 lib
    program "" same "99\n" assert-contains
    program "-O0" same "exit 0" assert-contains
    program "-O3" same "exit 0" assert-contains
end

# The program fails on both sides alike, with the message.
[*, src:ptr, src_len:int, message:ptr | message_len:int] -> [*]
word wrong
    let s sn m mn in s sn "" same m mn assert-contains end
end

# (the body is read at each way out: one warning for each place)
test "a store in a defer that hides a word is told of as in the native ones"
    "selfhost/l2s" root-path "the compiler (tools/scripts/build_l2_lib.sh)" require
    0 lib 1 lib
    "[* | int] -> [*] word n! drop end [*] -> [*]
word f 1 let n in defer 10 n! n puti 10 n+! end n 5 > if ret end 3 n+! defer n puti 4 n! n puti end end end
[* | int] -> [*] word n+! drop end
word main f 0 end" "" same
    let t tn in
        # (of the word the file defines later, at its first place)
        t tn "p.sl:7:28\n" assert-contains t tn "p.sl:7:41\n" assert-contains
        t tn "p.sl:7:87\n" assert-contains t tn "3 warning(s) emitted" assert-contains
    end
end

test "their errors are the native ones"
    "selfhost/l2s" root-path "the compiler (tools/scripts/build_l2_lib.sh)" require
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
    "word main defer 1 if break end end 0 end" "'break' in a defer's body" wrong
    "word main defer \"x\" puts" "error[parser-defer-invalid]: 'defer' without 'end'" wrong
    "word main defer nosuch end 0 end" "nosuch" wrong
    "macro m `defer 1 drop end` emit ;\nword main m 0 end" "'defer' in a macro's expansion" wrong
    "macro m `arena-scope 1 drop end` emit ;\nword main m 0 end" "'arena-scope' in a macro's expansion" wrong
    "word x arena-scope end end\ncompile-time x\nword main 0 end" "'arena-scope' in compile-time code" wrong
end

# The program, after the stdlib's and the module's imports, builds and
# prints WANTED; or does not build, with an error that has WANTED.
[*, src:ptr, src_len:int, wanted:ptr | wanted_len:int] -> [*]
word compiled
    let s sn w wn in
        "p.sl" "import stdlib.sl\nimport core/control.sl\nimport lang/scope_words.sl\n" s sn str_cat write-scratch 2drop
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
    "awk '/^This .defer. says when it runs/ { on = 1 } /^```/ { if (f != \"\") f = \"\"; else if (on && $0 == \"```l2\") f = \"p.sl\"; else if (on && $0 == \"```output\") { f = \"want\"; last = 1 } if (f == \"\" && last) exit; next } f != \"\" { print > f }' \"$ROOT/docs/reference/locals.md\"" sh-tree
    "p.sl --no-cache -o p" comp ok
    "want" scratch-path file_read ignore "p" exe-out 2swap assert-str=
end

test "a defer in control.sl's loops"
    "import core/control.sl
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

test "break and continue in control.sl's loops with more on the stack than at the loop's end"
    "import core/control.sl
import lang/short_circuit.sl
[* | n:int] -> [* | int]
word first let n in 0 while 1 + dup n < do 7 over 3 == if drop break end drop end end end
[* | n:int] -> [* | int]
word skipped 0 swap for 1 + 7 over 3 == if drop continue end drop 10 + end end
[* | n:int] -> [* | int]
word both let n in 0 while dup n < and-if dup 5 != end do 1 + end end end
word main 9 first puti cr 5 skipped puti cr 9 both puti cr 0 end" "3\n55\n5\n" compiled
end

test "control.sl's blocks in compile-time code: a ret out of a for, and a compile-only word kept by --no-dce"
    "flags \"--no-dce\"
import core/control.sl
word at-three 5 for r@ 3 == if 33 ret end end 0 end
compile-only
word named if ct-control-depth else 7 end end
compile-only
word shown \"literal\" at-three 0 named + ct-op-emit end
immediate compile-only
word main shown puti cr 0 end" "40\n" compiled
end

# Loops with names and loop-index, break, continue and ret out of them, in the
# program's code and in compile-time code.
[*] -> [*, addr:ptr | len:int]
word loops
    "[*, a:int | b:int] -> [* | int]
word sums let a b in 0 a for i in b for j in i j == if continue end i j + b > if break end i j * + end end end end noinline
[*, a:int | b:int] -> [* | int]
word numbers let a b in 0 a for 0 loop-index + b for 1 loop-index 0 loop-index * + end end end end noinline
[*, a:int | b:int] -> [* | int]
word found let a b in a for i in b for j in i j * 12 == if i ret end end end -1 end end noinline
[* | s:any] -> [* | n:int]
word digits 0 swap while dup 0 > do dup 5 > if 6 - else 1 - end swap 1 + swap end drop end noinline
[*] -> [* | int]
word early 0 5 for i in 3 for j in i j * + end 0 loop-index + end end compile-only
[* | n:int] -> [* | int]
word third for i in i 3 == if i 100 + ret end end 7 end compile-only
[*] -> [*]
word shown \"literal\" early ct-op-emit \"literal\" 6 third ct-op-emit end immediate compile-only
word main
  7 5 sums puti 32 putc 7 5 numbers puti 32 putc 5 7 found puti 32 putc 20 digits puti 32 putc
  shown puti 32 putc puti cr
  0
end
"
end

test-each "control.sl's loops with names, loop-index and the ways out of them, as the compiler's own"
    ( "-O0" ) ( "" ) ( "-O2" ) ( "-O3" ) ( "--debug" ) ( "--check-rstack --debug" ) ( "--annotate-asm" )
    let flags nf in
        2 for active in
            "p.sl" "import stdlib.sl\n" active if "import core/control.sl\n" else "\n" end str_cat loops str_cat write-scratch 2drop
            "p.sl --no-cache -o p " flags nf str_cat comp ok
            "p" exe-out "30 231 2 5 103 40\n" assert-str=
        end
    end
end

# let in compile-time code: in loops left early, one in the other, a str's.
[*] -> [*, addr:ptr | len:int]
word ct-lets
    "[*, a:int | b:int] -> [* | int]
word mixed
  let a b:int in
    0 a for i in
      b let c in
        i 2 == if c 2 == if continue end end
        i 4 == if break end
        i c * 7 2 rot let e:str d in d e.len + + end
      end
    end
    a b + let s in s 1 s+! s + + end
  end
end compile-only
[* | n:int] -> [* | int]
word inner let n in n 3 > if n let m in m 100 + ret end end 0 while dup n < do 1 + let k in k end end end end compile-only
[*, n:int | m:int] -> [* | int]
word shadow let n m in n let n in n 1 + n! n m + end n + end end compile-only
[*] -> [*]
word show \"literal\" 6 5 mixed ct-op-emit \"literal\" 9 inner ct-op-emit \"literal\" 2 inner ct-op-emit \"literal\" 4 5 shadow ct-op-emit end immediate compile-only
word main show puti cr puti cr puti cr puti cr 0 end
"
end

test-each "let in compile-time code written in L2, as the compiler's own"
    ( "" "" ) ( "" "--debug" ) ( "import lib/scopes.sl" "" ) ( "import lib/scopes.sl" "--debug" )
    ( "import core/control.sl\nimport lib/scopes.sl" "" ) ( "import core/control.sl\nimport lib/scopes.sl" "-O3" )
    let head hn flags nf in
        "" "sh" _sup_command "-c" cmd_arg "mkdir -p lib && cp \"$ROOT/tools/l2tests/scope_forms.sl\" lib/scopes.sl" cmd_arg
        scratch cmd_cwd "ROOT" root cmd_env run
        "p.sl" "import stdlib.sl\n" head hn str_cat "\n" str_cat ct-lets str_cat write-scratch 2drop
        "p.sl --no-cache -o p " flags nf str_cat comp ok
        "p" exe-out "14\n2\n109\n61\n" assert-str=
    end
end

test-each "an error in the blocks of blocks.sl, and the rest is still read"
    ( "word f 1 if 5 let w in w drop else 2 drop end end end" 2
      "error[parser-control-mismatch]: 'else' needs an open 'if', but the innermost open block is 'let' (opened at 3:21)" "p.sl:3:31\n" )
    ( "word f 3 for else end end" 2
      "error[parser-control-mismatch]: 'else' needs an open 'if', but the innermost open block is 'for' (opened at 3:10)" "p.sl:3:14\n" )
    ( "word f 1 let a in do end end" 2
      "error[parser-control-mismatch]: 'do' needs an open 'while', but the innermost open block is 'let' (opened at 3:16)" "p.sl:3:19\n" )
    ( "word f 1 if 2 else 3 else 4 end end" 2
      "error[parser-control-mismatch]: 'else' needs an open 'if', but the innermost open block is 'else' (opened at 3:15)" "p.sl:3:22\n" )
    ( "word f 1 while 2 end end" 2
      "error[parser-control-mismatch]: 'while' loop has no 'do': write 'while <condition> do <body> end'" "p.sl:3:18\n" )
    ( "word f 0 while list-new do 1 + end puti end compile-only\ncompile-time f" 1
      "error[ct-control-flow-invalid]: branch expects integer or boolean condition" "p.sl:3:25\n" )
    ( "word f 1 if else 3 end elif 5 end end" 2
      "error[parser-control-underflow]: 'elif' without a matching 'if'" "p.sl:3:24\n" )
    ( "word f 1 if 2 elif 3 end end" 2
      "error[parser-control-mismatch]: 'elif' at 3:15 has no 'if' before this 'end': write 'elif <condition> if <body>'" "p.sl:3:22\n" )
    ( "word f 1 if 2 elif 3 else 4 end end" 2
      "error[parser-control-mismatch]: 'elif' at 3:15 has no 'if' before this 'else': write 'elif <condition> if <body>'" "p.sl:3:22\n" )
    let text n count first fn place pn in
        "p.sl" "import core/core.sl\n\n" text n str_cat "\nword main 0 end\nword g else end\n" str_cat write-scratch 2drop
        "p.sl --no-cache -o p" comp code 1 assert=
        err first fn assert-contains err place pn assert-contains
        err count int>str " error(s) emitted" str_cat assert-contains
    end
end

test-each "a wrong block in a compile-time word is one error, and names the block"
    ( "1 if 2 for else end end" "'for' block opened at 3:10" ) ( "5 let a in else end" "'let' block opened at 3:11" )
    ( "1 if 2 else 3 else 4 end" "'else' block opened at 3:10" ) ( "begin end" "'begin' block opened at 3:3" )
    let body n note nn in
        "p.sl" "import stdlib.sl\nword w1\n  " body n str_cat "\nend\ncompile-only\nword main 0 end\n" str_cat write-scratch 2drop
        "p.sl --no-cache --no-effects -o p" comp code 1 assert=
        err "\n1 error(s) emitted" assert-contains err note nn assert-contains
    end
end

test-each "block words of a program's own: unless with the language's else, a loop with its test at the end"
    ( "" ) ( "-O0" ) ( "-O2" ) ( "-O3" ) ( "--debug" ) ( "--check-rstack --debug" ) ( "--annotate-asm" ) ( "--no-dce" )
    let flags nf in
        "p.sl" "import stdlib.sl
import core/control.sl
block-word unless as if   word not branch_zero if_false   => label if_false ;
block-word repeat loop next done then until   label begin ;
block-word until after repeat   label next branch_zero begin label done ;
[* | n:int] -> [* | int]
word turns let n in 0 repeat 1 n-! n 7 == if break end n 2 % if n 0 <= continue end 1 + n 0 <= until end end
[* | n:int] -> [* | int]
word kind unless 1 else 2 end end
[*] -> [*]
word shown \"literal\" 6 turns 10 * 0 kind + ct-op-emit end immediate compile-only
[*] -> [*]
word last 2 repeat defer \"d\" puts end 1 - dup 0 == until drop end
word main 6 turns puti 12 turns puti 0 kind puti 5 kind puti shown puti cr last 0 end
" write-scratch 2drop
        "p.sl --no-cache --no-effects -o p " flags nf str_cat comp ok
        "p" exe-out "321231\nd\nd\n" assert-str=
    end
end

# (the scans ahead for a block's `end` know what each of them does: opens, goes on after a
# condition, closes)
test-each "block words of a program's own like while, elif and begin, in a defer's body, a macro and a match"
    ( "" ) ( "-O0" ) ( "-O3" )
    let flags nf in
        "q.sl" "import stdlib.sl
import core/control.sl
block-word xif   branch_zero if_false   => label if_false ;
block-word xif after xelif   branch_zero if_false   => label if_false label if_end ;
block-word xelse after xif   jump if_end label if_false   => label if_end ;
block-word xelif after xif then xif   jump if_end label if_false ;
block-word xwhile as while_open with end then xdo   label begin ;
block-word xdo after while_open as xwhile loop begin end   branch_zero end   => jump begin label end ;
block-word xbegin loop begin again_end then xagain   label begin ;
block-word xagain after xbegin   jump begin label again_end ;
macro three 0 0 xbegin 1 + dup 3 == xif break end xagain puti 0 xif 5 puti xelif 1 xif 6 puti end ;
three
[* | n:int] -> [*]
word forms
    let n in
        defer 0 let a in xwhile a n < xdo 1 a+! end a puti end 32 putc end
        defer n 1 == xif 1 xelif n 2 == xif 2 xelse 3 end puti end
        0 xbegin 1 + dup n > xif break end xagain puti
        n match
            [2] => 0 xbegin 1 + dup 4 == xif break end xagain puti
            [_] => n 1 == xif 7 xelif n 3 == xif 8 xelse 9 end puti
        end
    end
end
word main 1 forms 2 forms 3 forms 4 forms cr 0 end
" write-scratch 2drop
        "q.sl --no-cache -o q " flags nf str_cat comp ok
        out "36" assert-contains
        "q" exe-out "2711 3422 4833 5934 \n" assert-str=
    end
end

# A form of a program's own: names and a word at every way out, in the words
# that follow it and at each of them; one for later; in compile-time code too.
test-each "block words of a program's own with names, a word at every way out, and later"
    ( "" ) ( "-O0" ) ( "-O2" ) ( "-O3" ) ( "--debug" ) ( "--check-rstack --debug" ) ( "--annotate-asm" ) ( "--no-dce" )
    let flags nf in
        "p.sl" "import stdlib.sl
import core/control.sl
import except.sl
block-word given names scope ;
block-word finally-do later ;
block-word locked leave unlocking   word locking ;
block-word each-of loop next done with top   names   label next ;
word locking \"<\" puts end
word unlocking \">\" puts end
[* | n:int] -> [* | int]
word ways given n:int in
    finally-do \"f\" puts end
    locked
      n 0 == if 10 ret end
      n 1 == if \"out\" throw_msg end
      3 for i in locked i n == if break end i puti end end cr
    end
    n 1 n+! n +
end end
[*, a:int | b:int] -> [* | int]
word sum given a b in b 2 given b:int c in a b c + + 1 a+! a + end end end compile-only
[*] -> [*]
word shown \"literal\" 3 4 sum ct-op-emit end immediate compile-only
word main 0 ways puti cr 2 ways puti cr try 1 ways puti catch drop \"caught\" puts end shown puti cr 0 end
" write-scratch 2drop
        "p.sl --no-cache --no-effects -o p " flags nf str_cat comp ok
        "p" exe-out "<\n>\nf\n10\n<\n<\n0>\n<\n1>\n<\n>\n\n>\nf\n5\n<\n>\nf\ncaught\n13\n" assert-str=
    end
end

test-each "what is wrong at a block word of a program's own is told by its name"
    ( "block-word given names scope ; word main 1 given a b" "'given' without 'in': write 'given a b in ... end'" )
    ( "block-word given names scope ; word main 1 given in end 0 end" "'given' without names: write 'given a b in ... end'" )
    ( "block-word locked leave b word a ; word a end word b end word x locked end end compile-only compile-time x word main 0 end" "'locked' in compile-time code" )
    ( "block-word locked leave b word a ; word a end word b end macro m `locked 1 drop end` emit ; word main m 0 end" "'locked' in a macro's expansion" )
    ( "block-word after-all later ; word main after-all ret end 0 end" "'ret' in a defer's body" )
    ( "block-word after-all later ; word main after-all 0 if after-all 1 drop end end end 0 end" "'after-all' in a defer's body" )
    ( "block-word after-all later ; word x after-all 1 drop end end compile-only compile-time x word main 0 end" "'after-all' in compile-time code" )
    let text n part pn in
        "p.sl" "import stdlib.sl\nimport core/control.sl\n" text n str_cat "\n" str_cat write-scratch 2drop
        "p.sl --no-cache --no-effects -o p" comp code 1 assert=
        err part pn assert-contains err "p.sl:" assert-contains
    end
end

test-each "what is wrong in the definition of a block word is told"
    ( "block-word a label x\n:asm b { ret } ;" "':asm' is no operation (label, jump, branch_zero, for_begin, for_end, word): is a ';' missing before it?" )
    ( "block-word a label x word" "a block word's definition has no closing ';'" )
    ( "block-word a goto x ;" "'goto' is no operation" )
    ( "block-word a with b with c with d with e with f with g with h with i with j label b ;" "more than 8 labels" )
    ( "block-word a label b label b label b label b label b label b label b label b label b label b label b label b label b ;" "more than 12 operations" )
    ( "block-word a then b label x ;\n\nword f a end end word main 0 end" "'a'" )
    let text n part pn in
        "p.sl" "import stdlib.sl\nimport core/control.sl\n" text n str_cat " " str_cat write-scratch 2drop
        "p.sl --no-cache -o p" comp code 1 assert=
        err part pn assert-contains err "p.sl:" assert-contains
    end
end

test "the kinds of let's names are known: %v, a wrong kind, floats"
    0 lib 1 lib
    "import lang/derive.sl
import fmt.sl
struct Box field a i64 field c i64 end
derive show
struct Pin field a i64 end
word main
  Box.size alloc 7 let b:Box n in
    1 b.a! 2 b.c! b n \"%v %v\\n\" printf
  end
  1.5 2.5 let x:float y:float in x y f+ x \"%v %v\\n\" printf end
  0
end
" "-O2" same
    let s sn in
        s sn "Box(a: 1, c: 2) 7\n" assert-contains
        s sn "4.0 1.5\n" assert-contains
    end
    "struct Box field a i64 end
struct Pin field a i64 end
[* | p:Pin] -> [*]
word pin Pin.a@ puti cr end
word main Box.size alloc let b:Box in b pin end 0 end
" "'pin' takes p:Pin, but gets a Box" wrong
end
