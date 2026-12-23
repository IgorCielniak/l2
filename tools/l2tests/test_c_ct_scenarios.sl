# The compiler under test (support.sl's l2c-path) accepts and rejects the
# L2 scenarios of the compile-time tests as recorded: each scenario of
# tools/goldens/ct_scenarios.json (its files, and which of them is
# compiled; taken from the runs of the Python compiler's compile-time
# tests, tools/test_ct_*.py, gone with it) is built with --emit-asm (parse,
# compile-time code, emission), and the verdict, "accepted" (exit status
# 0) or "rejected", is the one recorded in
# tools/goldens/test_c_ct_scenarios.json (l2s's, the same as l2c's from
# when it agreed with the Python compiler).  A failure names the scenario and the compiler's
# first error line.
#
#   selfhost/l2s tools/l2tests/test_c_ct_scenarios.sl -o build/l2tests/test_c_ct_scenarios
#   build/l2tests/test_c_ct_scenarios

import ./parity_support.sl

#scenarios [*] -> [* | node]
# tools/goldens/ct_scenarios.json: {key: {"main": file name, "files":
# {name: text}}}, a key being the test it came from and its number there.
word scenarios
    "tools/goldens/ct_scenarios.json" root-path file_read not if
        2drop "cannot read tools/goldens/ct_scenarios.json" fail-test 0 ret
    end
    json_parse dup 0 == if "tools/goldens/ct_scenarios.json is not JSON" fail-test end
end

#first-error [*, addr | len] -> [*, addr | len]
# The first line of the text with "error" in it, in any case ("" when none
# has).
word first-error
    py-lines
    with sl in
        ""
        sl @ strlist_len for
            sl @ sl @ strlist_len r@ - strlist_get
            2dup to_lower "error" contains? if 2swap 2drop else 2drop end
        end
    end
end

#replay [*, scenario | i] -> [*, verdict, verdict_len, note | note_len]
# Writes the scenario's files to a directory of their own (sI/src in the
# scratch directory) and compiles its main file there into sI/build: the
# verdict ("accepted" for exit status 0, else "rejected"; a compile that
# runs past 120 seconds is rejected) and the first error line it printed.
word replay
    with sc i in
        "s" i @ int>s str_cat
        with d dn in
            d @ dn @ "/src" str_cat scratch-path
            d @ dn @ "/build" str_cat scratch-path
            with src srcn out outn in
                src @ srcn @ mkdir_p drop out @ outn @ mkdir_p drop
                sc @ "files" json_get
                with fs in
                    fs @ json_len upto
                        with j in
                            src @ srcn @ fs @ j @ json_key_at path_join
                            fs @ j @ json_at json_str file_write 0 < if "cannot write a scenario's file" fail-test end
                        end
                    end
                end
                src @ srcn @ l2s-in
                src @ srcn @ sc @ "main" json_get json_str path_join cmd_arg
                "-o" cmd_arg out @ outn @ "p.asm" path_join cmd_arg "--emit-asm" cmd_arg
                "--temp-dir" cmd_arg out @ outn @ cmd_arg
                "-I" cmd_arg root cmd_arg "-I" cmd_arg "stdlib" root-path cmd_arg
                120000 cmd_timeout run
                code 0 == if "accepted" else "rejected" end
                code -110 == if "timed out" else err first-error end
            end
        end
    end
end

#verdict-is-recorded [*, key, key_len, verdict, verdict_len, note | note_len] -> [*]
# The verdict is the one recorded for the scenario in
# tools/goldens/test_c_ct_scenarios.json (recorded instead under
# L2_UPDATE_GOLDENS=1); a failure shows the key and the error line, and
# does not end the test.
word verdict-is-recorded
    with k kn v vn e en in
        "L2_UPDATE_GOLDENS" env-set? if "test_c_ct_scenarios" k @ kn @ v @ vn @ golden ret end
        "test_c_ct_scenarios" golden-doc k @ kn @ json_get
        dup 0 == if
            drop "no recorded verdict for '" k @ kn @ str_cat
            "' in tools/goldens/test_c_ct_scenarios.json (record it: L2_UPDATE_GOLDENS=1)" str_cat
            "" assert-str=
            ret
        end
        json_str
        with r rn in
            v @ vn @ r @ rn @
            "tools/goldens/test_c_ct_scenarios.json"
            k @ kn @ en @ if ": " str_cat e @ en @ str_cat end
            _l2t_streq
        end
    end
end

# The scenarios (in key order) are split among four tests, which run at
# once.
@timeout 600000
test-each "scenarios as recorded" ( 0 ) ( 1 ) ( 2 ) ( 3 )
    scenarios
    with shard doc in
        doc @ json_len 0 assert>
        doc @ json_len upto
            with i in
                i @ shard @ 4 shard? if
                    doc @ i @ json_key_at
                    doc @ i @ json_at i @ replay
                    verdict-is-recorded
                end
            end
        end
    end
end
