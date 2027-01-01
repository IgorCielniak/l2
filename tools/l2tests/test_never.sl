# never.sl: the promises no-alloc, never WORD and never syscall, what breaks
# one, what cannot be proved, trust, the errors of wrong use, and that a
# promise leaves the program as it is.
#
#   tools/l2tests/run.sh tools/l2tests/test_never.sl

import ./support.sl
import lang/short_circuit.sl

const HEAD "import stdlib.sl
import hma.sl
import lang/quot.sl
import except.sl
import core/linux.sl
import dyn_arr.sl
import lang/never.sl
extern double cbrt(double x)
word grab 8 halloc ignore end
word say puts end
word each_call let n q in n for i in i q call end end end
"

# Compiles HEAD (11 lines) and the source with the arguments (split at spaces).
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word compile-src
    let n nn s sn a an in
        n nn ".sl" str_cat HEAD s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg a an args run
        end
    end
end

# The promises in the source hold.
[*, src:ptr | src_len:int] -> [*]
word keeps
    "ok" 2swap "\nword main 0 end\n" str_cat "--check" compile-src
    err "" assert-str=
    code 0 assert=
end

# The source fails with the message (its paths without their directories).
[*, src:ptr, src_len:int, message:ptr | message_len:int] -> [*]
word breaks
    let s sn m mn in
        "bad" s sn "\nword main 0 end\n" str_cat "--check" compile-src
        code 1 assert=
        err m mn assert-contains
    end
end

test "the way to the call, at the promise's line"
    "word push_sample da_push drop end\nword mix_audio 0 0 push_sample end no-alloc"
    "error[promise-broken]: 'mix_audio' is no-alloc, but takes memory: mix_audio -> push_sample -> da_push -> _da_grow -> da_reserve -> a_realloc (called at " breaks
    err "dyn_arr.sl:" assert-contains
    err "bad.sl:13:36" assert-contains
    "word deep 1 2 say end\nno-alloc never puts\nword top deep end"
    "error[promise-broken]: 'top' promises never puts, but calls it: top -> deep -> say -> puts (called at " breaks
    err "bad.sl:10)" assert-contains
end

test "every level gives the same answer"
    "word never-run 0 if grab end ret grab end no-alloc"
    let s sn in
        "" s sn 5 for i in
            "bad" s sn "\nword main 0 end\n" str_cat
            i match [0] => "-O0" [1] => "-O1" [2] => "-O2" [3] => "-O3" [_] => "-o p" end
            compile-src
            code 1 assert=
            err "'never-run' is no-alloc, but takes memory: never-run -> grab -> halloc" assert-contains
        end
        2drop 2drop
    end
end

test "every option gives the same answer"
    # (memory words, exit, a caught error, an allocator's cells: what the
    # options add code to)
    "global nn
word mem nn@ 1 + nn! nn @ drop nn 1 +! nn u8@ drop nn 7 u8! end
word kept mem try 1 throw catch drop end 0 exit end no-alloc never puts never hfree
word quiet mem 3 4 + drop end never syscall"
    let s sn in
        11 for i in
            i match
                [0] => "--check-memory" [1] => "--check-memory=full" [2] => "--check-dstack" [3] => "--check-rstack"
                [4] => "--debug" [5] => "--profile" [6] => "--coverage" [7] => "--crash-handler"
                [8] => "--check-overflow" [9] => "--heap-profile" [_] => "--stack-guard"
            end
            "--no-artifact " 2swap str_cat
            let o on in
                "good" s sn "\nword main 0 end\n" str_cat o on compile-src
                err "" assert-str=
                code 0 assert=
                "bad" s sn "\nword w mem grab end no-alloc\nword main 0 end\n" str_cat o on compile-src
                code 1 assert=
                err "'w' is no-alloc, but takes memory: w -> grab -> halloc (called at " assert-contains
                "bad" "word w 0 exit end never syscall\nword main 0 end\n" o on compile-src
                code 1 assert=
                err "'w' promises never syscall, but calls it: w -> exit -> syscall (called at " assert-contains
                "bad" "word w 0 swap call end no-alloc\nword main 0 end\n" o on compile-src
                code 1 assert=
                err "error[promise-unproved]: 'w' is no-alloc, which cannot be proved:\n  w: a call of an address (" assert-contains
            end
        end
    end
end

test "what takes memory"
    "word w [ 1 2 ] drop end no-alloc" "w -> [ ... ] (at " breaks
    "word w 0 -1 34 3 4096 0 6 9 syscall drop end no-alloc" "w -> the system call mmap (called at " breaks
    "word w 100 syscall.brk drop end no-alloc" "w -> the system call brk (called at " breaks
    "word w defer grab end end no-alloc" "w -> grab -> halloc (called at " breaks
    "word w \"no\" throw_msg end no-alloc" "w -> throw_msg -> halloc (called at " breaks
    "extern void* malloc(long n)\nword w 8 malloc drop end no-alloc" "w -> malloc (called at " breaks
    ":asm w { mov eax, 9\n syscall } ; no-alloc" "w -> the system call mmap (called at " breaks
    ":asm w { call grab } ; no-alloc" "w -> grab -> halloc (called at " breaks
    ":asm w { lea rax, [rel w_grab]\n mov [r12], rax } ; no-alloc" "w -> grab -> halloc (called at " breaks
end

test "what does not"
    "word w { 1 2 } drop 0 syscall.brk drop 1 \"x\" 1 syscall.write drop end no-alloc" keeps
    "word w 1 throw end no-alloc\nword v try 1 throw catch drop end end no-alloc" keeps
    "word w hfree end no-alloc\nword v free end no-alloc" keeps
    "word odd dup if 1 - even else drop 0 end end no-alloc\nword even dup if 1 - odd else drop 1 end end no-alloc" keeps
    ":asm w { mov eax, 1\n syscall\n test rax, rax\n jz .end\n mov eax, 60\n syscall\n.end: } ; no-alloc" keeps
    ":asm w { xor eax, eax\n.top: cmp rax, 9\n jb .top } ; no-alloc never syscall" keeps
end

test "never syscall"
    "word w try 1 drop catch drop end end never syscall" "-> __uncaught -> " breaks
    "word w \"x\" say end never syscall" "'w' promises never syscall, but calls it: w -> say -> puts -> " breaks
    "word w [ 1 ] drop end never syscall" "w -> [ ... ] (at " breaks
    "word w 3 4 + drop end never syscall never puts" keeps
end

test "an address counts as a call where it is taken"
    "word w 1 &grab call end no-alloc" "w -> grab -> halloc" breaks
    "word w 1 q( drop grab ) qcall end no-alloc" "w -> q( ... ) -> grab -> halloc" breaks
    "word w 1 &drop call 1 q( drop ) qcall end no-alloc" keeps
    "trust each_call no-alloc\nword w 2 &drop each_call end no-alloc" keeps
    "trust each_call no-alloc\nword g drop grab end\nword w 2 &g each_call end no-alloc" "w -> g -> grab -> halloc" breaks
end

test "what cannot be followed"
    "word w 2 &drop each_call end no-alloc"
    "error[promise-unproved]: 'w' is no-alloc, which cannot be proved:\n  w -> each_call: a call of an address (" breaks
    err "bad.sl:11)" assert-contains
    err "if you know it keeps the promise: trust each_call no-alloc" assert-contains
    "word w 8.0 cbrt drop end never puts" "w -> cbrt: a C function (" breaks
    err "trust cbrt never puts" assert-contains
    "word w call end no-alloc" "put such a call of the word itself in a word of its own, and trust that" breaks
    "word w 0 swap syscall drop end no-alloc" "w: a system call whose number is not known (" breaks
    "word w 0 swap syscall drop end never puts" keeps
    ":asm w { jmp rax } ; no-alloc" "w: an :asm body goes to an address (" breaks
    ":asm w { mov eax, 9\n jmp .go\n mov eax, 1\n.go: syscall } ; no-alloc" "w: a system call whose number is not known (" breaks
    ":asm w { push rax\n ret } ; no-alloc" "w: an :asm body goes to an address (" breaks
    ":asm w { call nowhere } ; no-alloc" "w: an :asm body calls nowhere, which is no word (" breaks
end

test "trust"
    "trust cbrt no-alloc never puts never syscall\nword w 8.0 cbrt drop end no-alloc never puts never syscall" keeps
    "trust grab no-alloc\nword w grab end no-alloc" keeps
    "trust grab no-alloc\nword w grab end never halloc" "w -> grab -> halloc" breaks
    "word w 8.0 cbrt drop end no-alloc\ntrust cbrt no-alloc" keeps
end

test "a promised word inside another: the error is the inner one's, once"
    "word in grab end no-alloc\nword out in end no-alloc" "'in' is no-alloc" breaks
    err "more broken" assert-not-contains
    "word a grab end no-alloc\nword b grab end no-alloc" "(1 more broken or unproved)" breaks
end

test "wrong use"
    "word w 1 drop end never" "error[promise-invalid]: never needs a word after it" breaks
    "word w 1 drop end never nothing" "error[promise-invalid]: never: there is no word 'nothing'" breaks
    "word w 1 drop end never let" "never: " breaks
    "trust\nword w 1 drop end" "trust needs a word and what it keeps" breaks
    "trust grab" "trust needs what the word keeps" breaks
    "trust grab always" "trust: 'always' is no promise (no-alloc, never WORD)" breaks
    "trust nothing no-alloc\nword w 1 drop end no-alloc" "trust: there is no word 'nothing'" breaks
    "trust call no-alloc\nword w 1 drop end no-alloc" "trust: 'call' calls any address: trust the word that uses it" breaks
    "trust w no-alloc\nword w grab end no-alloc" "'w' promises no-alloc itself: trust the word it calls instead" breaks
    "trust grab never\nword w 1 drop end" "never needs a word after it" breaks
    "word w trust grab no-alloc end" "trust NAME PROMISE stands outside the words" breaks
end

test "names of an imported file, private ones too"
    "lib.sl" "import stdlib.sl\nimport lang/never.sl\nprivate\nword inner 1 puts end\nend\nword outer inner end\nword kept 1 drop end never inner\n" write-scratch 2drop
    "import ./lib.sl as l\nword w l.outer end never puts" "w -> l.outer -> inner -> puts (called at " breaks
    "import ./lib.sl as l\nword w l.kept end never l.outer" keeps
end

# A promised word for each documented word of the stdlib's module that can be
# written alone in a word.
[*, module:ptr | module_len:int] -> [*, text:ptr | text_len:int]
word words-of
    "" let m mn t tn in
        "stdlib/" m mn str_cat ".sl" str_cat file_read 0 assert= "\n" split let ls in
            ls strlist_len for i in
                ls i strlist_get let l ln in
                    l ln "word " starts_with? l ln ":asm " starts_with? or i 0 > and and-if ls i 1 - strlist_get " -> " contains? end if
                        l 5 + ln 5 - over over ' ' index_of_byte dup 0 < if drop else nip end let w wn in
                            w wn "_" starts_with? not if
                                t tn "word p" str_cat i int>str str_cat " " str_cat w wn str_cat " end no-alloc\n" str_cat tn! t!
                            end
                        end
                    end
                end
            end
        end
        t tn
    end
end

test "the stdlib's words that never allocate"
    "simd" words-of let t tn in
        t tn " v4f+ end" assert-contains
        "import simd.sl\n" t tn str_cat keeps
    end
    "math" words-of let t tn in
        t tn " gcd end" assert-contains
        "import math.sl\n" t tn str_cat keeps
    end
    "word a memcpy end no-alloc\nword b memmove end no-alloc\nword c memcmp end no-alloc\nword d memset end no-alloc\nword e streq end no-alloc\nword f index_of_byte end no-alloc\nword g brk_current end no-alloc" keeps
    "word a map_realloc end no-alloc" "a -> map_realloc (called at " breaks
end

test "without program events the promise is checked at once"
    "now" "word w grab end no-alloc\nword main 0 end\n" "--check --no-events" compile-src
    code 1 assert=
    err "'w' is no-alloc, but takes memory: w -> grab -> halloc" assert-contains
    "now" "word w later end no-alloc\nword later 1 drop end\nword main 0 end\n" "--check --no-events" compile-src
    code 1 assert=
    err "w: 'later' is not defined yet (" assert-contains
end

test "a promise leaves the program as it is"
    4 for i in
        i match [0] => "-O0" [1] => "-O2" [2] => "-O3" [_] => "--debug" end
        let o on in
            "p" "\n\nword sq dup * end\nword main 7 sq puti cr 0 end\n" "-o one " o on str_cat compile-src
            code 0 assert=
            "p" "\ntrust puti no-alloc\nword sq dup * end no-alloc never puts\nword main 7 sq puti cr 0 end no-alloc\n" "-o two " o on str_cat compile-src
            code 0 assert=
            "one" scratch-path file_read 0 assert= "two" scratch-path file_read 0 assert= assert-str=
        end
    end
end

test "in an eval, once its text is read; in the REPL, after each input or file"
    lib-a "the target's static eval library (tools/scripts/build_l2_lib.sh)" require
    "evals" "import stdlib.sl
import eval.sl
word t eval if \"ok\" else \"failed\" end puts end
word main
    \"import hma.sl
import lang/never.sl
trust grab no-alloc
word user grab end no-alloc
word early later end no-alloc never puts
word grab 8 halloc ignore end
word later 1 drop end\" t
    \"word bad later2 end no-alloc
word later2 8 halloc ignore end\" t
    \"word bad 1 drop end no-alloc\" t
    \"trust nothing no-alloc\" t
    \"word fine user early end no-alloc fine 7 puti cr\" t
    0
end
" write-scratch
    let p pn in
        "evals-program" scratch-path let e en in
            l2s p pn cmd_arg "-o" cmd_arg e en cmd_arg "--no-cache" cmd_arg run
            code 0 assert=
            e en cmd_new "L2_ROOT" root cmd_env 20000 cmd_timeout run
        end
    end
    code 0 assert=
    out "ok\nfailed\nok\nfailed\n7\nok\n" assert-str=
    err "'bad' is no-alloc, but takes memory: bad -> later2 -> halloc (called at " assert-contains
    err "trust: there is no word 'nothing'" assert-contains
    l2s "--repl" cmd_arg "import hma.sl
import lang/never.sl
word bad 8 halloc ignore end no-alloc
word soon later end no-alloc
word bad 1 drop end no-alloc
word later bad end no-alloc
later 7 puti cr
" cmd_stdin "NO_COLOR" "1" cmd_env 60000 cmd_timeout run
    code 0 assert=
    out err str_cat let o on in
        o on "'bad' is no-alloc, but takes memory: bad -> halloc (called at " assert-contains
        o on "soon: 'later' is not defined yet (" assert-contains
        o on "7\n" assert-contains
        o on "error" split strlist_len 1 - 4 assert=
    end
    "loaded.sl" "import stdlib.sl\nimport hma.sl\nimport lang/never.sl\nword bad later end no-alloc\nword later 8 halloc ignore end\n" write-scratch
    let p pn in l2s "--repl" cmd_arg p pn cmd_arg ":quit\n" cmd_stdin "NO_COLOR" "1" cmd_env 60000 cmd_timeout run end
    out err str_cat "'bad' is no-alloc, but takes memory: bad -> later -> halloc (called at " assert-contains
end
