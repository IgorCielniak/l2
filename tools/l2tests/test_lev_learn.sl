# test_lev_learn - the lessons in lev (tools/lev/lessons.sl: :learn), without a
# terminal: the list, the page beside one's file, the tests that run as one
# types, hints, the next exercise.  How a page is read is test_learn.sl's.

import ./tools_support.sl

global g_lev_tool           # the editor this test built (a path), or 0

const DOUBLE "## Numbers

What a `cell` is.

### Try it: twice a number

<!-- exercise: double -->

Leave twice the number.

```l2 start
import stdlib.sl

word double
    # your code goes here
end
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
2. Two of them.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

word double
    2 *
end
```

Worth keeping: `2 *` is twice.

</details>

"

const HELLO "### Try it: say hello

<!-- exercise: hello -->

Print two words.

```l2 start
import stdlib.sl

word main
    \"hello\" puts
    0
end
```

```output
hello
you
```

<details>
<summary>Hints</summary>

1. Use `puts`.
2. Use it twice.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

word main
    \"hello\" puts \"you\" puts
    0
end
```

Worth keeping: a line for each `puts`.

</details>
"

# (a program built in two steps)
const STEPS "# sum: add numbers

## Step 1: twice

About twice.

### To do

<!-- exercise: twice -->

`twice` shall leave twice its number.

```l2 start
import stdlib.sl

word twice
end

word main 0 end
```

```l2 tests
import test.sl

test \"twice\" 4 twice 8 assert= end
```

1. A nudge.
2. `2 *`.

```l2 solution
word twice
    2 *
end
```

## Step 2: read them

### To do

<!-- exercise: read -->

Print twice each number.

```l2 start
import str.sl
import bufio.sl

word times 1 end
```

<!-- args: 10 -->

```input
1
2
```

```output
20
40
```

1. `br_line`.
2. `1 arg`.

```l2 solution
word times 1 arg parse_int drop end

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
"

global g_project            # the pages have the project too

# lev in the scratch directory with `-c \"learn ARGS\"` and the keys (a line
# each, what runs waited for after it); `out` is the screen.
[*, args:ptr, len:int, keys:ptr | len:int] -> [*]
word lev-on
    let what:str keys:str in
        "pages/tutorials" scratch-path mkdir_p ignore
        "pages/README.md" "(tutorials/one.md) (tutorials/two.md)" write-scratch 2drop
        "pages/tutorials/one.md" "# First steps\n\n" DOUBLE str_cat HELLO str_cat write-scratch 2drop
        "pages/tutorials/two.md" "# Next steps\n\n## More\n\n" HELLO str_cat write-scratch 2drop
        g_project @ if
            "pages/projects" scratch-path mkdir_p ignore
            "pages/README.md" "(tutorials/one.md) (projects/sum.md)" write-scratch 2drop
            "pages/projects/sum.md" STEPS write-scratch 2drop
        end
        g_lev_tool "lev" _sup_tool dup strlen cmd_new 120000 cmd_timeout cmd_tied
        "--screen" cmd_arg "46x120" cmd_arg "-u" cmd_arg "NONE" cmd_arg "--keys" cmd_arg keys cmd_arg
        "--compiler" cmd_arg compiler-path cmd_arg "-c" cmd_arg "learn " what str_cat cmd_arg
        "L2_ROOT" root cmd_env "LEV_CLIPBOARD" "internal" cmd_env "XDG_STATE_HOME" "state" scratch-path cmd_env
        "L2_LEARN_DOCS" "pages" scratch-path cmd_env "XDG_DATA_HOME" "xdg" scratch-path cmd_env
        scratch cmd_cwd run ok
    end
end

# What is in the file of the first exercise.
[*] -> [*, text:ptr | len:int]
word file "xdg/l2-learn/one/double.sl" read-scratch end

test "the list of the lessons"
    "" "" lev-on
    out "L2, step by step\n\n  First steps                                   ..           0 of 2\n      . twice a number\n      . say hello\n  Next steps                                    .            0 of 1\n\n0 of 3 exercises are done" assert-starts-with
    # (Tab shows the other one's)
    "" "2j\t" lev-on out "  First steps                                   ..           0 of 2\n  Next steps                                    .            0 of 1\n      . say hello\n" assert-contains
    # (Enter opens the lesson, or the exercise)
    "" "\r" lev-on out "one 1 of 2: 0 of 2 green" assert-contains
    "" "j\r" lev-on out "one 2 of 2: not done" assert-contains
end

test "an exercise: the page and the file, results as one types"
    "one" "\n" lev-on
    out "First steps " assert-starts-with out "What a `cell` is." assert-contains out "Leave twice the number." assert-contains
    out "word double" assert-contains
    out "test \"twice 4 is 8\"  => expected: 8, actual: 4" assert-contains
    out "( 3 6 )  => (3 6) expected" assert-contains
    out "one 1 of 2: 0 of 2 green" assert-contains
    # (one begins to write on the line that says so)
    "one" "S1 *\e\n" lev-on out "    1 *" assert-contains out "one 1 of 2: 0 of 2 green" assert-contains
    file "    1 *\n" assert-contains
    "one" "Szork\e\n" lev-on out "!! line 4: unknown word 'zork'" assert-contains
    "xdg/l2-learn/progress" scratch-path exists? assert-false
    # (another way than the page's: that one beside it)
    "one/double" "Sdup +\e\n" lev-on out "one 1 of 2: done" assert-contains
    out "Worth keeping: `2 *` is twice." assert-contains out "The usual way" assert-contains out "\n        2 *  " assert-contains
    "one/double" "Slet x in x x + end\e\n" lev-on out "A shorter way" assert-contains
    # (and all is green: kept, and Enter opens the next one)
    "one/double" "S2 *\e\n" lev-on
    out "one 1 of 2: done" assert-contains out "All green. Enter opens the next one." assert-contains
    out "twice 4 is 8\"  => passed" assert-contains out "( 3 6 )  => passed" assert-contains
    "xdg/l2-learn/progress" read-scratch "done one/double\n" assert-str=
    "one/double" "\n\r\n" lev-on out "one 2 of 2: not done" assert-contains
    # (what one wrote is there the next time, and the lesson goes on after it)
    "one" "\n" lev-on out "one 2 of 2: not done" assert-contains
    out "=> line 2 is missing: you" assert-contains
end

test "an exercise that prints"
    "two" "\n" lev-on out "It shall print" assert-contains out "=> line 2 is missing: you" assert-contains
    "two" "o\"you\" puts\e\n" lev-on out "=> it prints what it shall" assert-contains out "two 1 of 1: done" assert-contains
    # (after the last one comes the list)
    "two" "\n\r" lev-on out "That was the last exercise" assert-contains out "#            1 of 1" assert-contains
    "two" ":%d\riimport stdlib.sl\rword main \"hello\" puts 0 @ end\e\n" lev-on
    out "!! segmentation fault" assert-contains
end

test "hints, one more each time, then the solution"
    "one" "gh" lev-on out "Hint 1 of 2" assert-contains out "A nudge." assert-contains out "Two of them." assert-not-contains
    "one" "ghgh" lev-on out "Two of them." assert-contains out "A solution" assert-not-contains
    "one" "ghghgh" lev-on out "A solution " assert-contains out "        2 *" assert-contains
    "one" ":learn solution\r" lev-on out "Two of them." assert-contains out "        2 *" assert-contains
    # (the next exercise begins without)
    "one" "gh]e" lev-on out "Hint" assert-not-contains
end

test "next, before, reset, page and try"
    "one" "]e\n" lev-on out "one 2 of 2: not done" assert-contains
    "xdg/l2-learn/progress" read-scratch "skipped one/double\n" assert-str=
    "two" "[e" lev-on out "one 2 of 2" assert-contains
    "one/double" "[e" lev-on out "this is the first exercise" assert-contains
    # (the file as at the start, and u what was there)
    "one/double" "S1 1 *\e\n:learn reset\r\n" lev-on file "    # your code goes here\n" assert-contains
    out "one 1 of 2: 0 of 2 green" assert-contains
    "one/double" "S1 1 *\e\n:learn reset\r\nu\n:wa\r" lev-on file "    1 1 *\n" assert-contains
    "one/double" ":learn page\r" lev-on out "<!-- exercise: double -->" assert-contains
    "" "t\n" lev-on out "word main  => 0  prints 5" assert-contains
    "xdg/l2-learn/try.sl" read-scratch "# A place to try things out" assert-starts-with
    "three" "" lev-on out "learn: there is no lesson three (:learn lists them)" assert-contains
    "" ":learn off\r" lev-on out "there is no lesson off" assert-contains
end

test "tests that were changed do not count"
    "one" "Sdrop 8\e/test-each\rdG\n" lev-on
    out "the tests are not the page's any more" assert-contains
    "xdg/l2-learn/progress" scratch-path exists? assert-false
    # (they are the page's again the next time)
    "one" "\n" lev-on out "( 3 6 )  => (3 6) expected" assert-contains
end

test "a program that crashes or never ends: said in plain words, and one goes on"
    "one" ":live limit 300\rSbegin again\e\n" lev-on out "What happened" assert-contains out "It ran and ran, so it was stopped." assert-contains
    out "one 1 of 2: 0 of 2 green" assert-contains
    "one" "Sdouble 1 +\e\n" lev-on out "A word calls itself again and again." assert-contains
    out "!! native stack overflow" assert-contains
    "one" "S0 @\e\n" lev-on out "It crashed: it read or wrote at a place that" assert-contains
    # (also when the signal that stops it was ignored where lev was started)
    25 signal_ignore ignore
    "one" "Sbegin \"0123456789012345678901234567890123456789\" puts again\e0\n" lev-on out "It printed and printed, so it was stopped." assert-contains
end

test "a crash mended: its words are gone, and it is done"
    "one" ":live limit 300\rSbegin 1 puti again\e\nS2 *\e\n" lev-on out "What happened" assert-not-contains out "one 1 of 2: done" assert-contains
    "two/hello" ":live limit 300\r:%d\riimport stdlib.sl\rword main begin \"x\" puts again end\e\n" lev-on out "It ran and ran, so it was stopped." assert-contains
    "two/hello" ":live limit 300\r:%d\riimport stdlib.sl\rword main begin \"x\" puts again end\e\n:learn reset\ro\"you\" puts\e\n" lev-on out "two 1 of 1: done" assert-contains
end

test "a narrow screen has the page above"
    "one" ":set nonu\r:q\r" lev-on
    code 0 assert=
end

test "a project: a step goes on with one's own program, and is given what it reads"
    1 g_project!
    "" "" lev-on out "      . say hello\n\nProjects: a program each, built in steps\n\n  sum: add numbers                              ..           0 of 2\n\n0 of 4 exercises are done" assert-contains
    "sum" "\n" lev-on out "sum: add numbers " assert-starts-with out "Step 1: twice" assert-contains
    out "sum 1 of 2: not done" assert-contains out "=> expected: 8" assert-contains
    # (without step 1 done, step 2 has the page's program)
    "sum/read" "\n" lev-on
    out "It is started with the arguments: 10" assert-contains out "It reads" assert-contains
    out "sum 2 of 2: not done" assert-contains
    "xdg/l2-learn/sum/read.sl" read-scratch "word twice\n    2 *\nend" assert-contains
    # (with it, one's own; and the page's with :learn take, u takes that back)
    "sum/twice" "/^word twice\rodup +\e\n" lev-on out "sum 1 of 2: done" assert-contains
    "sum/read" ":learn reset\r\n" lev-on
    "xdg/l2-learn/sum/read.sl" read-scratch "word twice\ndup +\nend" assert-contains
    "sum/read" ":learn take\r\n" lev-on
    "xdg/l2-learn/sum/read.sl" read-scratch "word twice\n    2 *\nend" assert-contains
    # (the page shows what is new, and the program is given its text and argument)
    "sum/read" ":learn solution\r" lev-on out "what is new or changed" assert-contains
    out "word times 1 arg parse_int drop end" assert-contains
    "sum/read" ":%d\riimport stdlib.sl\rimport str.sl\rimport bufio.sl\rword main\r0 64 br_new let r in\rwhile r br_line do\rparse_int drop 2 * 1 arg parse_int drop * puti cr\rend\r2drop r br_free end 0\rend\e\n" lev-on
    out "=> it prints what it shall" assert-contains out "sum 2 of 2: done" assert-contains
end

test "a program that writes a file does not write it here"
    1 g_project!
    "sum/read" ":%d\riimport stdlib.sl\rimport fs.sl\rword main\r\"made.txt\" \"x\" file_write as int puti cr 0\rend\e\n" lev-on
    out "but it is: 0" assert-contains
    "made.txt" scratch-path exists? assert-false
end
