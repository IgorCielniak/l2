# User-defined modifiers (ct-modifier-define) in l2s: their errors, at the
# modifier, and modifiers.sl's checks failing.  What the handle does is
# tests/general/modifier_api.sl's, modifiers.sl's helpers
# tests/general/modifiers_lib.sl's.
#
#   selfhost/l2s tools/l2tests/test_modifiers.sl -o build/l2tests/test_modifiers
#   build/l2tests/test_modifiers

import ./support.sl

# Writes the source to NAME.sl in the scratch directory and compiles it
# there with the arguments (split at spaces) and --no-cache: code, out
# and err are the compiler's.
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word build
    let n nn s sn a an in
        n nn ".sl" str_cat s sn write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg a an args "--no-cache" cmd_arg run
        end
    end
end

# Runs the program NAME of the scratch directory: code, out and err are
# its.
[*, name:ptr | name_len:int] -> [*]
word exe
    scratch-path scratch 2swap _sup_command run
end

# Handlers and modifiers the cases use.
[*] -> [*, addr:ptr | len:int]
word mod-prelude
    "import stdlib.sl
word nop-h drop end
compile-only
word reads-h ct-def-name drop end
compile-only
word later-h \"no-such-word\" ct-modifier-later end
compile-only
word defs
    \"reads\" \"reads-h\" \"prefix\" nil ct-modifier-define
    \"later\" \"later-h\" \"suffix\" nil ct-modifier-define
    \"before\" \"nop-h\" \"prefix\" nil ct-modifier-define
    \"after\" \"nop-h\" \"suffix\" nil ct-modifier-define
end
compile-only
compile-time defs
"
end

# The source, after the prelude, fails to compile with the message.
[*, src:ptr, src_len:int, message:ptr | message_len:int] -> [*]
word mod-error
    let s sn m mn in
        "bad" mod-prelude s sn str_cat "\nword main 0 end\n" str_cat "-o bad" build
        code 1 assert=
        err m mn assert-contains
    end
end

test "ct-modifier-define's arguments"
    "word w \"word\" \"nop-h\" \"suffix\" nil ct-modifier-define end compile-only compile-time w"
    "error[definition-modifier-invalid]: ct-modifier-define: 'word' is a keyword" mod-error
    "word w \"x\" \"nop-h\" \"middle\" nil ct-modifier-define end compile-only compile-time w"
    "ct-modifier-define: the place must be \"prefix\", \"suffix\" or \"both\", got \"middle\"" mod-error
    "word w \"y\" \"nop-h\" \"suffix\" list-new \"struct\" list-append ct-modifier-define end compile-only compile-time w"
    "ct-modifier-define: a kind must be \"word\" or \":asm\"" mod-error
    "word w \"\" \"nop-h\" \"suffix\" nil ct-modifier-define end compile-only compile-time w"
    "ct-modifier-define: the name must not be empty" mod-error
    "word w \"z\" \"nop-h\" \"suffix\" 5 ct-modifier-define end compile-only compile-time w"
    "error[definition-argument-type]: ct-modifier-define: the kinds must be a list of strings or nil" mod-error
end

test "a modifier before a definition"
    "reads word e 1 end"
    "error[definition-modifier-invalid]: ct-def-name: the definition after the modifier is not read yet" mod-error
    "bad" mod-prelude "word main 0 end\nbefore\n" str_cat "-o bad" build
    code 1 assert=
    err "error[definition-modifier-invalid]: 'before' must be followed by a definition" assert-contains
    "before const X 1"
    "error[definition-modifier-invalid]: 'before' must be followed by a definition" mod-error
    "word e 1 end later"
    "error[definition-argument-invalid]: ct-modifier-later: 'no-such-word' is not defined" mod-error
end

test "a modifier is one only at the top level"
    "bad" mod-prelude "word after 5 end\nword main after puti cr 0 end\n" str_cat "-o bad" build
    code 0 assert=
    "bad" exe
    out "5\n" assert-str=
end

# The source, after an import of modifiers.sl, fails to compile with the
# message.
[*, src:ptr, src_len:int, message:ptr | message_len:int] -> [*]
word lib-error
    let s sn m mn in
        "bad" "import stdlib.sl\nimport lang/modifiers.sl\n" s sn str_cat "\nword main 0 end\n" str_cat "-o bad" build
        code 1 assert=
        err m mn assert-contains
    end
end

test "modifiers.sl's checks"
    "word helper 1 + end\nword w helper end leaf"
    "error[definition-modifier-error]: a leaf word calls no other word; this one calls 'helper'" lib-error
    "word helper 1 + end\nleaf\nword w helper end"
    "a leaf word calls no other word; this one calls 'helper'" lib-error
    "word talks \"hi\" puts end nosys"
    "error[definition-modifier-error]: a nosys word reaches no syscall; this one does: puts -> write_buf" lib-error
    "word c drop \"too big\" ct-modifier-error end compile-only\nword d \"big\" \"c\" check-modifier end compile-only compile-time d\nword w 1 end big"
    "error[definition-modifier-error]: too big" lib-error
    "word c drop \"[my-code] mine\" ct-modifier-error end compile-only\nword d \"big\" \"c\" check-modifier end compile-only compile-time d\nword w 1 end big"
    "error[my-code]: mine" lib-error
    ":asm a { } ; traced"
    "modifier 'traced' takes words, not the :asm word 'a'" lib-error
end

test "a wrap-modifier before a definition"
    "wrap" "import stdlib.sl\nimport lang/modifiers.sl\nword d \"w\" \"\\\"[{name}\\\" puts\" \"\\\"{name}]\\\" puts\" wrap-modifier end\ncompile-only compile-time d\nw\nword a 1 puti cr end w\ntraced\nword b 2 puti cr end\nword main a b 0 end\n" "-o wrap" build
    code 0 assert=
    "wrap" exe
    out "[a\n[a\n1\na]\na]\n2\n" assert-str=
    err "> b\n< b\n" assert-str=
end

# A pure fib and a main that calls it with a literal.
[*] -> [*, addr:ptr | len:int]
word pure-src
    "import stdlib.sl
[* | n:int] -> [* | f:any]
word fib dup 2 < if ret end dup 1 - fib swap 2 - fib + end
pure
word main 10 fib puti cr 0 end
"
end

test "timed: a body with a q( ... ) where q is a word of the program"
    "timedq" "import stdlib.sl\nimport lang/quot.sl\nimport lang/modifiers.sl\nword q drop 99 end\nword w let n in q( n | n 1 + ) qcall puti cr n q puti cr end end timed\nword main 6 w 0 end\n" "-o timedq" build
    code 0 assert=
    "timedq" exe
    out "7\n99\n" assert-str=
    err "w: " assert-contains
end

test "pure: a call with literal arguments runs at compile time"
    "fold" pure-src "--emit-asm -o -" build
    code 0 assert=
    out "mov qword [r12 - 8], 55\n" assert-contains
    "fold" pure-src "-O3 --emit-asm -o -" build
    code 0 assert=
    # (puti's argument, in its register)
    out "mov rax, 55\n" assert-contains
    "fold" pure-src "-O0 --emit-asm -o -" build
    code 0 assert=
    out ", 55\n" assert-not-contains
    "fold" pure-src "-o fold" build
    code 0 assert=
    "fold" exe
    out "55\n" assert-str=
end

test "pure: what is not pure"
    "bad" "import stdlib.sl\nword main 0 end\npure\nword w 1 end\n" "-o bad" build
    code 0 assert=
    "bad" "pure\nword main 0 end\n" "-o bad" build
    code 1 assert=
    err "error[definition-modifier-invalid]: 'pure' must follow a definition" assert-contains
    "bad" "import stdlib.sl\n[* | a:any] -> [* | b:any]\nword w \"x\" puts end\npure\nword main 0 end\n" "-o bad" build
    code 1 assert=
    err "error[definition-pure-error]: 'w' is pure, but it calls 'puts', which is not pure" assert-contains
    "bad" "import stdlib.sl\n:asm a { } ;\npure\n[*] -> [*]\nword w a end\npure\nword main w 0 end\n" "-o bad" build
    code 0 assert=
end

test "a suffix modifier needs a definition in its own file"
    "bad" "import stdlib.sl\npure\nword main 0 end\n" "-o bad" build
    code 1 assert=
    err "error[definition-modifier-invalid]: 'pure' must follow a definition in this file" assert-contains
    "bad" "import stdlib.sl\nimmediate\nword main 0 end\n" "-o bad" build
    code 1 assert=
    err "error[definition-modifier-invalid]: 'immediate' must follow a definition in this file" assert-contains
    "modifier_forms.sl" "tools/l2tests/modifier_forms.sl" root-path file_read ignore write-scratch 2drop
    "bad" "import stdlib.sl\nimport modifier_forms.sl\ncompile-time _mbi-defs\nnoreturn\nword main 0 end\n" "-o bad" build
    code 1 assert=
    err "error[definition-modifier-invalid]: 'noreturn' must follow a definition in this file" assert-contains
end

test "a suffix modifier between a word's effect and the word"
    "bad" "import stdlib.sl
word a 1 end
[* | n:int] -> [* | n:int]
noinline word b 2 + end
word main a b end
" "-o bad" build
    code 1 assert=
    err "error[definition-modifier-invalid]: 'noinline' follows a word, and the effect above it is the next one's: write it after that word's end, `end noinline`" assert-contains
end

# A suffix modifier after a declaration changed the word above it, or the last
# one the declaration made, or nothing.
test-each "a suffix modifier cannot follow" (
    "extern" "extern long labs(long n)" )
    ( "const" "const K 5" )
    ( "global" "global gg" )
    ( "sized_global" "sized_global sg 16" )
    ( "struct" "struct P field x end" )
    ( "enum" "enum E\n A\n B\nend" )
    ( "bits" "bits F\n A\n B\nend" )
    ( "callback" "callback void up(int a)" )
    ( "import" "import core/mem.sl" )
    ( "macro" "macro m ` 1 ` emit ;" )
    ( "variant" "variant V\n case A\n case B\nend" )
    let k kn d dn in
        "immediate" "compile-only" "runtime" "noinline" "wrapping" "pure" "must-use" 7 for
            let m mn in
                k kn "extern" streq m mn "pure" streq m mn "must-use" streq or and not if
                    "bad" "import stdlib.sl\nimport lang/enum.sl\nimport lang/gvars.sl\n[* | a:int] -> [*]\nword up drop end\n"
                    d dn str_cat "\n  " str_cat m mn str_cat "\nword main 0 end\n" str_cat "-o bad" build
                    code 1 assert=
                    err "error[definition-modifier-invalid]: '" m mn str_cat "' cannot follow '" str_cat k kn str_cat
                    "': it changes the word or :asm defined right before it" str_cat assert-contains
                    err "bad.sl:" assert-contains
                    err "  " m mn str_cat "\n" str_cat assert-contains
                end
            end
        end
    end
end

test "a suffix modifier with something between it and its word"
    # (it did nothing)
    "bad" "import stdlib.sl\nword a end\ncompile-time a\nnoinline\nword main 0 end\n" "-o bad" build
    code 1 assert=
    err "error[definition-modifier-invalid]: 'noinline' must follow a definition directly" assert-contains
    # (those that say something of an extern's C function, and more than one)
    "good" "import stdlib.sl\nextern long labs(long n)\npure\nmust-use\nextern void exit(int c)\nnoreturn\nword main -3 labs exit end\n"
    "-l libc.so.6 -o good" build
    code 0 assert=
    # (a declaration, then a word)
    "good" "import stdlib.sl\nconst K 5\nword a K end\nimmediate\nnoinline\nword main a 5 - end\n" "-o good" build
    code 0 assert=
end

# (they changed the word before it)
test "a suffix modifier after an :asm word is that word's"
    "bad" "import stdlib.sl\nword a 1 end\n[*] -> [* | any:rax]\n:asm b { mov eax, 2 }\n;\ncompile-only\nword main a puti b puti 0 end\n" "-o bad" build
    code 1 assert=
    err "'b' is compile-time only" assert-contains
    err "'a' is compile-time only" assert-not-contains
    "good" "import stdlib.sl\nword a 1 end\n[*] -> [* | any:rax]\n:asm b { mov eax, 2 }\n;\nnoinline\nword main a puti b puti 0 end\n" "-O3 --emit-asm -o good.asm" build
    code 0 assert=
    "good.asm" read-scratch "call w_a" assert-not-contains
end

test "a suffix modifier a macro of another file emits"
    "lib.sl" "import stdlib.sl\nword mk ct-parser-consume let n in `word $(n) list-new drop end immediate compile-only` emit end end\nimmediate\ncompile-only\n" write-scratch 2drop
    "good" "import ./lib.sl\nmk nothing\nword main nothing 0 end\n" "-o good" build
    code 0 assert=
end

test "the comment of a definition is not the next one's, on a modifier's line too"
    "modifier_forms.sl" "tools/l2tests/modifier_forms.sl" root-path file_read ignore write-scratch 2drop
    "c" "import stdlib.sl\nimport modifier_forms.sl\ncompile-time _mbi-defs\n\n[*, r:int | i:int] -> [* | p:int]\ninline word aa 8 * + end\ninline word bb 1808 + end\n\n# (the modifier on a line of its own)\n[*, r:int | i:int] -> [* | p:int]\ninline\nword cc drop end\n\nword main 1 2 aa bb 1 cc drop 0 end\n" "-o c" build
    code 0 assert=
    err "stack effect" assert-not-contains
end

test-each "after an :asm definition: its own, not the word's before it" ( "compile-only" ) ( "noinline" )
    let m mn in
        "a" "import stdlib.sl
word before 1 end
compile-time before
word plain 2 end
[*] -> [* | int:rax]
:asm seven {
    mov eax, 7
}
;
" m mn str_cat "
word main plain puti 0 end
" str_cat "-o a" build
        err "" assert-str= code 0 assert=
        "a" exe out "2" assert-str=
    end
    "a" "import stdlib.sl
[*] -> [* | int:rax]
:asm seven {
    mov eax, 7
}
;
compile-only
word main seven puti 0 end
" "-o a" build
    err "word 'seven' is compile-time only" assert-contains
end

test "a new body given at the input's end, with the modifiers of modifier_forms.sl"
    "modifier_forms.sl" "tools/l2tests/modifier_forms.sl" root-path file_read ignore write-scratch 2drop
    # (its text starts with the word's priority, which waited for one more
    # definition)
    "a" "import modifier_forms.sl
import stdlib.sl
import lang/law.sl
law $x 0 + => $x
word main 5 0 + puti 0 end
" "-o a" build
    err "" assert-str= code 0 assert=
    "a" exe out "5" assert-str=
end

test "a modifier on a later line than a macro whose text has lines: of what follows"
    "lines" "import stdlib.sl
import test.sl
word two ct-parser-consume let n in `word $( n ) 1 end

word other 2 end` emit end end immediate compile-only
two one

test \"it is of the next definition\"
    one other + 3 assert=
end
two three test
" "-o lines" build
    err "error[definition-modifier-invalid]" assert-not-contains
    code 0 assert=
end

test-each "modifier-word: modifiers of a program's own that set flags, before a definition, after it, or either way"
    ( "-O0" ) ( "" ) ( "-O3" )
    let flags nf in
        "p" "import stdlib.sl
import core/control.sl
modifier-word hot sets inline ;
modifier-word quiet after sets noinline must-use ;
modifier-word kept before word sets preserve ;
[* | int] -> [* | int]
word sq dup * end hot
[*] -> [* | int]
hot
word five 5 end quiet
[*] -> [*]
kept word never \"kept text\" puts end
word main 7 sq puti five puti cr five drop 0 end
" "--no-effects -o p " flags nf str_cat build
        code 0 assert=
        err "the result of 'five' is dropped" assert-contains
        "p" exe out "495\n" assert-str=
        "p" scratch-path file_read ignore "kept text" assert-contains
    end
end

test-each "what is wrong in or at a modifier-word is told"
    ( "modifier-word kept before word sets preserve ;\nkept const X 1\nword main 0 end" "'kept' must be followed by 'word'" "p.sl:4:1" )
    ( "modifier-word quiet after sets noinline ;\nquiet word main 0 end" "'quiet' must follow a definition" "p.sl:4:1" )
    ( "modifier-word odd sets inlined ;\nword main 0 end" "'inlined' is no flag of a definition: is a ';' missing before it?" "p.sl:3:24" )
    ( "modifier-word odd after ;\nword main 0 end" "no flag is given: write 'sets FLAG...'" "p.sl:3:25" )
    ( "modifier-word odd sets inline" "a modifier's definition has no closing ';'" "p.sl" )
    ( "modifier-word word sets inline ;" "'word' is a keyword" "p.sl:3:15" )
    ( "inline const X 1\nword main 0 end" "'inline' must be followed by 'word', ':asm', or 'preserve'" "p.sl:3:1" )
    ( "preserve const X 1\nword main 0 end" "'preserve' must be followed by 'word' or ':asm'" "p.sl:3:1" )
    let text n part pn place ln in
        "p" "import stdlib.sl\nimport core/control.sl\n" text n str_cat "\n" str_cat "--no-effects -o p" build
        code 1 assert=
        err part pn assert-contains err place ln assert-contains
    end
end
