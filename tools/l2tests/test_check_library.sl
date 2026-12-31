# --check of a file without main: it is checked as a library, all its words,
# and a line says so; and where warnings are told: in the files the program
# imports as in its own, not in those of the installed stdlib/
#
#   tools/l2tests/run.sh tools/l2tests/test_check_library.sl

import ./support.sl

const LIB "import stdlib.sl

[* | p:ptr] -> [* | n:int]
word half 2 / end

# (nobody calls it)
word unused-here dup drop end
"

# Writes NAME.sl and runs the compiler on it with the arguments.
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word check-src
    let n nn s sn a an in
        n nn ".sl" str_cat s sn write-scratch
        let p pn in scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg a an args run end
    end
end

test "a file without main is checked as a library"
    "lib" LIB "--check -W idiom" check-src
    # (--check makes the kinds' warnings errors)
    code 1 assert=
    err "[note] no 'main': checked as a library\n" starts_with? 1 assert=
    err "error[warning-kinds]: '/' has a ptr and an int" assert-contains
    err "warning[warning-idiom]: `dup drop` does nothing" assert-contains
    err "emission-main-missing" assert-not-contains
    out "" assert-str=
    # (the same as --artifact obj says, the line but)
    err let a an in
        "lib" LIB "--check --artifact obj -W idiom" check-src
        a an "\n" index_of 1 + let k in a k + an k - err assert-str= end
    end
end

test "warnings leave the status 0, but with --Werror"
    "warns" "import stdlib.sl\nword f dup drop end\n" "--check -W idiom" check-src
    code 0 assert=
    err "1 warning(s) emitted" assert-contains
    "warns" "import stdlib.sl\nword f dup drop end\n" "--check -W idiom --Werror" check-src
    code 1 assert=
    err "error[warning-idiom]" assert-contains
    "bad" "import stdlib.sl\nword f 1 no-such end\n" "--check" check-src
    code 1 assert=
    err "unknown word 'no-such'" assert-contains
    err "emission-main-missing" assert-not-contains
end

test "that there is no main is no record in the machine-readable forms"
    "lib" LIB "--check --diagnostics-format json" check-src
    err "emission-main-missing" assert-not-contains
    err "checked as a library" assert-not-contains
    err "warning-kinds" assert-contains
    "ok" "import stdlib.sl\nword f 1 end\n" "--check --diagnostics-format json" check-src
    code 0 assert=
    err "" assert-str=
end

test-each "a main written wrongly is named" ( "Main" 1 ) ( "MAIN" 1 ) ( "mian" 1 ) ( "man" 1 ) ( "mainn" 1 ) ( "start" 0 )
    let n nn hint in
        "near" "import stdlib.sl\nword " n nn str_cat " 0 end\n" str_cat
        let s sn in
            "near" s sn "--check" check-src
            code 0 assert=
            err "[note] no 'main': checked as a library\n" starts_with? 1 assert=
            err "did you mean 'main'? The program starts at that word, and this one is '" n nn str_cat "'" str_cat contains? hint assert=
            "near" s sn "--no-artifact" check-src
            code 1 assert=
            err "error[emission-main-missing]: missing 'main' definition" assert-contains
            err "did you mean 'main'?" contains? hint assert=
        end
        2drop
    end
end

test-each "the other ways to compile need main" ( "" ) ( "--no-artifact" ) ( "--script" ) ( "--check --artifact exe" )
    let a an in
        "lib" LIB a an check-src
        code 1 assert=
        err "error[emission-main-missing]" assert-contains
    end
end

test "a program with main is checked as one"
    "prog" "import stdlib.sl\nword main 0 end\n" "--check" check-src
    code 0 assert=
    err "" assert-str=
end

test "l2 check says the same"
    "lib.sl" LIB write-scratch let p pn in
        scratch "build/l2" root-path _sup_command "L2C" compiler-path cmd_env "check" cmd_arg p pn cmd_arg run
        code 1 assert=
        err "[note] no 'main': checked as a library\n" assert-contains
        err "error[warning-kinds]" assert-contains
    end
end

test "the warnings of an imported file are told as the main file's"
    "part.sl" LIB write-scratch 2drop
    "whole" "import part.sl\nword main 0 half ignore 0 end\n" "" check-src
    code 0 assert=
    err "warning[warning-kinds]: '/' has a ptr and an int" assert-contains
    err "part.sl:4:13" assert-contains
    "whole" "import part.sl\nword main 0 half ignore 0 end\n" "-W idiom" check-src
    err "`dup drop` does nothing" assert-contains
    # (a directory called stdlib is the program's own when it is not l2's)
    "stdlib" scratch-path mkdir 0 assert=
    "stdlib/part2.sl" LIB write-scratch 2drop
    "whole" "import stdlib/part2.sl\nword main 0 half ignore 0 end\n" "-W idiom" check-src
    err "`dup drop` does nothing" assert-contains
end

test "the installed libraries' warnings are not told to a program"
    # (an install: its stdlib/, found by L2_ROOT)
    "inst/stdlib" scratch-path mkdir_p 0 assert=
    "sh" cmd_new "-c" cmd_arg "ln -s \"$1\"/* \"$2\"" cmd_arg "sh" cmd_arg "stdlib" root-path cmd_arg "inst/stdlib" scratch-path cmd_arg run code 0 assert=
    "inst/stdlib/part3.sl" LIB write-scratch 2drop
    "whole" ".sl" str_cat "import part3.sl\nword main 0 half ignore 0 end\n" write-scratch
    let p pn in
        scratch l2s-in p pn cmd_arg "--no-cache --no-artifact -I inst/stdlib -W all" args "L2_ROOT" "inst" scratch-path cmd_env run
        code 0 assert=
        err "part3.sl" assert-not-contains
    end
    # (a program of the install itself has them all)
    "inst/stdlib/user.sl" "import part3.sl\nword main 0 half ignore 0 end\n" write-scratch
    let p pn in
        scratch l2s-in p pn cmd_arg "--no-cache --no-artifact -W all" args "L2_ROOT" "inst" scratch-path cmd_env run
        code 0 assert=
        err "part3.sl:4:13" assert-contains
    end
end
