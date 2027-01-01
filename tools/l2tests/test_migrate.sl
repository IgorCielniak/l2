# The migration tool (tools/migrate/main.sl, build/l2migrate; built by
# selfhost/l2s): its rule elif on fixtures written to the test's scratch
# directory, each migrated once (--write) and compared with the text
# expected: else-if chains over lines, with blocks in their conditions,
# nested, in a macro's quotation; an if on the line after an else, and a
# chain on one line followed by an end for each block (nested blocks,
# unchanged); too few ends (ends written out, listed in a file that fails
# to compile); comments and strings untouched (an else-if in a string
# listed); --check's listing and exit status, --diff, a file with nothing
# to change, pre-collected reports (--report, --report-cwd), what the tool
# cannot decide (an else no report covers, reports that disagree or name
# no token) listed; a relative --l2s, and one that writes no reports.
# The rule gvars: a global's stores and increments as NAME! and NAME+!
# (the program printing the same), and what it leaves.
# The rule qret: `dup 0 < if ret end` as `?ret` where it is the same.
# The reports of the parsers' decisions come from L2MIGRATE_L2S (an l2s in
# its tree, from before the layout rule for else-if chains was removed),
# else selfhost/l2s, else the seed (selfhost/seed/l2s) when only it writes
# them.  Skipped without selfhost/l2s, or when no reporter writes reports.
#
#   tools/l2tests/run.sh tools/l2tests/test_migrate.sl
#   L2MIGRATE_L2S=/path/to/older/l2s tools/l2tests/run.sh tools/l2tests/test_migrate.sl

import ./support.sl

global g_tool       # the tool built by before-all (a path), or 0
global g_tool_n
global g_fail       # why its build failed, or 0
global g_fail_n
global g_norep      # 1 when the reporter writes no reports
global g_seedrep    # 1 when the reporter is the seed (selfhost/l2s writes none)

# selfhost/l2s (absolute).
[*] -> [*, addr:ptr | len:int]
word l2s-path "selfhost/l2s" root-path end

# The compiler that reports its parsers' decisions to the tool:
# L2MIGRATE_L2S (a relative path from the root), else selfhost/l2s (the
# seed, selfhost/seed/l2s, when only that writes reports); absolute.
[*] -> [*, addr:ptr | len:int]
word reporter
    "L2MIGRATE_L2S" getenv over 0 != and if root-path ret end
    2drop g_seedrep @ if "selfhost/seed/l2s" root-path else l2s-path end
end

# g_norep set when the reporter, compiling a file with an else, writes
# no report (an l2s without --chain-report).
[*] -> [*]
word check-reporter
    "probe.sl" "word main 1 if 0 else 0 end end\n" write-scratch 2drop
    scratch reporter _sup_command "probe.sl" cmd_arg "--check" cmd_arg "--no-cache" cmd_arg
    "--chain-report=probe.rep" cmd_arg run
    code 0 != if 1 g_norep! ret end
    "probe.rep" read-scratch
    let a n in a n "else\t" starts_with? not if 1 g_norep! end a n str_free end
end

# tools/migrate/main.sl built by selfhost/l2s, once (before-all: in the runner,
# its scratch directory the tests' processes inherit).
[*] -> [*]
word build-tool
    l2s-path exists? not if ret end
    "l2migrate" scratch-path g_tool_n! g_tool!
    root l2s-path _sup_command "tools/migrate/main.sl" root-path cmd_arg "--no-cache" cmd_arg
    "--temp-dir" cmd_arg "l2migrate-build" scratch-path cmd_arg "-o" cmd_arg g_tool @ g_tool_n @ cmd_arg
    300000 cmd_timeout run
    code 0 != if err str_copy g_fail_n! g_fail! ret end
    reporter exists? if check-reporter end
    # (selfhost/l2s without --chain-report: the seed, while it has it)
    g_norep @ "L2MIGRATE_L2S" env-set? not and if
        1 g_seedrep! 0 g_norep!
        reporter exists? if check-reporter else 1 g_norep! end
    end
end

# Goes on when the tool was built and the reporter writes reports;
# skipped without selfhost/l2s, without the reporter or when it writes
# none.
[*] -> [*]
word need-tool
    l2s-path "the compiler the tool is built by" require
    g_tool @ 0 == if "the tool was not built (its before-all did not run)" fail-test end
    g_fail @ if "building tools/migrate/main.sl failed:\n" g_fail @ g_fail_n @ str_cat fail-test end
    reporter "the compiler that reports its parsers' decisions (L2MIGRATE_L2S)" require
    g_norep @ if
        reporter " has no --chain-report (L2MIGRATE_L2S names an l2s from before the layout rule for else-if chains was removed)" str_cat
        skip-test
    end
end

# The tool run in DIR with --l2s the reporter and the arguments (split at
# spaces): code, out and err give what it did.
[*, dir:ptr, dir_len:int, args:ptr | args_len:int] -> [*]
word migrate-in
    let d dn a an in
        need-tool
        d dn g_tool @ g_tool_n @ _sup_command "--l2s" cmd_arg reporter cmd_arg
        a an args 300000 cmd_timeout run
    end
end

# migrate-in the scratch directory.
[*, args:ptr | args_len:int] -> [*]
word migrate scratch 2swap migrate-in end

# The fixture written to the scratch directory as NAME and migrated once
# (--write): its text then.
[*, name:ptr, name_len:int, text:ptr | text_len:int] -> [*, addr:ptr | len:int]
word migrated
    let na nn t tn in
        na nn t tn write-scratch 2drop
        "--rule elif --write " na nn str_cat migrate
        na nn read-scratch
    end
end

# ---------------------------------------------------------------------------
#  The fixtures
# ---------------------------------------------------------------------------

# An else-if chain over lines.
[*] -> [*, addr:ptr | len:int]
word chain
    "import stdlib.sl

[* | n:int] -> [* | m:any]
word classify
    dup 0 < if drop 1
    else dup 0 == if drop 2
    else dup 10 < if drop 3
    else drop 4
    end
end

word main -5 classify puti cr 0 end
"
end

# chain migrated.
[*] -> [*, addr:ptr | len:int]
word chain-elif
    "import stdlib.sl

[* | n:int] -> [* | m:any]
word classify
    dup 0 < if drop 1
    elif dup 0 == if drop 2
    elif dup 10 < if drop 3
    else drop 4
    end
end

word main -5 classify puti cr 0 end
"
end

# A chain whose conditions hold a loop and a with block.
[*] -> [*, addr:ptr | len:int]
word blocks
    "import stdlib.sl

[* | n:int] -> [* | m:any]
word f
    dup 0 < if drop 1
    else 0 over for 1 + end 5 > if drop 2
    else dup with x in x @ 3 * end 30 > if drop 3
    else drop 4
    end
end

word main 7 f puti cr 0 end
"
end

[*] -> [*, addr:ptr | len:int]
word blocks-elif
    "import stdlib.sl

[* | n:int] -> [* | m:any]
word f
    dup 0 < if drop 1
    elif 0 over for 1 + end 5 > if drop 2
    elif dup with x in x @ 3 * end 30 > if drop 3
    else drop 4
    end
end

word main 7 f puti cr 0 end
"
end

# Chains in a chain's branches.
[*] -> [*, addr:ptr | len:int]
word nested
    "import stdlib.sl

[*, a:any | b:any] -> [* | n:int]
word pick
    with a b in
        a @ 0 < if
            b @ 0 < if 1
            else b @ 0 == if 2
            else 3
            end
        else a @ 0 == if
            b @ 0 < if 4 else b @ 0 == if 5 else 6 end
        else 7
        end
    end
end

word main 0 0 pick puti cr 0 end
"
end

[*] -> [*, addr:ptr | len:int]
word nested-elif
    "import stdlib.sl

[*, a:any | b:any] -> [* | n:int]
word pick
    with a b in
        a @ 0 < if
            b @ 0 < if 1
            elif b @ 0 == if 2
            else 3
            end
        elif a @ 0 == if
            b @ 0 < if 4 elif b @ 0 == if 5 else 6 end
        else 7
        end
    end
end

word main 0 0 pick puti cr 0 end
"
end

# An if on the line after an else, and a chain on one line followed by an
# end for each block: nested blocks either way, nothing to change.
[*] -> [*, addr:ptr | len:int]
word nests
    "import stdlib.sl

[* | n:int] -> [* | m:any]
word f
    dup 0 < if drop 1
    else
        dup 0 == if drop 2 else drop 3 end
    end
end

[* | n:int] -> [* | m:any]
word g
    dup 0 > if drop 1 else dup 0 == if drop 2 else drop 3 end 10 + end
end

word main 0 f puti cr 0 g puti cr 0 end
"
end

# Ends that close blocks besides their own: an if's and a with's, a
# chain's after a nested if's, a macro's two ifs.
[*] -> [*, addr:ptr | len:int]
word few
    "import stdlib.sl

[* | n:int] -> [* | m:any]
word first3
    0 10 for
        dup with i in i @ 3 == if break end
        1 +
    end
    nip
end

[* | v:any] -> [* | n:int]
word utf8-len
    with v in
        v @ 0x80 < if 1 else v @ 0x800 < if 2 else
        v @ 0x10000 < if 3 else 4 end
        1 -
    end
end

macro twice-if ( )
  1 if 1 if `7` emit end
;

word main 0 first3 puti cr 0x900 utf8-len puti cr twice-if puti cr 0 end
"
end

[*] -> [*, addr:ptr | len:int]
word few-ends
    "import stdlib.sl

[* | n:int] -> [* | m:any]
word first3
    0 10 for
        dup with i in i @ 3 == if break end end
        1 +
    end
    nip
end

[* | v:any] -> [* | n:int]
word utf8-len
    with v in
        v @ 0x80 < if 1 elif v @ 0x800 < if 2 else
        v @ 0x10000 < if 3 else 4 end end
        1 -
    end
end

macro twice-if ( )
  1 if 1 if `7` emit end end
;

word main 0 first3 puti cr 0x900 utf8-len puti cr twice-if puti cr 0 end
"
end

# A with in a with, an if with no end in the inner one: the inner with's
# scan closes the if at the end the outer one gave it, so each with takes
# one of the ends and the definition is left without one.
[*] -> [*, addr:ptr | len:int]
word broken
    "import stdlib.sl
word main
    1 with l in
        2 with d in
            d @ drop
        if
        l @ drop
    end
    0
end
"
end

# A chain in the quotation a macro emits.
[*] -> [*, addr:ptr | len:int]
word quoted
    "import stdlib.sl

macro choose ( )
  `dup 0 == if drop 10 else dup 1 == if drop 20 else drop 30 end` emit
;

[* | n:int] -> [* | m:any]
word f choose end

word main 1 f puti cr 0 end
"
end

[*] -> [*, addr:ptr | len:int]
word quoted-elif
    "import stdlib.sl

macro choose ( )
  `dup 0 == if drop 10 elif dup 1 == if drop 20 else drop 30 end` emit
;

[* | n:int] -> [* | m:any]
word f choose end

word main 1 f puti cr 0 end
"
end

# A chain, and else ... if in a comment and in strings (an L2 program in
# one).
[*] -> [*, addr:ptr | len:int]
word texts
    "import stdlib.sl

# else 1 if 2: a comment
[* | n:int] -> [* | m:any]
word f
    \"a else b if c\" drop drop   # else x if: a comment
    \"word g\\n  1 if 2 else 3 if 4 end\\nend\" drop drop
    dup 0 < if drop 1
    else dup 0 == if drop 2
    else drop 3
    end
end

word main 0 f puti cr 0 end
"
end

[*] -> [*, addr:ptr | len:int]
word texts-elif
    "import stdlib.sl

# else 1 if 2: a comment
[* | n:int] -> [* | m:any]
word f
    \"a else b if c\" drop drop   # else x if: a comment
    \"word g\\n  1 if 2 else 3 if 4 end\\nend\" drop drop
    dup 0 < if drop 1
    elif dup 0 == if drop 2
    else drop 3
    end
end

word main 0 f puti cr 0 end
"
end

# A chain in an ifdef's branch the compile leaves out: no report covers it.
[*] -> [*, addr:ptr | len:int]
word unread
    "import stdlib.sl

ifdef MIGRATE_TEST_NOT_DEFINED
[* | n:int] -> [* | m:any]
word g
    dup 0 < if drop 1
    else dup 0 == if drop 2
    else drop 3
    end
end
endif

word main 0 end
"
end

# A chain after a private name (l2s puts a prefix before the name in the
# text it reads).  The name is put in from parts: l2s, reading this file,
# renames a private name a line of a string over lines defines.
[*] -> [*, addr:ptr | len:int]
word hidden
    "import stdlib.sl

[* | n:int] -> [* | m:any]
word NAME 2 * end

[* | n:int] -> [* | m:any]
word f
    dup 0 < if drop 1
    else dup 0 == if NAME
    else drop 3
    end
end

word main 0 f puti cr 0 end
" "NAME" "_" "_twice" str_cat replace
end

# chain's change as --diff prints it (for diff.sl).
[*] -> [*, addr:ptr | len:int]
word chain-diff
    "--- diff.sl
+++ diff.sl
@@ -3,8 +3,8 @@
 [* | n:int] -> [* | m:any]
 word classify
     dup 0 < if drop 1
-    else dup 0 == if drop 2
-    else dup 10 < if drop 3
+    elif dup 0 == if drop 2
+    elif dup 10 < if drop 3
     else drop 4
     end
 end
"
end

# Where the nth (from 0) needle starts in the text.
[*, text:ptr, text_len:int, needle:ptr, needle_len:int | nth:int] -> [* | offset:int]
word offset-of
    let t tn nd nn k in
        -1
        k 1 + for t tn nd nn 4 pick 1 + index_of_from nip end
    end
end

# ---------------------------------------------------------------------------
#  The tests
# ---------------------------------------------------------------------------

suite "elif"

before-all build-tool end

test "an else-if chain over lines becomes elif"
    "chain.sl" chain migrated chain-elif assert-str=
    code 0 assert=
    out "rewrote chain.sl (2 edits)" assert-contains
end

test "blocks in a chain's conditions"
    "blocks.sl" blocks migrated blocks-elif assert-str=
    code 0 assert=
end

test "nested chains"
    "nested.sl" nested migrated nested-elif assert-str=
    code 0 assert=
end

test "nested blocks stay as they are"
    "nests.sl" nests migrated nests assert-str=
    code 0 assert=
    out "nothing to change in 1 file" assert-contains
end

test "too few ends: the ends written out"
    "few.sl" few migrated few-ends assert-str=
    code 0 assert=
    out "elif: end -> end end: 3" assert-contains
end

test "an end closing blocks besides its own in a file that fails to compile: listed"
    "broken.sl" broken write-scratch 2drop
    "--rule elif --write broken.sl" migrate
    "broken.sl" read-scratch broken assert-str=
    code 2 assert=
    out "broken.sl:8:5: elif: undecided: an end that closed blocks besides its own, in a file whose compile fails: not rewritten" assert-contains
end

test "a chain in a macro's quotation"
    "quoted.sl" quoted migrated quoted-elif assert-str=
    code 0 assert=
end

test "a chain after a private name"
    "hidden.sl" hidden migrated
    hidden "else dup 0 ==" "elif dup 0 ==" replace assert-str=
    code 0 assert=
end

test "comments and strings untouched, an else-if in a string listed"
    "texts.sl" texts migrated texts-elif assert-str=
    code 2 assert=
    out "texts.sl:6:8: elif: undecided: a line of this string literal's text reads as an else-if chain" assert-contains
    out "texts.sl:7:23: elif: undecided: a line of this string literal's text reads as an else-if chain" assert-contains
    # (the comments' else and if are not listed)
    out "texts.sl:3:" assert-not-contains
    out "2 undecided, in 1 file" assert-contains
end

test "--check lists the changes and exits 1"
    "check.sl" chain write-scratch 2drop
    "--check check.sl" migrate
    code 1 assert=
    out "check.sl:6:5: elif: else -> elif\ncheck.sl:7:5: elif: else -> elif\n" assert-starts-with
    out "would rewrite 1 of 1 file (2 edits)" assert-contains
    "check.sl" read-scratch chain assert-str=
end

test "--check is the default"
    "default.sl" chain write-scratch 2drop
    "default.sl" migrate
    code 1 assert=
    out "default.sl:6:5: elif: else -> elif" assert-contains
    "default.sl" read-scratch chain assert-str=
end

test "--diff prints a unified diff"
    "diff.sl" chain write-scratch 2drop
    "--diff diff.sl" migrate
    code 1 assert=
    out chain-diff assert-str=
    err "would rewrite 1 of 1 file (2 edits)" assert-contains
    "diff.sl" read-scratch chain assert-str=
end

test "a file with nothing to change"
    "plain.sl" "import stdlib.sl\n\nword main 1 if 2 else 3 end puti cr 0 end\n" migrated
    "import stdlib.sl\n\nword main 1 if 2 else 3 end puti cr 0 end\n" assert-str=
    code 0 assert=
    out "l2 migrate: nothing to change in 1 file\n" assert-str=
end

test "a directory: its .sl files"
    "dir" scratch-path mkdir_p ignore
    "dir/a.sl" chain write-scratch 2drop
    "dir/b.txt" chain write-scratch 2drop
    "--rule elif --write dir" migrate
    code 0 assert=
    "dir/a.sl" read-scratch chain-elif assert-str=
    "dir/b.txt" read-scratch chain assert-str=
end

test "pre-collected reports"
    "rep.sl" chain write-scratch 2drop
    need-tool
    scratch reporter _sup_command "rep.sl" cmd_arg "--check" cmd_arg "--chain-report=rep.txt" cmd_arg run
    code 0 assert=
    # (from the root, the report's paths relative to the scratch directory;
    # a compiler that does not exist: the report is used, nothing compiled)
    root "--report-cwd " scratch str_cat " --report " str_cat "rep.txt" scratch-path str_cat
    " --l2s /nonexistent/l2s --write " str_cat "rep.sl" scratch-path str_cat migrate-in
    code 0 assert=
    "rep.sl" read-scratch chain-elif assert-str=
end

test "a relative --l2s is taken from the working directory (each file is compiled in its root)"
    need-tool
    64 strbuf_new "#!/bin/sh\nexec " strbuf_append reporter strbuf_append " \"$@\"\n" strbuf_append strbuf_detach
    let a n in "rl2s" a n write-scratch 493 chmod ignore a n str_free end
    "rel.sl" chain write-scratch 2drop
    scratch g_tool @ g_tool_n @ _sup_command "--l2s" cmd_arg "./rl2s" cmd_arg "--write" cmd_arg
    "rel.sl" cmd_arg 300000 cmd_timeout run
    code 0 assert=
    "rel.sl" read-scratch chain-elif assert-str=
end

test "a compiler that writes no reports: an error, nothing compiled"
    need-tool
    "nol2s" "#!/bin/sh\necho 'l2s: unknown option' >&2\nexit 1\n" write-scratch 493 chmod ignore
    "norep.sl" chain write-scratch 2drop
    scratch g_tool @ g_tool_n @ _sup_command "--l2s" cmd_arg "nol2s" scratch-path cmd_arg "--write" cmd_arg
    "norep.sl" cmd_arg 300000 cmd_timeout run
    code 3 assert=
    err "writes no reports: the rule elif needs an l2s that reads else-if chains by layout" assert-contains
    "norep.sl" read-scratch chain assert-str=
end

test "an else no report covers is listed"
    "unread.sl" unread migrated unread assert-str=
    code 2 assert=
    out "unread.sl:7:5: elif: undecided: no report covers this else (no report names this file); an if follows it on its line\n" assert-contains
    out "unread.sl:8:5: elif: undecided: no report covers this else (no report names this file)\n" assert-contains
end

test "reports that disagree, or name no token, are listed"
    "conf.sl" chain write-scratch 2drop
    chain "else" 0 offset-of chain "else" 1 offset-of
    let e1 e2 in
        64 strbuf_new "else\tconf.sl\t" strbuf_append e1 strbuf_append_int "\t1\n" strbuf_append strbuf_detach
        let ra rn in "r1.txt" ra rn write-scratch 2drop ra rn str_free end
        64 strbuf_new "else\tconf.sl\t" strbuf_append e1 strbuf_append_int "\t0\n" strbuf_append
        "else\tconf.sl\t" strbuf_append e2 strbuf_append_int "\t0\n" strbuf_append
        "ends\tconf.sl\t3\t1\nelse\t?\t-1\t1\n" strbuf_append strbuf_detach
        let ra rn in "r2.txt" ra rn write-scratch 2drop ra rn str_free end
    end
    "--report r1.txt --report r2.txt --write conf.sl" migrate
    code 2 assert=
    "conf.sl" read-scratch chain assert-str=
    out "conf.sl:6:5: elif: undecided: conflicting reports" assert-contains
    out "conf.sl:1:4: elif: undecided: a report names an end here, but no end of the code starts here" assert-contains
    out "conf.sl:7:5:" assert-not-contains
    out "conf.sl:8:5: elif: undecided: no report covers this else\n" assert-contains
end

test "an unknown rule is an error"
    "rule.sl" chain write-scratch 2drop
    "--rule nope rule.sl" migrate
    code 3 assert=
    err "l2 migrate: no rule nope" assert-contains
    "rule.sl" read-scratch chain assert-str=
end

suite "gvars"

# The tool run in DIR with the arguments (split at spaces), the rule gvars
# needing no reports.
[*, dir:ptr, dir_len:int, args:ptr | args_len:int] -> [*]
word gv-tool-in
    let d dn a an in
        l2s-path "the compiler the tool is built by" require
        g_tool @ 0 == if "the tool was not built (its before-all did not run)" fail-test end
        g_fail @ if "building tools/migrate/main.sl failed:\n" g_fail @ g_fail_n @ str_cat fail-test end
        d dn g_tool @ g_tool_n @ _sup_command a an args 300000 cmd_timeout run
    end
end

# The fixture written as NAME and migrated by the rule gvars (--write):
# its text then.
[*, name:ptr, name_len:int, text:ptr | text_len:int] -> [*, addr:ptr | len:int]
word gv-migrated
    let na nn t tn in
        na nn t tn write-scratch 2drop
        scratch "--rule gvars --write " na nn str_cat gv-tool-in
        na nn read-scratch
    end
end

# The program NAME of the scratch directory built by selfhost/l2s and run:
# what it printed (a new string).
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word gv-output
    let na nn in
        scratch l2s-path _sup_command na nn cmd_arg "--no-cache" cmd_arg
        "--temp-dir" cmd_arg na nn ".t" str_cat cmd_arg "-o" cmd_arg na nn ".bin" str_cat cmd_arg
        300000 cmd_timeout run
        code 0 != if "building " na nn str_cat " failed:\n" str_cat err str_cat fail-test end
        scratch na nn ".bin" str_cat scratch-path _sup_command 60000 cmd_timeout run
        out str_copy
    end
end

# A program storing to its globals every way the rule rewrites.
[*] -> [*, addr:ptr | len:int]
word gv-text
"import stdlib.sl
import lang/gvars.sl

global count
global total
sized_global buf 64

word bump
    count count @ 1 + !
    total total @ 5 - !
    count @ 2 + count swap !
    7 total swap !
    buf 'a' !
    total count @ 3 * 0x10 + !
    count count @ -2 - !
end

word main bump count @ puti cr total @ puti cr buf @ puti cr 0 end
"
end

# gv-text as the rule writes it.
[*] -> [*, addr:ptr | len:int]
word gv-text-new
"import stdlib.sl
import lang/gvars.sl

global count
global total
sized_global buf 64

word bump
    1 count+!
    -5 total+!
    2 count+!
    7 total!
    'a' buf!
    count @ 3 * 0x10 + total!
    2 count+!
end

word main bump count @ puti cr total @ puti cr buf @ puti cr 0 end
"
end

test "a global's stores and increments become NAME! and NAME+!, the program the same"
    "gv.sl" gv-text gv-migrated gv-text-new assert-str=
    code 0 assert=
    out "gvars: NAME swap ! -> NAME!: 1" assert-contains
    out "gvars: NAME NAME @ N + ! -> N NAME+!: 3" assert-contains
    "gv0.sl" gv-text write-scratch 2drop
    "gv0.sl" gv-output "gv.sl" gv-output assert-str=
end

test "what the rule leaves: a local or parameter of the name, a macro's body, a comment, code taking from below, a word of its own"
    "import stdlib.sl
import lang/gvars.sl

global a
global b
global c
global d

word f
    3 with a in a @ drop end
    a 1 !
    b # the value
    swap !
    c dup 2 ! drop
    d 4 !
end

macro m (x) b 9 ! ;

word d! drop end
"
    let t tn in
        "keep.sl" t tn gv-migrated t tn assert-str=
        code 0 assert=
    end
    "import stdlib.sl\nimport lang/gvars.sl\nglobal a\nword swap 1 end\nword f a swap ! end\n"
    let t tn in
        "swap.sl" t tn gv-migrated t tn assert-str=
    end
end

suite "defer"

test "defer.sl's funcs become words with defer blocks"
    "import stdlib.sl\nimport defer.sl\n\nword bye \"bye\" puts end\nfunc f\n    &bye defer\n    \"f\" puts\nfend\nword main f 0 end\n"
    let t tn in
        "df.sl" t tn write-scratch 2drop
        scratch "--rule defer --write df.sl" gv-tool-in
        code 0 assert=
        "df.sl" read-scratch
        "import stdlib.sl\n\nword bye \"bye\" puts end\nword f\n    defer bye end\n    \"f\" puts\nend\nword main f 0 end\n" assert-str=
        "df.sl" gv-output "f\nbye\n" assert-str=
    end
    # (frames by hand: left, listed)
    "import stdlib.sl\nimport defer.sl\nword g defer_frame &g defer run_defers end\n"
    let t tn in
        "df2.sl" t tn write-scratch 2drop
        scratch "--rule defer --write df2.sl" gv-tool-in
        out "frames by hand" assert-contains
        "df2.sl" read-scratch t tn assert-str=
    end
end

suite "else-if"

const ELSE_IF_OLD "import stdlib.sl
import lang/short_circuit.sl
[*, a:int | b:int] -> [* | n:int]
word pick let a b in
    a 1 == if 1 else a and-if b end if 2 else 3 end end
    a 2 == if 1
    else b 2 == if 2
    else b a == if 3 else 4 end
    end
    end +
    a if 1 elif b if 2 else a not if 3 else 4 end end +
    a if 1 else b if 2 else 3 end 3 + end +
    a if 1 else b if 0 else 1 end if 2 else 3 end end +
    a if 1 else
        b if 2 else 3 end
    end +
end end
word main 3 for i in 3 for j in i j pick puti end end cr 0 end
"

test "else A if B end end becomes elif"
    "ei.sl" ELSE_IF_OLD write-scratch 2drop "ei0.sl" ELSE_IF_OLD write-scratch 2drop
    scratch "--rule else-if --write ei.sl" gv-tool-in
    code 0 assert=
    "ei.sl" read-scratch "    a 1 == if 1 elif a and-if b end if 2 else 3 end
    a 2 == if 1
    elif b 2 == if 2
    elif b a == if 3 else 4 end
    +
    a if 1 elif b if 2 elif a not if 3 else 4 end +
    a if 1 else b if 2 else 3 end 3 + end +
    a if 1 else b if 0 else 1 end if 2 else 3 end end +
    a if 1 else
        b if 2 else 3 end
    end +
" assert-contains
    "ei0.sl" gv-output "ei.sl" gv-output assert-str=
end

suite "short"

test "the import goes where every program has it, not into an ifdef"
    "si.sl" "import stdlib.sl
ifdef NOT_THERE
import str.sl
endif

word a let n in n 0 > if n 5 != else 0 end if 1 else 2 end end end
word main 3 let c in c 1 == c 3 == or puti end 3 a puti cr 0 end
" write-scratch 2drop
    scratch "--l2s " l2s-path str_cat " --rule short --rule is --write si.sl" str_cat gv-tool-in
    code 0 assert=
    "si.sl" read-scratch "import stdlib.sl\nimport lang/short_circuit.sl\nimport lang/is.sl\nifdef NOT_THERE\n" assert-contains
    "si.sl" gv-output "11\n" assert-str=
end

const SHORT_OLD "# conditions
import stdlib.sl

[* | int] -> [* | is:bool]
word three? 3 == end
[* | int] -> [* | is:bool]
word odd 1 band end

word a let s n in n 0 > if s u8@ '#' == else 0 end if 1 else 2 end end end
word b let n in
    n 0 > if
        # why
        n odd
    else 0 end
end end
word c let n in n 5 == if 1 else n three? end end end
word d let n in n if n 1 - else 0 end if 7 else 8 end end end
word e let n in while n 0 > if n 5 != else 0 end do n 1 - n! end n end end
word f let n in n 1 > if n 9 < else 0 end if n three? not else 0 end end end
word g let n in n if n 7 < if n odd else 0 end else 0 end end end
word h let n in let m in m if m 1 > else 0 end end 0 == end end
# values, a chain, and one with a comment
word o let n in n if n 1 - else 0 end end end
word p let n in n if 1 else 0 end end end
word q let n in n 0 == if 1 elif n 3 > if n odd else 0 end end end
word r let n in n if n 5 > else 0 # no
    end end end
word s \"n if n 1 > else 0 end\" end
word all let n in
    \"#x\" drop n a puti n b puti n c puti n d puti n e puti n f puti n g puti
    n n h puti n o puti n p puti n q puti n r puti s nip puti cr
end end
word main 0 all 1 all 3 all 5 all 7 all 0 end
"

test "conditions become and-if and or-if, values stay ifs, the program the same"
    "sh.sl" SHORT_OLD write-scratch 2drop "sh0.sl" SHORT_OLD write-scratch 2drop
    scratch "--rule short --write -v sh.sl" gv-tool-in
    code 2 assert=
    out "short: A if B else 0 end -> A and-if B end: 9" assert-contains
    out "short: A if 1 else B end -> A or-if B end: 1" assert-contains
    out "sh.sl:23:19: short: undecided: a value" assert-contains
    out "sh.sl:26:19: short: undecided: a comment beside its `else 0 end`" assert-contains
    "sh.sl" read-scratch let t tn in
        t tn "import stdlib.sl\nimport lang/short_circuit.sl\n\n[* | int] -> [* | is:bool]\nword three?" assert-contains
        t tn "in n 0 > and-if s u8@ '#' == end if 1 else 2 end end end" assert-contains
        t tn "    n 0 > and-if\n        # why\n        n odd\n    end\nend end" assert-contains
        t tn "word c let n in n 5 == or-if n three? end end end" assert-contains
        t tn "word d let n in n and-if n 1 - end if 7" assert-contains
        t tn "while n 0 > and-if n 5 != end do" assert-contains
        t tn "n 1 > and-if n 9 < end and-if n three? not end end end" assert-contains
        t tn "n and-if n 7 < and-if n odd end end end end" assert-contains
        t tn "let m in m and-if m 1 > end end 0 == end end" assert-contains
        # (from the values on, all as it was)
        t tn "# values" index_of t tn rot let a n at in a at + n at - end
        SHORT_OLD "# values" index_of SHORT_OLD rot let a n at in a at + n at - end assert-str=
    end
    "sh0.sl" gv-output "sh.sl" gv-output assert-str=
    # (once more: nothing left to do)
    scratch "--rule short --check sh.sl" gv-tool-in
    code 0 assert=
end

test "and-if: files that define if or end are left, one that has the import gets no second"
    "import stdlib.sl\nimport core/control.sl\nword f let n in n if n 5 > else 0 end end end\n" let t tn in
        "sh1.sl" t tn write-scratch 2drop
        scratch "--rule short --write sh1.sl" gv-tool-in
        "sh1.sl" read-scratch t tn assert-str=
    end
    # (a program without the stdlib)
    "[* | a] -> [*, a | a]\n:asm dup { mov rax, [r12] } ;\nword f dup if dup else 0 end if 1 end end\n" let t tn in
        "sh3.sl" t tn write-scratch 2drop
        scratch "--rule short --write sh3.sl" gv-tool-in
        "sh3.sl" read-scratch t tn assert-str=
    end
    "sh2.sl" "import lang/short_circuit.sl\nimport stdlib.sl\nword f let n in n if n 5 > else 0 end end end\n" write-scratch 2drop
    scratch "--rule short --write sh2.sl" gv-tool-in
    "sh2.sl" read-scratch "import lang/short_circuit.sl\nimport stdlib.sl\nword f let n in n and-if n 5 > end end end\n" assert-str=
end

suite "bytes"

# The fixture written to the scratch directory as NAME, the rule bytes run
# on it (--write): its text then.
[*, name:ptr, name_len:int, text:ptr | text_len:int] -> [*, addr:ptr | len:int]
word bytes-migrated
    let na nn t tn in
        na nn t tn write-scratch 2drop
        scratch "--rule bytes --write " na nn str_cat gv-tool-in
        na nn read-scratch
    end
end

# (each line is a definition: before and after)
test-each "c@ and c! by what they are where they stand"
    ( "the bytes" "word f let p in p c@ 1 + p swap c! end end" "word f let p in p u8@ 1 + p swap u8! end end" )
    ( "a let name c is set by c!, c@ is the byte" "word f let p c in p c@ c! c p c@ + end end" "word f let p c in p u8@ c! c p u8@ + end end" )
    ( "with a kind" "word f let c:int in 5 c! c end 5 c! end" "word f let c:int in 5 c! c end 5 u8! end" )
    ( "after its block it is the byte again" "word f let c in c if 1 c! end end 5 c! end" "word f let c in c if 1 c! end end 5 u8! end" )
    ( "in a chain's condition" "word f let c in c 1 == if 2 c! elif c if 1 else 0 end if 3 c! end end 5 c! end" "word f let c in c 1 == if 2 c! elif c if 1 else 0 end if 3 c! end end 5 u8! end" )
    ( "a with name has no c!" "word f with c in c @ 5 c! end end" "word f with c in c @ 5 u8! end end" )
    ( "a with name in a let block" "word f let c in 1 with c in c @ 5 c! end 6 c! end end" "word f let c in 1 with c in c @ 5 u8! end 6 c! end end" )
    ( "a loop's index has none" "word f 3 for c in c 5 c! end end" "word f 3 for c in c 5 u8! end end" )
    ( "a loop's index in a let block" "word f let c in 3 for c in 5 c! end end end" "word f let c in 3 for c in 5 c! end end end" )
    ( "a library's block" "word f 1 sq-each a:str c:int in 5 c! end 5 c! end" "word f 1 sq-each a:str c:int in 5 c! end 5 u8! end" )
    ( "a pattern's name" "word f match [Circle c] => 5 c! [Square d] => d 5 c! end end" "word f match [Circle c] => 5 c! [Square d] => d 5 u8! end end" )
    ( "a quotation sees no local" "word f let c in q( 5 c! ) q( c | c @ 5 c! ) 5 c! end end" "word f let c in q( 5 u8! ) q( c | c @ 5 u8! ) 5 c! end end" )
    ( "a template" "word f let c in `dup c@ swap c!` emit 5 c! end end" "word f let c in `dup u8@ swap u8!` emit 5 c! end end" )
    ( "addresses" "word f let c in &c@ &c! end end" "word f let c in &u8@ &u8! end end" )
    ( "fields and parts of names" "word f let p in p.c@ p.c! p S.c@ abc@ c@@ $c! end end" "word f let p in p.c@ p.c! p S.c@ abc@ c@@ $c! end end" )
    ( "an :asm body" "[* | p:any:rax] -> [*]\n:asm f { mov al, 1 ; c@ it's c!\n} ;\nword g c@ end" "[* | p:any:rax] -> [*]\n:asm f { mov al, 1 ; c@ it's c!\n} ;\nword g u8@ end" )
    ( "a string with code" "word f \"word g let c in 5 c! end 5 c! end\\nc@\" end" "word f \"word g let c in 5 c! end 5 u8! end\\nu8@\" end" )
    ( "a string whose let names a letter" "word f \"8 alloc let p n in 5 n! p 5 c! end\" end" "word f \"8 alloc let p n in 5 n! p 5 u8! end\" end" )
    ( "a string in a string" "word f \"a \\\"c@\\\"\\nc!\" end" "word f \"a \\\"u8@\\\"\\nu8!\" end" )
    ( "a string with « and »" "word f \"«c@ 1 c!»\" end" "word f \"«u8@ 1 u8!»\" end" )
    ( "comments" "# `c@`, c! and abc@: don't.\nword f c@ end" "# `u8@`, u8! and abc@: don't.\nword f u8@ end" )
    ( "comments stay in their column" "word f\n    c@          # one\n    c@ c@ c@    # two\n    1           # three\nend" "word f\n    u8@         # one\n    u8@ u8@ u8@ # two\n    1           # three\nend" )
    ( "names that are block words elsewhere" "word f let test c in test if 1 c! end end 5 c! end" "word f let test c in test if 1 c! end end 5 u8! end" )
    let what whatn t tn want wantn in
        t tn "\n" str_cat let t tn in
            "b.sl" t tn bytes-migrated want wantn "\n" str_cat assert-str=
            code 0 assert=
            # (a second run changes nothing)
            scratch "--rule bytes --write b.sl" gv-tool-in
            code 0 assert=
            out "l2 migrate: nothing to change in 1 file\n" assert-str=
        end
    end
end

test-each "what the rule bytes leaves"
    ( "a word without a name at the end" "word g end\ninline word" 0 "" )
    ( "a c! of the file's own" ":asm c! { ret } ;\nword f 5 c! \"c!\" drop end\n" 0 "" )
    ( "a c@ of the file's own" "# c@ is this\nword c@ @ 255 band end\nword f c@ end\n" 0 "" )
    ( "a global c" "import lang/gvars.sl\nglobal c\nword f 5 c! end\n" 0 "" )
    ( "a piece of code whose c is named elsewhere" "word f \"c 1 + c!\" end\n" 2 "b.sl:1:15: bytes: undecided: `c!` left as it is: a c is used here that is named elsewhere" )
    ( "stores of locals that are named elsewhere" "word f \"a! b! c!\" end\n" 2 "b.sl:1:15: bytes: undecided: `c!` left as it is: a c is used here that is named elsewhere" )
    ( "blocks that do not add up" "word f let c in 5 c! end\n\nword g 1 end\n" 2 "b.sl:1:19: bytes: undecided: `c!` left as it is: the blocks of this definition do not add up" )
    ( "a comment where c is a local" "word f let c in # see c!\nc end end\n" 2 "b.sl:1:23: bytes: undecided: `c!` in a comment left as it is" )
    let what whatn t tn status said saidn in
        "b.sl" t tn bytes-migrated t tn assert-str=
        code status assert=
        out said saidn assert-contains
    end
end

test "a c! that sets a local where a byte store was meant is said"
    "import stdlib.sl

[*, to:ptr | n:int] -> [*]
word fill
    let to n in
        n for i in
            i 2 % let c in
                to i + 'a' c + c!
            end
        end
    end
end

[* | n:int] -> [* | n:int]
word count let c in c 1 + c! c 1 + c! c 1 + c! c 1 + c! c end end

word main 8 alloc 8 fill 1 count puti cr 0 end
" let t tn in
        "b.sl" t tn write-scratch 2drop
        scratch "--rule bytes --write b.sl --l2s " l2s-path str_cat gv-tool-in
        "b.sl" read-scratch t tn assert-str=
        code 2 assert=
        out "b.sl:8:32: bytes: undecided: `c!` sets the local c here, and the stack adds up only with a byte store" assert-contains
        out "b.sl:15" assert-not-contains
        # (the file it asked with is gone)
        scratch listdir ignore let dl in
            dl dl_len for i in dl i dl_name ".l2migrate-" starts_with? assert-false end
            dl dl_free
        end
    end
end

test "Markdown and other files"
    "m.md" "`c!` writes, c@ reads.\n\n```l2\nword f let c in 5 c! p c@ end 5 c! end   # c@\n```\n\n```c\nl2_eval(\"p c@\");\n```\n" bytes-migrated
    "`u8!` writes, u8@ reads.\n\n```l2\nword f let c in 5 c! p u8@ end 5 u8! end # u8@\n```\n\n```c\nl2_eval(\"p u8@\");\n```\n" assert-str=
    code 0 assert=
    "e.c" "l2_eval(\"word w let c in 1 c! end end p c@ 5 swap c!\"); /* a c@d */\n" bytes-migrated
    "l2_eval(\"word w let c in 1 c! end end p u8@ 5 swap u8!\"); /* a c@d */\n" assert-str=
    # (a directory: its .sl and .md files)
    "d" scratch-path mkdir_p ignore
    "d/a.sl" "word f c@ end\n" write-scratch 2drop
    "d/a.md" "`c@`\n" write-scratch 2drop
    "d/a.c" "\"c@\"\n" write-scratch 2drop
    scratch "--rule bytes d" gv-tool-in
    code 1 assert=
    out "d/a.md:1:2: bytes: c@ -> u8@" assert-contains
    out "d/a.sl:1:8: bytes: c@ -> u8@" assert-contains
    out "d/a.c" assert-not-contains
end

# ---------------------------------------------------------------------------
suite "order"

# The fixture written to the scratch directory as NAME, the rule order run
# on it (--write): its text then.
[*, name:ptr, name_len:int, text:ptr | text_len:int] -> [*, addr:ptr | len:int]
word order-migrated
    let na nn t tn in
        na nn t tn write-scratch 2drop
        scratch "--rule order --write " na nn str_cat gv-tool-in
        na nn read-scratch
    end
end

# The code in a word with some locals and globals.
[*, code:ptr | code_len:int] -> [*, addr:ptr | len:int]
word in-f
    let c cn in
        256 strbuf_new "make Ints Vec(int)\nmake Line Queue(int)\nmake Ages Map(int int)\nglobal g_a\nconst FIVE 5\nenum Color red end\n"
        strbuf_append "word f let a i v in " strbuf_append c cn strbuf_append " end end\n" strbuf_append strbuf_str
    end
end

# (what is between two calls stays: each line is the code before and after)
test-each "the value last, where it is"
    ( "two names" "a v i da_set" "a i v da_set_at" )
    ( "expressions" "a v 1 + i 2 * 1 + arr_set" "a i 2 * 1 + v 1 + arr_set_at" )
    ( "numbers, consts, globals, enum values" "g_a @ FIVE -1 da_set g_a@ Color.red 'c' da_set" "g_a @ -1 FIVE da_set_at g_a@ 'c' Color.red da_set_at" )
    ( "a field of a local" "a.p@ v.x@ i.y@ da_set" "a.p@ i.y@ v.x@ da_set_at" )
    ( "a value of the array itself" "a dup i da_get 1 + i da_set" "a i over i da_get 1 + da_set_at" )
    ( "a swap before the call" "i v a -rot swap da_set" "i v a -rot da_set_at" )
    ( "a swap before the index" "v a swap i 1 + da_set" "v a i 1 + rot da_set_at" )
    ( "a rot after the value" "i a FIVE rot da_set" "i a swap FIVE da_set_at" )
    ( "a value nothing is known of" "a v foo i da_set" "a v foo i swap da_set_at" )
    ( "a value a block gives" "a v if 1 else 2 end i da_set" "a v if 1 else 2 end i swap da_set_at" )
    ( "an index nothing is known of" "a v foo da_set" "a v foo swap da_set_at" )
    ( "a field written with a word's name" "a v.pop i da_set" "a v.pop i swap da_set_at" )
    ( "a call has effects, wherever it stands" "a v i foo da_set a g_a! 1 da_set" "a v i foo swap da_set_at a g_a! 1 swap da_set_at" )
    ( "the address: the index was first" "i a arr_item_ptr @" "a i arr_addr @" )
    ( "simd" "q v i v4f_set q 1.5 1 v2f_set" "q i v v4f_set_lane q 1 1.5 v2f_set_lane" )
    ( "a Vec's" "a v i Ints.set" "a i v Ints.set_at" )
    ( "a Queue's: the index was first" "a i v Line.set a i v dq_set &dq_set" "a i v Line.set_at a i v dq_set_at &dq_set_at" )
    ( "a Map's stays" "a i v Ages.set" "a i v Ages.set" )
    ( "over two lines" "a v\n    i da_set" "a i v\n    da_set_at" )
    ( "a comment in it" "a v # why\n    i da_set" "a v # why\n    i swap da_set_at" )
    ( "a quotation sees no local" "q( a v i da_set )" "q( a v i swap da_set_at )" )
    ( "a name after its block" "5 let w in end a w i da_set" "5 let w in end a w i swap da_set_at" )
    ( "a template" "`$a 1 2 da_set`" "`$a 2 1 da_set_at`" )
    ( "a string with code" "\"word g a 1 2 da_set\\nend\"" "\"word g a 2 1 da_set_at\\nend\"" )
    ( "a string of text" "\"da_set stores\"" "\"da_set_at stores\"" )
    ( "a comment" "a # da_set: `a 1 2 da_set`, not my_da_set or da_set?\n" "a # da_set_at: `a 2 1 da_set_at`, not my_da_set or da_set?\n" )
    ( "a comment stays in its column" "a 1 2 da_set       # one\n" "a 2 1 da_set_at    # one\n" )
    let what whatn t tn want wantn in
        "o.sl" t tn in-f order-migrated want wantn in-f assert-str=
        code 0 assert=
        # (a second run changes nothing)
        scratch "--rule order --write o.sl" gv-tool-in
        code 0 assert=
        out "l2 migrate: nothing to change in 1 file\n" assert-str=
    end
end

test-each "what the rule order leaves"
    ( "a da_set of the file's own" "word da_set 2drop drop end\nword f 1 2 3 da_set end\n" 0 "" )
    ( "an address" "word f &da_set end\n" 2 "o.sl:1:9: order: undecided: `&` of a word whose last two inputs have changed places" )
    ( "a piece of code in a string" "word f \"code here da_set\" end\n" 2 "o.sl:1:19: order: undecided: the last two inputs have changed places: write the call by hand" )
    ( "an enum's value" "enum Part\n    get\n    set\nend\nword f Part.set end\n" 0 "" )
    ( "a container made elsewhere" "word f 1 2 3 Ints.set end\n" 2 "o.sl:1:14: order: undecided: its `make` is in none of the files given" )
    ( "a type's own set" "struct Pt field x int end\nword Pt.set Pt.x! end\nword f 1 2 Pt.set end\n" 0 "" )
    let what whatn t tn status said saidn in
        "o.sl" t tn order-migrated t tn assert-str=
        code status assert=
        out said saidn assert-contains
    end
end

test "a name that is a word of the program is no value and no operator"
    "q" scratch-path mkdir_p ignore
    "q/lib.sl" "global g_n\nconst TWO 2\nword + drop end\nword half dup end\n" write-scratch 2drop
    "q/other.sl" "import dyn_arr.sl\nglobal half\n" write-scratch 2drop
    "q/a.sl" "import ./lib.sl\nword f let a i in a TWO g_n@ da_set a i 1 + 3 da_set a half 1 da_set end end\n" write-scratch 2drop
    "q/b.sl" "import other.sl\nword f let a i in a TWO 1 da_set a i 1 + 3 da_set a half 1 da_set end end\n" write-scratch 2drop
    "q/c.sl" "struct P field x int end\nword P.y@ 5 g! end\nword f let a p:P in a p.y@ 1 da_set a p.x@ 1 da_set end end\n" write-scratch 2drop
    scratch "--rule order --write q" gv-tool-in
    code 0 assert=
    "q/a.sl" read-scratch "import ./lib.sl\nword f let a i in a g_n@ TWO da_set_at a i 1 + 3 swap da_set_at a half 1 swap da_set_at end end\n" assert-str=
    "q/b.sl" read-scratch "import other.sl\nword f let a i in a TWO 1 swap da_set_at a 3 i 1 + da_set_at a 1 half da_set_at end end\n" assert-str=
    "q/c.sl" read-scratch "struct P field x int end\nword P.y@ 5 g! end\nword f let a p:P in a p.y@ 1 swap da_set_at a 1 p.x@ da_set_at end end\n" assert-str=
end

test "--swaps: a swap before each call, no argument moved"
    "s.sl" "word f let a v i in a v i da_set v a swap i da_set a v i dq_set end end\n" write-scratch 2drop
    scratch "--rule order --swaps --write s.sl" gv-tool-in
    code 0 assert=
    "s.sl" read-scratch "word f let a v i in a v i swap da_set_at v a swap i swap da_set_at a v i dq_set_at end end\n" assert-str=
end

test "every rule at once: each reads what the one before it left"
    "all.sl" "import stdlib.sl\nimport dyn_arr.sl\nword main\n    2 da_new 1 da_push with a in a @ a @ 0 da_get 1 + 0 da_set a @ 0 da_get puti a @ da_data c@ puti cr end\n    0\nend\n" write-scratch 2drop
    scratch "--l2s " l2s-path str_cat " --diff all.sl" str_cat gv-tool-in
    code 1 assert=
    out "--- all.sl\n+++ all.sl\n@@ -1,6 +1,6 @@\n import stdlib.sl\n import dyn_arr.sl\n word main\n-    2 da_new" starts_with? assert-true
    out "u8@ puti cr end\n     0\n end\n" assert-contains
    scratch "--l2s " l2s-path str_cat " --write all.sl" str_cat gv-tool-in
    code 0 assert=
    "all.sl" read-scratch "let a in a 0 a 0 da_get 1 + da_set_at a 0 da_get puti a da_data u8@ puti cr end" assert-contains
    out "bytes: c@ -> u8@: 1" assert-contains
    scratch l2s-in "all.sl -o all --no-cache" args run code 0 assert=
    "all" scratch-path cmd_new run out "22\n" assert-str=
end

test "every rule at once, over files: a file's own block words stay for the next"
    "q" scratch-path mkdir_p ignore
    "word f 5 with a in a @ if 1 else 2 end a @ + p c@ end end\n" let t tn in
        "q/a.sl" t tn write-scratch 2drop "q/b.sl" t tn write-scratch 2drop
    end
    scratch "--l2s " l2s-path str_cat " --write q" str_cat gv-tool-in
    code 0 assert=
    "q/a.sl" read-scratch let t tn in
        t tn "word f 5 let a in a if 1 else 2 end a + p u8@ end end\n" assert-str=
        "q/b.sl" read-scratch t tn assert-str=
    end
end

test "with the rule bytes, over files"
    "p" scratch-path mkdir_p ignore
    "p/made.sl" "make Ints Vec(int)\nmake Both Vec(int)\n" write-scratch 2drop
    "p/two.sl" "make Both Queue(int)\n" write-scratch 2drop
    "p/use.sl" "word f let a p c in a p c@ p 1 + c@ Ints.set a 1 2 Both.set end end\n" write-scratch 2drop
    "p/doc.md" "`da_set` takes `a 1 2 da_set`.\n\n```l2\nword f let a p in a p c@ 2 da_set end end   # one\n```\n" write-scratch 2drop
    scratch "--rule bytes --rule order --write p" gv-tool-in
    "p/use.sl" read-scratch "word f let a p c in a p 1 + u8@ p u8@ Ints.set_at a 1 2 Both.set end end\n" assert-str=
    "p/doc.md" read-scratch "`da_set_at` takes `a 2 1 da_set_at`.\n\n```l2\nword f let a p in a 2 p u8@ da_set_at end end # one\n```\n" assert-str=
    code 2 assert=
    out "p/use.sl:1:54: order: undecided: containers of two kinds have this name" assert-contains
end

test "a call in a Markdown text whose inputs are not known"
    "p" scratch-path mkdir_p ignore
    "p/t.md" "`da_set` is `a 5 2 da_set`, not `a code here da_set` or `code da_set`.\n" write-scratch 2drop
    scratch "--rule order --write p/t.md" gv-tool-in
    "p/t.md" read-scratch "`da_set_at` is `a 2 5 da_set_at`, not `a code here da_set` or `code da_set`.\n" assert-str=
    code 2 assert=
    out "p/t.md:1:46: order: undecided: the last two inputs have changed places: write the call by hand" assert-contains
end

# The program after it prints what it did with the older words.
test "the program does the same"
    "import stdlib.sl\nimport dyn_arr.sl\nimport arr.sl\nword main\n    4 da_new 5 da_push 6 da_push 7 da_push let a in\n        a 50 0 da_set a dup 1 da_get 1 + 1 da_set 70 a swap 2 da_set\n        3 for i in a i da_get puti cr end\n    end\n    [ 1 2 3 ] let l in l 9 1 arr_set 1 l arr_item_ptr @ puti cr end\n    0\nend\n"
    let t tn in
        "r.sl" t tn write-scratch 2drop
        "r.sl" t tn order-migrated t tn streq assert-false
        code 0 assert=
        scratch l2s-in "r.sl -o r --no-cache" args run code 0 assert=
        "r" scratch-path cmd_new run out "50\n7\n70\n9\n" assert-str=
    end
end

suite "with, upto and range"

# The fixture written to the scratch directory as NAME, the three rules run on
# it (--write): its text then.
[*, name:ptr, name_len:int, text:ptr | text_len:int] -> [*, addr:ptr | len:int]
word with-migrated
    let na nn t tn in
        na nn t tn write-scratch 2drop
        scratch "--l2s " l2s-path str_cat " --rule with --rule upto --rule range --write " str_cat na nn str_cat gv-tool-in
        na nn read-scratch
    end
end

# (each line is a definition: before and after)
@timeout 300000
test-each "a with block by what is done with its names"
    ( "read" "word f with a b in a @ b @ + end end" "word f let a b in a b + end end" )
    ( "set by what is on the stack" "word f with a in 5 a swap ! 6 a swap +! end end" "word f let a in 5 a! 6 a + a! end end" )
    ( "set by code after it" "word f with a b in a 5 ! a b @ 1 + ! a b @ +! end end" "word f let a b in 5 a! b 1 + a! a b + a! end end" )
    ( "added to on the stack" "word f with a in 5 a swap a @ + ! a a @ rot + ! end end" "word f let a in 5 a + a! a + a! end end" )
    ( "set by a word's value" "word two 1 2 end\nword g with s in s two + ! s 1 2 max ! end end" "word two 1 2 end\nword g let s in two + s! 1 2 max s! end end" )
    ( "set by an if's value" "word f with a in a a @ if 1 elif a @ 3 > if 2 else 3 end ! end end" "word f let a in a if 1 elif a 3 > if 2 else 3 end a! end end" )
    ( "an if in an elif's condition" "word f with a in a @ if 1 elif a @ let b in b if 1 else 0 end end if 2 else 3 end drop end end" "word f let a in a if 1 elif a let b in b if 1 else 0 end end if 2 else 3 end drop end end" )
    ( "its address" "word g @ end\nword f with a in a g a dup 5 swap drop ! end end" "word g @ end\nword f let a in &a g &a dup 5 swap drop ! end end" )
    ( "its address, written so" "word w! 2drop end\nword f with w in &w w == drop 5 6 w! &w 1 +! end end" "word w! 2drop end\nword f let w_ in &w_ &w_ == drop 5 6 w! &w_ 1 +! end end" )
    ( "the address taken: an add stays one" "word g 5 ! 1 end\nword f with a in a g a 3 +! end end" "word g 5 ! 1 end\nword f let a in &a g &a 3 +! end end" )
    ( "code from deep in the stack" "word f 7 with a in 8 a 1 pick ! drop end end" "word f 7 let a in 8 &a 1 pick ! drop end end" )
    ( "set by a constant" "const K 5\nconst T \"ab\"\nword f with a in a K ! a T nip ! end end" "const K 5\nconst T \"ab\"\nword f let a in K a! T nip a! end end" )
    ( "code with an effect not known" "word f with a in a nosuch ! end end" "word f let a in &a nosuch ! end end" )
    ( "blocks in blocks" "word f with a in a @ with a b in a @ b @ end a @ end end" "word f let a in a let a b in a b end a end end" )
    ( "under a let and a loop" "word f with a in 3 for a in a drop end 4 let a in a @ drop end a @ end end" "word f let a in 3 for a in a drop end 4 let a in a @ drop end a end end" )
    ( "a name that hides a word used" "word c! 2drop end\nword f with c in c @ 5 c! c 6 ! end end" "word c! 2drop end\nword f let c_ in c_ 5 c! 6 c_! end end" )
    ( "a name that would hide a word" "import lang/gvars.sl\nglobal n\nword f with n in n 1 +! end end" "import lang/gvars.sl\nglobal n\nword f let n_ in n_ 1 + n_! end end" )
    ( "a kind" "struct P\n    field x int\nend\nword f let p:P in 1 with n in n p.x@ ! end end end" "struct P\n    field x int\nend\nword f let p:P in 1 let n in p.x@ n! end end end" )
    ( "over lines" "word f\n    with a b in\n        a\n            b @ 1 +\n        !\n    end\nend" "word f\n    let a b in\n            b 1 +\n        a!\n    end\nend" )
    ( "comments stay in their column" "word f\n    with a in     # one\n        a @ drop  # two\n    end\nend" "word f\n    let a in      # one\n        a drop    # two\n    end\nend" )
    ( "a pattern's names" "word f with r in match [Circle r] => r @ [_] => r @ end r @ end end" "word f let r in match [Circle r] => r @ [_] => r end r end end" )
    ( "a quotation's copies" "word f with a in q( a | a @ 1 + ) q( a @ ) end end" "word f let a in q( a | a 1 + ) q( a @ ) end end" )
    ( "a copy by its address" "word f let a in q( a | &a 5 ! &a @ ) end end" "word f let a in q( a | &a 5 ! &a @ ) end end" )
    ( "a copy set, and one that points" "word f let a in q( a | a 5 ! a @ @ a ) end end" "word f let a in q( a | 5 a! &a @ @ &a ) end end" )
    ( "a quotation with a match" "word f with a in 3 q( match [1 | 2] => 10 [_] => 30 end ) drop a @ end end" "word f let a in 3 q( match [1 | 2] => 10 [_] => 30 end ) drop a end end" )
    ( "a str in a quotation stays" "word f let s:str in q( s | s puts ) end end" "word f let s:str in q( s | s puts ) end end" )
    ( "a string with code" "word f \"word g with a in a @ a 5 ! end end\\nwith you in mind\" end" "word f \"word g let a in a 5 a! end end\\nwith you in mind\" end" )
    ( "nothing in a comment" "# with a in a @ end\nword f 1 end" "# with a in a @ end\nword f 1 end" )
    let what whatn t tn want wantn in
        t tn "\n" str_cat let t tn in
            "w.sl" "import stdlib.sl\n" t tn str_cat with-migrated "import stdlib.sl\n" want wantn str_cat "\n" str_cat assert-str=
            code 0 assert=
            # (a second run changes nothing, but for the copies: `a @` is another thing then)
            what whatn "copy" contains? what whatn "copies" contains? or not if
                scratch "--l2s " l2s-path str_cat " --rule with --write w.sl" str_cat gv-tool-in
                out "l2 migrate: nothing to change in 1 file\n" assert-str=
            end
        end
    end
end

@timeout 300000
test-each "upto and range"
    ( "the index on the stack" "word f 3 upto puti end end" "word f 3 for i in i puti end end" )
    ( "a let of it" "word f 3 upto let k in k puti end end end" "word f 3 for k in k puti end end" )
    ( "a let of it over lines" "word f\n    3 upto\n        let k in\n            k puti # one\n\n            \"a\n            b\" puts\n        end\n    end\nend" "word f\n    3 for k in\n        k puti # one\n\n        \"a\n            b\" puts\n    end\nend" )
    ( "a let that is set" "word f 3 upto let k in k 1 + k! end end end" "word f 3 for i in i let k in k 1 + k! end end end" )
    ( "a let that is not all" "word f 3 upto let k in k puti end cr end end" "word f 3 for i in i let k in k puti end cr end end" )
    ( "dropped" "word f 3 upto drop cr end end" "word f 3 for cr end end" )
    ( "in each other" "word f 3 upto 2 upto over puti puti end drop end end" "word f 3 for i in i 2 for j in j over puti puti end drop end end" )
    ( "a name in use" "word f let i in 3 upto i + puti end end end" "word f let i in 3 for j in j i + puti end end end" )
    ( "named" "word f 3 upto k in k puti end 1 3 range k in k puti end end" "word f 3 for k in k puti end 1 3 range k in k puti end end" )
    ( "range" "word f 1 3 range puti end 1 3 range let k in k puti end end 1 3 range drop cr end end" "word f 1 3 range i in i puti end 1 3 range k in k puti end 1 3 range i in cr end end" )
    ( "a with of it" "word f 3 upto with k in k @ puti end end end" "word f 3 for k in k puti end end" )
    ( "in each other over lines" "word f\n    3 upto\n        let i in\n            2 upto\n                let j in\n                    i j + puti\n                end\n            end\n        end\n    end\nend" "word f\n    3 for i in\n        2 for j in\n            i j + puti\n        end\n    end\nend" )
    ( "one on fewer lines in one over lines" "word f\n    3 upto\n        let i in\n            2 upto\n                let j in i j + puti end\n            end\n        end\n    end\nend" "word f\n    3 for i in\n        2 for j in i j + puti end\n    end\nend" )
    ( "the return stack used in it" "word f 3 upto >r r@ puti r> drop 2 for r@ puti end end end" "word f 3 for i in i >r r@ puti r> drop 2 for r@ puti end end end" )
    ( "a string" "word f \"word g 3 upto puti end end\\nup to here\" end" "word f \"word g 3 for i in i puti end end\\nup to here\" end" )
    let what whatn t tn want wantn in
        "u.sl" "import stdlib.sl\nimport arr.sl\n" t tn str_cat "\n" str_cat with-migrated
        "import stdlib.sl\nimport arr.sl\n" want wantn str_cat "\n" str_cat assert-str=
        code 0 assert=
    end
end

test-each "what the rules leave, and say"
    ( "word f with a in a @" "no end found" )
    ( "word f with a in `a @` drop a @ end end" "a backtick quotation in the block" )
    ( "word f 5 for 3 upto r@ + puti end end end" "the body reads the return stack" )
    ( "word c! 2drop end\nword f with c in q( c | c @ ) 5 c! end end" "a quotation keeps a copy of it" )
    let t tn why whyn in
        t tn "\n" str_cat let t tn in
            "l.sl" t tn with-migrated t tn assert-str=
            code 2 assert=
            out why whyn assert-contains
        end
    end
end

test-each "blocks in strings, and in the strings of those"
    ( "word f \"g with a in a @ end\\n3 upto drop end\" end" "word f \"g let a in a end\\n3 for end\" end" )
    ( "word f \"word g \\\"1 with a in a @ \\\\n end\\\" eval end\" end" "word f \"word g \\\"1 let a in a \\\\n end\\\" eval end\" end" )
    ( "word f \"\\\"1 with a in \\\\\\\"x\\\\\\\" puts a @ end\\\" eval\" end" "word f \"\\\"1 let a in \\\\\\\"x\\\\\\\" puts a end\\\" eval\" end" )
    ( "word f \"\\\" puts\n with a b in a @ b @ + end\n\" end" "word f \"\\\" puts\n let a b in a b + end\n\" end" )
    ( "word f \"g 3 upto\\x0b\\nputi end\" end" "word f \"g 3 for i in\\x0b\\ni puti end\" end" )
    ( "word f \"word upto 0 end\\ng 3 upto drop end\" end" "word f \"word upto 0 end\\ng 3 upto drop end\" end" )
    ( "word f \":[range]m|down\nthe end of it\" end" "word f \":[range]m|down\nthe end of it\" end" )
    ( "word f \"go with it in the @ of 3 upto-date\" end" "word f \"go with it in the @ of 3 upto-date\" end" )
    let t tn w wn in
        "t.sl" t tn with-migrated w wn assert-str=
        code 0 assert=
    end
end

test-each "a string with the old form in it that is not read as code is said"
    ( "word f \"5 # with a b in a @ b @ + end\n\" end" ": with: undecided: a string with what looks like the old form" )
    ( "word f \"for upto range let\" end" ": upto: undecided: a string with what looks like the old form" )
    let t tn why whyn in
        "t.sl" t tn with-migrated t tn assert-str=
        code 2 assert=
        out why whyn assert-contains
    end
end

test "a word of its own by the name of range, and Markdown"
    "r.sl" "word range 5 end\nword f range end\n" with-migrated "word range 5 end\nword f range end\n" assert-str=
    "d.md" "With `with a in`:\n\n```l2\nword f with a in 3 upto a @ + puti end end end\n```\n\n```text\nwith a in a @ end\n```\n" with-migrated
    "With `with a in`:\n\n```l2\nword f let a in 3 for i in i a + puti end end end\n```\n\n```text\nwith a in a @ end\n```\n" assert-str=
end

@timeout 300000
test "a program with all of it does the same"
    "import stdlib.sl
import arr.sl
import lang/quot.sl
word add-to with p n in p @ @ n @ + p @ swap ! end end
word three 1 2 3 end
word main
    1 2 with a b in
        a b @ 1 + ! a 5 +! b swap drop 3 a swap !
        b a @ if 7 elif b @ 3 > if 2 else 3 end !
        a 4 add-to b @ puti a @ puti cr
        q( a b | a @ b @ * ) with q in q @ qcall puti cr q @ qfree end
    end
    5 with n in n three drop drop ! n @ puti 3 upto n swap +! end n @ puti end cr
    3 upto 2 upto over puti puti end drop end cr
    2 5 range let k in k puti end end 2 upto drop \"x\" puts end
    0
end
"
    let t tn in
        "g1.sl" t tn with-migrated let u un in
            u un " with " contains? u un " upto" contains? or assert-false
            # (what it printed when the compiler still had these forms)
            "g1.sl" gv-output "77\n49\n14\n000110112021\n234x\nx\n" assert-str=
        end
    end
end

@timeout 300000
test "without --rule old code becomes new code, and new code stays"
    "app" scratch-path mkdir_p ignore
    "app/words.sl" "import stdlib.sl\nword two with x in x @ 1 + x swap ! x @ dup end end\n" write-scratch 2drop
    "app/main.sl" "import stdlib.sl\nimport arr.sl\nimport lang/quot.sl\nimport words.sl\nword main\n    5 7 with a b in\n        a b @ two + !\n        2 upto puti end\n        q( a | a @ puti ) with q in q @ qcall q @ qfree end\n    end\n    0\nend\n" write-scratch 2drop
    scratch "--l2s " l2s-path str_cat " --write app" str_cat gv-tool-in
    code 0 assert=
    "app/words.sl" read-scratch "import stdlib.sl\nword two let x in x 1 + x! x dup end end\n" assert-str=
    # (what two takes and leaves is known, from the other file)
    "app/main.sl" read-scratch "import stdlib.sl\nimport arr.sl\nimport lang/quot.sl\nimport words.sl\nword main\n    5 7 let a b in\n        b two + a!\n        2 for i in i puti end\n        q( a | a puti ) let q in q qcall q qfree end\n    end\n    0\nend\n" assert-str=
    "app/main.sl" gv-output "0116" assert-str=
    # (now that it compiles, two gets its effect)
    scratch "--l2s " l2s-path str_cat " --write app" str_cat gv-tool-in
    "app/words.sl" read-scratch "import stdlib.sl\n[* | any] -> [*, any | any]\nword two let x in x 1 + x! x dup end end\n" assert-str=
    # a quotation's copy that is an address: read as before
    "app/new.sl" "import stdlib.sl\nimport lang/quot.sl\nword main 5 let a in &a let p in q( p | p @ puti ) let q in q qcall q qfree end end end 0 end\n" write-scratch 2drop
    scratch "--l2s " l2s-path str_cat " --write app" str_cat gv-tool-in
    out "l2 migrate: nothing to change in 3 files\n" assert-str=
    code 0 assert=
end

suite "add"

# (each line is a body, its names a:int b:int p:P: before and after)
@timeout 300000
test-each "x V + x! as V x+!"
    ( "a number" "a 1 + a! a 1 - a! a -3 - a! a 0x10 - a!" "1 a+! -1 a+! 3 a+! -0x10 a+!" )
    ( "code" "a b 2 * + a! a a 2 * + a! a one + a! a \"ab\" nip + a!" "b 2 * a+! a 2 * a+! one a+! \"ab\" nip a+!" )
    ( "an if" "a b if 1 elif a if 2 else 3 end + a!" "b if 1 elif a if 2 else 3 end a+!" )
    ( "the name last" "b a + a! 2 dup a + a! drop" "b a+! 2 dup a+! drop" )
    ( "over lines" "a\n        b 1 +\n        +\n    a!" "    b 1 +\n        a+!" )
    ( "fields" "p.x@ 1 + p.x! p.x@ b 2 * + p.x! p.x@ 1 - p.x! b p.x@ + p.x! p.in.z@ 1 + p.in.z!" "1 p.x+! b 2 * p.x+! -1 p.x+! b p.x+! 1 p.in.z+!" )
    ( "a text's cells" "\"ab\" let s:str in s.ptr 1 + s.ptr! s.len 1 - s.len! end" "\"ab\" let s:str in 1 s.ptr+! -1 s.len+! end" )
    ( "a string with code" "\"let i in i 1 + i! end\" puts" "\"let i in 1 i+! end\" puts" )
    ( "in a quotation" "q( 1 let n in n 2 + n! end ) drop" "q( 1 let n in 2 n+! end ) drop" )
    ( "its address taken" "&a drop a 1 + a!" "&a drop 1 a+!" )
    ( "what is no sum of it" "a b - a! b 1 + a! a 1 + b! a 1 + dup a! drop p.x@ 1 + p.y!" "a b - a! b 1 + a! a 1 + b! a 1 + dup a! drop p.x@ 1 + p.y!" )
    ( "a sum of two" "a b + 1 + a! a 1 + b + a! a b + 3 - a! a one b + + 0x10 + a!" "b 1 + a+! 1 b + a+! b 3 - a+! one b + 0x10 + a+!" )
    ( "a sum of two that stays" "a one + b + a! a b - 1 + a!" "a one + b + a! a b - 1 + a!" )
    ( "a constant, for a field" "p.x@ STEP + p.x! p.x@ In.size 2 * + p.x!" "STEP p.x+! In.size 2 * p.x+!" )
    ( "after and-if and or-if" "while a and-if b end do 0 if end a 1 + a! end a 1 + a!" "while a and-if b end do 0 if end 1 a+! end 1 a+!" )
    ( "and-if in the value" "a b or-if p.x@ end + a!" "b or-if p.x@ end a+!" )
    ( "a global" "g @ 1 + g! g @ b 2 * + g! g @ 4 - g! g @ -4 - g! b g @ + g!" "1 g+! b 2 * g+! -4 g+! 4 g+! b g+!" )
    ( "a global's that stays" "g @ b - g! g @ 1 + a! g 1 + g!" "g @ b - g! g @ 1 + a! g 1 + g!" )
    ( "a global without g+!" "bare @ 1 + bare !" "bare @ 1 + bare !" )
    let what whatn t tn want wantn in
        "import stdlib.sl\nimport lang/gvars.sl\nimport lang/quot.sl\nimport lang/short_circuit.sl\nstruct In field z int end\nstruct P field x int field y int field in In end\nglobal g\nglobal bare\nconst STEP 8\nword one 1 end\nword f let a:int b:int p:P in\n    " let h hn in
            "add.sl" h hn t tn str_cat "\nend end\n" str_cat write-scratch 2drop
            scratch "--l2s " l2s-path str_cat " --rule add --write add.sl" str_cat gv-tool-in
            code 0 assert=
            "add.sl" read-scratch h hn want wantn str_cat "\nend end\n" str_cat assert-str=
            scratch l2s-in "--check --no-cache add.sl" args run code 0 assert=
        end
    end
end

@timeout 300000
test "x V + x! that is left: a word may change x, or a comment is in the way"
    "add.sl" "import stdlib.sl
import lang/gvars.sl
struct P field x int end
global g
word one 1 end
word f let a:int p:P in
    p.x@ one + p.x!
    &a drop a one + a!
    a 1 +  # why
    a!
    g @ one + g!
    p.x@ one + 1 + p.x!
end end
word main 0 end
" write-scratch 2drop
    scratch "--l2s " l2s-path str_cat " --rule add add.sl" str_cat gv-tool-in
    code 2 assert=
    out "add.sl:7:5: add: undecided: the code between may change it" assert-contains
    out "add.sl:8:13: add: undecided: the code between may change it" assert-contains
    out "add.sl:10:5: add: undecided: a comment before the store: write it by hand" assert-contains
    out "add.sl:11:5: add: undecided: the code between may change it" assert-contains
    out "add.sl:12:5: add: undecided: the code between may change it" assert-contains
end

suite "is"

# (each line is a body, its names c:int d:int a:ptr n:int s:str p:P k:Color: before and after)
@timeout 300000
test-each "a chain of comparisons as is?"
    ( "values" "c 'a' == c '\\t' == or c 10 == or" "c is? ['a' | '\\t' | 10]" )
    ( "ranges" "c 'a' >= c 'z' <= and c '0' >= c '9' <= and or c '_' == or" "c is? ['a'..'z' | '0'..'9' | '_']" )
    ( "one range" "c 9 <= c 0 >= and" "c is? [0..9]" )
    ( "names" "c BIG == c d == or" "c is? [BIG | d]" )
    ( "an enum's members" "k Color.red == k Color.green == or" "k is? [Color.red | Color.green]" )
    ( "a dup" "c dup 1 == over 2 == or swap drop" "c dup is? [1 | 2] swap drop" )
    ( "a dup that goes" "c dup 1 == over 2 == or swap 3 == or" "c is? [1 | 2 | 3]" )
    ( "a dup under two flags" "c dup '0' >= over '9' <= and over 'a' >= 2 pick 'f' <= and or swap '_' == or" "c is? ['0'..'9' | 'a'..'f' | '_']" )
    ( "texts" "a n \"if\" streq a n \"for\" streq or s \"x\" streq s \"y\" streq or or" "a n is? [\"if\" | \"for\"] s is? [\"x\" | \"y\"] or" )
    ( "a field" "p.x@ 1 == p.x@ 2 == or" "p.x@ is? [1 | 2]" )
    ( "a part of a chain" "c 1 == c 2 == or d 3 == and" "c is? [1 | 2] d 3 == and" )
    ( "none" "c 1 == c d == d 2 == or and c 1 == d 1 == or and c 5 >= d 9 <= and and" "c 1 == c d == d 2 == or and c 1 == d 1 == or and c 5 >= d 9 <= and and" )
    ( "no range" "c 9 >= c 0 <= and" "c 9 >= c 0 <= and" )
    let what whatn t tn want wantn in
        "import lang/is.sl\n" let imp impn in
            "import stdlib.sl\nimport str.sl\nimport lang/enum.sl\n" let h hn in
                "const BIG 7\nstruct P field x int end\nenum Color red green end\nword f let c:int d:int a:ptr n:int s:str p:P k:Color in\n    " let g gn in
                    "chain.sl" h hn g gn str_cat t tn str_cat "\nend end\nword main 0 end\n" str_cat write-scratch 2drop
                    scratch "--l2s " l2s-path str_cat " --rule is --write chain.sl" str_cat gv-tool-in
                    code 0 assert=
                    "chain.sl" read-scratch
                    h hn t tn want wantn streq if "" else imp impn end str_cat g gn str_cat want wantn str_cat "\nend end\nword main 0 end\n" str_cat assert-str=
                    scratch l2s-in "--check --no-cache chain.sl" args run code 0 assert=
                end
            end
        end
    end
end

@timeout 300000
test "a chain that is left: a comment in it, compile-time code, an own is?, or a file without the library"
    "chain.sl" "import stdlib.sl
word f let c in
    c 1 ==  # one
    c 2 == or
end end
word main 0 end
" write-scratch 2drop
    scratch "--l2s " l2s-path str_cat " --rule is chain.sl" str_cat gv-tool-in
    code 2 assert=
    out "chain.sl:3:5: is: undecided: a comment in the chain: write it by hand" assert-contains
    # (compile-time code: u<, an :asm word, is slow there)
    "ct.sl" "import stdlib.sl\nword f let c in c 1 == c 2 == or end end compile-only\nword g let c in c 1 == c 2 == or end end\nimmediate\nword main 0 end\n" write-scratch 2drop
    scratch "--l2s " l2s-path str_cat " --rule is ct.sl" str_cat gv-tool-in
    out "l2 migrate: nothing to change in 1 file\n" assert-str=
    # (a word of the program's own)
    "own.sl" "import stdlib.sl\nword f let c in c 1 == c 2 == or if c c is? end end end\nword is? == end\nword main 0 end\n" write-scratch 2drop
    scratch "--l2s " l2s-path str_cat " --rule is own.sl" str_cat gv-tool-in
    out "l2 migrate: nothing to change in 1 file\n" assert-str=
    "low.sl" "import core/core.sl\nword f let c in c 1 == c 2 == or end end\nword main 0 end\n" write-scratch 2drop
    scratch "--l2s " l2s-path str_cat " --rule is low.sl" str_cat gv-tool-in
    out "l2 migrate: nothing to change in 1 file\n" assert-str=
end

# ---------------------------------------------------------------------------
suite "foreach"

test "the loops of before as the one foreach"
    "loops.sl" "word f xs da_foreach i in drop end ns strlist_foreach puts end g foreach_gen drop end v Points.foreach drop end end
word da_foreach end # da_foreach
" write-scratch 2drop
    scratch "--rule foreach --write --l2s " l2s-path str_cat " loops.sl" str_cat gv-tool-in code 0 assert=
    "loops.sl" scratch-path file_read 0 assert= "word f xs as List foreach i in drop end ns as List(str) foreach puts end g dup as Gen foreach drop end v as Points foreach drop end end
word da_foreach end # da_foreach
" assert-str=
end

suite "errors"

test "what follows a call that can fail"
    "er.sl" "import fs.sl
[* | p:str] -> [* | fd:Fd|Errno]
word open-it O_RDONLY 0 open_file dup 0 < if ret end end
[* | e:Errno] -> [*] word show as int puti cr end
word main
    \"a\" O_RDONLY 0 open_file let fd in fd 0 < if 1 ret end fd close drop end
    \"a\" O_RDONLY 0 open_file let fd in fd 0 < if 1 ret end 2 let err in err end end
    \"a\" file_read not if 2drop 1 ret end str_free
    \"a\" file_read if str_free else 2drop end
    \"a\" file_read let a n ok in ok puti end
    \"a\" unlink 0 < if 1 puti end
    \"a\" \"b\" file_write 1 == puti
    \"x\" listdir drop
    \"x\" listdir # why
        drop
    \"close drop\" puts
end
" write-scratch 2drop
    scratch "--rule errors --write er.sl" gv-tool-in code 2 assert=
    "er.sl" scratch-path file_read 0 assert= "import fs.sl
[* | p:str] -> [* | fd:Fd|Err]
word open-it O_RDONLY 0 open_file ?ret end
[* | e:Err] -> [*] word show as int puti cr end
word main
    \"a\" O_RDONLY 0 open_file let fd in fd 0 < if 1 ret end fd close ignore end
    \"a\" O_RDONLY 0 open_file let fd in fd 0 < if 1 ret end 2 let err in err end end
    \"a\" file_read if 2drop 1 ret end str_free
    \"a\" file_read 0 == if str_free else 2drop end
    \"a\" file_read let a n ok in ok puti end
    \"a\" unlink if 1 puti end
    \"a\" \"b\" file_write 1 == puti
    \"x\" listdir ignore drop
    \"x\" listdir # why
        ignore drop
    \"close drop\" puts
end
" assert-str=
    out let all:str in
        all "er.sl:6:20: errors: undecided: 'open_file' leaves an error on top" assert-contains
        all "er.sl:10:9: errors: undecided: 'file_read' leaves an error on top here, where it left a flag" assert-contains
        all "er.sl:12:13: errors: undecided: 'file_write' leaves an error here" assert-contains
    end
end

test "the error gets a name where the word has none of it"
    "er2.sl" "word f let p:str in p O_RDONLY 0 open_file let fd:Fd in fd 0 < if 1 ret end fd close drop 0 end end end
word g \"d\" mkdir let r in r 0 < if 1 puti end end end
" write-scratch 2drop
    scratch "--rule errors --write er2.sl" gv-tool-in code 0 assert=
    "er2.sl" scratch-path file_read 0 assert= "word f let p:str in p O_RDONLY 0 open_file let fd:Fd err in err if 1 ret end fd close ignore 0 end end end
word g \"d\" mkdir let r in r if 1 puti end end end
" assert-str=
end

test "a word of the program's own, a local of that name: no call of the library's"
    "er3.sl" "word close drop 0 end
word f let read in read 0 < if 3 close drop end end end
" write-scratch 2drop
    scratch "--rule errors er3.sl" gv-tool-in code 0 assert=
end

suite "folders"

test "imports by the names the modules have in the folders"
    "f" scratch-path mkdir_p 0 assert=
    "f/mine.sl" "word mine end\n" write-scratch 2drop "f/term.sl" "word own end\n" write-scratch 2drop
    "f/gen.sl" "word gen end\n" write-scratch 2drop
    "f/is.sl" "word of-its-own end\n" write-scratch 2drop
    "f/a.sl" "import stdlib.sl  # import enum.sl
import enum.sl
import str.sl
import libs/http_server.sl only http_run
import   sqlite_write.sl as q
import mine.sl
import is.sl
import lang/quot.sl
word main \"import enum.sl\" puts 0 end
" write-scratch 2drop
    scratch "--rule folders --write f/a.sl" gv-tool-in code 0 assert=
    "f/a.sl" scratch-path file_read 0 assert= "import stdlib.sl  # import enum.sl
import lang/enum.sl
import str.sl
import web/server.sl only http_run
import   sqlite/write.sl as q
import mine.sl
import is.sl
import lang/quot.sl
word main \"import enum.sl\" puts 0 end
" assert-str=
end

test "every name of today is there"
    "tools/migrate/main.sl" root-path file_read 0 assert= let text:str in
        text "const FOLDERS \"" index_of 15 + let from in text.ptr from + text.len from - text! end
        text '"' cut_char 2drop
    end
    "\\n" split let l in
        l strlist_len 80 assert>
        l strlist_len for i in
            l i strlist_get ' ' cut_char 2swap 2drop let new:str in
                "stdlib/" new str_cat root-path exists? or-if new root-path exists? end not if new fail-test end
            end
        end
    end
end

suite "containers"

const CONTAINER_FILE "import stdlib.sl
import containers.sl
import hashmap.sl
import smap.sl
import set.sl
import intern.sl
import bitset.sl
import ring.sl
import strs.sl
import lang/short_circuit.sl
make Ages Map(int int)
make Names StrMap(int)
make Nums Set(int)
make Ints Vec(int)
"

# The code in a word with some locals.
[*, code:ptr | code_len:int] -> [*, addr:ptr | len:int]
word with-containers
    let c cn in
        1024 strbuf_new CONTAINER_FILE strbuf_append "word f let a m k n in " strbuf_append c cn strbuf_append " end end\n" strbuf_append strbuf_str
    end
end

# The fixture written to the scratch directory as NAME, the rule containers run
# on it (--write): its text then.
[*, name:ptr, name_len:int, text:ptr | text_len:int] -> [*, addr:ptr | len:int]
word containers-migrated
    let na nn t tn in
        na nn t tn write-scratch 2drop
        scratch "--rule containers --write --l2s " l2s-path str_cat " " str_cat na nn str_cat gv-tool-in
        na nn read-scratch
    end
end

# (what is between two calls stays: each line is the code before and after)
test-each "what the container was on the stack for"
    ( "dropped at once" "m k hm_get rot drop m k n smap_get rot drop m k hm_has? nip" "m k hm_find m k n smap_find m k hm_contains?" )
    ( "dropped with the flag" "m k hm_get drop nip" "m k hm_find drop" )
    ( "dropped with the value" "m k hm_get nip nip" "m k hm_find nip" )
    ( "dropped after other code" "m k hm_get drop 1 + puti cr drop" "m k hm_find drop 1 + puti cr" )
    ( "dropped under a new value" "m k hm_has? not nip" "m k hm_contains? not" )
    ( "dropped in each way of an if" "m k hm_get if nip puti else 2drop cr end" "m k hm_find if puti else drop cr end" )
    ( "dropped in the way that leaves" "m k hm_get if nip ret end 2drop" "m k hm_find if ret end drop" )
    ( "dropped after an if" "m k hm_get if puti else drop cr end drop" "m k hm_find if puti else drop cr end" )
    ( "dropped in a chain" "m k hm_get if nip elif a if 2drop 1 else 2drop 2 end" "m k hm_find if elif a if drop 1 else drop 2 end" )
    ( "nothing left before the else" "m k hm_get if nip else 2drop -1 end" "m k hm_find not if drop -1 end" )
    ( "nothing left after the else" "m k hm_has? if drop 1 puti else drop end" "m k hm_contains? if 1 puti end" )
    ( "0 is there already" "m k n smap_get if nip else 2drop 0 end" "m k n smap_find drop" )
    ( "0 is there already: a comment stays" "m k hm_get if nip else # none\n 2drop 0 end" "m k hm_find not if # none\n drop 0 end" )
    ( "under a loop and a let" "m k hm_get let v f in 3 for i in i puti end f v end 2drop drop" "m k hm_find let v f in 3 for i in i puti end f v end 2drop" )
    ( "a name for it that is not used" "m k hm_get let h v f in v f + end" "m k hm_find let v f in v f + end" )
    ( "a name for it that is used" "m k hm_get let h v f in h v f + end" "m dup k hm_find let h v f in h v f + end" )
    ( "used later" "m k hm_get drop puti hm_free" "m dup k hm_find drop puti hm_free" )
    ( "used later, the key an expression" "a.m@ k 1 + n min hm_has? puti hm_free" "a.m@ dup k 1 + n min hm_contains? puti hm_free" )
    ( "used later, the container on the line before" "m\n    k hm_has? puti hm_free" "m\n    dup k hm_contains? puti hm_free" )
    ( "used later, the key from before" "foo hm_has? puti hm_free" "foo over swap hm_contains? puti hm_free" )
    ( "used later, a string key from before" "foo smap_get foo" "foo 2 pick -rot smap_find foo" )
    ( "used in one way of an if only" "m k hm_get if nip else drop hm_len end" "m dup k hm_find if nip else drop hm_len end" )
    ( "left by a ret" "m k hm_get if ret end 2drop" "m dup k hm_find if ret end 2drop" )
    ( "dropped in a loop" "m k hm_get 1 for drop end 2drop" "m dup k hm_find 1 for drop end 2drop" )
    ( "two calls, one in the other" "m a k hm_has? nip hm_get rot drop" "m a k hm_contains? hm_find" )
    ( "a set of strings, a table of names" "a k n sset_has? nip a k n sset_find nip a k n intern_find nip a k iset_has? nip" "a k n sset_contains? a k n sset_slot a k n intern_id a k iset_contains?" )
    ( "a Map's, a StrMap's, a Set's" "m k Ages.get rot drop m k n Names.get rot drop m k Nums.has? nip m k n Names.has? nip" "m k Ages.find m k n Names.find m k Nums.contains? m k n Names.contains?" )
    ( "a Vec's stays" "m k Ints.get" "m k Ints.get" )
    ( "the same effect" "a k n strlist_has? a k bitset_has? &bitset_has?" "a k n strlist_contains? a k bitset_contains? &bitset_contains?" )
    ( "it changes: a drop" "a k bitset_set 1 puti a 3 bitset_flip" "a k bitset_add drop 1 puti a 3 bitset_toggle drop" )
    ( "it changes: the dup goes" "a dup k bitset_clear bitset_free" "a k bitset_remove bitset_free" )
    ( "it changes: the same local after it" "a k ring_push a 1 ring_push a ring_clear a ring_free" "a k ring_add 1 ring_add ring_reset ring_free" )
    ( "it changes: a string from it" "a 0 strs_take a 1 strs_remove a strs_clear" "a 0 strs_take_at rot drop a 1 strs_remove_at strs_reset drop" )
    ( "a string with code" "\"word g 5 6 hm_get rot drop\\nend\"" "\"word g 5 6 hm_find\\nend\"" )
    ( "a string of text" "\"hm_get asks\" \"hm_get\"" "\"hm_find asks\" \"hm_find\"" )
    ( "a comment" "a # hm_get: `m k hm_get rot drop`, not my_hm_get or hm_get!\n" "a # hm_find: `m k hm_find`, not my_hm_get or hm_get!\n" )
    ( "a comment stays in its column" "m k hm_has? nip       # one\n" "m k hm_contains?      # one\n" )
    let what whatn t tn want wantn in
        "o.sl" t tn with-containers containers-migrated want wantn with-containers assert-str=
        code 2 < assert-true
    end
end

test-each "what the rule containers leaves"
    ( "a word of the file's own" "word hm_get 2drop drop end\nword f 1 2 3 hm_get end\n" 0 "" )
    ( "an address" "word f &hm_get end\n" 2 "o.sl:1:8: containers: undecided: `&` of a word that takes or keeps its container now" )
    ( "a piece of code in a string" "word f \"code here hm_get\" end\n" 2 "o.sl:1:19: containers: undecided: the word takes or keeps its container now: write the call by hand" )
    ( "a type's own get" "struct Pt field x int end\nword Pt.get Pt.x@ end\nword f 1 Pt.get end\n" 0 "" )
    let what whatn t tn status said saidn in
        "o.sl" t tn containers-migrated t tn assert-str=
        code status assert=
        saidn if out said saidn assert-contains end
    end
end

test "the rule containers in Markdown"
    "o.md" "`hm_get` and `m k hm_get rot drop`:\n\n```l2\nword f let m k in m k hm_has? nip end end\n```\n" containers-migrated
    "`hm_find` and `m k hm_find`:\n\n```l2\nword f let m k in m k hm_contains? end end\n```\n" assert-str=
end
