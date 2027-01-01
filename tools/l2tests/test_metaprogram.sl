# Programs that watch and change their own compilation in l2s: the
# program.* events, the source program.parsed handlers add, the errors of
# their handlers.
#
#   selfhost/l2s tools/l2tests/test_metaprogram.sl -o build/l2tests/test_metaprogram
#   build/l2tests/test_metaprogram

import fmt.sl
import ./support.sl

# Writes the source, after an import of stdlib.sl, to NAME.sl in the
# scratch directory and compiles it there with the arguments (split at
# spaces) and --no-cache: code, out and err are the compiler's.
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word build
    let n nn s sn a an in
        n nn ".sl" str_cat "import stdlib.sl\n" s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg a an args run
        end
    end
end

# What --emit-model writes of the source (m.sl, checked only) that is the
# program's own: its definitions, all types and the imports it has, with
# the scratch directory's path as "@".
[*, src:ptr | src_len:int] -> [*, text:ptr | len:int]
word model
    let s sn in "m" s sn "--check --emit-model m.json" build end
    code 0 assert=
    "m.json" read-scratch scratch "@" replace rel-root lines
    let ls in
        "" ls strlist_len for i in
            ls i strlist_get
            let l ln in
                l ln "\"file\":\"@/" contains? l ln "\"form\":" contains? or l ln "\":[" contains? or if
                    l ln str_cat "\n" str_cat
                end
            end
        end
        ls strlist_free
    end
end

# Runs the program NAME of the scratch directory: code, out and err are
# its.
[*, name:ptr | name_len:int] -> [*]
word exe
    scratch-path scratch 2swap _sup_command run
end

# How many times the last run's stderr has the part.
[*, part:ptr | part_len:int] -> [* | n:int]
word err-times let p pn in err p pn count_of end end

# A handler of every program.* event that tells its name.
[*] -> [*, addr:ptr | len:int]
word tell-prog
    "word tell event-name \"<\" swap string-append \">\" string-append ct-diagnostic-note end on-event \"program.*\"\nword main 0 end\n"
end

# ---------------------------------------------------------------------------
#  The events
# ---------------------------------------------------------------------------

test "the events of a compile, in order"
    "tell" tell-prog "-o tell" build
    code 0 assert=
    err "<program.parsed>" index_of err "<program.checked>" index_of assert<
    err "<program.checked>" index_of err "<program.emitted>" index_of assert<
    err "<program.emitted>" index_of err "<program.built>" index_of assert<
    # (nothing added: one round)
    "<program." err-times 4 assert=
    # (nothing is built)
    "tell" tell-prog "--check" build
    code 0 assert=
    "<program." err-times 2 assert=
    "<program.checked>" err-times 1 assert=
    "tell" tell-prog "--no-artifact" build
    "<program." err-times 3 assert=
    "<program.built>" err-times 0 assert=
    "tell" tell-prog "--emit-asm -o tell.asm" build
    "<program.built>" err-times 0 assert=
    "tell" tell-prog "--no-events -o tell2" build
    code 1 assert=
end

test "the events' payloads"
    "pay" "word tell repr ct-diagnostic-note end on-event \"program.*\"
word w 1 end
word h \"three\" ct-def-exists? not if \"word three 3 end word four 4 end\" ct-program-add-source end drop end on-event \"program.parsed\"
word main three four + puti cr 0 end
"   "-o pay" build
    code 0 assert=
    err "\"payload\":{\"added\":[],\"round\":1}" assert-contains
    err "\"payload\":{\"added\":[\"<DefinitionHandle " assert-contains
    err ">\"],\"round\":2}" assert-contains
    "program.parsed" err-times 2 assert=
    err "\"payload\":{\"last\":0,\"round\":1,\"warnings\":0}" assert-contains
    err "\"words\":" assert-contains
    err "\"payload\":{\"artifact\":\"" scratch str_cat "/pay\",\"kind\":\"exe\",\"last\":1}" str_cat assert-contains
    "pay" exe
    out "7\n" assert-str=
    "pay" "word tell \"kind\" event-payload-get drop ct-diagnostic-note end on-event \"program.built\"\nword main 0 end\n" "--artifact static -o pay.a" build
    err "]: static\n" assert-contains
end

# ---------------------------------------------------------------------------
#  Source added
# ---------------------------------------------------------------------------

# main calls words two handlers add, the second one's made from the
# first's in the next round.
[*] -> [*, addr:ptr | len:int]
word add-prog
    "word a \"one\" ct-def-exists? not if \"word one 1 end\" ct-program-add-source end drop end on-event \"program.parsed\"
word b
    \"one\" ct-def-exists? \"two\" ct-def-exists? not and if
        `word two one one + end` ct-program-add-source
    end
    \"round\" event-payload-get drop 3 == if \"last round\" ct-diagnostic-note end
end on-event \"program.parsed\"
word main one puti cr two puti cr 0 end
"
end

test "source added in rounds"
    "add" add-prog "-o add" build
    code 0 assert=
    "]: last round\n" err-times 1 assert=
    "add" exe
    out "1\n2\n" assert-str=
    # (the same bytes again, and with every optimizer level a program)
    "add" read-scratch
    "add" add-prog "-o add" build
    "add" read-scratch assert-str=
    "-O0" "-O2" "-O3"
    3 for
        let o on in
            "add" add-prog "-o add " o on str_cat build
            code 0 assert=
            "add" exe
            out "1\n2\n" assert-str=
        end
    end
end

test "handlers run in the order of their subscriptions"
    "first.sl" "word h1 drop \"h1\" ct-diagnostic-note end on-event \"program.parsed\"\n" write-scratch 2drop
    "second.sl" "word h2 drop \"h2\" ct-diagnostic-note end on-event \"program.parsed\"\n" write-scratch 2drop
    "order" "import second.sl\nimport first.sl\nword main 0 end\n" "-o order" build
    code 0 assert=
    err "]: h2\n" index_of 0 assert>=
    err "]: h2\n" index_of err "]: h1\n" index_of assert<
end

test "added source is a file of its own"
    "sub" scratch-path mkdir ignore
    "sub/x.sl" "word subw 77 end\n" write-scratch 2drop
    # (its imports are looked for next to the input)
    "sub/imp.sl" "import stdlib.sl
word h \"subw\" ct-def-exists? not if \"import x.sl\" ct-program-add-source end drop end on-event \"program.parsed\"
word main subw puti cr 0 end
"   write-scratch
    let p pn in scratch l2s-in p pn cmd_arg "-o imp --no-cache" args run end
    code 0 assert=
    "imp" exe
    out "77\n" assert-str=
    # (what emit gives is read too)
    "emits" "word h \"w\" ct-def-exists? not if `word w 5 end` emit end drop end on-event \"program.parsed\"\nword main w puti cr 0 end\n" "-o emits" build
    code 0 assert=
    "emits" exe
    out "5\n" assert-str=
    # (and the debug information names it)
    "dbg" add-prog "--debug -o dbg" build
    code 0 assert=
    "dbg" exe
    out "1\n2\n" assert-str=
end

# A program whose handler h, on line 3, adds the text once.
[*, text:ptr | text_len:int] -> [*, src:ptr | src_len:int]
word adds
    let t tn in
        "word h \"one\" ct-def-exists? not if\n        \"" t tn str_cat
        "\" ct-program-add-source end drop end on-event \"program.parsed\"\nword main 0 end\n" str_cat
    end
end

test "errors in added source"
    "bad" "word one 1 end\\nword two 2 if end end end" adds "-o bad" build
    code 1 assert=
    err "error[parser-unexpected-end]" assert-contains
    err "--> <added by h>:2:" assert-contains
    err "| word two 2 if end end end" assert-contains
    err "note: added by ct-program-add-source at " "bad.sl" scratch-path str_cat ":3\n" str_cat assert-contains
    "bad" "word one 1 nope end preserve\\n" adds "-o bad" build
    code 1 assert=
    "bad" "word one 1 nope end\\npreserve word keep one end" adds "-o bad" build
    code 1 assert=
    err "error[emission-unknown-word]: unknown word 'nope'" assert-contains
    err "--> <added by h>:1:" assert-contains
end

test "a handler that always adds"
    "ever" "word h drop \"word \" \"x\" gensym string-append \" 1 end\" string-append ct-program-add-source end on-event \"program.parsed\"\nword main 0 end\n" "-o ever" build
    code 1 assert=
    err "error[program-rounds-exceeded]: program.parsed handlers still add source after 100 rounds: 'h'" assert-contains
    err "ever.sl:2" assert-contains
    err "help: do that once" assert-contains
end

test "source is added in program.parsed only"
    "late" "word h drop \"word one 1 end\" ct-program-add-source end on-event \"program.checked\"\nword main 0 end\n" "-o late" build
    code 1 assert=
    err "error[ct-argument-invalid]: ct-program-add-source: source can be added only in a program.parsed handler" assert-contains
    "late" "word h \"word one 1 end\" ct-program-add-source end compile-only compile-time h\nword main 0 end\n" "-o late" build
    code 1 assert=
    err "source can be added only in a program.parsed handler" assert-contains
    "late" "word h drop `word one 1 end` emit end on-event \"program.emitted\"\nword main 0 end\n" "-o late" build
    code 1 assert=
    err "a program.emitted handler emitted source, which nothing reads" assert-contains
    "late" "word h drop 5 ct-program-add-source end on-event \"program.parsed\"\nword main 0 end\n" "-o late" build
    code 1 assert=
    err "ct-program-add-source expects a string or a Syntax, got int" assert-contains
end

# ---------------------------------------------------------------------------
#  A handler that fails
# ---------------------------------------------------------------------------

# A handler failing in the event: the error, with the note, and exit 1.
[*, event:ptr | event_len:int] -> [*]
word fails-in
    let e en in
        "fail" "word h drop \"no\" ct-parser-error end on-event \"" e en str_cat "\"\nword main 0 end\n" str_cat "-o fail" build
        code 1 assert=
        err "error[ct-parser-error-raised]: no" assert-contains
        err "note: event handler 'h' (" "fail.sl" scratch-path str_cat ":2) failed in " str_cat e en str_cat "\n" str_cat assert-contains
        # (program.built's artifact is there)
        "fail" scratch-path exists? e en "program.built" streq assert=
    end
end

test "a failing handler is named"
    "program.parsed" fails-in
    "program.checked" fails-in
    "program.emitted" fails-in
    "program.built" fails-in
    # (another event's handler: no note)
    "fail" "word h drop \"no\" ct-parser-error end on-event \"compile.end\"\nword main 0 end\n" "-o fail" build
    code 1 assert=
    err "failed in" assert-not-contains
end

test "the time limit holds in a handler"
    "slow" "word h drop begin again end on-event \"program.checked\"\nword main 0 end\n" "--ct-time-limit 1 -o slow" build
    code 1 assert=
    err "error[ct-time-limit]" assert-contains
    err "failed in program.checked" assert-contains
end

test "warnings of the last phase are told"
    "warn" "word h drop \"look\" ct-diagnostic-warning end on-event \"program.built\"\nword main 0 end\n" "-o warn" build
    code 0 assert=
    err "warning[ct-warning-raised]: look" assert-contains
end

# ---------------------------------------------------------------------------
#  No subscriber
# ---------------------------------------------------------------------------

test "a build with a program.built handler is not kept in the cache"
    "c.sl" "import stdlib.sl\nword h drop \"ran\" puts end on-event \"program.built\"\nword main 0 end\n" write-scratch
    let p pn in
        2 for
            scratch l2s-in p pn cmd_arg "-o c" args
            "L2_CACHE_DIR" "cache" scratch-path cmd_env run
            code 0 assert=
            out "ran" assert-contains
        end
    end
end

test "a compile without handlers has no events of its own"
    # (the subscription of another event sees none of them)
    "none" "word h drop end on-event \"compile.*\"\nword main 0 end\n" "-o none" build
    code 0 assert=
    err "" assert-str=
end

test "--check makes the program's code only for the events of it"
    "import stdlib.sl\nword h drop \"told\\n\" eputs end on-event \""
    let h hn in
        "chk" h hn "program.parsed\"\nword main 0 end\n" str_cat "--check --time-report" build
        code 0 assert= "told" err-times 1 assert=
        err "optimize" assert-contains err "runtime and tables" assert-not-contains
        "chk" h hn "word.compile.end\"\nword main 0 end\n" str_cat "--check --time-report" build
        code 0 assert= err "told" assert-contains
        err "runtime and tables" assert-contains
    end
end

# ---------------------------------------------------------------------------
#  The program model
# ---------------------------------------------------------------------------

test "--emit-model: every kind of definition"
    "lib.sl" "[* | n:int] -> [* | m:any]\nword twice 2 * end\nword __hidden 3 end\nword uses __hidden end\n" write-scratch 2drop
    "import lang/gvars.sl
import lib.sl
import lib.sl as other
extern int getpid()
extern double pow(double x, double y)
const LIMIT 10
global counter
:asm nopw { ret } ;
inline word small 1 + end
macro sq (x) `$x $x *` emit ;
macro defw (n) `word $n 4 end` emit ;
macro text 2 dup * ;
word mk `word made 7 end` emit end immediate compile-only
word reg \"word registered 8 end\" ct-def-register-source drop end immediate compile-only
mk
defw nine
reg

[* | a] -> [*, a | b:any]
word pair dup made + end
word loops begin again end
word main 0 end
"
    model let t tn in "test_metaprogram" "definitions" t tn golden end
end

test "--emit-model: types"
    "import lang/enum.sl
struct Point field x i32 field y f64 field name 24 end
cstruct C cfield a int cfield s char* cfield arr int 4 cfield next struct C * end
cunion U
    cfield i int    # a comment
    cfield d double
end
enum Color red green blue end\nbits Perm read write end
variant Shape\n    case circle r\n    case rect w h\nend
word main 0 end\n"
    model let t tn in "test_metaprogram" "types" t tn golden end
end

test "--emit-model is written with every artifact"
    "a" "word main 0 end\n" "-o a --emit-model out/dir/m.json" build
    code 0 assert=
    "out/dir/m.json" read-scratch "\"name\":\"main\"" assert-contains
    "b" "word main 0 end\n" "--emit-asm -o b.asm --emit-model b.json" build
    code 0 assert=
    "b.json" read-scratch "\"name\":\"main\"" assert-contains
    "c" "word main nope end\n" "-o c --emit-model c.json" build
    code 1 assert=
end

test "the copies -O2 makes of words for quotations are not the program's definitions"
    "copies" "import lang/quot.sl\nword inc 1 + end noinline\nword twice let x f in x f qcall f qcall end end
word h drop ct-program-defs let l in l list-length for i in l i list-get dup ct-def-own? if ct-def-name puts else drop end end end
end on-event \"program.emitted\"
word main 1 &inc quot twice puti cr 0 end\n" "-O2 -o copies" build
    code 0 assert=
    out "inc\ntwice\nh\nmain\n" assert-contains
end

test "the model words in a handler"
    "words" "word leaf 1 end\nword both leaf leaf + 2 * end\nword unused both drop end
word names let l in l list-length for i in l i list-get ct-def-name puts end end end compile-only
word get ct-def-find end compile-only
word own let l in list-new l list-length for i in l i list-get dup ct-def-own? if list-append else drop end end end end compile-only
word h drop
    \"defs\" puts ct-program-defs own names
    \"callees\" puts \"both\" get ct-def-callees names
    \"callers\" puts \"leaf\" get ct-def-callers names
    \"both\" get ct-def-reached? puti \"unused\" get ct-def-reached? puti cr
    ct-program-files 0 list-get ct-program-imports 0 list-get dup \"path\" map-get drop puts
    dup \"line\" map-get drop puti \"own?\" map-get drop puti cr
    \"words.sl\" string-contains? puti cr
end on-event \"program.checked\"
word main both drop 0 end\n" "-o words" build
    code 0 assert=
    out "defs\nleaf\nboth\nunused\nnames\nget\nown\nh\nmain\n" assert-contains
    out "callees\nleaf\n+\n*\ncallers\nboth\n10\nstdlib.sl\n11\n1\n" assert-contains
end

test "the model outside a phase is an error"
    7 for i in
        i match
            [0] => "ct-program-defs" [1] => "0 ct-def-own?" [2] => "ct-program-imports" [3] => "ct-program-files"
            [4] => "0 ct-def-callees" [5] => "0 ct-def-callers" [_] => "0 ct-def-reached?"
        end
        let w wn in
            "early" "word h " w wn str_cat " drop end immediate compile-only\nh\nword main 0 end\n" str_cat "--check" build
        end
        code 1 assert=
        err "error[ct-argument-invalid]:" assert-contains
        err "the program is still being read (use it in a program.* handler)" assert-contains
    end
end

test-each "a defining word's declaration" ( "form NME" 1 ) ( "form name NAMES" 0 ) ( "form a x NAME-of" 0 ) ( " NAME" 1 ) ( "form" 0 )
    let form fl bad in
        "declared" "word f \"" form fl str_cat "\" ct-parser-register-definition-form end compile-only\ncompile-time f\nword main 0 end\n" str_cat "--check" build
        code bad assert=
        bad if err "error[ct-argument-invalid]: ct-parser-register-definition-form: a form is its word alone or its word, NAME and the names it makes" assert-contains end
    end
end

test "the types read so far, the last one, and whether the events come"
    "sofar" "import lang/enum.sl\nword h ct-type-last dup nil? if drop \"none\" end puts ct-program-types list-length puti ct-program-events? puti cr end immediate compile-only
h struct A field x end h enum E a b end h type K int h\nword main 0 end\n" "--check" build
    code 0 assert=
    out "none\n01\nA\n11\nE\n21\nK\n21\n" assert-str=
end

test "a Diagnostic is told at its own origin"
    "orig" "word h ct-parser-consume token-origin let o in
    \"warning\" \"my-warn\" nil nil \"w\" o list-new diagnostic-new ct-diagnostic-warning
    \"note\" \"my-note\" nil nil \"n\" o list-new diagnostic-new ct-diagnostic-note
    \"error\" \"my-err\" \"c\" nil \"e\" o list-new diagnostic-new ct-diagnostic-raise
end end immediate compile-only
word main 0 end\n   h here\n" "--check" build
    code 1 assert=
    err "warning[my-warn]: w\n" assert-contains
    err "note[my-note]: n\n" assert-contains
    err "error[my-err]: e\n" assert-contains
    err "orig.sl:8:6\n" assert-contains
end

test "the macros and the store of a program stay for its later handlers"
    "store" "import lang/ct_store.sl\nword h drop \"k\" 5 ct-store-set \"k\" ct-store-get drop puti cr end on-event \"program.checked\"\nword main 0 end\n" "-o store" build
    code 0 assert=
    out "5\n" assert-contains
end

# ---------------------------------------------------------------------------
#  metaprogram.sl
# ---------------------------------------------------------------------------

test "a generator of a compile-only word reports from inside"
    "gen" "import gen.sl\nword l1 \"one\" ct-diagnostic-note 1 gen_yield \"two\" ct-diagnostic-note 2 gen_yield end compile-only
word start &l1 gen_new dup gen_next drop puti dup gen_next drop puti gen_free cr end compile-only\ncompile-time start\nword main 0 end\n" "--check" build
    code 0 assert=
    out "12\n" assert-str=
    err "note[ct-note-raised]: one" assert-contains
    err "note[ct-note-raised]: two" assert-contains
end

test "a generator runs at compile time whose word has a macro of the program's or the library's"
    # (the word is compiled when it first runs, in the generator, while the call
    # of gen_next waits)
    "genm" "import stdlib.sl\nimport gen.sl\nmacro five ` 5 ` emit ;
word g five + gen_yield syscall.getpid 0 > gen_yield 0 gen_yield end
word z &g 7 gen_new_arg dup foreach puti cr end gen_free end\ncompile-time z\nword main 0 end\n" "--check" build
    code 0 assert=
    out "12\n1\n0\n" assert-str=
end

test "a loop's index at compile time, with a loop in a generator, a task or a comparator it runs"
    # (each has stacks of its own, and the counts its loops began with)
    "loops" "import stdlib.sl\nimport gen.sl\nimport async.sl
word g 3 for i in i gen_yield end end
word t drop 2 for end end
word z
    &g gen_new
    let g in
        4 for j in
            g gen_next drop puti
            8 sched_new &t 0 sched_spawn_arg sched_run sched_free
            j puti ' ' putc
        end
        g gen_free
    end
    cr
end\ncompile-time z\nword main 0 end\n" "--check" build
    code 0 assert=
    out "00 11 22 03 \n" assert-str=
end

# A program with three loops: one that adds source and counts, one that
# only looks, one that stops at its first message.
[*] -> [*, addr:ptr | len:int]
word loop-src
    "import lang/metaprogram.sl
word my-build
    \"started\" puts 0
    let n in
        while compiler-next-message do
            1 n+!
            let e in
                e event-name \"program.parsed\" string-equal? if
                    \"answer\" ct-def-exists? not if \"word answer 42 end\" ct-program-add-source end
                end
                e event-name \"program.built\" string-equal? if e \"kind\" event-payload-get drop puts end
            end
        end
        n puti \" messages\" puts
    end
end compile-only
word look while compiler-next-message do event-name puts end end compile-only
word once compiler-next-message drop drop \"once\" puts end compile-only
compiler-loop my-build\ncompiler-loop look\ncompiler-loop once
word main answer puti cr 0 end\n"
end

test "compiler-loop: the events in one loop"
    "loop" loop-src "-o loop" build
    code 0 assert=
    out "started\nprogram.parsed\nonce\nprogram.parsed\nprogram.checked\nprogram.emitted\n[info] built loop\nexe\n5 messages\nprogram.built\n" assert-str=
    "loop" exe
    out "42\n" assert-str=
end

test "compiler-loop: the last message of a check and of an assembly"
    "check" loop-src "--check" build
    code 0 assert=
    out "started\nprogram.parsed\nonce\nprogram.parsed\n3 messages\nprogram.checked\n" assert-str=
    "asm" loop-src "--emit-asm -o asm.asm" build
    code 0 assert=
    out "program.checked\n4 messages\nprogram.emitted\n" assert-contains
end

test "compiler-loop: errors"
    "lost" "import lang/metaprogram.sl\ncompiler-loop nothing\nword main 0 end\n" "--check" build
    code 1 assert=
    err "nothing" assert-contains
    "bad" "import lang/metaprogram.sl\nword b compiler-next-message drop drop \"stop here\" ct-parser-error end compile-only\ncompiler-loop b\nword main 0 end\n" "--check" build
    code 1 assert=
    err "stop here" assert-contains
end

# ---------------------------------------------------------------------------
#  Plugins
# ---------------------------------------------------------------------------

# A plugin, rules.sl: long names are warned about, ARG is printed, and
# `noted` after a definition prints its name.
[*] -> [*]
word rules
    "rules.sl" "import stdlib.sl
word check-all
    drop ct-program-defs
    let defs in
        defs list-length for
            defs r@ 1 - list-get
            let h in
                h ct-def-own? if
                    h ct-def-name string-length 20 > if h ct-def-name \" is a long name\" string-append ct-diagnostic-warning end
                end
            end
        end
    end
end compile-only
word noted-h ct-def-name puts end compile-only
word plugin-init
    ct-plugin-arg dup nil? if drop \"no arg\" end puts
    \"program.checked\" \"check-all\" nil ct-event-subscribe drop
    \"noted\" \"noted-h\" \"suffix\" nil ct-modifier-define
end compile-only
" write-scratch 2drop
end

test-each "a plugin is loaded before the program" ( "-p ./rules.sl" "no arg" ) ( "--plugin rules.sl=a=b" "a=b" )
    ( "--plugin=rules.sl=1" "1" ) ( "-prules.sl=x" "x" ) ( "-p rules.sl= " "" )
    let a an o on in
        rules
        "p" "word a-name-of-more-than-20 1 end noted\nword noted-h \"mine\" puts end\nword main noted-h 0 end\n" "-o p " a an str_cat build
        code 0 assert=
        out o on "\na-name-of-more-than-20\n[info] built p\n" str_cat assert-str=
        err "a-name-of-more-than-20 is a long name" assert-contains
        "p" exe out "mine\n" assert-str=
    end
end

test "a plugin given twice: read once, begun twice, in order"
    rules
    "p" "word main 0 end\n" "--check -p rules.sl=1 -p ./rules.sl=2" build
    code 0 assert=
    out "1\n2\n" assert-str=
end

test "a plugin in an include directory, and the build cache"
    "inc/plugins" scratch-path mkdir_p ignore
    "inc/plugins/say.sl" "import stdlib.sl\nword plugin-init \"said\" puts end compile-only\n" write-scratch 2drop
    "c" "word main 0 end\n" "-I inc -p say -o c" build
    code 0 assert=
    out "said\n" assert-contains
end

test "plugins: errors"
    "e" "word main 0 end\n" "--check -p tset" build
    code 1 assert=
    err "error[plugin-not-found]: plugin 'tset' not found; did you mean 'test'?" assert-contains
    err "stdlib/plugins/tset.sl" assert-contains
    "e" "word main 0 end\n" "--check -p ./none.sl" build
    code 1 assert=
    err "plugin './none.sl' not found" assert-contains
    "e" "word main 0 end\n" "--check -p =3" build
    code 1 assert=
    err "error[plugin-invalid]: -p: a plugin's name is expected" assert-contains
    rules
    "d" scratch-path mkdir_p ignore
    "d/rules.sl" "word x 1 end\n" write-scratch 2drop
    "e" "word main 0 end\n" "--check -p rules.sl -p d/rules.sl" build
    code 1 assert=
    err "two plugins are named 'rules': rules.sl and d/rules.sl" assert-contains
    "e" "flags \"-p test\"\nword main 0 end\n" "--check" build
    code 1 assert=
    err "error[plugin-invalid]" assert-contains
end

test "a handler named in a file imported as a name"
    rules
    "a" "import rules.sl as r\nword go r.plugin-init end compile-only\ncompile-time go\nword main 0 end noted\n" "--check" build
    code 0 assert=
    out "no arg\nmain\n" assert-str=
end

test "what a modifier's handler emits is read after the definition's modifiers"
    "m" "word m-h drop `word made 5 end` emit end compile-only
word n-h drop `word before 6 end` emit end compile-only
word defs \"m\" \"m-h\" \"suffix\" nil ct-modifier-define \"n\" \"n-h\" \"prefix\" nil ct-modifier-define end compile-only
compile-time defs
word a 1 end m
# the next is a's
compile-only
n
word b 2 end
word main made puti before puti b puti cr 0 end\n" "-o m" build
    code 0 assert=
    "m" exe out "562\n" assert-str=
end

test "a modifier only after definitions, and a word of its name"
    "w" "word w-h ct-def-name puts end compile-only
word defs \"w\" \"w-h\" \"suffix\" nil ct-modifier-define end compile-only
compile-time defs
word w \"the word\" puts end immediate compile-only
word a 1 end w
w
word main 0 end\n" "--check" build
    code 0 assert=
    out "a\nthe word\n" assert-str=
end

[*] -> [*, addr:ptr | len:int]
word tested
    "import test.sl
word double 2 * end
word doubles 4 double 8 assert= end test
@skip \"later\"
word other 1 2 assert= end test
test \"a third\" 1 1 assert= end
word main \"app\" puts 0 end\n"
end

test "-p test: the program's tests, whatever its main"
    "t" tested "-o t" build
    code 0 assert=
    "t" exe out "app\n" assert-str=
    "t" tested "-o t -p test" build
    code 0 assert=
    err "" assert-str=
    "t" exe code 0 assert=
    out "2 passed, 1 skipped" assert-contains
    "t" tested "-p test --run -- --format tap" build
    code 0 assert=
    out "ok 1 - doubles\nok 2 - other # SKIP later\nok 3 - a third\n1..3" assert-contains
    "t" "word main 0 end\n" "-p test --check" build
    code 1 assert=
    err "the program has no tests" assert-contains
end

[*] -> [*, addr:ptr | len:int]
word commands
    "import plugins/registry.sl
word a 1 + end command \"add\" \"adds \\\"one\\\"\"
word b 2 * end command \"twice\" command \"double\"
word main
    5 \"double\" command-find if call puti cr else 2drop end
    \"nope\" command-find puti puti cr
    command-count for
        command-count r@ - dup command-name write_buf \":\" write_buf dup command-help write_buf 7 swap command-fn call puti cr
    end
    0
end\n"
end

test-each "plugins/registry.sl: a table of commands" ( "-O0" ) ( "-O2" ) ( "-O3" ) ( "-p registry" )
    let a an in
        "r" commands "-o r " a an str_cat build
        code 0 assert=
        err "" assert-str=
        "r" exe out "10\n00\nadd:adds \"one\"8\ntwice:14\ndouble:14\n" assert-str=
    end
end

test "plugins/registry.sl: errors"
    "r" "import plugins/registry.sl\nword a 1 end command \"x\"\nword b 1 end command \"x\"\nword main 0 end\n" "--check" build
    code 1 assert=
    err "the command \"x\" is already the word 'a'" assert-contains
    "r" "import plugins/registry.sl\nword a 1 end command x\nword main 0 end\n" "--check" build
    code 1 assert=
    err "command \"NAME\"" assert-contains
end

# ---------------------------------------------------------------------------
#  Bodies as trees, and replaced
# ---------------------------------------------------------------------------

# Compile-only named [* | name:any] -> [* | handle:any], and round [* | event:any] -> [* | n:int].
[*] -> [*, addr:ptr | len:int]
word named
    "import stdlib.sl
word named
    let n in
        ct-program-defs let l in
            l list-length for l r@ 1 - list-get dup ct-def-name n string-equal? if ret end drop end
        end
        nil
    end
end compile-only
word round \"round\" event-payload-get drop end compile-only
"
end

# A program whose program.checked handler runs the code in the first round.
[*, code:ptr, code_len:int, rest:ptr | rest_len:int] -> [*, addr:ptr | len:int]
word replacing
    let c cn r rn in
        named "word go round 1 == if " c cn " end end on-event \"program.checked\"\n" str_cat str_cat str_cat r rn str_cat
    end
end

# shl.sl, a plugin that writes `1 shl` for `2 *` in the program's words.
[*] -> [*]
word shl-plugin
    "shl.sl" "import stdlib.sl
import lang/tree.sl
word on-checked
    drop
    ct-program-defs let l in
        l list-length for l r@ 1 - list-get dup ct-def-own? if shift-it else drop end end
    end
end compile-only
word shift-it
    let h in
        h ct-def-tree dup nil? if drop ret end
        dup tree-lists 0
        let t ls changed in
            ls list-length for k in
                ls k list-get let l in
                    l list-length 1 - 0 max for i in
                        l i list-get \"value\" map-get if 2 == else drop 0 end
                        if l i 1 + list-get \"call\" \"*\" node-is? else 0 end if
                            l i list-get \"token\" \"1\" map-set drop
                            l i 1 + list-get \"token\" \"shl\" map-set drop
                            1 changed!
                        end
                    end
                end
            end
            changed if h t ct-def-replace end
        end
    end
end compile-only
word plugin-init \"program.checked\" \"on-checked\" nil ct-event-subscribe drop end compile-only
" write-scratch 2drop
end

test-each "a word's tree with other nodes is its new body" ( "-O0" ) ( "-O2" ) ( "-O3" )
    let o on in
        shl-plugin
        # (leaf is called by an inline word)
        "s" "import stdlib.sl
[* | any] -> [* | y:any]
word leaf dup 0 > if 2 * else begin 2 * 1 + break again end end
inline word mid leaf 1 + end
inline word twice 2 * end
word main 5 mid puti cr -5 mid puti cr 7 twice puti cr 6 3 * puti cr 0 end
"       "-p ./shl.sl -o s " o on str_cat build
        code 0 assert= err "" assert-str=
        "s" exe out "11\n-8\n14\n18\n" assert-str=
    end
end

# A handler that prints the tree of `t`, a node a line: its depth in
# spaces, op, token, and names.
[*] -> [*, addr:ptr | len:int]
word show-tree
    named "word show
    let l d in
        l list-length for i in
            l i list-get let n in
                \"\" d for \" \" string-append end
                n \"op\" map-get drop string-append \" \" string-append
                n \"token\" map-get drop token-lexeme string-append
                n \"names\" map-get if
                    let ns in ns list-length for k in \" \" string-append ns k list-get token-lexeme string-append end end
                else drop end
                n \"set\" map-get if drop \" set\" string-append else drop end
                n \"end\" map-get if token-lexeme \" .\" swap string-append string-append else drop end
                puts
                n \"children\" map-get if d 1 + show else drop end
                n \"parts\" map-get if d 1 + show else drop end
            end
        end
    end
end compile-only
word go drop \"t\" named ct-def-tree 0 show end on-event \"program.checked\"
" str_cat
end

# The tree of a word with the body, as show-tree prints it.
[*, body:ptr | body_len:int] -> [*, text:any | len:int]
word tree-of
    let b bn in
        "t" show-tree "import arr.sl\nmacro sq (x) `$x $x *` emit ;\nconst SEVEN 7\nword f 1 + end\nword t " str_cat b bn str_cat " end\nword main 0 end\n" str_cat
        "--check" build
        code 0 assert= err "" assert-str=
        out
    end
end

test-each "the nodes of a tree"
    ( "1 -2 1.5 'a' \"s t\" SEVEN f ret" "int 1\nint -2\nfloat 1.5\nchar 'a'\nstr \"s t\"\nconst SEVEN\ncall f\nret ret\n" )
    ( "&f drop sq 5" "addr &f\ncall drop\nmacro sq\nint 5\n" )
    ( "if 1 elif 2 if 3 else 4 end" "if if .end\n int 1\n elif elif\n  int 2\n if if\n  int 3\n else else\n  int 4\n" )
    ( "while dup do 1 - end" "while while .end\n call dup\n do do\n  int 1\n  call -\n" )
    ( "3 for r@ drop end 3 for k in k drop end" "int 3\nfor for .end\n call r@\n call drop\nint 3\nfor for k in .end\n local k\n call drop\n" )
    ( "begin break continue again" "begin begin .again\n break break\n continue continue\n" )
    ( "let a:int in a 2 a! end" "let let a:int in .end\n local a\n int 2\n local a! set\n" )
    ( "match [1 | 2] => [ 3 ] [_] => [ 4 ] end" "match match .end\n clause [ 1 | 2 ] =>\n  list [ .]\n   int 3\n clause [ _ ] =>\n  list [ .]\n   int 4\n" )
    ( "# a comment\n    1 # and more\n" "int 1\n" )
    let b bn w wn in
        b bn tree-of w wn assert-str=
    end
end

# (the compiler makes a global's NAME@ as an inline word, where it is first used)
test "the body of an inline word that was made by code is replaced"
    "one.sl" "import stdlib.sl
word on-checked
    \"round\" event-payload-get drop 1 != if ret end
    ct-program-defs let l in
        l list-length for l r@ 1 - list-get let h in
            h ct-def-own? if
                h ct-def-name \"one\" string-equal? if h \"2\" ct-def-replace end
                h ct-def-name \"n@\" string-equal? if h h ct-def-tree ct-def-replace end
                h ct-def-name \"main\" string-equal? if h h ct-def-tree ct-def-replace end
            end
        end end
    end
end compile-only
word plugin-init \"program.checked\" \"on-checked\" nil ct-event-subscribe drop end compile-only
" write-scratch 2drop
    "made.sl" "import stdlib.sl
import lang/gvars.sl
global n:int
word mk \"inline word one 1 end\" \"<made>\" ct-tokenizer-run ct-parser-inject end immediate compile-only
mk
word main 5 n! one if n@ one + puti end 0 end
" write-scratch 2drop
    "made.sl" scratch-path l2s -rot cmd_arg "--run" cmd_arg "-W" cmd_arg "no-effects" cmd_arg "-p" cmd_arg "one.sl" scratch-path cmd_arg "-o" cmd_arg "made" scratch-path cmd_arg run
    code 0 assert= out "7" assert-contains err "" assert-str=
end

test "the tree of every word of a program, written back, is the program"
    "back.sl" "import stdlib.sl
import lang/tree.sl
word on-checked
    \"round\" event-payload-get drop 1 != if ret end
    ct-program-defs let l in
        l list-length for l r@ 1 - list-get let h in
            h ct-def-own? if h ct-def-tree dup nil? if drop else h swap ct-def-replace end end
        end end
    end
end compile-only
word plugin-init \"program.checked\" \"on-checked\" nil ct-event-subscribe drop end compile-only
" write-scratch 2drop
    "tools/migrate/main.sl" root-path l2s -rot cmd_arg "-p" cmd_arg "back.sl" scratch-path cmd_arg "-o" cmd_arg "migrate" scratch-path cmd_arg run
    code 0 assert= err "" assert-str=
    "o.sl" "word main 1 if 2 drop else 3 if 4 drop end end 0 end\n" write-scratch
    let a an in
        "migrate" scratch-path root 2swap _sup_command "--rule" cmd_arg "elif" cmd_arg a an cmd_arg run
        code out str_copy err str_copy
        let c o on e en in
            "tools/migrate/main.sl" root-path l2s -rot cmd_arg "--run" cmd_arg "-o" cmd_arg "m0" scratch-path cmd_arg
            "--" cmd_arg "--rule" cmd_arg "elif" cmd_arg a an cmd_arg run
            out o on assert-contains c code assert=
        end
    end
end

test "ct-def-replace: text, a Syntax, a tree and values in it"
    "p" "\"a\" named \"1 +\" ct-def-replace
        \"b\" named dup ct-def-tokens ct-def-replace
        \"c\" named list-new 5 list-append \"+\" list-append ct-def-replace
        \"d\" named dup ct-def-tree dup 0 list-get \"token\" \"70 3 +\" map-set drop ct-def-replace
        \"twice\" named \"3 *\" ct-def-replace"
    "[* | any] -> [* | y:any]
word a 9 * end must-use
word b 2 + end
word c 7 * end
word d 1 swap - end
inline word twice 2 * end
word main 1 a puti cr 1 b puti cr 1 c puti cr 1 d puti cr 4 twice puti cr 1 &a call puti cr 0 end
" replacing
    "-o p" build
    code 0 assert= err "" assert-str=
    "p" exe out "2\n3\n6\n72\n12\n2\n" assert-str=
end

test "two handlers of a round: the second sees the first's body"
    "p" named "word h1 round 1 == if \"a\" named \"1 + 2 +\" ct-def-replace end end on-event \"program.checked\"
word h2 round 1 == if \"b\" named \"5\" ct-def-replace \"a\" named dup ct-def-tree dup list-length puti cr \"4 +\" list-append ct-def-replace end end on-event \"program.checked\"
word a 9 * end
word b 9 end
word main b a puti cr 0 end\n" str_cat "-o p" build
    code 0 assert= out "4\n" assert-starts-with
    "p" exe out "12\n" assert-str=
end

test "ct-def-replace in program.parsed, and too late"
    "p" named "word go round 2 < if \"a\" named \"1 +\" ct-def-replace end end on-event \"program.parsed\"
word a 9 * end\nword main 1 a puti cr 0 end\n" str_cat "-o p" build
    code 0 assert=
    "p" exe out "2\n" assert-str=
    "p" named "word go drop \"a\" named \"1 +\" ct-def-replace end on-event \"program.emitted\"
word a 9 * end\nword main 1 a puti cr 0 end\n" str_cat "-o p" build
    code 1 assert=
    err "a program.emitted handler changed a definition, whose code is made" assert-contains
end

test "the checks after a body is replaced"
    # (told once, of the last bodies)
    "\"a\" named \"dup\" ct-def-replace \"b\" named \"1 +\" ct-def-replace"
    "[* | any] -> [* | y:any]\nword a 1 + end\n[* | any] -> [* | y:any]\nword b dup end\n[* | any] -> [* | y:any]\nword c dup end\nword main 1 a b c drop drop drop 0 end\n" replacing
    let s sn in
        "p" s sn "--check" build
        code 1 assert=
        err "error[effect-wrong]: 'a' leaves 2 cells, but its effect says 1" assert-contains
        err "error[effect-wrong]: 'c' leaves 2 cells, but its effect says 1" assert-contains
        "p" s sn "--check --diagnostics-format json" build
        "\"code\":\"effect-wrong\"" err-times 2 assert=
    end
end

test "a wrong effect above a word is told of the last body"
    "\"a\" named \"dup\" ct-def-replace \"b\" named \"1 +\" ct-def-replace"
    "[* | any] -> [* | any]\nword a 1 + end\n[* | any] -> [* | any]\nword b dup end\nword main 1 a b drop drop 0 end\n" replacing
    let s sn in
        "p" s sn "--check" build
        code 1 assert=
        err "error[effect-wrong]: 'a' leaves 2 cells, but its effect says 1" assert-contains
        err "'b'" assert-not-contains
        err "1 error(s) emitted" assert-contains
    end
end

test-each "errors in a new body are at the word"
    ( "1 nosuch" "unknown word 'nosuch'" ) ( "1 if" "unclosed definition" ) ( "1 end" "unexpected 'end'" )
    ( "[ 1" "unclosed '['" )
    let b bn m mn in
        "p" "\"bad\" named \"" b bn str_cat "\" ct-def-replace" str_cat "word bad 1 end\nword main bad 0 end\n" replacing "-o p" build
        code 1 assert=
        err m mn assert-contains
        err "p.sl:13:6\n" assert-contains
    end
end

test "an unknown word a tree brings is where it was written"
    "p" "\"bad\" named dup ct-def-tree \"donor\" named ct-def-tree list-extend ct-def-replace"
    "word bad 1 end\nword donor 2\n    nosuch end\nword main bad drop drop 0 end\n" replacing "-o p" build
    code 1 assert= err "p.sl:15:5\n" assert-contains
end

test "bodies replaced without end"
    "p" named "word go drop \"a\" named \"1 +\" ct-def-replace end on-event \"program.checked\"
word a 9 * end\nword main 1 a puti cr 0 end\n" str_cat "-o p" build
    code 1 assert=
    err "error[program-rounds-exceeded]: program.checked handlers still replace bodies after 20 rounds: 'a' (by 'go')\n" assert-starts-with
end

test-each "ct-def-replace of what has no body" ( ":asm a { nop } ;" ) ( "extern int getpid()" ) ( "macro a 1 ;" )
    let d dn in
        "p" "\"" d dn "getpid" contains? if "getpid" else "a" end str_cat "\" named \"1\" ct-def-replace" str_cat
        d dn "\nword main 0 end\n" str_cat replacing "--check" build
        code 1 assert=
        err "definition-argument-invalid" assert-contains
    end
end

test "ct-def-ops"
    "p" named "word go drop \"a\" named ct-def-ops let l in l list-length for i in l i list-get repr puts end end end on-event \"program.checked\"
macro two `2` emit ;
word a if 5 else two end end
word main 1 a drop 0 end\n" str_cat "--check" build
    code 0 assert=
    out rel-root "^\\{\"column\":8,\"data\":\"L_if_false_\\d+\",\"file\":\"[^\"]*p.sl\",\"line\":14,\"op\":\"branch_zero\"\\}\n\\{\"column\":11,\"data\":5,\"file\":\"[^\"]*p.sl\",\"line\":14,\"op\":\"literal\"\\}\n" assert-match
    out "\"column\":12,\"data\":2,\"file\"" assert-contains
end

test "a modifier's word in a file imported as a name keeps its names"
    "m.sl" "import stdlib.sl\nword helper 1 end\nprivate\nword own 2 end\nend\nword f helper own + puti cr end traced\n" write-scratch 2drop
    "p" "import stdlib.sl
word trace \"7 puti cr\" nil ct-def-wrap end compile-only
word mods \"traced\" \"trace\" \"suffix\" nil ct-modifier-define end compile-only
compile-time mods
import ./m.sl as m
word main m.f 0 end\n" "-o p" build
    code 0 assert=
    "p" exe out "7\n3\n" assert-str=
end

test "a new body's q( stays a quotation in a program with a word q"
    "q" "\"w\" named dup ct-def-tree ct-def-replace \"v\" named \"3 let n in q( n | n 1 + ) qcall end\" ct-def-replace"
    "import lang/quot.sl
word q drop 99 end
word w let n in q( n | n 1 + ) qcall puti cr n q puti cr end end
word v 1 end
word main 6 w v puti cr 0 end\n" replacing "-o q" build
    code 0 assert=
    "q" exe out "7\n99\n4\n" assert-str=
end

test "core.sl imported as a name"
    "c.sl" "import core/core.sl as c\nword main 3 4 c.* 12 c.- end\n" write-scratch
    let p pn in scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "c" cmd_arg run end
    code 0 assert=
    "c" exe code 0 assert=
end

# A map with many keys finds them by an index, made when it has 16.
test "a compile-time map with thousands of keys"
    "big" "word big
    map-new let m in
        3000 for i in m i int>string i map-set drop m i i 3 * map-set drop end
        m map-length puti cr
        m \"2999\" map-get puti puti cr
        m 2999 map-get puti puti cr
        m 3000 map-get puti drop cr
        m \"5\" map-delete puti drop m \"5\" map-has? puti m \"6\" map-get puti puti cr
        m \"5\" 77 map-set drop m \"5\" map-get puti puti cr
        m map-clone let c in c \"x\" 1 map-set drop m \"x\" map-has? puti c \"x\" map-has? puti c \"99\" map-has? puti cr end
        m map-clear \"6\" map-has? puti
        40 for i in m i int>string i map-set drop end m \"32\" map-get puti puti cr
    end
end compile-only
compile-time big
word main 0 end\n" "--check" build
    code 0 assert=
    out "6000\n12999\n18997\n0\n1016\n177\n011\n0132\n" assert-str=
end

test "the operation of a const, and what made a definition"
    "k" "import lang/enum.sl
enum Dir up down end
macro three () `word made 3 end` emit ;
three
const K 42
const S \"ab\"
word look
    drop
    \"K\" ct-def-find ct-def-ops 0 list-get
    dup \"op\" map-get drop puts dup \"data\" map-get drop puti cr \"line\" map-get drop puti cr
    \"S\" ct-def-find ct-def-ops 0 list-get \"op\" map-get drop puts
    \"made\" ct-def-find ct-def-made-by
    dup \"name\" map-get drop puts dup \"line\" map-get drop puti cr \"named?\" map-get drop puti cr
    \"look\" ct-def-find ct-def-made-by nil? puti cr
end on-event \"program.checked\"
word main 0 end\n" "--check" build
    code 0 assert=
    out "int\n42\n6\nliteral\nthree\n5\n0\n1\n" assert-str=
end

# The operations of a macro of another file are at its call, not at lines
# counted on from it.
test "the places of another file's macro"
    "lib.sl" "macro lines 0 `\n    1\n    2 +\n` emit ;\n" write-scratch 2drop
    "ml" "import ./lib.sl
word w 7 lines + end
word look
    drop \"w\" ct-def-find ct-def-ops let ops in
        ops list-length for i in ops i list-get \"line\" map-get drop puti end cr
    end
end on-event \"program.checked\"
word main w drop 0 end\n" "--check" build
    code 0 assert=
    out "33333\n" assert-str=
end

# Every word of the program written back, the imported files' too (their
# modifiers and inline words with them).
test "ct-def-replace: the words of other files, with their modifiers"
    "lib.sl" "word mdies puts 1 exit end noreturn
word mslow 1 + end
noinline
word wide 1 + end wrapping
inline word nl 10 putc end
inline word say write_buf nl end\n" write-scratch 2drop
    "ro" "import stdlib.sl
import ./lib.sl
word back
    \"round\" event-payload-get drop 1 != if ret end
    ct-program-defs let l in
        l list-length for i in l i list-get let h in
            h ct-def-tree dup nil? if drop else h swap ct-def-replace end
        end end
    end
end on-event \"program.checked\"
word main 0x7fffffffffffffff wide drop 1 mslow puti nl \"x\" say \"y\" mdies end\n" "-O2 --check-overflow --run -o ro" build
    code 1 assert=
    out "[info] built ro\n2\nx\ny\n" assert-str=
end

# The quotations of the old bodies go with them.
test "ct-def-replace: what was made for the old body"
    "rq" "import lang/quot.sl
word a 3 let n in n q( 1 + ) qcall drop end end
word back
    \"round\" event-payload-get drop 1 != if ret end
    ct-program-defs let l in
        l list-length for i in l i list-get let h in
            h ct-def-own? if h ct-def-tree dup nil? if drop else h swap ct-def-replace end end
        end end
    end
end on-event \"program.checked\"
word main a q( 7 puti cr q( 8 puti cr ) qcall ) qcall 0 end\n" "--no-dce -o rq --run" build
    code 0 assert=
    out "[info] built rq\n7\n8\n" assert-str=
    "rq" scratch-path file_read 0 assert= let a n in
        a n "w_quot_7" contains? 1 assert= a n "w_quot_1" contains? 0 assert=
    end
end

# ---------------------------------------------------------------------------
#  What a plugin adds to the program's code
# ---------------------------------------------------------------------------

test "ct-program-at-start: words called before main, in order"
    "clock.sl" "import stdlib.sl\n[*] -> [*]\nword one \"one\" puts end\nword two \"two\" puts end\nword plugin-init \"two\" ct-program-at-start \"one\" ct-program-at-start end compile-only\n" write-scratch 2drop
    "app" "import stdlib.sl\nword one 1 end\nword main \"main\" puts one 1 - end\n" "-p ./clock.sl -o app" build
    code 0 assert=
    "app" exe
    code 0 assert=
    out "two\none\nmain\n" assert-str=
    "app" "import stdlib.sl\nword one 1 end\nword main \"main\" puts one 1 - end\n" "-p ./clock.sl -O3 --libc -o app" build
    code 0 assert=
    "app" exe
    out "two\none\nmain\n" assert-str=
end

test "ct-program-at-start: what cannot be called is an error"
    "bad" "import stdlib.sl\nword s \"nothing\" ct-program-at-start end compile-only\ncompile-time s\nword main 0 end\n" "-o bad" build
    code 1 assert=
    err "ct-program-at-start: 'nothing' is not defined" assert-contains
    "bad" "import stdlib.sl\nword s \"s\" ct-program-at-start end compile-only\ncompile-time s\nword main 0 end\n" "-o bad" build
    code 1 assert=
    err "ct-program-at-start: 's' is not a word of the program with code of its own" assert-contains
    "bad" "import stdlib.sl\n[*] -> [* | n:int]\nword v 1 end\nword s \"v\" ct-program-at-start end compile-only\ncompile-time s\nword main 0 end\n" "-o bad" build
    code 1 assert=
    err "ct-program-at-start: 'v' does not have the effect [*] -> [*]" assert-contains
    "bad" "import stdlib.sl\nword v end\nword s \"v\" ct-program-at-start end compile-only\ncompile-time s\n" "--artifact shared -o bad.so" build
    code 1 assert=
    err "ct-program-at-start: only a program (--artifact exe) has a start" assert-contains
    "bad" "import stdlib.sl\nword v end\nword h drop \"v\" ct-program-at-start end on-event \"program.emitted\"\nword main 0 end\n" "-o bad" build
    code 1 assert=
    err "ct-program-at-start: the program's code is made" assert-contains
end

test "an error keeps its notes in a build that listens to events"
    "ev" "word h drop end on-event \"program.emitted\"\nword main 0 end\nglobal seed\n" "-o ev" build
    code 1 assert=
    err "'global' is defined in lang/gvars.sl: add `import lang/gvars.sl`" assert-contains
end

test "ct-program-frame-table: the tables are there"
    "walk.sl" "import stdlib.sl
[*] -> [*, f:any:rax, l:any:rcx | e:any:rdx]
:asm frames {
    lea rax, [rel __l2_frames]
    lea rcx, [rel __l2_prof_lines]
    lea rdx, [rel __l2_text_end]
}
;
word show frames let f l e in f @ 0 > f 8 + @ e < and l @ 0 == and if \"tables\" puts end end end
word plugin-init ct-program-frame-table \"show\" ct-program-at-start end compile-only
" write-scratch 2drop
    "walked" "import stdlib.sl\nword main 0 end\n" "-p ./walk.sl -o walked" build
    code 0 assert=
    "walked" exe
    out "tables\n" assert-str=
end

test "a quotation in a word compile-time code runs"
    "ctquot" "import stdlib.sl
import lang/quot.sl
word helper q( 1 2 + ) qcall end
word now helper puti cr 5 let x in q( x | x 1 + ) end dup qcall puti cr qfree end
immediate compile-only
now
word main helper puti cr 0 end
now
" "-o ctquot" build
    code 0 assert=
    out "3\n6\n3\n6\n" assert-contains
    "ctquot" exe
    out "3\n" assert-str=
end

# ---------------------------------------------------------------------------
#  Tokens put in by an import's last line
# ---------------------------------------------------------------------------

test "tokens put at the input's end by the last line of an import: the next ones are read where they are put"
    "last.sl" "import stdlib.sl
word at-end list-new ct-parser-current \"word\" token-with-lexeme list-append ct-parser-current \"late\" token-with-lexeme list-append ct-parser-current \"end\" token-with-lexeme list-append ct-parser-inject-end end
compile-only
word five list-new ct-parser-current \"5\" token-with-lexeme list-append ct-parser-inject end
immediate compile-only
compile-time at-end" write-scratch 2drop
    "first" "import last.sl\nword main five puti late 0 end\n" "-o first" build
    code 0 assert=
    "first" exe out "5" assert-str=
end

# ---------------------------------------------------------------------------
#  Code outside of definitions (ct-parser-top-code)
# ---------------------------------------------------------------------------

# top.sl: what imports it needs no main, its code outside of definitions is.
[*] -> [*]
word top-library
    "top.sl" "import stdlib.sl
import lang/quot.sl
import lang/enum.sl
word made
    list-new ct-parser-current ct-parser-top-code let l at names in
        l at \"word\" token-with-lexeme list-append at \"main\" token-with-lexeme list-append drop
        names list-length for i in l at names i list-get token-with-lexeme list-append drop end
        l at \"0\" token-with-lexeme list-append at \"end\" token-with-lexeme list-append ct-parser-inject
    end
end
immediate compile-only
word on
    ct-parser-top-code list-length 0 == static-assert
    list-new ct-parser-current \"made\" token-with-lexeme list-append ct-parser-inject-end
end
compile-only
compile-time on" write-scratch 2drop
end

# Builds a program with top.sl.
[*, src:ptr | src_len:int] -> [*]
word top let s sn in top-library "prog" "import top.sl\n" s sn str_cat "-o prog" build end end

[*, src:ptr, src_len:int, want:ptr | want_len:int] -> [*]
word prints
    let s sn w wn in
        s sn top err "" assert-str= code 0 assert=
        "prog" exe out w wn assert-str= code 0 assert=
    end
end

test "a piece of code outside of definitions has its text"
    "outside.sl" "import stdlib.sl
word made
    ct-parser-top-code 0 list-get ct-def-source dup nil? not static-assert string-strip \"1 2 +\" string-equal? static-assert
    ct-parser-top-code list-length 3 == static-assert
    ct-parser-top-code 1 list-get ct-def-candidates 0 list-get \"source-origin\" map-get drop source-origin-start-line 5 == static-assert
    ct-parser-top-code 2 list-get ct-def-source dup nil? not static-assert string-strip \"1 if\\n 5 else\\n 6 end drop\" string-equal? static-assert
    list-new ct-parser-current \"word main 0 end\" let l at text in
        text at token-origin source-origin-path ct-tokenizer-run dup list-length for i in dup i list-get token-lexeme let w in l at w token-with-lexeme list-append drop end end drop
        l ct-parser-inject
    end
end
immediate compile-only
word on
    ct-parser-top-code drop
    list-new ct-parser-current \"made\" token-with-lexeme list-append ct-parser-inject-end
end
compile-only
compile-time on" write-scratch 2drop
    "first" "import outside.sl\n\n1 2 +\n  drop\nword a end\n1 if\n 5 else\n 6 end drop\n" "-o first" build
    err "" assert-str= code 0 assert=
end

test-each "code outside of definitions runs in the order of the text"
    ( "\"a\" write_buf\nword b \"b\" write_buf end\nb \"c\" write_buf\n" "abc" )
    ( "" "" )
    # what is left on the stack goes to the next piece
    ( "1 2\nconst THREE 3\n+ THREE + puti" "6" )
    ( "3 for i in\n    i puti\nend\nbegin 1 if break end again\n7 let x in x puti end" "0127" )
    ( "global g\n5 g!\nstruct P\n    field a i64\nend\ng @ puti P.size puti" "58" )
    ( "enum Way up down end\nWay.down match\n    [Way.up] => \"u\" write_buf\n    [Way.down] => \"d\" write_buf\nend" "d" )
    ( "q( \"q\" write_buf ) qcall 4 let n in q( n | n puti ) dup qcall qfree end" "q4" )
    ( "macro two (x) `$x $x` emit ;\ntwo 3 puti puti\nmacro def (x) `word $x 5 end` emit ;\ndef five\nfive puti" "335" )
    ( "private\nword z 6 end\nend\nz puti\nprivate\nword y 7 end\nend\ny puti" "67" )
    # (a list begins with its length)
    ( "[ 7 8 ] @ puti\n[ 9 ] @ puti" "21" )
    ( "\"a\" write_buf\nimport fmt.sl\n5 \"%d\" printf" "a5" )
    let src:str want:str in src want prints end
end

test "code outside of definitions: errors are where they are written"
    "1 drop\nword x 1 end\n\"b\" nonsense" top code 1 assert= err "unknown word 'nonsense'" assert-contains err "prog.sl:5:5" assert-contains
    # (a block that is open stays the definition's error)
    "1 if\n  2 drop\nword x 1 end" top code 1 assert= err "prog.sl:5:1" assert-contains err "'if' block opened at 3:3" assert-contains
    "end" top code 1 assert= err "unexpected 'end' at 3:1" assert-contains
end

test "code outside of definitions: an effect after it is the next word's"
    "3 puti\n[* | int] -> [* | int]\nword w 1 + end\n4 w puti\n" top code 0 assert=
end

test "code outside of definitions: without the word it is an error, an eval and the REPL run theirs themselves"
    "none" "1 drop\nword main 0 end\n" "-o none" build code 1 assert= err "emission-top-level-form" assert-contains
    top-library
    "import top.sl\n1 2 + puti cr\n" let s:str in scratch l2s-in "--repl" cmd_arg s cmd_stdin run end
    out "3\n" assert-contains
end

test "code outside of definitions: from the caches"
    top-library
    "cache" scratch-path let dir:str in
        5 for i in
            i "\"kept\" write_buf\nword k 1 end\nk %d + puti\n" sprintf let s:str in
                "import top.sl\nimport process.sl\nimport json.sl\n" s str_cat let all:str in
                    "m.sl" all write-scratch let p:str in scratch l2s-in p cmd_arg "-o" cmd_arg "m" cmd_arg "L2_CACHE_DIR" dir cmd_env run end
                    code 0 assert=
                    "m" exe out i 1 + "kept%d" sprintf assert-str=
                    300 sleep_ms
                end
            end
        end
    end
end
