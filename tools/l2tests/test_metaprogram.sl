# Programs that watch and change their own compilation in l2s: the
# program.* events, the source program.parsed handlers add, the errors of
# their handlers.
#
#   selfhost/l2s tools/l2tests/test_metaprogram.sl -o build/l2tests/test_metaprogram
#   build/l2tests/test_metaprogram

import ./support.sl

#build [*, name, name_len, src, src_len, args | args_len] -> [*]
# Writes the source, after an import of stdlib.sl, to NAME.sl in the
# scratch directory and compiles it there with the arguments (split at
# spaces) and --no-cache: code, out and err are the compiler's.
word build
    let n nn s sn a an in
        n nn ".sl" str_cat "import stdlib.sl\n" s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg a an args "--no-cache" cmd_arg run
        end
    end
end

#exe [*, name | name_len] -> [*]
# Runs the program NAME of the scratch directory: code, out and err are
# its.
word exe
    scratch-path scratch 2swap _sup_command run
end

#err-times [*, part | part_len] -> [* | n]
# How many times the last run's stderr has the part.
word err-times let p pn in err p pn count_of end end

#tell-prog [*] -> [*, addr | len]
# A handler of every program.* event that tells its name.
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
word h \"three\" ct-definition-exists? not if \"word three 3 end word four 4 end\" ct-program-add-source end drop end on-event \"program.parsed\"
word main three four + puti cr 0 end
"   "-o pay" build
    code 0 assert=
    err "\"payload\":{\"added\":[],\"round\":1}" assert-contains
    err "\"payload\":{\"added\":[\"<DefinitionHandle " assert-contains
    err ">\"],\"round\":2}" assert-contains
    "program.parsed" err-times 2 assert=
    err "\"payload\":{\"round\":1,\"warnings\":0}" assert-contains
    err "\"words\":" assert-contains
    err "\"payload\":{\"artifact\":\"" scratch str_cat "/pay\",\"kind\":\"exe\"}" str_cat assert-contains
    "pay" exe
    out "7\n" assert-str=
    "pay" "word tell \"kind\" event-payload-get drop ct-diagnostic-note end on-event \"program.built\"\nword main 0 end\n" "--artifact static -o pay.a" build
    err "]: static\n" assert-contains
end

# ---------------------------------------------------------------------------
#  Source added
# ---------------------------------------------------------------------------

#add-prog [*] -> [*, addr | len]
# main calls words two handlers add, the second one's made from the
# first's in the next round.
word add-prog
    "word a \"one\" ct-definition-exists? not if \"word one 1 end\" ct-program-add-source end drop end on-event \"program.parsed\"
word b
    \"one\" ct-definition-exists? \"two\" ct-definition-exists? not and if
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
    "sub" scratch-path mkdir drop
    "sub/x.sl" "word subw 77 end\n" write-scratch 2drop
    # (its imports are looked for next to the input)
    "sub/imp.sl" "import stdlib.sl
word h \"subw\" ct-definition-exists? not if \"import x.sl\" ct-program-add-source end drop end on-event \"program.parsed\"
word main subw puti cr 0 end
"   write-scratch
    let p pn in scratch l2s-in p pn cmd_arg "-o imp --no-cache" args run end
    code 0 assert=
    "imp" exe
    out "77\n" assert-str=
    # (what emit gives is read too)
    "emits" "word h \"w\" ct-definition-exists? not if `word w 5 end` emit end drop end on-event \"program.parsed\"\nword main w puti cr 0 end\n" "-o emits" build
    code 0 assert=
    "emits" exe
    out "5\n" assert-str=
    # (and the debug information names it)
    "dbg" add-prog "--debug -o dbg" build
    code 0 assert=
    "dbg" exe
    out "1\n2\n" assert-str=
end

#adds [*, text | text_len] -> [*, src | src_len]
# A program whose handler h, on line 3, adds the text once.
word adds
    let t tn in
        "word h \"one\" ct-definition-exists? not if\n        \"" t tn str_cat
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
    err "help: add the source once" assert-contains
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

#fails-in [*, event | event_len] -> [*]
# A handler failing in the event: the error, with the note, and exit 1.
word fails-in
    let e en in
        "fail" "word h drop \"no\" ct-diagnostic-error end on-event \"" e en str_cat "\"\nword main 0 end\n" str_cat "-o fail" build
        code 1 assert=
        err "error[ct-diagnostic-raised]: no" assert-contains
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
    "fail" "word h drop \"no\" ct-diagnostic-error end on-event \"compile.end\"\nword main 0 end\n" "-o fail" build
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
