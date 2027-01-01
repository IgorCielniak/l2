# Compile-time code tools and limits, in the compiler under test
# (support.sl's compiler-path): --ct-time-limit and --ct-memory-limit end a
# runaway compile with a diagnostic (the time compile-time code's CPU
# time); --ct-profile counts the words
# compile-time code runs; --ct-break reports the stack and the calls;
# compile-time I/O and the build cache (a file a compile-time C call opens
# is an input of the build; the environment, the clock or an unknown C call
# or syscall make the build uncacheable); a body read later is read with the
# rules of its definition in every kind of build; a string returned to
# native code.  Each test compiles in
# its scratch directory.
#
#   selfhost/l2s tools/l2tests/test_ct_tools.sl -o build/l2tests/test_ct_tools
#   build/l2tests/test_ct_tools

import ./tools_support.sl
import lang/short_circuit.sl

test "--ct-time-limit"
    "spin.sl" "import stdlib.sl\nword spin begin again end compile-only\nword outer spin end immediate compile-only\nword main outer 0 end\n"
    write-scratch 2drop
    "spin.sl --no-cache --no-artifact --ct-time-limit 1" comp
    rc 1 assert=
    err "error[ct-time-limit]: compile-time code took longer than the --ct-time-limit (1 s of CPU time)"
    assert-contains
    # (the word running and its callers)
    err "compile-time stack: outer -> spin" assert-contains
end

test "--ct-time-limit counts CPU time, not time asleep"
    "nap.sl" "import stdlib.sl\nimport time.sl\nword nap 1500 sleep_ms end compile-only\ncompile-time nap\nword main 0 end\n"
    write-scratch 2drop
    "nap.sl --no-cache --no-artifact --ct-time-limit 1" comp
    rc 0 assert=
end

test "--ct-memory-limit"
    "grow.sl" "import stdlib.sl
word grow list-new begin 1 list-append again end immediate compile-only
word main grow 0 end
" write-scratch 2drop
    "grow.sl --no-cache --no-artifact --ct-memory-limit 150 --ct-time-limit 200" comp
    rc 1 assert=
    err "error[ct-memory-limit]" assert-contains
end

# Whether the string is not empty and each byte is a digit or the byte
# EXTRA (0 for none).
[*, addr:ptr, len:int | extra:int] -> [* | bool]
word digits?
    let a n x in
        n 0 == if 0 ret end
        1 n for j in
            j a + u8@ dup is_digit? swap x == or and
        end
    end
end

# The calls of --ct-profile's table in the text (its lines of white
# space, a count, a time and a name) as "NAME=COUNT" lines in name order.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word profile-calls
    lines strlist_new
    let sl found in
        sl strlist_len for j in
            j sl swap strlist_get
            let l ln in
                ln 0 > and-if l u8@ is_space? end if
                    l ln split_ws
                    let w in
                        w strlist_len 3 == if
                            w 0 strlist_get 0 digits? w 1 strlist_get '.' digits? and if
                                w 2 strlist_get "=" str_cat w 0 strlist_get str_cat
                                found -rot strlist_push found!
                            end
                        end
                    end
                end
            end
        end
        found strlist_sort strlist-show
    end
end

test "--ct-profile and --ct-break"
    "prof.sl" "import stdlib.sl
word sq dup * end compile-only
word twice sq sq end compile-only
word go 3 twice drop 2 twice drop end immediate compile-only
word main go 0 end
" write-scratch 2drop
    "prof.sl --no-cache --no-artifact --ct-profile --ct-break sq" comp
    err lines strlist_new
    let sl breaks in
        sl strlist_len for j in
            j sl swap strlist_get 2dup "[ct-break]" starts_with? if
                breaks -rot strlist_push breaks!
            else 2drop end
        end
        breaks strlist_len 4 assert=
        breaks strlist_len if
            breaks 0 strlist_get "[ct-break] sq: stack [3] calls go -> twice -> sq" assert-str=
        end
    end
    # (mem.sl's __oom_data runs once, at its import)
    err profile-calls "?ret=1\ngo=1\nmem.sl:__oom_data=1\nsq=4\ntwice=2\n" assert-str=
end

# Builds the source (-o x -v 1, the build directory t); it must succeed:
# whether the build cache was used.
[*, source:ptr | source_len:int] -> [* | bool]
word cached?
    " -o x -v 1 --temp-dir t" str_cat comp ok hit?
end

test "compile-time I/O and the build cache"
    "data.txt" "x\n" write-scratch 2drop
    "fo.sl" "import stdlib.sl
extern void *fopen(const char *path, const char *mode)
extern int fclose(void *f)
word o \"data.txt\" \"r\" fopen fclose drop end immediate compile-only
word main o 0 end
" write-scratch 2drop
    "env.sl" "import stdlib.sl
extern char *getenv(const char *name)
word e \"HOME\" getenv drop end immediate compile-only
word main e 0 end
" write-scratch 2drop
    "pr.sl" "import stdlib.sl\nword hello \"hi\" puts end immediate compile-only\nword main hello 0 end\n"
    write-scratch 2drop
    # a file compile-time code opens is an input
    "" "fo.sl" cached? +flag "fo.sl" cached? +flag "01" assert-str=
    "data.txt" "changed for " "l2s" str_cat "\n" str_cat write-scratch 2drop
    "" "fo.sl" cached? +flag "fo.sl" cached? +flag "01" assert-str=
    # the environment and output make a build uncacheable
    "" "env.sl" cached? +flag "env.sl" cached? +flag "00" assert-str=
    "" "pr.sl" cached? +flag "pr.sl" cached? +flag "00" assert-str=
end

test-each "a body read later has its definition's rules, hooks and packs"
    ( "" ) ( "-O0" ) ( "-O2" ) ( "-O3" ) ( "--debug" ) ( "--check-rstack" ) ( "--check-dstack --stack-guard" )
    ( "--check-memory" ) ( "--check-overflow" ) ( "-O3 --check-rstack --check-overflow" )
    ( "--profile" ) ( "--heap-profile" ) ( "--coverage" ) ( "--annotate-asm" ) ( "--no-dce" ) ( "--script" )
    let f fn in
        # (what a plain build of it prints is in its .expected)
        "tests/ct/ct_rules_of_definition.sl" root-path " --no-cache -o rules " str_cat f fn str_cat comp
        rc 0 assert=
        f fn "--script" streq if out else "rules" exe-out end
        "tests/ct/ct_rules_of_definition.expected" root-path file_read 0 assert= assert-str=
    end
end

test "a word called by address from compile-time asm returns a string"
    "ret.sl" "import stdlib.sl
[* | f:any:rdi] -> [*]
:asm call-at {
    call rdi
} ;
word lit 7 \"a text of the word\" end compile-only
word go &lit call-at puts puti cr end compile-only
compile-time go
word main 0 end
" write-scratch 2drop
    "ret.sl --no-cache -o ret" comp
    rc 0 assert=
    out "a text of the word\n7\n" assert-contains
end

test "a string of compile-time code in a str local, a str field and a str result"
    "strs.sl" "import stdlib.sl
import str.sl
import hma.sl
struct Named
    field n
    field name str
end
[* | n:int] -> [* | s:str]
word pick 1 == if \"one\" else \"many\" end end
[*, a:str | b:str] -> [*]
word show let a:str b:str in a puts b puts end end
word go
    \"left\" 7 \"right\" let a:str n b:str in a b show n puti cr \"new\" a! a.len puti cr a puts end
    1 pick 2 pick show
    Named.size halloc as Named let r:Named in 3 r.n! \"field\" r.name! r.name@ puts r.n@ puti cr r hfree end
end compile-only
compile-time go
word main 0 end
" write-scratch 2drop
    "strs.sl --no-cache -o strs" comp
    rc 0 assert=
    out "left\nright\n7\n3\nnew\none\nmany\nfield\n3\n" assert-contains
end
