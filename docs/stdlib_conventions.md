# Standard library conventions

The rules below hold across the modules in `stdlib/`. New words follow them, so a
name says how to use a word before you read its comment.

## Imports

`import stdlib.sl` brings in `core/core.sl`, `core/mem.sl` and `core/io.sl`: the stack, arithmetic,
memory, the basic string words (`strlen`, `streq`, `strcmp`, `index_of_byte`) and
console and descriptor I/O. Every other module is imported by its path below `stdlib/` (`import str.sl`,
`import lang/enum.sl`, `import web/server.sl`, ...), and each imports what it needs itself.

## Where a file goes

- What would be of use in somebody else's program is in `stdlib/`: `core/` for what `import stdlib.sl`
  gives and the words that open and close blocks, `lang/` for what adds to the language, `sqlite/`,
  `tui/`, `web/` and `bpf/` for these fields, and beside the folders what many programs use.
- A file of a folder has no name that one beside the folders has: an import looks next to its own
  file first.
- What belongs to one of our tools is in `tools/`. A tool with several files has a folder, in it
  `main.sl`; what several tools share is in `tools/shared/`.

## Names

- Words that run in the program are snake_case: `str_copy`, `path_join`.
  Compile-time words are kebab-case: `ct-store-get`, `meta-token`.
- A word that answers yes or no ends in `?`: `starts_with?`, `hm_contains?`, `is_dir?`.
- A word that changes its input in place ends in `!`: `to_upper!`. Words
  that read or write a cell or a field may end in `@` or `!` (`be32@`). A word for a value in memory
  that is no cell says its kind and its bits: `u8@`, `i16@`, `u32!`, `f32@`. No such word has one letter
  before its `@` or `!`: a local of that name would hide it (`c!` sets a local `c`).
- A word that stores at a place takes the object, then the place, then the value: `arr i x da_set_at`,
  `m key value hm_set`. One whose place is an index ends in `_at`, one for a vector's lane in
  `_lane`. A word for an address takes the object, then the index: `arr i arr_addr`.
- A word that only asks a container takes it off the stack: `da_len`, `hm_find`, `iset_contains?`. One
  that changes it leaves it, under what else it gives: `da_push`, `bitset_add`, `da_pop`, `hm_remove`.
  A store at a place leaves nothing, like `!`: `da_set_at`.
- Each container has one prefix, and the same verbs:

  | Container | Prefix |
  |---|---|
  | list literal (`[ ... ]`, `{ ... }`) | `arr_` |
  | growable array (`dyn_arr.sl`) | `da_` |
  | hash map | `hm_` |
  | sorted map | `sm_` |
  | sets of integers, of strings | `iset_`, `sset_` |
  | deque | `dq_` |
  | priority queue | `pq_` |
  | string list; one that owns its strings | `strlist_`; `strs_` |
  | the last N cells of a series | `ring_` |
  | string buffer | `strbuf_` |

  The size is `_len`, the capacity `_cap`, removal `_remove`, lookup `_find`,
  membership `_contains?` and emptiness `_empty?`. Getters have no `@` (`strbuf_len`, not `strbuf_len@`).
- Words named after a C function keep the C name and behave like it: `strlen`,
  `strcmp`, `memcpy`, `getenv`, `fork`, `htons`.
- A new module is added to `stdlib/find_all.sl`, so that `l2 find '3 4 -> 7'` looks in it;
  one whose words are no use there (they are for files, or change the program) goes in
  `NOT_SEARCHED` in `tools/l2tests/test_find.sl` instead.
- Words whose names start with `__`, and those in a `private ... end` block, are a module's own: no
  other file sees them ([Private names](reference/definitions.md#private-names)). A name that starts
  with one `_` is shared by files of the library. It can change without notice; don't call it.

## Effects and comments

- Every word has its effect on the line above it, with types, and with a name for each value whose
  meaning the type does not say: `[*, arr:ptr, i:int | x:int] -> [*]`.
- The comment above that says what the word does, in a sentence or two, and what is special. It does
  not repeat the effect. `l2 docs` shows both.

## Strings

- A string is two cells: an address and a length. Paths and other strings passed
  to the stdlib need no NUL terminator; the words that call the kernel copy the
  path when they need one.
- Effects say whose memory a value is: `own` in front of a name for what the
  caller has to free (on an input: what it gives away), `tmp` for what a later call
  overwrites, nothing for the rest. See [Who frees
  it](reference/definitions.md#who-frees-it-own-and-tmp).
- A word that makes a new string returns a heap string (`own`): free it with `str_free`.
  This covers `str_copy`, `str_cat`, `replace`, `join`, `sprintf`,
  `strbuf_detach`, `file_read` and every other such word.
- A word that returns part of its input (`trim`, `split` fields, `path_base`,
  regex groups) makes no copy. Its result is valid as long as the input is.
- A few words write to a buffer that their next call overwrites (`tmp`): `int>str`,
  `int>hex`, `int>base` and `uint>str`. Copy the result with `str_copy` to keep it.
- A word that keeps an input without owning it (`strlist_push`, `err_new`, a quotation
  that holds an address) says in its comment how long the memory has to live.
- `alloc`/`free` is a separate allocator, which maps memory from the system. Never
  free a string with the other allocator's word.

## Errors

- A word that can fail leaves an error on top of its results, `-> [*, fd:Fd | err:Err]` or
  `-> [* | err:Err]`: 0 when all went well, else a negative number. For the system's errors
  it is `-ENOENT` and its like (errno.sl).
- A module's own errors are constants below -1000, with names, and its comment says what
  they mean.
- The values under an error are 0, as `?ret` and `fail-ret` leave them: a caller who drops
  the error with `ignore` has an empty text or a 0, and nothing to free.
- Hand an error on with `?ret`, and make one with `ENOENT fail-ret`. A plain `ret` with an
  error does not run a `defer on-failure`.
- Such a word needs no `must-use`: an error that is dropped is a warning by itself. The
  comment does not repeat that the word can fail. It says what is special: `-ENOENT when it
  is not there`.
- A flag on top says only found or not (`parse_int`, `hm_find`), and an address that may
  be missing is `ptr|0`. Neither has a reason to tell. A flag is named `found` or `ok`, and is
  true when there is a value; an error is named `err`, and is true when something went wrong.
- A raw system call (`syscall.NAME`) leaves the kernel's one number, `X|Err`: `checked`
  makes a value and an error of it.
- An exit code stays one number: `wait_code`, `cmd_run`, `sh`.

`sqlite/sqlite.sl` and `sqlite/write.sl` are an exception: their words throw (except.sl), an error record with a code and
a text. Any read of a value may come upon a damaged page, so nearly every word can fail,
also those in the condition of a loop. An error that has to be looked at after each of
them would be overlooked, and wrong data taken for right. Such a module says at its top
that it throws, and gives its codes names.

## The return stack

A word that reads, takes or leaves cells of its caller's return stack says so with
an `R:` effect after its data stack effect: `>r` has `[* | any] -> [*]  R: [*] -> [* | any]`.
`--check-rstack` checks every word against it, and every module compiles clean
under it.

## Name clashes

All words share one namespace, and a redefinition replaces a word everywhere,
including inside the stdlib (`[warn] redefining word NAME`). Two ways to deal
with it:

- `import str.sl as s` puts the module's words under `s.` (`s.trim`). The module's
  own calls keep using its words, so a program word of the same name can't
  change them.
- `priority 1` before a definition replaces a stdlib word on purpose, for every
  caller.
