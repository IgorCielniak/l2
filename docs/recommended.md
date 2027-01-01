# The recommended ways

L2 often has more than one word for a job, some because they are older, some because they are
the small steps the others are made of. This page names the one to take first. The other
documents and the examples use it too.

## In a word

| Job | Take | Rather than |
|---|---|---|
| say what a word takes and leaves | its effect on the line above, with types: `[*, text:str \| n:int] -> [* \| bool]` | a comment, or none |
| hold a value for more than two or three steps | `let a b in ... end` | `rot`, `pick`, `>r` |
| change it | `v x!`, `1 n+!` | a global |
| set a global, and back when the block is left | `during` ([control](reference/control.md#during)) | the old value kept by hand |
| a global | `global NAME:TYPE`: what goes into it is checked | `global NAME`, unless it holds anything |
| hand on its address | `&x` | a cell of `alloc` |
| choose one of two or three | `if ... elif ... else ... end` | `if` in `else` |
| choose by a value, a text or a variant | `match` | many `==` |
| ask whether it is one of a few | `c is? ['a'..'z' \| '_']` | `==` and `or` |
| go on only when the first is true | `a and-if b end`, `a or-if b end` | `and`, which runs both |
| count | `n for i in ... end`; `a b range i in ... end` from a up to b | a `while` with a counter |
| go through a list | `xs foreach ... end`, `xs foreach i in ... end` with the index | a loop with `da_get` |
| repeat while something holds | `while ... do ... end` | `begin` with `break` at its top |
| repeat until the middle says so | `begin ... again` with `break` | a flag |
| give back what was taken, on every way out | `defer ... end` | the same line before each `ret` |
| give it back only when the word fails | `defer on-failure ... end` | a flag |

## Data

| Job | Take |
|---|---|
| a text | `str`: `let s:str in`, `s.len`; two cells, the bytes are not copied |
| put a text together | `sprintf` (`fmt.sl`) for a line, a `strbuf` for more |
| things that belong together | `struct`, and `let p:Point in p.x@` |
| all its fields at once | `Point{ x: 3 y: 4 }` (`lang/fill.sl`): a field that is forgotten is an error |
| some of its fields as names | `let { x y }:Point in` |
| data that never changes | `const ORIGIN Point{ x: 0 y: 0 }`, `const SIZES [ 1 2 3 ]` |
| a number that is not any number | a type of its own: `type Port int` |
| one of several shapes | `variant`, with `match` |
| a row of values that grows | `dyn_arr.sl` (`da_`), `List(Person)` in the effect; of texts: `strlist`, `List(str)` |
| look up by a text | `smap.sl`; by a number: `hashmap.sl`; `Map(str int)` in the effect |
| memory of its own | `halloc` and `hfree` |
| much memory that goes at the same time | `arena-scope` |
| a block that is there all the time | `sized_global NAME BYTES` |

## What goes wrong

| Job | Take |
|---|---|
| a word that can fail | leave an error on top of the results, 0 when all went well: `-> [*, fd:Fd \| err:Err]` |
| look at it | `let fd err in err if ... end` right after the call |
| hand it on | `?ret` |
| make one | `EINVAL fail-ret` (the names are in `errno.sl`) |
| drop it on purpose | `ignore` (`drop` warns) |
| a raw system call's number | `syscall.NAME checked`, which leaves the value and the error |
| a search that may find nothing | leave 0, and say so: `-> [* \| p:ptr\|0]`; where 0 may be a value, a flag on top: `-> [*, n:int \| found:bool]` |
| a failure far down, handled far up, or code where nearly every word can fail | `throw`, and `try ... catch ... end` |
| throw the error a word left | `?fail "cannot save"` |
| find out what breaks when a call fails | `l2 db --fail FILE` |
| find where a changed version does something else | `l2 db --diff OLD NEW` |

## Code as a value

| Job | Take |
|---|---|
| hand a word to another | `&name` |
| the same with values of its own | `q( a b \| ... )`, freed with `qfree` |
| the same few lines in many places | a word; it is written into its caller when that is faster |
| a new piece of syntax | a macro, and a `compile-time` word when a macro cannot do it |

## At the same time

| Job | Take |
|---|---|
| wait for many things | tasks: `task-group ... end` (`taskgroup.sl`) |
| do the rounds of a loop on all cores | `xs parallel foreach`, `a b parallel range i in` (`parallel.sl`) |
| let something else go on beside it | a thread: `thread_spawn` and `thread_join` (`threads.sl`) |
| hand values from one to another | a channel (`chan_new`, `chan_put`, `chan_get`) |
| share a value | `mutex_lock` around it; `atomic_add` and its kind for one number |

## What the compiler can know

A word can say more of itself than its effect does, and the compiler holds it, or those who call it, to
that. The mark stands after the word's `end`.

| Job | Take |
|---|---|
| a result that nobody should drop | `must-use` (an error, an `Err`, needs none) |
| a word that gives the same for the same, and does nothing else | `pure`: the optimizer may make equal calls once |
| a word that must not allocate, or not call another | `no-alloc`, `never WORD` ([never.sl](reference/modifiers.md#promises-langneversl)) |
| data that is used with its lock held | `lock-guards` ([lock_guards.sl](reference/modifiers.md#data-that-belongs-to-a-lock-langlock_guardssl)) |
| tables that a program makes at its start | `prepared`: they are made while it is compiled ([prepared.sl](reference/modifiers.md#a-start-that-is-already-finished-langpreparedsl)) |
| a value that the caller has to free, or that lasts until the next call | `own`, `tmp` in the effect |

## All of it at work

```l2
import stdlib.sl
import str.sl
import fmt.sl
import fs.sl
import smap.sl
import lang/is.sl
import lang/short_circuit.sl

# Whether the byte is one of a word's.
[* | c:int] -> [* | bool]
word word-byte? is? ['a'..'z' | 'A'..'Z'] end

# Adds one to what the map has for the text.
[*, m:ptr | key:str] -> [* | m:ptr]
word count-one
    let m key:str in
        m key smap_find not if drop 0 end let n:int in m key n 1 + smap_set end
    end
end

# How often each word is in the text.
[* | text:str] -> [* | own m:Map(str int)]
word count-words
    16 smap_new 0 0 let text:str m from at in
        while at text.len <= do
            at text.len < and-if text.ptr at + u8@ word-byte? end not if
                at from > if m text.ptr from + at from - count-one m! end
                at 1 + from!
            end
            1 at+!
        end
        m
    end
end

# The words of the file, counted.
[* | path:str] -> [*, words:int | err:Err]
word report
    file_read ?ret
    let text:str in
        defer text str_free end
        text count-words let m in
            defer m smap_free end
            m "the" smap_find drop "the: %d\n" printf
            m smap_len
        end
    end
    0
end

word main
    "/tmp/l2-recommended.txt" let path:str in
        path "the cat and the dog and the bird" file_write if "cannot write" eputs 1 ret end
        defer path unlink ignore end
        path report let n err in
            err if "cannot read" eputs 1 ret end
            n "%d different words\n" printf
        end
        "/tmp/l2-no-such-file" report nip if "that one is not there" puts end
    end
    0
end
```

```output
the: 3
5 different words
that one is not there
```
