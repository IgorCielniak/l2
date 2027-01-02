# test_learn - lessons with exercises: how a page is read, shown in plain
# letters and checked (tools/learn/lessons.sl), and `l2 learn --plain`, --list,
# --check, --reset and --verify (tools/learn/main.sl).  That the exercises of the
# tutorials themselves are right is test_tutorials.sl's; lev's :learn is
# test_lev_learn.sl's.

import ./tools_support.sl
import ../learn/lessons.sl

global g_tool               # the tool this test built (a path), or 0

# (a page with two exercises, and a section that has none)
const PAGE "# First steps

About it all.

## Numbers

A [cell](../reference/x.md) is **64** bits.

### Try it: twice a number

<!-- exercise: double -->

`double` shall leave
twice its number.

```l2 start
import stdlib.sl

word double end
```

```l2 tests
import test.sl

test \"twice 4 is 8\"
    4 double 8 assert=
end

test-each \"twice\" ( 0 0 ) ( 3 6 )
    let x twice in x double twice assert= end
end
```

<details>
<summary>Hints</summary>

1. A nudge.
2. Look:

   ```
   2 *    [* | 8]
   ```

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

word double 2 * end
```

Worth keeping: `2 *` is
twice.

</details>

## Between

Nothing to do here.

## Words

Print it.

### Try it: say hello

<!-- exercise: hello -->

Print a greeting.

```l2 start
import stdlib.sl

word main 0 end
```

```output
hello
you
```

<details>
<summary>Hints</summary>

1. puts
2. puts puts

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

word main \"hello\" puts \"you\" puts 0 end
```

Worth keeping: a line each.

</details>
"

# A folder of lessons in the scratch directory: the page, one that has no
# exercises and one that is not there.
[*, page:ptr | page_len:int] -> [*]
word docs
    let page:str in
        "pages/tutorials" scratch-path mkdir_p ignore "xdg/l2-learn/one" scratch-path mkdir_p ignore
        "pages/README.md" "- [One](tutorials/one.md)\n- [None](tutorials/none.md), [gone](tutorials/gone.md)\n" write-scratch 2drop
        "pages/tutorials/one.md" page write-scratch 2drop
        "pages/tutorials/none.md" "# Nothing\n" write-scratch 2drop
    end
end

# (a program built in two steps)
const STEPS "# sum: add numbers

What it does.

## Step 1: twice

About twice.

### To do

<!-- exercise: twice -->

`twice` shall leave twice its number.

```l2 start
import stdlib.sl

[* | n:int] -> [* | m:int]
word twice end

word main 0 end
```

```l2 tests
import test.sl

test \"twice\" 4 twice 8 assert= end
```

<details>
<summary>Hints</summary>

1. A nudge.
2. `2 *`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
[* | n:int] -> [* | m:int]
word twice 2 * end
```

Worth keeping: `2 *`.

</details>

## Step 2: read them

It reads numbers.

### To do

<!-- exercise: read -->

Print twice each number that is read, times the argument.

```l2 start
import str.sl
import bufio.sl

const ONE 1

[*] -> [* | n:int]
word times ONE end
```

<!-- args: 10 x -->

```input
1
2
```

It shall print:

```output
20
40
```

<details>
<summary>Hints</summary>

1. `br_line`.
2. `1 arg`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
[*] -> [* | n:int]
word times 1 arg parse_int not if drop ONE end end

word main
    0 4096 br_new
    let r in
        while r br_line do parse_int drop twice times * puti cr end
        2drop
        r br_free
    end
    0
end
```

Worth keeping: a line at a time.

</details>

## It is done

Try it with *yours*.

- More.
"

# The lesson of `docs`, and the project after it.
[*] -> [*]
word project-docs
    PAGE docs
    "pages/projects" scratch-path mkdir_p ignore
    "pages/README.md" "- [Sum](projects/sum.md)\n- [One](tutorials/one.md)\n" write-scratch 2drop
    "pages/projects/sum.md" STEPS write-scratch 2drop
end

[*] -> [* | learn:Learn]
word open "pages" scratch-path "data" scratch-path learn_open end

[*, args:ptr | len:int] -> [* | cmd:ptr]
word tool-cmd
    let a:str in
        g_tool "l2learn" _sup_tool dup strlen cmd_new 120000 cmd_timeout cmd_tied
        "NO_COLOR" "1" cmd_env "XDG_DATA_HOME" "xdg" scratch-path cmd_env scratch cmd_cwd
        "--compiler" cmd_arg compiler-path cmd_arg "--docs" cmd_arg "pages" cmd_arg a args
    end
end

# `l2 learn` with the arguments in the scratch directory.
[*, args:ptr | len:int] -> [*]
word learn tool-cmd run end

# The same with those lines typed.
[*, args:ptr, len:int, typed:ptr | len:int] -> [*]
word learn-typing let a:str t:str in a tool-cmd t cmd_stdin run end end

test "a page is read"
    PAGE docs open let l:Learn in
        l.wrong@ strlist_len 0 assert=
        l.lessons@ da_len 1 assert=
        l "one/double" learn_find let e:LearnExercise in
            e.lesson@ let s:LearnLesson in s.title@ s.titlen@ "First steps" assert-str= end
            e.title@ e.titlen@ "twice a number" assert-str=
            e.section@ e.sectionn@ "Numbers" assert-str=
            e.text@ e.textn@ "A [cell](../reference/x.md) is **64** bits." assert-str=
            e.task@ e.taskn@ "`double` shall leave\ntwice its number." assert-str=
            e.start@ e.startn@ "import stdlib.sl\n\nword double end" assert-str=
            e.tests@ e.testsn@ "import test.sl" assert-starts-with
            e.solution@ e.solutionn@ "word double 2 * end" assert-ends-with
            e.hints@ strlist_len 2 assert=
            e.hints@ 0 strlist_get "A nudge." assert-str=
            e.hints@ 1 strlist_get "Look:\n\n```\n2 *    [* | 8]\n```" assert-str=
            e.keep@ e.keepn@ "`2 *` is\ntwice." assert-str=
            e.line@ 11 assert=
            e.moren@ 0 assert=
            l e learn_before 0 assert=
            l e learn_next let n:LearnExercise in
                n.name@ n.namen@ "hello" assert-str=
                n.out@ n.outn@ "hello\nyou" assert-str= n.tests@ 0 assert=
                n.more@ n.moren@ "Between" assert-str=
                l n learn_before e assert= l n learn_next 0 assert=
            end
        end
        l "one/none" learn_find 0 assert= l "two" learn_find 0 assert=
        l learn_free
    end
end

test "what a page lacks is said at its line"
    "# T\n\n## S\n\n<!-- exercise: a -->\n\n```l2 tests\n```\n\n## T\n\n### Try it: b\n\n<!-- exercise: a -->\n\nDo.\n\n```l2 start\nx\n```\n" docs
    open let l:Learn in
        l.wrong@ "\n" join "pages/" scratch-path "" replace
        "tutorials/one.md:5: exercise a: no `### Try it: TITLE` before it
tutorials/one.md:8: exercise a: a ```l2 tests that is not in its place
tutorials/one.md:10: exercise a: no task
tutorials/one.md:10: exercise a: no ```l2 start
tutorials/one.md:10: exercise a: no ```l2 tests and no ```output
tutorials/one.md:10: exercise a: fewer than two hints
tutorials/one.md:10: exercise a: no ```l2 solution
tutorials/one.md:14: exercise a: there are two of the name
tutorials/one.md:20: exercise a: no ```l2 tests and no ```output
tutorials/one.md:20: exercise a: fewer than two hints
tutorials/one.md:20: exercise a: no ```l2 solution" assert-str=
        l learn_free
    end
end

test "what is done is kept"
    PAGE docs open let l:Learn in
        l learn_current l "one/double" learn_find assert=
        l l "one/double" learn_find LEARN_SKIPPED learn_mark 0 assert=
        l learn_current l "one/hello" learn_find assert=
        l l "one/hello" learn_find LEARN_DONE learn_mark 0 assert=
        # (a skipped one is where to go on when nothing else is open)
        l learn_current l "one/double" learn_find assert=
        "data/progress" read-scratch "skipped one/double\ndone one/hello\n" assert-str=
        # (leaving out one that is solved does not take that back)
        l l "one/hello" learn_find LEARN_SKIPPED learn_mark 0 assert=
        l learn_free
    end
    # (a line for an exercise that is no more, and one that is none, do no harm)
    "data/progress" "done one/hello\ndone old/thing\nzork\n" write-scratch 2drop
    open let l:Learn in
        l.lessons@ 0 da_get learn_done 1 assert=
        l l "one/double" learn_find LEARN_DONE learn_mark 0 assert=
        l learn_current 0 assert=
        l learn_free
    end
end

test "the file one writes"
    PAGE docs open let l:Learn in
        l "one/double" learn_find let e in
            l e learn_work let p:str res in
                res 0 assert=
                p "data/one/double.sl" scratch-path assert-str=
                p file_read ignore "import stdlib.sl\n\nword double end\n\n# ---- The tests (leave them as they are) ----\n\nimport test.sl\n" assert-starts-with
                # (what one wrote stays, tests that were changed are the page's again)
                p "word double 1 end\n\n# ---- The tests (leave them as they are) ----\n\ntest \"no\" end\n" file_write ignore
                l e learn_work ignore 2drop
                p file_read ignore 2dup "word double 1 end\n\n# ---- The tests" assert-starts-with "4 double 8 assert=" assert-contains
                l e learn_reset 0 assert=
                p file_read ignore e learn_text assert-str=
            end
        end
        l learn_free
    end
end

test "what one has done and cannot be read is not written over"
    syscall.geteuid 0 == if "root can read every file" skip-test end
    PAGE docs open let l:Learn in
        l "one/double" learn_find let e in
            l e learn_work ignore let p:str in
                p "word double 2 * end\n" file_write 0 assert=
                "data/progress" "done one/hello\n" write-scratch 2drop
                p 0o200 chmod 0 assert= "data/progress" scratch-path 0o200 chmod 0 assert=
                l e learn_work nip nip -13 assert=
                l e LEARN_DONE learn_mark -13 assert=
                p 0o600 chmod 0 assert= "data/progress" scratch-path 0o600 chmod 0 assert=
                p file_read ignore "word double 2 * end\n" assert-str=
                "data/progress" read-scratch "done one/hello\n" assert-str=
            end
        end
        l learn_free
    end
end

test-each "markdown in plain letters"
    ( "a [link](x.md) and **bold** and *this*, `a *b* [c](d)`" "a link and bold and this,\n`a *b* [c](d)`" )
    ( "one two three four five six seven eight nine" "one two three four five six\nseven eight nine" )
    ( "text\nmore\n\n\nnext" "text more\n\nnext" )
    ( "a\n\n- one two three four five six seven\n- b\n\nc" "a\n\n- one two three four five\n  six seven\n- b\n\nc" )
    ( "x:\n\n```l2\nword a end\n\n1\n```\n\n```output\n5\n```" "x:\n\n    word a end\n    \n    1\n\nprints\n\n    5" )
    ( "| a | b |\n|---|---|\n| long \\| er | c |\n\nd" "a          b\nlong | er  c\n\nd" )
    ( "| word | what it does |\n|---|---|\n| dup | copies the top of it all |" "word\n  what it does\ndup\n  copies the top of it all" )
    ( "now we say `one two three four`" "now we say\n`one two three four`" )
    ( "<!-- not seen -->\n## Head\ntext" "Head\n\ntext" )
    ( "```l2\n# docs:skip-check (a part)\nword a end\n```" "    word a end" )
    ( "3 * 4 and a*b" "3 * 4 and a*b" )
    let md:str want:str in
        md 28 learn_render let got:str in got want assert-str= got str_free end
    end
end

test-each "what is printed is compared"
    ( "a\nb\n" "a\nb" "" )
    ( "a  \nb\n\n" "a\nb" "" )
    ( "a\n" "a\nb" "line 2 is missing: b" )
    ( "a\nb\nc\n" "a\nb" "line 3 is too much: c" )
    ( "a\nx\n" "a\nb" "line 2 shall be: b\n        but it is: x" )
    ( "" "a" "line 1 is missing: a" )
    let out:str want:str why:str in out want learn_compare why assert-str= end
end

test "--list and --check"
    PAGE docs "--list" learn ok
    out "one                       0 of  2  ..\n\n0 of 2 exercises are done.\n" assert-str=
    "--check" learn code 1 assert= err "" assert-str=
    out "--  one/double
  --  twice 4 is 8
        4 double 8 assert=
        expected: 8
          actual: 4
  ok  twice (0 0)
  --  twice (3 6)
        let x twice in x double twice assert=
        expected: 6
          actual: 3
--  one/hello
  --  it prints what it shall
        line 1 is missing: hello
" assert-str=
    "xdg/l2-learn/one/double.sl" "import stdlib.sl\nword double dup + end\n" write-scratch 2drop
    "--check one/double" learn ok out "ok  one/double\n" assert-str=
    "--list" learn out "1 of  2  #.\n" assert-contains
    "--check two" learn code 2 assert= err "l2learn: there is no lesson two (l2 learn --list)\n" assert-str=
    "--check one/two" learn code 2 assert= err "l2learn: there is no exercise one/two (l2 learn --list)\n" assert-str=
    "--zork" learn code 2 assert= err "l2learn: unknown option --zork (l2 learn --help)\n" assert-str=
    "--reset one/double" learn ok "xdg/l2-learn/one/double.sl" read-scratch "word double end" assert-contains
end

test "what waits is told from what never ends"
    "p.sl:3: the test had not ended after 10000 ms, most of them spent waiting (its time limit is 2000 ms)" learn_plain "What does it wait for?" assert-contains
    "p.sl:3: the test ran past its time limit of 2000 ms" learn_plain "It ran and ran" assert-contains
end

test "a program on a slow machine is not one that never ends"
    # (it takes longer than its limit, but does not work so long)
    PAGE docs "xdg/l2-learn/one/double.sl" "import stdlib.sl\nword double 2300 sleep_ms 2 * end\n" write-scratch 2drop
    "--check one/double" learn ok out "ok  one/double" assert-contains
end

test-each "how it goes wrong"
    ( "word double zork end" "unknown word 'zork'" )
    ( "word double begin again end" "It ran and ran, so it was stopped." )
    ( "word double begin \"0123456789012345678901234567890123456789\" puts again end" "It printed and printed, so it was stopped." )
    ( "word double begin 1 again end" "The stack grew and grew" )
    ( "word double double 1 + end" "A word calls itself again and again." )
    ( "word double 0 / end" "it divided by 0.\n        (division by zero in word double)" )
    ( "word double 1 40 shl alloc ignore end" "It asked for more memory than there is." )
    ( "word double 0 exit end" "The program ended itself" )
    ( "word double 2 * end\nword main 0 end" "your code has a word `main`" )
    ( "word double 2 *" "'double' has no `end`: the `import` at line " )
    ( "word double 0 @ drop 2 * end" "It crashed: it read or wrote at a place that is not its own." )
    let body:str why:str in
        PAGE docs "xdg/l2-learn/one/double.sl" "import stdlib.sl\n" body str_cat "\n" str_cat write-scratch 2drop
        "--check one/double" learn code 1 assert= out why assert-contains
        # (the place is in one's own file, and no copy stays)
        out ".learn-" assert-not-contains
        "test $(ls -A xdg/l2-learn/one | wc -l) = 1" sh-ok
    end
end

test-each "the page's way beside one's own"
    ( "word double 2 * end" "" 0 )
    ( "word double   # (twice)\n    2 *\nend" "" 0 )
    ( "word double dup + end" "word double 2 * end" 0 )
    ( "word double let x in x 2 * end end" "word double 2 * end" 1 )
    ( "word double 2* end" "" 0 )
    let own:str way:str short in
        PAGE docs open let l:Learn in
            l "one/double" learn_find "import stdlib.sl\n\n" own str_cat "\n\nimport test.sl\n\ntest \"x\" word end\n" str_cat learn_other_way
            let got:str shorter in got way assert-str= shorter short assert= got str_free end
            l learn_free
        end
    end
end

test "the names of locals make no other way"
    PAGE "word double 2 * end" "word double\n    0 let x sum in\n        x for i in sum 2 + sum! end\n        sum\n    end\nend" replace docs
    open let l:Learn in
        l "one/double" learn_find "word double 0 let n s in n for k in s 2 + s! end s end end" learn_other_way
        0 assert= "" assert-str=
        l "one/double" learn_find "word double 0 let n s in n for k in s 2 + n! end s end end" learn_other_way
        0 assert= "word double\n" assert-starts-with
        l learn_free
    end
    # (NAME+! names one too)
    PAGE "word double 2 * end" "word double\n    0 let x sum in\n        x for i in 2 sum+! end\n        sum\n    end\nend" replace docs
    open let l:Learn in
        l "one/double" learn_find "word double 0 let n s in n for k in 2 s+! end s end end" learn_other_way
        0 assert= "" assert-str=
        l learn_free
    end
end

test "options for the compiler"
    PAGE "exercise: hello -->" "exercise: hello --Werror -->" replace docs
    "xdg/l2-learn/one/hello.sl" "import stdlib.sl\nword f if 1 end end\nword main \"hello\" puts \"you\" puts 0 end\n" write-scratch 2drop
    "--check one/hello" learn code 1 assert= out "'f' leaves the stack" assert-contains
    PAGE docs "--check one/hello" learn ok
end

# (the page where one writes the test)
const CHECKS "# Tests

### Try it: find it

<!-- exercise: find -->

Write a check.

```l2 start
import stdlib.sl
import test.sl

word checks 1 1 assert= end
```

```l2 tests
import lang/gvars.sl

global wrong
word three wrong @ if 4 else 3 end end

test \"right\" checks end
@xfail \"it is wrong\"
test \"wrong is found\" 1 wrong! checks end
```

<details>
<summary>Hints</summary>

1. Three.
2. `three 3 assert=`

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import test.sl

word checks three 3 assert= end
```

Worth keeping: a check says what must come out.

</details>
"

test "what the compiler says of its own code is left out"
    PAGE docs "xdg/l2-learn/one/hello.sl" "import stdlib.sl\nimport lang/never.sl\nword a 8 alloc drop end no-alloc\nword main a 0 end\n" write-scratch 2drop
    "--check one/hello" learn code 1 assert=
    out "error[promise-broken]: 'a' is no-alloc" assert-contains out "compile-time" assert-not-contains out "event handler" assert-not-contains
end

test "an exercise where one writes the tests"
    CHECKS docs "--verify one" learn code 0 assert= out "" assert-str=
    # (its start imports test.sl too: that is not where the tests begin)
    "xdg/l2-learn/one/find.sl" "import stdlib.sl\nimport test.sl\nword checks 1 1 assert= end\n" write-scratch 2drop
    "--check one/find" learn code 1 assert=
    out "ok  right" assert-contains out "There is a mistake in this one, and nothing was said about it." assert-contains
    "xdg/l2-learn/one/find.sl" "import stdlib.sl\nimport test.sl\nword checks three 3 assert= end\n" write-scratch 2drop
    "--check one/find" learn ok
end

test "a program that prints and crashes"
    PAGE docs "xdg/l2-learn/one/hello.sl" "import stdlib.sl\nword main \"hello\" puts \"you\" puts 0 @ end\n" write-scratch 2drop
    "--check one/hello" learn code 1 assert= out "(segmentation fault in word main)" assert-contains
    # (one that never ends, printing; also when the signal that stops it was
    # ignored where l2 learn was started, as Python does)
    25 signal_ignore ignore
    "xdg/l2-learn/one/hello.sl" "import stdlib.sl\nword main begin \"hello\" puts again end\n" write-scratch 2drop
    "--check one/hello" learn code 1 assert= out "It printed and printed, so it was stopped." assert-contains
    "xdg/l2-learn/one/hello.sl" "import stdlib.sl\nword main \"hello\" puts begin again end\n" write-scratch 2drop
    "--check one/hello" learn code 1 assert= out "It ran and ran, so it was stopped." assert-contains
end

test "a program that waits and does not end"
    PAGE docs "xdg/l2-learn/one/hello.sl" "import stdlib.sl\nimport time.sl\nword main begin 50 sleep_ms again end\n" write-scratch 2drop
    "--check one/hello" learn code 1 assert= out "What does it wait for?" assert-contains
end

test "--verify"
    PAGE docs "--verify" learn ok out "" assert-str=
    PAGE "word double 2 *" "word double 3 *" replace "word main 0 end" "word main \"hello\" puts \"you\" puts 0 end" replace docs
    "--verify" learn code 1 assert=
    out "one/double: the solution is not right\n" assert-starts-with
    out "one/hello: the start passes already\n" assert-ends-with
end

test "--plain"
    PAGE docs "--plain one/double" "h\nh\nh\ns\nzork\n" learn-typing ok
    out "\nFirst steps, 1 of 2: twice a number\n\nNumbers\n\nA cell is 64 bits.\n\nYour task\n\n`double` shall leave twice its number.\n\nEdit this file and save it: " assert-starts-with
    out "Hint 1 of 2\n\nA nudge.\n\nHint 2 of 2\n\nLook:\n\n    2 *    [* | 8]\n\nThat was the last hint; s shows the solution.\nA solution\n\n    import stdlib.sl\n" assert-contains
    # (n skips one that is not done, at the end is the list)
    "--plain" "n\nn\n" learn-typing ok
    out "(The page " assert-contains out "has more: Between.)" assert-contains
    out "It shall print\n\n    hello\n    you\n" assert-contains
    out "That was the last one.\none                       0 of  2  --\n" assert-contains
end

test "--plain watches the file"
    PAGE docs
    g_tool "l2learn" _sup_tool dup strlen let exe:str in
        # (saved by another program while it runs, and Enter goes on once all is
        # green: each when the screen shows what comes before it, a minute at most)
        "seen() { i=0; until grep -q \"$1\" screen.txt || [ $i -ge 600 ]; do sleep 0.1; i=$((i+1)); done; }
: > screen.txt
(seen 'twice 4 is 8'; printf 'import stdlib.sl\nword double 2 * end\n' > xdg/l2-learn/one/double.sl
seen 'All green'; echo; seen '2 of 2: say hello'; echo q) | XDG_DATA_HOME=$PWD/xdg NO_COLOR=1 '" exe str_cat
        "' --compiler '" str_cat compiler-path str_cat "' --docs pages --plain > screen.txt && cat screen.txt" str_cat sh
    end
    ok out "  --  twice 4 is 8" assert-contains out "  ok  twice 4 is 8\n  ok  twice (0 0)\n  ok  twice (3 6)\n\nWorth keeping: `2 *` is twice.\n\nAll green. Enter: the next one." assert-contains
    out "First steps, 2 of 2: say hello" assert-contains
    "xdg/l2-learn/progress" read-scratch "done one/double\n" assert-str=
end

test-each "a program with other definitions put in"
    # (in their place)
    ( "word a 1 end\n\nword b 2 end\n" "word a 3 end" 0 "word a 3 end\n\nword b 2 end\n" )
    ( "word a 1 end\n\nword b 2 end\n" "word a 3 end" 1 "word a 1 end\n\nword b 2 end\n" )
    # (new ones: imports, data before the words, words before the next that is there, or before main)
    ( "import stdlib.sl\n\nword b 2 end\n\nword main 0 end\n" "import str.sl\n\nconst N 1\n\nword a 1 end\n\nword b 3 end\n\nword z 9 end" 0
      "import stdlib.sl\nimport str.sl\n\nconst N 1\n\nword a 1 end\n\nword b 3 end\n\nword z 9 end\n\nword main 0 end\n" )
    ( "word a 1 end\n" "word b 2 end" 0 "word a 1 end\n\nword b 2 end\n" )
    ( "" "word b 2 end" 0 "word b 2 end\n" )
    ( "word b 2 end\n" "" 0 "word b 2 end\n" )
    # (the comment above goes along; one that stands alone stays)
    ( "# alone\n\n# old\n[*] -> [*]\nword a\n    1\nend\n" "[*] -> [*]\nword a\n    2\nend" 0 "# alone\n\n[*] -> [*]\nword a\n    2\nend\n" )
    ( "[* | int] -> [* | int]\nword a 1 + end\n[*\n | int] -> [* | int]\nR: [*] -> [* | int]\nword b 2 + end\n" "const X 1\n\n# more\n[* | int] -> [* | int]\nword b 3 + end" 0 "const X 1\n\n[* | int] -> [* | int]\nword a 1 + end\n\n# more\n[* | int] -> [* | int]\nword b 3 + end\n" )
    # (a string over lines, a quote and a # that begin nothing, end with a word after it)
    ( "const T \"x\nword a\n\"\n\nword a '\"' '#' drop drop end\n" "word a 1 end" 0 "const T \"x\nword a\n\"\n\nword a 1 end\n" )
    # (one that is not indented, with a comment in it; the next one may follow at once)
    ( "word a\n1 if 2 drop end 3\n# note\ndrop\nend\nword b 2 end\n" "word b 3 end" 0 "word a\n1 if 2 drop end 3\n# note\ndrop\nend\n\nword b 3 end\n" )
    ( "word a\n    1 end # one\n# of b\nword b 2 end\n" "word a 3 end" 0 "word a 3 end\n\n# of b\nword b 2 end\n" )
    ( "word a 1 end\nmust-use\n\nword b 2 end\n" "word b 3 end" 0 "word a 1 end\n\nmust-use\n\nword b 3 end\n" )
    let have:str new:str keep want:str in
        have new keep learn_merge let got:str in got want assert-str= got str_free end
    end
end

test-each "what differs between two programs"
    ( "word a 1 end\n\nword b 2 end" "# head\n\nword b 2 end\n\nword a 1 end\n" "" )
    ( "word a 1 end" "word a 2 end" "only in the first: word a\nonly in the second: word a\n" )
    ( "word a 1 end\n\nconst X 1" "word a 1 end" "only in the first: const X\n" )
    ( "relative struct A\n    field x i64\nend\n\ninline word b 1 end" "relative struct B\n    field x i64\nend\n\nword b 1 end" "only in the first: struct A\nonly in the first: word b\nonly in the second: struct B\nonly in the second: word b\n" )
    let a:str b:str want:str in
        a b learn_differs let got:str in got want assert-str= got str_free end
    end
end

test "a project is read: a step goes on with the program of the one before"
    project-docs open let l:Learn in
        l.wrong@ strlist_len 0 assert=
        l.lessons@ da_len 2 assert=
        # (after the lessons, wherever its link stands)
        l "one/hello" learn_find l swap learn_next let e:LearnExercise in
            e.name@ e.namen@ "twice" assert-str=
            e.title@ e.titlen@ "Step 1: twice" assert-str=
            e.lesson@ LearnLesson.project@ 1 assert=
        end
        l "sum/read" learn_find let e:LearnExercise in
            e.start@ e.startn@ "import stdlib.sl\nimport str.sl\nimport bufio.sl\n\nconst ONE 1\n\n[* | n:int] -> [* | m:int]\nword twice 2 * end\n\n[*] -> [* | n:int]\nword times ONE end\n\nword main 0 end\n" assert-str=
            e.solution@ e.solutionn@ "word twice 2 * end" assert-contains
            e.solution@ e.solutionn@ "word main 0 end" assert-not-contains
            e.part@ e.partn@ "[*] -> [* | n:int]\nword times" assert-starts-with
            e.input@ e.inputn@ "1\n2" assert-str=
            e.args@ e.argsn@ "10 x" assert-str=
        end
        l learn_free
    end
end

test "input and arguments are for a program that prints"
    project-docs
    "pages/projects/sum.md" STEPS "```l2 tests\n" "<!-- args: 1 -->\n\n```l2 tests\n" replace write-scratch 2drop
    open let l:Learn in
        l.wrong@ 0 strlist_get "```input and args are for ```output" assert-contains
        l learn_free
    end
end

test "a step goes on with one's own program"
    project-docs
    # (without one, with the page's)
    "--check sum/read" learn code 1 assert=
    "xdg/l2-learn/sum/read.sl" read-scratch "word twice 2 * end" assert-contains
    "--reset sum/twice" learn ok
    "xdg/l2-learn/sum/twice.sl" "import stdlib.sl\n\nconst MINE 7\n\nword twice dup + end\n\nword main 0 end\n\nimport test.sl\ntest \"twice\" 4 twice 8 assert= end\n" write-scratch 2drop
    # (the step before is not solved yet: not with it)
    "--reset sum/read" learn ok
    "xdg/l2-learn/sum/read.sl" read-scratch "MINE" assert-not-contains
    "--check sum/twice" learn ok
    "--reset sum/read" learn ok
    "xdg/l2-learn/sum/read.sl" read-scratch let t:str in
        t "const MINE 7" assert-contains t "word twice dup + end" assert-contains
        t "word times ONE end" assert-contains t "test " assert-not-contains
    end
    # (or with the page's, when one says so)
    "--take sum/read" learn ok
    "xdg/l2-learn/sum/read.sl" read-scratch let t:str in
        t "MINE" assert-not-contains t "word twice 2 * end" assert-contains
    end
end

test "a program that reads and has arguments"
    project-docs
    "xdg/l2-learn/sum" scratch-path mkdir_p ignore
    "xdg/l2-learn/sum/read.sl" "import stdlib.sl\nimport str.sl\nimport bufio.sl\nword main\n    0 64 br_new let r in while r br_line do parse_int drop 2 * 1 arg parse_int drop * puti cr end 2drop r br_free end\n    2 arg \"x\" streq not\nend\n" write-scratch 2drop
    "--check sum/read" learn ok
end

test "a program that writes a file does not write it here"
    project-docs
    "xdg/l2-learn/sum" scratch-path mkdir_p ignore
    "xdg/l2-learn/sum/read.sl" "import stdlib.sl\nimport fs.sl\nword main \"made.txt\" \"x\" file_write as int puti cr 0 end\n" write-scratch 2drop
    "--check sum/read" learn out "shall be: 20\n" assert-contains out "but it is: 0\n" assert-contains
    "made.txt" scratch-path exists? assert-false
end

test "a project's --list, --verify and --plain"
    project-docs
    "--list" learn ok
    out "one   " assert-starts-with
    out "\n\nProjects: a program each, built in steps\nsum                       0 of  2  ..\n\n0 of 4 exercises are done.\n" assert-ends-with
    "--verify sum" learn ok out "" assert-str=
    # (the last program is the example's)
    "examples" scratch-path mkdir_p ignore
    "examples/sum.sl" "word twice 2 * end\n" write-scratch 2drop
    "--verify sum" learn code 1 assert=
    out "sum/read: the last program and " assert-contains out "only in the second: word twice\n" assert-contains
    # (or prints the same, where the page says so)
    "pages/projects/sum.md" STEPS "\n<!-- example: the same output -->\n" str_cat write-scratch 2drop
    "examples/sum.expected" "20\n4\n" write-scratch 2drop
    "--verify sum" learn code 1 assert=
    out "sum/read: the last program's output and " assert-contains out "sum.expected differ\n" assert-contains
    "examples/sum.expected" "20\n40\n" write-scratch 2drop
    "--verify sum" learn ok out "" assert-str=
    "pages/projects/sum.md" STEPS write-scratch 2drop
    "--plain sum/read" "s\np\n" learn-typing ok
    out "sum: add numbers, 2 of 2: Step 2: read them\n\nIt reads numbers.\n\nYour task\n\nPrint twice" assert-contains
    out "It is started with the arguments: 10 x\n\nIt reads\n\n    1\n    2\n\nIt shall print\n\n    20\n    40\n" assert-contains
    out "A solution (what is new or changed)\n\n    [*] -> [* | n:int]\n    word times" assert-contains
    out "It is done" assert-not-contains
    # (what the page says at its end, when the last step is solved)
    "xdg/l2-learn/sum/read.sl" "import stdlib.sl\nword main \"20\" puts \"40\" puts 0 end\n" write-scratch 2drop
    "--plain sum/read" "q\n" learn-typing ok
    out "\nIt is done\n\nTry it with yours.\n\n- More.\n\nAll green." assert-contains
    "--take one/double" learn code 2 assert=
end
