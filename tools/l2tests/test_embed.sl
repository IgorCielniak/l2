# embed NAME "path": a file's bytes in the program, in each kind of build,
# with both assemblers and by both linkers, its errors, the build cache and
# --watch.
#
#   selfhost/l2s tools/l2tests/test_embed.sl -o build/l2tests/test_embed
#   build/l2tests/test_embed

import ./support.sl
import lang/short_circuit.sl

# Writes the source to NAME.sl in the scratch directory and compiles it
# there to NAME with the arguments (split at spaces): code, out and err are
# the compiler's.
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word build
    let n nn s sn a an in
        n nn ".sl" str_cat s sn write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg a an args "-o" cmd_arg n nn cmd_arg run
        end
    end
end

# The program NAME of the scratch directory writes that and ends with 0.
[*, name:ptr, name_len:int, want:ptr | want_len:int] -> [*]
word runs
    let n nn w wn in
        n nn scratch-path scratch 2swap _sup_command run
        code 0 assert=
        out w wn assert-str=
    end
end

# hello.txt, an empty file, and every byte value but 0, then 0s.
[*] -> [*]
word files
    "hello.txt" "hello\nworld" write-scratch 2drop
    "empty" "" write-scratch 2drop
    300 alloc
    let b in
        b 300 0 memset
        255 for i in b i + i 1 + u8! end
        "bytes.bin" b 300 write-scratch 2drop
    end
end

# Prints the files' lengths, a text, the byte after it, the sum of the bytes,
# whether an embed and a literal of the same bytes stay two, and whether two
# calls give one address.
[*] -> [*, addr:ptr | len:int]
word prog
    "import stdlib.sl
embed HELLO \"hello.txt\"
embed NONE \"empty\"
embed BYTES \"bytes.bin\"
embed IDLE \"idle.bin\"
word sum let a n in 0 n for i in a i + u8@ + end end end
word main
    HELLO write_buf cr
    HELLO + u8@ puti 32 putc NONE puti u8@ puti 32 putc
    BYTES dup puti 32 putc sum puti 32 putc
    HELLO drop \"hello\\nworld\" drop == puti 32 putc
    HELLO drop HELLO drop == puti cr
    0
end
"
end

test-each "a program" ( "" ) ( "-O0" ) ( "-O3" ) ( "--debug" ) ( "--libc" ) ( "--small" )
    let a an in
        files
        "idle.bin" "nothing names this one" write-scratch 2drop
        "p" prog a an build
        code 0 assert=
        "p" "hello\nworld\n0 00 300 32640 0 1\n" runs
        "p" read-scratch "nothing names this one" assert-not-contains
    end
end

test-each "with nasm" ( "" ) ( "--debug" ) ( "--libc" )
    let a an in
        "nasm" have? not if "nasm is needed" skip-test end
        files
        "idle.bin" "" write-scratch 2drop
        "p" prog a an " --backend nasm --no-cache" str_cat build
        code 0 assert=
        "p" "hello\nworld\n0 00 300 32640 0 1\n" runs
    end
end

test "read-only: a store into it faults"
    files
    "ro" "import stdlib.sl\nembed H \"hello.txt\"\nword main H drop 65 u8! 0 end\n" "" build
    code 0 assert=
    "ro" scratch-path scratch 2swap _sup_command run
    signal 11 assert=
end

test "--script, --repl and eval"
    files
    scratch l2s-in "--repl" cmd_arg "embed H \"hello.txt\"\nH write_buf cr\nH nip puti cr\n:quit\n" cmd_stdin run
    out "hello\nworld\n" assert-contains
    out "11\n" assert-contains
    "s.sl" "import stdlib.sl\nembed H \"hello.txt\"\nword main H write_buf 0 end\n" write-scratch
    let p pn in scratch l2s-in "--script" cmd_arg p pn cmd_arg run end
    code 0 assert=
    out "hello\nworld" assert-str=
end

test "compile-time code reads the bytes as a string"
    files
    "ct" "import stdlib.sl\nembed H \"hello.txt\"\nstatic-assert H string-length 11 == \"eleven\" end\nword main 0 end\n" "" build
    code 0 assert=
end

test-each "a shared library" ( "--linker own" ) ( "--linker ld" ) ( "--backend nasm" )
    let a an in
        "cc" have? not if "cc is needed" skip-test end
        files
        "lib" "import stdlib.sl\nembed H \"hello.txt\"\nword last  # ( -- n)\n    H + 1 - u8@\nend\n"
        "--artifact shared --c-abi --no-cache " a an str_cat build
        code 0 assert=
        "use.c" "#include <stdio.h>\n#include <stddef.h>\nlong l2_last(size_t, ...);\nint main(void) { printf(\"%ld\\n\", l2_last(0)); return 0; }\n" write-scratch 2drop
        "sh" cmd_new "-c" cmd_arg "mv lib libe.so && cc use.c -o use ./libe.so" cmd_arg scratch cmd_cwd run
        code 0 assert=
        "use" "100\n" runs
    end
end

test-each "private and an alias" ( "" ) ( "-O3" )
    let a an in
        files
        "shapes.sl" "import stdlib.sl\nembed H \"hello.txt\"\nprivate\n    embed hid \"empty\"\nend\nword hid_n hid nip end\n" write-scratch 2drop
        "q" "import stdlib.sl\nimport shapes.sl as S\nembed H \"empty\"\nword main H nip puti S.H nip puti S.hid_n puti 0 end\n" a an build
        code 0 assert=
        "q" "0110" runs
        "q" "import stdlib.sl\nimport shapes.sl\nword main hid nip puti 0 end\n" a an build
        code 1 assert=
        err "unknown word 'hid'" assert-contains
    end
end

# The line does not compile: the message.
[*, src:ptr, src_len:int, message:ptr | message_len:int] -> [*]
word bad
    let s sn m mn in
        "bad" "import stdlib.sl\n" s sn str_cat "\nword main 0 end\n" str_cat "" build
        code 1 assert=
        err m mn assert-contains
    end
end

test "errors"
    files
    "embed A \"nope.txt\"" "error[embed-unresolved]: cannot embed 'nope.txt'\ntried:\n" bad
    err "bad.sl:2:10\n" assert-contains
    "embed A \".\"" "error[embed-unresolved]: cannot embed '.': it is a directory" bad
    "embed" "error[parser-directive-invalid]: 'embed' needs" bad
    "embed A" "error[parser-directive-invalid]: 'embed' needs a path after the name, a string literal" bad
    "embed A hello.txt" "error[parser-directive-invalid]: 'embed' needs a path after the name, a string literal" bad
    "embed A \"\"" "error[parser-directive-invalid]: 'embed' needs a path after the name, a string literal" bad
    "embed \"hello.txt\"" "error[parser-directive-invalid]: 'embed' needs a name and a path" bad
    "embed 12 \"hello.txt\"" "error[parser-directive-invalid]: invalid embed name '12'" bad
end

test "a word named embed keeps the name"
    "w" "import stdlib.sl\nword embed 3 end\nword main embed puti 0 end\n" "" build
    code 0 assert=
    "w" "3" runs
end

# The file is one of the program's sources for the build cache: the same
# length and another text is a change.
[*] -> [*, name:ptr, name_len:int, src:ptr | src_len:int]
word cached "c" "import stdlib.sl\nembed T \"c.txt\"\nword main T write_buf 0 end\n" end

test-each "the build cache" ( "" ) ( "--libc" )
    let a an in
        "c.txt" "one" write-scratch 2drop
        cached a an build
        "c" "one" runs
        cached a an build
        out err str_cat "is up to date" assert-contains
        "c.txt" "two" write-scratch 2drop
        cached a an build
        "c" "two" runs
        "c.txt" scratch-path unlink ignore
        cached a an build
        code 1 assert=
        err "cannot embed 'c.txt'" assert-contains
    end
end

# What the program w of the scratch directory writes, once it is that or
# the time is over.
[*, want:ptr, want_len:int | deadline:int] -> [*, out:ptr | out_len:int]
word until-runs
    let w wn deadline in
        while monotonic_ns deadline < do
            300 sleep_ms
            "w" scratch-path exists? if
                "w" scratch-path "" 2swap _sup_command run
                out w wn streq if w wn ret end
            end
        end
        out
    end
end

@timeout 120000
test "--watch builds again when the file changes, goes and comes back"
    "w.txt" "one" write-scratch 2drop
    "w.sl" "import stdlib.sl\nembed T \"w.txt\"\nword main T write_buf 0 end\n" write-scratch 2drop
    "sh" cmd_new "-c" cmd_arg "exec \"$0\" w.sl -o w --watch > watch.log 2>&1" cmd_arg
    compiler-path cmd_arg scratch cmd_cwd "NO_COLOR" "1" cmd_env
    dup cmd_spawn 0 assert= swap cmd_free
    monotonic_ns 90000000000 +
    let pid deadline in
        "one" deadline until-runs "one" assert-str=
        500 sleep_ms
        "w.txt" "two" write-scratch 2drop
        "two" deadline until-runs "two" assert-str=
        500 sleep_ms
        "w.txt" scratch-path unlink ignore
        while monotonic_ns deadline < and-if "watch.log" read-scratch "cannot embed" contains? not end do 200 sleep_ms end
        500 sleep_ms
        "w.txt" "three" write-scratch 2drop
        "three" deadline until-runs "three" assert-str=
        pid 15 kill ignore pid 0 waitpid ignore 2drop
    end
    "watch.log" read-scratch "[watch] w.txt changed; building again" assert-contains
end
