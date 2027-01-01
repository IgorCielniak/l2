# Kinds

Names for what a cell holds, and the check that uses them. (Part of the [language
reference](README.md).)

A kind is the type of a stack cell: what the cell holds. A word's
[effect](definitions.md#stack-effects) names the kinds it takes and leaves, and the compiler
checks each call against them. Kinds make no code: a program with them compiles to the same
assembly as without (but for the operators of floats, [below](#kinds-and-floats)).

- [How a kind is declared and used](#how-a-kind-is-declared-and-used)
- [What fits](#what-fits)
- [Kinds and floats](#kinds-and-floats)
- [Checkpoints](#checkpoints)
- [What a list, a map or an address holds](#what-a-list-a-map-or-an-address-holds)
- [Code given to a word](#code-given-to-a-word)

```l2
import stdlib.sl

struct Point field x int field y int end
type Meters int

[* | p:Point] -> [*]
word show-point let p in p.x@ puti " " write_buf p.y@ puti cr end end

[* | m:Meters] -> [*]
word show-meters as int puti " m" puts end

word main
  Point.size alloc as Point let p in
    3 p.x! 4 p.y!
    p show-point
    p Point.size free
  end
  12 as Meters show-meters
  0
end
```

```output
3 4
12 m
```

`5 as int show-meters` in it would be an error: `'show-meters' takes m:Meters, but gets an int;
write `as Meters` if it is one`.

## How a kind is declared and used

```
type Fd int                 # an int of its own: a file descriptor
type Span (ptr int)         # a tuple: two cells
type Stack(a) ptr           # a type that holds others: Stack(int), Stack(Point)
[*, fd:Fd, buf:ptr | n:int] -> [* | got:int]
word fd_read ... end
let p:Point xs:List(Point) in ... end
3 as Fd                     # the value on top taken as an Fd
```

The built-in kinds are `int`, `float`, `bool`, `ptr`, `str` (the tuple `(ptr int)`:
an address and a length) and `any`. The name of a `struct`, `cstruct`, `cunion` or
`variant` is the kind of a pointer to one, and an `enum`'s or `bits` type's name is a kind
of its own over `int`.

- `type NAME BASE` declares a kind over another one, `type NAME (K1 K2 ...)` a tuple, at the
  top level, before the kind is used in a `type`, a `let` or after `as` (an effect
  may name one declared later). Declaring a name again as the same kind is accepted.
- `type NAME BASE error` marks a kind whose values say that something failed. The library has one,
  `type Err int error` (core/core.sl): what a word that can fail leaves on top of its results, 0 when all
  went well, else a negative number (`[*, fd:Fd | err:Err]`; see
  [Errors](definitions.md#errors-ret-fail-ret-and-fail)). Behind a `|` it is an error in the value's place,
  `Fd|Err`, as a raw system call leaves it.
- An `Err` is told where it is dropped right after the call (`warning-must-use`), and where it is
  taken for a value: `open_file close` gives `close` the error, not the descriptor. A number literal
  fits it (0, `ENOENT neg`); `n as Err` makes one of another number, and `err as int` a number of it.
- `VALUE as KIND` in a word takes the top cell (the top N of a tuple of N) as of that kind.
- In an effect an item is `KIND` or `NAME:KIND`; one of a tuple stands for its cells:
  `[* | s:str] -> [*]` takes two.
- In a `let`, `NAME:KIND`; a kind of two cells is a local of two, as `str`
  ([`let` locals](locals.md#let-locals)), and one of three or more cells is an error.
- A program that defines a word named `type` or `as` keeps it: from there on the name is
  that word. A local named `as` or `type` is the local inside its block.

## What fits

The stack check knows the kinds of the cells it follows, through locals, branches, loops
and stack words. What a word is given and cannot take is an error (`error[warning-kinds]`):

| Asked for | What fits |
|---|---|
| no kind, `any` | everything (and a value whose kind is not known fits everywhere) |
| `int`, `bool` | each other, a number literal |
| `ptr` | an address of any kind, the literal 0 |
| a struct's or variant's name | that one, `ptr`, the literal 0; not another struct's, nor a word's address (`&NAME`), nor the address of a text (`str`): that one needs `as` |
| `ptr(int -> int)` | a word's address (`&NAME`), `ptr`, the literal 0; not a struct's |
| `ptr(float)`, `List(int)` | the same, `ptr` or `List` without a type in brackets; not `ptr(int)`, not `List(str)` |
| `float` | `float`, the literal 0, a literal as large as a float's bits (`0x3ff0000000000000`) |
| `type Fd int` | `Fd`, a number literal; not an `int` (`n as Fd` says it is one) |
| a kind others are made over (`type Socket Fd`) | those too, through any number of steps; not the other way round, and `type File Fd` does not fit `Socket`. (`int` and the other built-in kinds still need `as`.) |
| an `enum`'s name | its own; a `bits` type's also the literal 0 |
| a tuple | its own cells, or cells that fit its parts; not another tuple of a name |

- An output that is the same letter as an input has that input's kind: `pass [* | a] -> [* | a]` of a
  `Point` leaves a `Point`. An input with a kind keeps it when the argument's is not known.
- A field's words have its type's: `Point.x@` takes a `Point` and leaves an `int`, a `float`
  (`f32`, `f64`), a `ptr` or an `int` (`u8`); one given by a width (`field x`) has none.
- A `let` name without a kind has that of what is stored in it.
- Another kind stored in a local that has one (`5 let p:Point in`, `7 p!`) is an error too; `as` says that it is meant.
- Other findings are warnings (`warning[warning-kinds]`): two values that do not go together (`1.5 2 +`, two addresses
  added), a text's length where a number is asked (`"abc" puti`), an argument at the REPL's
  prompt. `-W no-kinds` turns all of them off.
- An address that is certainly 0 (a literal, a const, a local that holds nothing else, a pointer in the branch where it was
  found to be 0) is told where a word surely reads or writes there: `@`, `!`, `u8@`, `u8!` and the like, `+!`, `cell@`, `memcpy`,
  `memset`, a struct's field (`warning-address-zero`). A 0 that is passed on is not: `0 free`. Dividing by such a 0 is
  `warning-divide-by-zero`. Where it is meant, `0 as ptr @` and `0 as int /` are not checked.
- `p 0 n memset` has C's order: `memset` takes [addr len value], and a length that is certainly 0 is told, as it fills nothing.
- `&total @` of a global reads the code of the word `total`, not its value: `warning-global-code`. A global's name alone is
  its value's address: `total @`.
- `!` takes [addr value]. An address stored at a number is told as swapped, with what to write: `0 total !` is `total 0 !` or
  `0 total!`.
- A text is two cells, so `"abc" puti` prints its length and leaves its address, and `"a" "b" ==` compares an address with a
  length: both are told.
- What prints or writes a number (`puti`, `int>str`, `strbuf_append_int`) takes an `int`: a float, an address, a struct
  and a kind over `int` are told. `pid as int puti` prints one that is meant.
- `+ - *` and the other integer operators warn on a float, on two addresses (their
  difference is an `int`) and on two different kinds; an address and an offset make a `ptr`, and `%` and
  `shr` of an address an `int`.
  Comparisons take two of a family, or a literal. `if`, `while` and `for` warn on a float.
- After a test of a value against 0 (`dup 0 == if`, `dup 0 < if`, `dup if`, `p 0 == if` of a
  local) an address is 0 or an `int` in the branch where it is none, and a kind over `int`
  below 0 has no kind there: `syscall.open dup 0 < if ret end` may return the error as an `int`.
- A C function's integer parameter (`int`, `long`, `size_t`, ...) takes a kind over `int` too,
  as C has no such kinds: an `Fd` goes to `extern int isatty(int fd)`. An L2 word's `n:int`
  does not take it.  Its integer result goes to an L2 word's `fd:Fd` without `as`, also
  through a local without a kind; elsewhere it is an `int` (what is computed from it too).
  A C enum's result, or one of a type that names a kind, has that kind.
- `core/linux.sl` (so `stdlib.sl`) has `type Fd int`, a file descriptor, which the words of
  `core/io.sl`, `fs.sl`, `net.sl` and the others take and leave. A program's own descriptors are
  made over it: `type Socket Fd`.
- `core/linux.sl` also has `type Pid int`, a process's or a thread's id: what `fork`,
  `cmd_spawn` and `getpid` leave, `waitpid` and `kill` take. A number read from a
  text or a file is one with `as Pid`.
- Code comes in two kinds. A quotation is a `Quot` (lang/quot.sl's struct): `q( ... )`, `quot`,
  `curry` and `compose` make one, and `qcall`, `task_start`, `sort_by`, `da_map` and others ask
  for one. A word's address is a `ptr(... -> ...)`: `&NAME` makes one, and `call`, `quot`,
  `thread_spawn`, `sched_spawn` and `gen_new` ask for one. Neither fits the other: `&fetch task_start`
  is an error that says to write `q( fetch )` or `&fetch quot`. A word of your own says
  it the same way: `[*, list:ptr | f:(int -> )] -> [*]`, with what it calls the code with, see
  [Code given to a word](#code-given-to-a-word).
- A call of a word whose effect varies (`[*, ... | q:Quot] -> [*, ...]`) has the inputs after its `...` checked.
- `&x` of a local is a `ptr`, and what is read through it (`&x @`) has the local's kind. `&p`
  where `p` holds a `Point` does not fit a `Point`: write `p`. An address of a local that is
  still on the stack at its block's `end` is told as `warning[warning-local-address]`
  ([locals](locals.md#the-address-of-a-local-x)).
- Compile-time words and those the stack check gives up on are not checked, but for a number,
  a word's address or a quotation given right before a word that asks for the other of the two
  (`&w qcall`).

`-W no-kinds` turns the warnings off (a library's about kinds too), `--check` makes them errors, and they go with the
stack check (`--no-stack-check`).

## Kinds and floats

With `float.sl` imported, `+ - * /` and `== != < > <= >=` on two values known to be floats are
the float words: `x x * y y * + fsqrt` compiles as `x x f* y y f* f+ fsqrt`. Known are float
literals, names, inputs and outputs of kind `float` (or of a kind made over it), `as float`, struct
fields `f32` and `f64`, a local whose first value was a float, and what stack words and branches
carry of them. The choice is made where the operator is read, so a word used before its definition
is not known there: if the stack check finds later that both sides are floats, that is an error
(`kind-float-late`). A float and an integer are never converted: that is a warning, write
`2 int>float` or `2.0`.

## Checkpoints

A checkpoint, a comment that starts with `#:`, says what a word's stack holds at that place,
written as one side of an effect: the word's own cells, its inputs included, the top one last.
It makes no code; the compiler warns (`warning[warning-stack-checkpoint]`) when the depth or a
kind is another:

```
[*, w:int | h:int] -> [* | int]
word area
    over over    #: [*, w:int, h:int, w:int | h:int]
    * nip nip    #: [* | area:int]
end
```

`any` fits every cell. An item with a kind also gives it to a cell whose kind is not known from
there on. After `...` only the cells on top are listed: `#: [*, ... | s:str]`. In a word that the
stack check does not follow (one with a varying effect, say) a checkpoint is a warning of its own,
as nothing can be said there. `#:` without a `[` after it is a plain comment.

`l2s --emit-kinds FILE` lists a program's kinds, a line each: `NAME FORM BASE CELLS PARTS`
(`Span tuple Span 2 ptr,int`). A wrong declaration or an unknown name in a `type`, a `let`
or after `as` is `error[parser-kind-invalid]`.

## What a list, a map or an address holds

A type in brackets says what is inside: `List(Person)`, `List(str)`, `Map(str int)`,
`ptr(float)`. It can be written wherever a type can: in an effect, after `as`, in a `let`, as a struct's
field and inside another (`List(List(int))`).

```
[* | people:List(Person)] -> [* | sum:int]
word ages
    0 swap foreach let p:Person in p.age@ + end end
end
```

- `[*, xs:List(a) | v:a] -> [* | xs:List(a)]`: a letter is one type in the whole call. `da_push` on a `List(Person)`
  takes a `Person` and leaves the `List(Person)`, `da_get` gives a `Person`, and a `Dog` there is an error.
- `@` on a `ptr(float)` gives a `float`, `!` takes one, and `p 8 +` still is a `ptr(float)`.
- `type NAME(a) BASE` and `type NAME(k v) BASE` make such types. The bracket touches the name: `type Span (ptr int)` is
  a tuple. `type Points List(Point)` is a name for one: it fits where a `List(Point)` is asked, and a word that gives back what it was
  given gives a `Points`.
- Without brackets nothing is known of what is inside, and nothing of it is checked: `List` fits a `List(int)` and the other way
  round. `List(any)` says that this is meant. A warning tells the effects of a file
  that leave them out (`-W no-bare-types`: none); a plain `ptr` is told only with `-W bare-types`.
- A list from dyn_arr.sl has elements of one cell. A list of texts is a `List(str)`, two cells for each: it has the `strlist_`
  words, and `da_push` on it is an error (`as List(any)` for its cells).

The types of the library: `List(a)` (dyn_arr.sl), `Arr(a)` (`[1 2 3]`, arr.sl), `Map(k v)` (hashmap.sl; smap.sl's is `Map(str v)`),
`SortedMap(v)` (sortedmap.sl), `Set(a)` (set.sl), `Queue(a)` (deque.sl), `PriorityQueue(a)` (pq.sl), `BufReader` (bufio.sl),
`Lru(v)` (lru.sl) and `Gen(a)` (gen.sl). [`foreach`](control.md#foreach) knows from them how to go over what it is given.

## Code given to a word

A word that takes a quotation or a word's address says in its effect what the code is called
with: the code's own effect in round brackets, `ptr` in front of it for a word's address.

```l2
# Sorts the n cells at addr by cmp, which leaves a negative number when a goes first.
[*, arr:ptr, len:int | cmp:(a a -> order:int)] -> [*]
```

The code given is then checked where it is given:

```l2
xs 5 q( drop drop ) sort_by
```

```text
error[warning-stack-effect]: the quotation takes 2 cells and leaves 0, but 'sort_by' calls its `cmp` as (a:any b:any -> order:int)
```

- A struct's field has it as its type: `field cells (sb:ptr row:int col:int -> ptr)` holds a
  quotation, `field done ptr(Table -> )` a word's address. What is stored with `t.cells!` is
  checked.
- `...` on both sides, `fn:(... int -> ...)`, is for code that may work with what
  lies below, as with one that counts what it is given: only the difference in cells is checked.
- The kinds in it are the kinds of what the code is given: in a `q( ... )` they are known as
  a word's inputs are, and a word's own effect must fit them. An `int` there also fits the program's own enum
  or kind over `int`: a library cannot name them.
- The cells a quotation takes along (`curry`, `q( n | ... )`) are counted.
- A `Quot` or a `ptr` without an effect of its own is not checked.
- Checked are a `q( ... )`, `&WORD` and `&WORD quot`, also through `dup`, `swap`, a local or `curry`. Code that a
  call or a field leaves is not known, and not checked.
- [lang/hook.sl](stdlib.md#hooks-langhooksl)'s `is` is checked in the same way.
