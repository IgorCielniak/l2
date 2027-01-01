# test_prepared - words marked `prepared` (stdlib/lang/prepared.sl, stdlib/meta/save_start.sl): what they do
# is done while compiling, and the program has the memory they made.

import ./tools_support.sl

const HEAD "import stdlib.sl\nimport hma.sl\nimport fs.sl\nimport fmt.sl\nimport arena.sl\nimport smap.sl\nimport dyn_arr.sl\nimport except.sl\nimport time.sl\nimport lang/prepared.sl\n"

# The program is built with the options.
[*, code:str | options:str] -> [*]
word built
    let code:str options:str in
        "a.sl" HEAD code str_cat write-scratch 2drop
        "rm -f a" sh-ok
        scratch l2s-in "a.sl -o a " options str_cat args "." scratch-path cmd_cwd run
    end
end
[*] -> [*]
word run-it "./a" scratch-path cmd_new "." scratch-path cmd_cwd run end

const MEMORY "
global names
global big
global doubled
global kept
global list
global odd
var_count
[* | int] -> [* | int]
word twice 2 * end
[*] -> [*]
word make
    \"made\" puts
    16 smap_new let m in 20000 for i in m i \"k%d\" sprintf i smap_set m! end m names! end
    5000000 halloc big! big @ 4000000 + 77 !
    &twice doubled!
    1000 arena_new_heap kept! kept @ \"in an arena\" arena_strdup drop text!
    # (an address where no cell begins)
    64 halloc odd! odd @ 3 + odd @ 20 + ! odd @ 20 + \"end\" memcpy 2drop
end prepared
global text
[*] -> [*]
word more 10 da_new let d in 20000 for i in d i da_push d! end d list! end end prepared
word main
    names @ \"k7777\" smap_find puti puti cr
    names @ \"new\" 5 smap_set names! names @ \"new\" smap_find drop puti cr names @ smap_free
    big @ 4000000 + @ puti big @ 9000000 hrealloc big! big @ 4000000 + @ puti cr big @ hfree
    21 doubled @ call puti cr
    list @ da_len puti cr list @ 5 da_push da_free
    text @ 11 puts kept @ \"more\" arena_strdup puts kept @ arena_free
    odd @ 3 + @ 3 puts
    1000000 halloc hfree 0
end
"

test-each "memory of each kind is in the program, and is its own"
    ( "" ) ( "--pie" ) ( "-O0" ) ( "-O3" ) ( "-O3 --pie" ) ( "--libc" ) ( "--libc --pie" ) ( "--debug" ) ( "--strip" ) ( "--check-memory" ) ( "--no-gs" ) ( "--profile" )
    let options:str in
        MEMORY "var_count\n" "" replace options built ok
        err "made\n" assert-str=
        "l2prof.out" scratch-path exists? assert-false
        2 for
            run-it ok out "17777\n5\n7777\n42\n20000\nin an arena\nmore\nend\n" assert-str=
        end
    end
end

test "a signal mask call that changes nothing is let through, one that does is not"
    # (--check-memory asks with one whether a place of the stack can be read, when its walk comes to another page)
    "global n\n[*] -> [*]\nword one -1 0 0 8 syscall.rt_sigprocmask n! end prepared\nword main n @ puti cr 0 end\n" "" built ok
    run-it ok out "0\n" assert-str=
    "global n\n[*] -> [*]\nword one 0 0 0 8 syscall.rt_sigprocmask n! end prepared\nword main n @ puti cr 0 end\n" "" built
    err "it sets what a signal does (system call 14)" assert-contains
end

test "the words run in their order, once, and only what they need is on the disk"
    "global n\n[*] -> [*]\nword one n @ 10 * 1 + n! end prepared\n[*] -> [*]\nword two n @ 10 * 2 + n! end prepared\nword main n @ puti cr one n @ puti cr 0 end\n" "" built ok
    run-it ok out "12\n121\n" assert-str=
    "global n\n[*] -> [*]\nword one 50000000 halloc n! n @ 40000000 + 1 ! end prepared\nword main n @ 40000000 + @ puti cr 0 end\n" "" built ok
    run-it ok out "1\n" assert-str=
    "a" scratch-path file_size ignore 40000000 > assert-true
    "test $(du -k a | cut -f1) -lt 1000" sh-ok
end

test "a file is read while compiling, and again when it has changed"
    "global text\nglobal len\n[*] -> [*]\nword one \"note.txt\" file_read ignore len! text! end prepared\nword main text @ len @ write_buf 0 end\n" let code:str in
        "note.txt" "first" write-scratch 2drop
        code "" built ok
        "note.txt" "second one" write-scratch 2drop
        run-it ok out "first" assert-str=
        scratch l2s-in "a.sl -o a" args "." scratch-path cmd_cwd run ok
        "rm note.txt" sh-ok
        run-it ok out "second one" assert-str=
    end
end

test-each "what cannot be saved is an error at the word"
    ( "\"/etc/passwd\\0\" drop 0 0 syscall.open g!" "a file is still open at the end: /etc/passwd" )
    ( "\"x\" \"a\" file_write g!" "it writes a file" )
    ( "monotonic_ns g!" "it asks for the time" )
    ( "syscall.getpid g!" "it asks who the process is" )
    ( "\"HOME\" getenv drop drop g!" "it looks at the environment" )
    ( "0 argv@ strlen g!" "it looks at the program's arguments" )
    ( "syscall.fork g!" "it starts a process or a thread" )
    ( "7 exit" "it ends the program" )
    ( "\"no\" throw_msg" "it ends the program" )
    ( "0 as ptr 5 !" "it uses a bad address, 0x0" )
    ( "1 g @ / g!" "it divides by zero" )
    let text:str said:str in
        "global g\n[*] -> [*]\nword fine 1 drop end prepared\n[*] -> [*]\nword bad " text str_cat "\nend prepared\nword main 0 end\n" str_cat "" built
        code 0 == assert-false
        err "what this word does cannot be saved: " said str_cat assert-contains
        err "| word bad" assert-contains
        "a" scratch-path exists? assert-false
    end
end

test-each "what was made from an address is found"
    ( "2000000 halloc g! g @ as int 3 * g @ swap !" "--pie" "in the memory it took, byte " )
    ( "100 halloc g! g @ as int 3 * g @ swap !" "--pie" "is not the same each time the program runs" )
    let code:str options:str said:str in
        "global g\n[*] -> [*]\nword bad " code str_cat "\nend prepared\nword main 0 end\n" str_cat options built
        err said assert-contains "a" scratch-path exists? assert-false
    end
end

test "a program that is always at one place may have such numbers"
    "global g\nglobal h\n[*] -> [*]\nword one 2000000 halloc g! g @ as int 3 * h! 2000000 halloc hfree end prepared\nword main h @ g @ as int 3 * == puti cr 0 end\n" "" built ok
    run-it ok out "1\n" assert-str=
end

test "a program run without being written runs them at its start; a library cannot have any"
    "global n\n[*] -> [*]\nword one 5 n! end prepared\nword main n @ puti cr 0 end\n" "--ct-run-main --no-artifact" built ok out "5\n" assert-contains
    "global n\n[*] -> [*]\nword one 5 n! end prepared\n" "--artifact shared" built code 0 == assert-false err "only a program" assert-contains
end
