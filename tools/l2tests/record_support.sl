# record_support - what the tests of l2db's recordings have in common: a
# program built, the debugger run on it, its answers.

import ./tools_support.sl

global db_tool                # the debugger this test built (a path), or 0
global g_parts                  # the answers of the last run: g_parts 0 is before the first command

#build [*, source, source_len, flags | flags_len] -> [*]
# Builds the source as the scratch directory's p, with the flags.
word build
    let s sn f fn in
        "p.sl" s sn write-scratch 2drop
        "p.sl --no-cache -o p " f fn str_cat comp ok
    end
end

#l2db [*, commands | commands_len] -> [*]
# Runs the debugger on p with the commands as its input, its answers kept.
word l2db
    let c cn in
        db_tool "l2db" _sup_tool dup strlen cmd_new "p" cmd_arg
        scratch cmd_cwd c cn cmd_stdin 300000 cmd_timeout run ok
        out "(l2db) " split g_parts!
    end
end

#answer [* | i] -> [*, addr | len]
# What the i-th command said (from 0).
word answer 1 + g_parts @ swap strlist_get end

#same-answers [*, i, j, n | what] -> [*]
# The n answers from the i-th and those from the j-th are the same.
word same-answers
    let i j n what in
        n for k in
            i k + answer j k + answer streq not if
                "number " write_buf what puti ", answer " write_buf k puti cr
                j k + answer i k + answer assert-str= ret
            end
        end
    end
end

#copies [*] -> [* | n]
# How many processes run the scratch directory's p.
word copies
    "sh" cmd_new "-c" cmd_arg
    "n=0; for e in /proc/[0-9]*/exe; do if [ \"$(readlink $e 2>/dev/null)\" = \"$P\" ]; then n=$((n+1)); fi; done; echo $n" cmd_arg
    "P" "p" scratch-path cmd_env run
    out trim parse_int drop
end

#told [*, script | script_len] -> [*]
# The debugger runs with ./cmds as its input and a signal from outside for the
# program each time SCRIPT, sh, says so ($KID is the program); `out` is what it says.
word told
    let s sn in
        db_tool "l2db" _sup_tool let tool in
            "sh" cmd_new "-c" cmd_arg
            "\"$L2DB\" p <cmds >said 2>&1 &
            db=$!
            while kill -0 $db 2>/dev/null; do
                KID=$(cat /proc/$db/task/$db/children 2>/dev/null); KID=${KID%% *}
                if [ -n \"$KID\" ]; then " s sn str_cat "; else sleep 0.01; fi
            done
            wait $db; echo \"ended $?\" >>said
            cat said" str_cat cmd_arg
            "L2DB" tool dup strlen cmd_env scratch cmd_cwd 300000 cmd_timeout run
        end
    end
end
