# The compile-time API

The words compile-time code can call: to look at the program being compiled, to
read and change its tokens, and to add definitions to it. (Part of the
[language reference](README.md).)

- [Compile-time hooks](#compile-time-hooks)
- [Compiler events](#compiler-events)
- [List operations](#list-operations)
- [Map operations](#map-operations)
- [nil](#nil)
- [String operations](#string-operations)
- [Token stream manipulation](#token-stream-manipulation)
  - [Rewrites](#rewrites)
  - [Deterministic random numbers](#deterministic-random-numbers)
  - [Control frames, operations, and labels](#control-frames-operations-and-labels)
- [Parser stream](#parser-stream)
- [Tokenizer and source cursor](#tokenizer-and-source-cursor)
- [Imports and custom frontends](#imports-and-custom-frontends)
- [Quotations and syntax](#quotations-and-syntax)
- [Assembly output control](#assembly-output-control)
- [Assertions and errors](#assertions-and-errors)
- [Diagnostics](#diagnostics)
- [Definitions](#definitions)
- [User-defined modifiers](#user-defined-modifiers)
- [Eval](#eval)
- [Macros](#macros)
- [Language packs](#language-packs)
- [Other words](#other-words)

Compile-time code is code that runs while the program is compiled: a word run with
`compile-time NAME`, an immediate word, a macro's body, an event's handler, a
modifier. l2s compiles it to native code and calls it. Unless an entry says
otherwise, the words here are compile-only: they exist only in compile-time code.

Compile-time code has a stack of values of its own, not of plain cells: a value is
an integer, a string, a list, a map, a token, a piece of quoted source (a Syntax), a
handle or nil. A string is one value here, not two cells.

A string literal, and a string that a word here leaves, is that one value. What a word
gets depends on the word:

| called | a string is |
|---|---|
| a word of this page, an immediate or compile-only word, a macro | the one value |
| a word whose effect has a `str`, or the two cells next to each other, `addr:ptr, len:int` (the names do not matter, the kinds do), as those of the library have | its address and its length, at any place of the inputs |
| an `:asm` word | its address and its length |
| any other word, and one that asks `CT` | the one value |

So `"q.txt" exists?` and `"a" "b" path_join` work as in a program. `dup` and `swap` move
the one value where a program needs `2dup` and `2swap`; `let s in` names it. `let s:str in`, `s!`
and a field of type `str` take the one value and the two cells, such as those `path_join` leaves,
and keep cells, as in a program. What a library word leaves is cells: `cells>string` makes a
string of them. Mark a word of such code
`compile-only`: the checks read any other word as the program's, where a literal is two cells.

Stack effects are written as elsewhere in the reference: `[*, a:any | b:any] -> [* | c:any]`
takes `a` and `b` (`b` on top) and leaves `c`; `||` separates alternative effects.
Entries one after the other share the text below them.

The library's words run here as in a program, on cells: `getenv` leaves an address, a
length and a flag, and `cells>string` makes the string of the first two. The environment
is l2s's own (`getenv`, `envp`, and what a command started here inherits). The build cache
knows the variables `getenv` was asked for: with another value, or set when it was not, the
program is compiled again; a compile that reads `envp` is not kept. Nor is one whose compile-time
code reads files, directories, the clock (an event's times too) or random numbers, starts processes, or
writes a file: it is made again each time. There are no arguments:
`argc` is 0, `argv` and `argv@` are errors, except in the REPL and in code evaluated by a program
(`--ct-run-main` runs `main` as a program, with the arguments `--ct-argv` gives).

```l2
import stdlib.sl

macro mode-text () `$( "MODE" getenv if cells>string else 2drop "debug" end repr )` emit ;
word main mode-text puts 0 end
```

If you are new to it, begin with [Quotations and macros](macros.md) and the tutorials
on [macros](../tutorials/macros.md) and on a [compile-time
DSL](../tutorials/ct_dsl.md); then read [Compile-time hooks](#compile-time-hooks),
[Parser stream](#parser-stream) and [Quotations and syntax](#quotations-and-syntax)
here.

## Compile-time hooks

- `compile-time` (immediate)\
  Runs the word that follows it, which is defined already, now. Inside
  another definition it also adds a call to that word to the body; the
  word's flags say whether that body is emitted for run time.
  At the top level it only runs the word.

  ```
  [*] -> [*]
  word hello "compiling" puts end
  compile-time hello               # printed while the program is compiled
  ```
- `immediate` (immediate)\
  Mark the preceding word as immediate: it runs at parse
  time whenever the compiler encounters it. Immediate words
  can read the tokens that follow and put tokens in their place.
- `compile-only` (immediate)\
  Mark the preceding word as compile-only. It can only be
  called during compilation, its asm is not emitted.
- `runtime` (immediate)\
  `runtime-only` (immediate)\
  Mark the preceding word as runtime-only. The program can call it;
  compile-time code that calls it is an error.
- `inline` (immediate)\
  Mark a word for inline expansion: its body
  is expanded at each call site instead of emitting a call.
- `preserve` (immediate)\
  Use immediately after inline to also emit the original
  standalone definition. Calls are still expanded inline.
- `CT` `[*] -> [* | bool]` (runtime + compile-time)\
  Pushes 1 when running in compile-time execution and 0 in
  emitted runtime code, so words can branch on execution
  mode explicitly.

  ```
  CT puti cr   # prints 1 at compile time and 0 at runtime
  ```

## Compiler events

Every event is a map `{event, timestamp_ns, payload}`: a non-empty
name, an integer publication time (Unix nanoseconds; not an
ordering key), and a payload map. The payload is copied when the
event is published, so later changes to the producer's maps do not
affect what handlers see. Dispatch is synchronous: an event
published inside a handler is fully dispatched before the outer
event reaches its next handler.

`on-event <pattern>` subscribes the preceding word as a handler.
Patterns are case-sensitive globs such as `word.compile.*`,
`import.*`, or `*`. A handler's effect is `[* | event:any] -> [*]`: it gets
its own copy of the event on an otherwise empty stack and must
consume it. A failing handler, or one that leaves values, stops
compilation with `event-handler-failed`.

```
[* | event:any] -> [*]
word inspect_word_compile_event
  event-payload "name" map-get static-assert drop
end on-event word.compile.begin
```

`emit-event <name>` publishes an event whose payload holds the
directive's SourceOrigin at key `source-origin`.

- `ct-event-subscribe` `[*, pattern:any, handler:any | owner:any] -> [* | handle:any]`\
  Subscribe a handler word (by name) to a pattern. owner is nil (a
  global subscription) or a DefinitionHandle: such a subscription runs
  only while that candidate is live and eligible and is removed with
  it. Each dispatch uses the subscriptions and handler words as they
  were when it started. A failing handler raises a recoverable error
  (its own Diagnostic, or `event-handler-failed`); the failing
  subscription is left out of that error's dispatch, and if a handler
  resumes it the original dispatch continues.
  While a handler runs, its own word calls' `ct.execute.*` events are
  not delivered to that subscription (other subscribers get them).
- `ct-event-unsubscribe` `[* | handle:any] -> [* | removed:any]`\
  Remove a subscription; 0 if it was already removed.
- `ct-event-current` `[*] -> [* | event:any]`\
  The event the running handler was given (the innermost one's), nil
  outside a handler.
- `ct-plugin-arg` `[*] -> [* | arg:any]`\
  The ARG of the plugin (`-p NAME=ARG`) whose plugin-init runs, a
  string; nil when it was given none, and at any other time.
- `ct-event-emit` `[*, name:any | payload:any] -> [* | any]`\
  Publish an event; payload is a map or nil (an empty map).
- `event-new` `[* | name:any] -> [* | event:any]`\
  A draft event with an empty payload and no timestamp.
- `event-payload-set` `[*, event:a, key:any | value:any] -> [* | event:a]`\
  `event-payload-get` `[*, event:any | key:any] -> [*, value:any | found:any]`\
  Write or read one payload entry; a missing key pushes nil 0.
- `ct-event-emit-object` `[* | event:any] -> [* | any]`\
  Publish a draft or received event with a fresh timestamp. Only the
  keys event, `timestamp_ns`, and payload are allowed. A draft can be
  published again; each publication is a separate copy.
- `event-name` `[* | event:any] -> [* | name:any]`\
  `event-timestamp` `[* | event:any] -> [*, timestamp:any | found:any]`\
  `event-payload` `[* | event:any] -> [* | payload:any]`\
  Read the event fields; a draft has no timestamp (nil 0).
- `ct-event-enabled?` `[*] -> [* | bool]`\
  `ct-event-set-enabled` `[* | bool] -> [* | previous:any]`\
  Turn event publication off or on for later events. While events
  are off, emitting or subscribing is an error. `--no-events`
  disables events (and error recovery) for the whole compilation.
- `ct-event-stream-enabled?` `[*] -> [* | bool]`\
  `ct-event-stream-set-enabled` `[* | bool] -> [* | previous:any]`\
  Pause or resume writes to the `--events-stream PATH` JSON Lines
  file (compiler values become objects tagged with a `kind` field).
  Enabling without a configured stream is an error. A value that
  cannot be written raises a recoverable `event-stream-output-failed`;
  JSONL output is skipped while that error is dispatched, and if a
  handler resumes it publication continues. `--no-events-json` turns
  off the JSONL file only.
- `ct-program-add-source` `[* | text:any] -> [*]`\
  Add source to the program, in a handler of `program.parsed` only: a
  string, read as the file `<added by HANDLER>` at the input's end, or
  a Syntax, read as what emit gives. `program.parsed` is published again
  after each round that added source (100 at most). The events
  `program.parsed`, `program.checked`, `program.emitted` and `program.built`
  are in [Programs that watch their own compilation](compilation.md).
- `ct-program-at-start` `[* | name:any] -> [*]`\
  The word NAME (`[*] -> [*]`) is called at the program's start, before
  main, after those given before it. Up to `program.checked`, for a
  program only (`--artifact` exe).
- `ct-program-frame-table` `[*] -> [*]`\
  The program has the tables `__l2_frames`, `__l2_prof_lines` and the label
  `__l2_text_end`, for code that walks the stack. See [What a plugin adds to
  the program's code](compilation.md#what-a-plugin-adds-to-the-programs-code).
- `ct-program-c-functions` `[*] -> [* | list:any]`\
  The C functions of a library made with `--emit-header`, in a handler of `program.emitted` or
  `program.built`: maps `{def name params result}`, `def` the word's handle, `name` the function's name in C.
  `params` is a list, `result` what it returns (nil: nothing), each such thing a map `{name kind class out?
  part item}`: `kind` the L2 type's name (nil: none), `class` how C has it (`int`, `float` or `bool`), `out?`
  whether it is the address an output goes to, and `part` 1 for the address of a text, 2 for its length
  (else 0), and `item` what the effect says of it, as it is written there (`own t:str`, nil: no effect).
  nil when no header is made. `plugins/python.sl` writes a Python module from it.
- `ct-program-call-lines` `[*] -> [*]`\
  The same, and a return address tells the word and the source line of its
  call: the program has its lines, no word is copied into its callers and
  no last call is a jump. In a plugin's plugin-init.
- `ct-program-code` `[*] -> [*, addr:ptr | len:int]`\
  The assembly of the program's words, as the optimizer left it and without
  those nothing uses; `_start` and the data are not in it. In a handler of
  `program.emitted`; the text is good until the handler returns.
- `ct-program-point-code` `[*, code:any | size:any] -> [*]`\
  CODE, assembly in which `%` is the point's number, is written at each
  source line of the program's words, with SIZE bytes of room a point
  at `__l2_points`. In a plugin's plugin-init, once a build.
- `ct-program-point-blocks` `[*] -> [*]`\
  The points are also at the start of each block: after a branch and
  where one goes to, so that two ways through one line are two points.
- `ct-program-points` `[*] -> [* | text:any]`\
  The points of the words the program reaches, by number, a line
  `PATH<tab>LINE<tab>WORD` each. In a handler of `program.emitted` or
  `program.built`.
- `ct-file-write` `[*, path:any | text:any] -> [* | errno:any]`\
  Makes the file (or replaces it) with the text: 0, or the negative
  errno.
- `ct-program-defs` `[*] -> [* | list:any]`\
  `ct-program-types` `[*] -> [* | list:any]`\
  `ct-program-type` `[* | name:any] -> [* | type:any]`\
  `ct-program-imports` `[*] -> [* | list:any]`\
  `ct-program-files` `[*] -> [* | list:any]`\
  `ct-def-callees` `[* | def:any] -> [* | list:any]`\
  `ct-def-callers` `[* | def:any] -> [* | list:any]`\
  `ct-def-reached?` `[* | def:any] -> [* | bool]`\
  `ct-def-own?` `[* | def:any] -> [* | bool]`\
  The program as a handler of a `program.*` event finds it: its
  definitions (handles), types (maps `{name form size align file line
  own? fields}`), one type by its name (nil: none), imports (`{path resolved file line column own?}`) and
  files (paths);
  the definitions one calls and those that call it, whether the program
  gets to it, and whether it is in one of the program's own files. An
  error while the program is still being read (but `ct-program-types`
  and `ct-program-type`: the types read so far). See [The program
  model](compilation.md#the-program-model); `--emit-model FILE` writes it as JSON.
  A type's `fields` are maps too, `value` the token after `=` in the declaration of a field
  (a `[ ... ]` or `T{ ... }` whole; nil: none).
- `ct-type-words` `[*, code:any, const:any | let:any] -> [*]`\
  The words (strings) that are run where a struct's name stands before `{`: the first in
  code, the second after `const NAME`, and for `const NAME [` too; the third at a `{` among
  the names of a `let`. They are immediate words; the name (in a `const` the one it defines,
  in a `let` the `{`) is the current token, and they read the rest and put code in its
  place. `lang/fill.sl` has them.
- `ct-let-names` `[*] -> [*, word:any | names:any]`\
  For the third of these: the word that binds the names (`let`, or a library's own), and
  the list of the names before the `{`. The block isn't open yet: what is put there opens it.
- `ct-address-word` `[* | address:int] -> [*, name:any | label:any]`\
  The word whose code starts at that address, as `&WORD` gives it in compile-time code, and
  the label of its code in the program (nil nil: there is none).
- `ct-type-last` `[*] -> [* | name:any]`\
  The name of the struct, enum, bits type, variant or kind read last
  in the file being read, nil when there is none.
- `ct-value-law` `[*, left:any, right:any, text:str | show:bool] -> [*]`\
  Two words of the program (handles), without branches, that do the same: where the
  optimizer's SSA form finds the values the left one computes, it makes those of the right
  one. A pair whose left side is not made of values alone changes nothing. text is what it is
  called in the note given for each word it was used in, when show is true (or with
  `--ir-report`). To be called while `program.parsed` is handled. `lang/law.sl` gives its laws
  to it.
- `ct-optimizer-steps` `[*] -> [* | names:any]`\
  `ct-optimizer-set-steps` `[* | names:any] -> [*]`\
  The steps `-O3` takes with each word in its SSA form (`-O2` with the words that have a
  loop), in their order: a list of names (`ir_gvn`, `ir_licm` ...), and the list they are to
  be. A list inside the list goes around until nothing changes, three times at most. Left
  out is turned off; a name may come more than once. Every step may go: the program is then
  slower, not wrong. A name that is none of the compiler's is a word of the program's,
  `[* | form:ptr] -> [*]`, run with the address of the form of each word compiled: an
  `IrBuilder` of [l2s_ssa.sl](../../selfhost/l2s_ssa.sl), which it may read; the words to
  change it with are l2s's own, for [the full l2s](#eval). To be called at the top level or
  while `program.parsed` or `program.checked` is handled. This turns one step off:

  ```
  [*] -> [*]
  word no-motion
      ct-optimizer-steps dup "ir_licm" list-find if list-remove drop else drop end
      ct-optimizer-set-steps
  end
  compile-only
  ```
- `ct-program-events?` `[*] -> [* | bool]`\
  Whether the `program.*` events come: 0 in an eval and in the REPL.
- `ct-def-tree` `[* | def:any] -> [* | tree:any]`\
  `ct-def-replace` `[*, def:any | body:any] -> [*]`\
  `ct-def-ops` `[* | def:any] -> [* | list:any]`\
  A word's body as a tree (a list of nodes, maps `{op token line column
  name def value names children parts end}`; nil when it has none), a
  new body for it (a string, a Syntax or such a tree), read once the
  handlers of the `program.parsed` or `program.checked` round have run,
  and the operations it was compiled from (`{op data line column file}`).
  See [Bodies as trees, and new
  bodies](compilation.md#bodies-as-trees-and-new-bodies); `stdlib/lang/tree.sl` walks trees.
- `ct-lint-define` `[*, name:any | word:any] -> [*]`\
  `ct-lint-warn` `[*, name:any, message:any | place:any] -> [*]`\
  `ct-def-find-ops` `[*, def:any | pattern:any] -> [* | list:any]`\
  `ct-file-words` `[* | path:any] -> [* | map:any]`\
  `ct-source-token` `[* | place:any] -> [* | str:any]`\
  `ct-def-made-by` `[* | def:any] -> [* | map:any]`\
  `ct-def-repeats` `[*, handles:any | n:int] -> [* | list:any]`\
  `ct-def-tokens-effect` `[*, def:any, first:any | last:any] -> [*, in:any | out:any]`\
  What the lints (`-W NAME`: `plugins/lint/NAME.sl`) are written with: the
  word (a string) given the program's own definitions when the lint is
  on, a warning at a place (a definition, token, node, operation or
  map with file, line and column), the operations matching a pattern
  (`"%int exit"`), how often each word is in a file, the token at a
  place, what made a definition not written in a file (else nil), the code
  the definitions have more than once (n tokens or more), and the cells a
  part of a body takes and leaves.
  See [Lints](compilation.md#lints).

Every compiler error is published twice with the same payload:
first as `compiler.error.<category>` (for example
`compiler.error.parser_error`), then as `compiler.error`. The payload
holds the Diagnostic (key diagnostic) and recoverable. Errors met
while parsing a token or emitting code are recoverable: their
payload also has `recovery`, `{attempt, limit}`, and `restore-point-id`. A
handler repairs the problem and calls `ct-recovery-resume` to retry
the failed operation; without that the error stands.

A retry that fails again continues the same chain (attempt 2, 3,
...). Each chain keeps the retry limit it started with (default 8).
When the last allowed attempt fails, the error is published once
more with recoverable 0 and terminal 1 and cannot be resumed.
`compile.recovery.start` is published before the first retry and
`compile.recovery.end` (outcome success or error) when the chain
ends. Every attempt stays in `ct-diagnostic-list`; compilation stops
after 20 unresolved errors, and recovered attempts do not count.

- `ct-recovery-list-restore-points` `[*] -> [* | points:any]`\
  The current restore points as maps with id, stage, pos, lexeme,
  line, and column. Works outside handlers too.
- `ct-recovery-get-restore-point` `[* | id:any] -> [* | point:any]`\
  One restore point; an unknown id raises `recovery-restore-point-invalid`.
- `ct-recovery-jump` `[* | id:any] -> [*]`\
  Choose where the retry starts (a point of the same stage). The
  last valid jump wins; an invalid one changes nothing.
- `ct-recovery-resume` `[*] -> [* | any]`\
  Ask to retry the error being dispatched. Outside a recoverable
  dispatch, jump and resume raise `recovery-operation-unavailable`.

To supply missing definitions, a handler calls
`ct-def-register-source` (see [Definitions](#definitions)) before resuming.
[examples/icons.sl](../../examples/icons.sl) makes the words it uses this way.

- `ct-recovery-get-retry-limit` `[*] -> [* | limit:any]`\
  `ct-recovery-set-retry-limit` `[* | limit:any] -> [* | previous:any]`\
  Read or set the retry limit (any positive integer) for chains
  that start later.

Example repair handler:

```
[* | event:any] -> [*]
word repair_missing
  event-payload dup "recoverable" map-get drop if
    "word missing_word 42 end" ct-def-register-source drop
    ct-recovery-resume drop
  end drop
end on-event compiler.error
```

A restore point saves the place in the source, not what compile-time code has changed:
that is not taken back, so a handler may be run twice for one error and must bear it.
Errors outside parsing and emission (tokenizing, imports, the
assembler and linker) are published but are not recoverable.

## List operations

Lists are dynamic arrays of compile-time code. They hold
integers, strings, tokens, other lists, maps, or nil.

Conventions for all list, map, and string words: reads consume
their subject; mutations return the subject first, then any
results. A negative index counts from the end; indexes
must be integers, not booleans. Wrong types, invalid indexes, and
unsupported map keys are CT errors raised before any mutation.

- `list-new` `[*] -> [* | list:any]`\
  Create a new empty list.
- `list-clone` `[* | list:any] -> [* | copy:any]`\
  Shallow copy: nested lists and maps are shared.
- `list-deep-clone` `[* | list:any] -> [* | copy:any]`\
  Recursive copy of nested lists and maps. Shared references and
  cycles inside the copied graph are preserved; immutable
  compiler-provided maps become ordinary mutable maps.
- `list-append` `[*, list:a | value:any] -> [* | list:a]`\
  Append value to the end of list (mutates in place).
- `list-push-front` `[*, list:a | value:any] -> [* | list:a]`\
  Insert value at the beginning of list.
- `list-pop` `[* | list:a] -> [*, list:a, value:any | found:any]`\
  Remove the last element. On an empty list pushes the unchanged
  list, nil, and 0.
- `list-pop-front` `[* | list:a] -> [*, list:a, value:any | found:any]`\
  Remove the first element. On an empty list pushes the unchanged
  list, nil, and 0.
- `list-peek-front` `[* | list:any] -> [* | value:any]`\
  Push the first element without removing it. Errors on an empty
  list.
- `list-last` `[* | list:any] -> [* | value:any]`\
  Push the last element without removing it. Errors on an empty
  list.
- `list-get` `[*, list:any | index:int] -> [* | value:any]`\
  Get the element at index. Errors outside the valid range.
- `list-set` `[*, list:a, index:int | value:any] -> [* | list:a]`\
  Replace the element at index. Errors outside the valid range.
- `list-insert` `[*, list:a, index:int | value:any] -> [* | list:a]`\
  Insert value at index. Valid indexes are -length..length
  inclusive; length appends.
- `list-remove` `[*, list:a | index:int] -> [*, list:a | value:any]`\
  Remove and push the element at index.
- `list-reverse` `[* | list:a] -> [* | list:a]`\
  Reverse the list in place.
- `list-clear` `[* | list:a] -> [* | list:a]`\
  Remove all elements from the list.
- `list-extend` `[*, target:a | source:any] -> [* | target:a]`\
  Append the elements of source to target. Extending a list with
  itself appends one snapshot of its elements.
- `list-length` `[* | list:any] -> [* | n:int]`\
  Push the number of elements.
- `list-empty?` `[* | list:any] -> [* | bool]`\
  Push 1 if the list is empty, 0 otherwise.
- `list-slice` `[*, list:any, start:any | end:any] -> [* | sublist:any]`\
  Push a new list of the elements from start up to, not including, end;
  negative bounds count from the end, and bounds past an end mean the end.
- `list-find` `[*, list:any | value:any] -> [*, index:int | found:any]`\
  First structurally equal element: (index, 1) or (-1, 0).
- `list-contains?` `[*, list:any | value:any] -> [* | bool]`\
  Push 1 if a structurally equal element exists, else 0.
  Equality compares lists and maps recursively (cycle-safe, map
  order ignored), tokens by lexeme, and numbers by value
  (true equals 1); other compiler objects compare by identity.

## Map operations

Maps are insertion-ordered. Keys are strings, integers, booleans,
or nil; true and 1 (false and 0) address the same entry. Updating
an existing key keeps its stored key and position.

- `map-new` `[*] -> [* | map:any]`\
  Create a new empty map.
- `map-set` `[*, map:a, key:any | value:any] -> [* | map:a]`\
  Set key to value in the map (mutates in place).
- `map-get` `[*, map:any | key:any] -> [*, value:any | found:any]`\
  Look up key: (value, 1) when present, (nil, 0) when absent.
  A present key whose value is nil gives (nil, 1).
- `map-has?` `[*, map:any | key:any] -> [* | bool]`\
  Push 1 if the key exists in the map, 0 otherwise.
- `map-delete` `[*, map:a | key:any] -> [*, map:a | found:any]`\
  Delete key if present. Pushes the map, then 1 if deleted, else 0.
- `map-clear` `[* | map:a] -> [* | map:a]`\
  Remove all entries from the map.
- `map-length` `[* | map:any] -> [* | n:int]`\
  Push number of entries in map.
- `map-empty?` `[* | map:any] -> [* | bool]`\
  Push 1 if map has no entries, 0 otherwise.
- `map-keys` `[* | map:any] -> [* | list:any]`\
  Push a list of map keys in insertion order.
- `map-values` `[* | map:any] -> [* | list:any]`\
  Push a list of map values in insertion order.
- `map-clone` `[* | map:any] -> [* | copy:any]`\
  Shallow copy into a new ordinary mutable map.
- `map-merge` `[*, target:a | source:any] -> [* | target:a]`\
  Copy source entries into target; source values win. Existing
  keys keep their position, new keys append in source order. All
  source keys are validated first; merging a map with itself is a
  no-op.

## nil

- `nil` `[*] -> [* | nil:any]`\
  Push the nil sentinel value.
- `nil?` `[* | value:any] -> [* | bool]`\
  Push 1 if the value is nil, 0 otherwise.

## String operations

Strings are immutable sequences of Unicode code points. String
inputs are strict: integers and tokens are not converted. Character
classes are fixed by L2, not by the host: whitespace is the 25
Unicode `White_Space` code points, and case mapping is ASCII-only.

- `string-equal?` `[*, a:any | b:any] -> [* | bool]`\
  Push 1 if a and b are the same code-point sequence (no
  normalization or case folding), 0 otherwise.
- `string-length` `[* | str:any] -> [* | n:int]`\
  Push the number of code points (not UTF-8 bytes).
- `string-utf8-length` `[* | str:any] -> [* | n:int]`\
  Push the number of UTF-8 bytes.
- `string-append` `[*, left:any | right:any] -> [* | result:any]`\
  Concatenate two strings.
- `string-slice` `[*, str:any, start:any | end:any] -> [* | part:any]`\
  Push the code points from start up to, not including, end; negative
  bounds count from the end, and bounds past an end mean the end.
- `cells>string` `[*, addr:ptr | len:int] -> [* | str:any]`\
  The string of the len bytes at addr, as a word of a program leaves them.
- `try-string>int` `[* | str:any] -> [*, value:any | found:any]`\
  Parse a signed integer: surrounding whitespace allowed, ASCII
  digits, optional 0x/0b/0o prefix (case-insensitive) after an
  optional sign, underscores only between digits. Pushes
  (value, 1) on success or (0, 0) on failure.
- `int>string` `[* | n:int] -> [* | str:any]`\
  Decimal string of an integer; booleans give "0"/"1". Floats and
  other types are errors.
- `identifier?` `[* | value:any] -> [* | bool]`\
  Push 1 for a string or token whose text is an L2 identifier: the
  first code point is an ASCII letter, `_`, or any code point at or
  above U+0080, and later ones may also be ASCII digits. Other
  values give 0.
- `string-contains?` `[*, haystack:any | needle:any] -> [* | bool]`\
  Push 1 if needle occurs inside haystack, else 0. An empty needle
  matches.
- `string-starts-with?` `[*, text:any | prefix:any] -> [* | bool]`\
  Push 1 if text starts with prefix, else 0.
- `string-ends-with?` `[*, text:any | suffix:any] -> [* | bool]`\
  Push 1 if text ends with suffix, else 0.
- `string-split` `[*, text:any | sep:any] -> [* | list:any]`\
  Split text by a non-empty separator, keeping empty fields.
- `string-join` `[*, list:any | sep:any] -> [* | str:any]`\
  Join a list of strings with sep. Non-string elements are errors
  (convert integers with `int>string`).
- `string-strip` `[* | text:any] -> [* | stripped:any]`\
  Trim leading and trailing whitespace.
- `string-replace` `[*, text:any, old:any | new:any] -> [* | replaced:any]`\
  Replace every non-overlapping occurrence of a non-empty old
  substring, left to right. new may be empty.
- `string-upper` `[* | text:any] -> [* | upper:any]`\
  Map a-z to A-Z; other code points are unchanged.
- `string-lower` `[* | text:any] -> [* | lower:any]`\
  Map A-Z to a-z; other code points are unchanged.

## Token stream manipulation

These words build and inspect Token values and configure how the
parser's token stream is produced. The live parser cursor itself
is covered in [Parser stream](#parser-stream).

Tokens are immutable values. Each has a primary SourceOrigin (the
span in its original file) and an expansion chain of ExpansionFrames
recording the transformations that produced it, outermost first.
Rewrites, token hooks, and macro expansions append a frame; new tokens
are built from an explicit origin or an existing token, never from a
bare lexeme.

- `token-lexeme` `[* | token:any] -> [* | str:any]`\
  The token's lexeme; a string is given back as it is.
- `token-from-origin` `[*, lexeme:any | origin:any] -> [* | token:any]`\
  New token with a non-empty lexeme, anchored at a SourceOrigin, with
  an empty expansion chain.
- `token-slice` `[*, token:a, start:any | end:any] -> [* | token:a]`\
  The code points `[start, end)` of the lexeme as a new token. A token
  read from source gets the exact sub-span as its origin; otherwise
  the origin is kept. The expansion chain is kept.
- `token?` `[* | value:any] -> [* | bool]`\
  1 when the value is a token.
- `token-with-lexeme` `[*, token:a | lexeme:any] -> [* | token:a]`\
  New token with a non-empty lexeme that keeps the template token's
  origin and expansion chain. The template is not changed.
- `token-origin` `[* | token:any] -> [* | origin:any]`\
  Push the token's SourceOrigin.
- `token-expansion-chain` `[* | token:any] -> [* | frames:any]`\
  Push the token's ExpansionFrames as a list, outermost first.
- `token-line` `[* | token:any] -> [* | line:any]`\
  1-based line of the token's origin in its file.
- `token-column` `[* | token:any] -> [* | column:any]`\
  1-based column (in code points, tabs count as one) of the token's
  origin.
- `token-comment` `[* | token:any] -> [* | text:any]`\
  The comment lines right above the token's line, where the token was
  written, each with its `#` and without its indentation, joined by
  newlines; lines of modifiers alone may stand between them and the
  token. nil when there is none. For a token of `token-from-origin`, the
  line is its origin's (`NAME handle ct-def-place token-from-origin
  token-comment`: a definition's). (The token stream has no comments: this
  is how a word that reads definitions gets a word's effect and
  description.) An effect above the definition, `[* | int] -> [* | int]`, is not part
  of it: the comment is what stands above that.
- `token-effect` `[* | token:any] -> [* | text:any]`\
  The effect above the token's line, `[*, a:int | b:int] -> [* | int]`, on one line and
  without its comments; nil when there is none. A word that makes a definition
  of its own out of what follows it (`hook NAME`) takes the effect with it, and
  gives it to its words with `ct-def-set-kinds`; one that nobody takes
  is the next `word`'s.

A SourceOrigin is an immutable span: canonical path, 0-based
half-open code-point offsets into the original file, and 1-based
start/end line and column (the end is one past the last character).
LF, CRLF, and lone CR each end one line.

- `source-origin-path` `[* | origin:any] -> [* | path:any]`\
  `source-origin-start` `[* | origin:any] -> [* | offset:any]`\
  `source-origin-end` `[* | origin:any] -> [* | offset:any]`\
  `source-origin-start-line` `[* | origin:any] -> [* | line:any]`\
  `source-origin-start-column` `[* | origin:any] -> [* | column:any]`\
  `source-origin-end-line` `[* | origin:any] -> [* | line:any]`\
  `source-origin-end-column` `[* | origin:any] -> [* | column:any]`\
  Read one field of a SourceOrigin.

An ExpansionFrame records one transformation: its kind (for example
macro, reader, grammar, or token-hook), the rule or word name, the
SourceOrigin of the triggering token, and, for macros, the macro's
definition origin when known.

- `expansion-frame-kind` `[* | frame:any] -> [* | kind:any]`\
  `expansion-frame-name` `[* | frame:any] -> [* | name:any]`\
  `expansion-frame-call-site` `[* | frame:any] -> [* | origin:any]`\
  `expansion-frame-definition-origin` `[* | frame:any] -> [* | origin-or-nil:any]`\
  Read one field of an ExpansionFrame.

Tokenizer separators are configured with `ct-tokenizer-set-config`
([Tokenizer and source cursor](#tokenizer-and-source-cursor)); a change affects later tokenization only.

### Rewrites

A rewrite rule replaces a token sequence matched by a pattern list
with a replacement list. Reader rules run first on each Token, then
the token hooks, then grammar rules. (The source stays as it is: to
change the source itself, once, see
[`l2 rewrite`](../tools.md#search-and-replace-by-structure); for a
rule that says two pieces of code do the same, and is tested, see
[laws](laws.md).) Eligible rules (enabled, on an
active pipeline, owning pack active) are tried in one fixed order:
priority descending, then earlier registration. After a rewrite the
parser retries at the replacement start; consumed input is never
revisited.

Pattern elements: a literal; `\x` (the literal x: `\*`, `\$x`,
`\!y`, `\\`); `*` (any one token); `$name[:constraint]` (one
token); `$*name[:constraint]` (zero or more); `!piece` (one token
that does not match piece); and a `?`, `*`, or `+` suffix on a
literal or `$name` capture. Constraints: any ident int float number
string char literal. Replacement elements are literals, `\x`
escapes, `$name` (a single-token capture), or `$*name` (a sequence
capture). Everything is validated at registration.

- `ct-rewrite-add` `[*, pattern:any, replacement:any, stage:any | name:any] -> [* | handle:any]`\
  Register a rule of the stage, "reader" or "grammar" (priority 0,
  enabled, pipeline "default", no guard), and push its RewriteHandle.
  Names need not be unique; with nil the rule gets a generated name. Example:

  ```
  list-new "kw" list-append
  list-new "42" list-append
  "grammar" nil ct-rewrite-add drop
  ```
- `ct-rewrite-remove` `[* | handle:any] -> [* | removed:any]`\
  Remove the rule a handle identifies (either stage). A stale
  handle pushes 0.
- `ct-rewrite-clear` `[* | stage:any] -> [* | count:int]`\
  Remove every rule of the stage that no language pack owns.
- `ct-rewrite-list` `[* | stage:any] -> [* | list:any]`\
  One `{handle, name}` map per registration, in registration order,
  including disabled rules and rules of inactive packs.
- `ct-rewrite-rule-set-priority` `[*, handle:any | priority:any] -> [* | found:any]`\
  `ct-rewrite-rule-set-enabled` `[*, handle:any | bool] -> [* | found:any]`\
  `ct-rewrite-rule-set-pipeline` `[*, handle:any | pipeline:any] -> [* | found:any]`\
  `ct-rewrite-rule-set-guard` `[*, handle:any | name-or-nil:any] -> [* | found:any]`\
  Change one property of a rule; 0 for a stale handle.
- `ct-rewrite-rule-get-priority` `[* | handle:any] -> [*, priority:any | found:any]`\
  `ct-rewrite-rule-get-enabled` `[* | handle:any] -> [*, bool | found:any]`\
  `ct-rewrite-rule-get-pipeline` `[* | handle:any] -> [*, pipeline:any | found:any]`\
  `ct-rewrite-rule-get-guard` `[* | handle:any] -> [*, name-or-nil:any | found:any]`\
  Read one property; also accepts `stage name` for a name unique in
  the stage (an ambiguous name is an error). Missing -> nil 0.

A guard is a compile-time word `[* | payload:any] -> [* | bool]` called when its rule
matches; payload has stage, handle, rule, start, end, pattern,
replacement, and captures. 0 skips the rule. See
[examples/powers.sl](../../examples/powers.sl).

- `ct-rewrite-set-pipeline-active` `[*, stage:any, pipeline:any | bool] -> [*]`\
  `ct-rewrite-list-active-pipelines` `[* | stage:any] -> [* | pipelines:any]`\
  Activate/deactivate a pipeline; list active ones (sorted).
- `ct-rewrite-scope-push` `[*] -> [* | depth:any]`\
  `ct-rewrite-scope-pop` `[*] -> [* | restored:any]`\
  Save/restore the active pipeline sets.
- `ct-rewrite-set-max-steps` `[* | limit:any] -> [*]`\
  `ct-rewrite-get-max-steps` `[*] -> [* | limit:any]`\
  Rewrite applications allowed per parse, shared by both stages
  (default 100000; 0 allows none).
- `ct-rewrite-set-loop-detection` `[* | bool] -> [*]`\
  `ct-rewrite-loop-detection?` `[*] -> [* | bool]`\
  Reject a rewrite that would repeat an earlier token sequence of
  the stage (default on).
- `ct-rewrite-get-loop-reports` `[*] -> [* | reports:any]`\
  `ct-rewrite-clear-loop-reports` `[*] -> [* | count:int]`\
  Read/clear the reports of detected loops.
- `ct-rewrite-run-on-list` `[*, stage:any | lexemes:a] -> [*, lexemes:a | patches:any]`\
  `ct-rewrite-dry-run` `[*, stage:any, lexemes:a | max-steps:any] -> [*, lexemes:a | patches:any]`\
  Apply the stage's rules to a lexeme list (the input is not
  changed) and push the result plus one patch map per application
  (stage, handle, rule, start, end, before, after, priority). Live
  rewrites publish the same patch as a `rewrite.applied` event.
- `ct-expansion-set-depth-limit` `[* | limit:any] -> [*]`
- `ct-expansion-get-depth-limit` `[*] -> [* | limit:any]`\
  Set/read the nesting limit shared by macro and rewrite
  expansion (default 256; positive integers only).

### Deterministic random numbers

One pseudo-random stream per compilation, starting from seed
0x1A2B3C4D; imports and CT code draw from it in execution order and
error recovery does not rewind it. Arguments are integers (booleans
are rejected). The same seed and draws give the same
numbers. The stream is not suitable for secrets.

- `ct-rng-seed` `[* | seed:any] -> [*]`\
  Reset the stream; the seed is reduced modulo 2^64.
- `ct-rng-int` `[* | bound:any] -> [* | n:int]`\
  `n` in `[0, bound)`; bound must be greater than 0.
- `ct-rng-range` `[*, lo:any | hi:any] -> [* | n:int]`\
  `n` from lo to hi, both included; lo must not be greater than hi.

### Control frames, operations, and labels

Control frames are ordinary maps on the parser's control stack
(shared with built-in control parsing; explicit pushes and pops are
not undone if parsing later fails). Push, peek, and pop copy the
top-level map only; nested lists and maps stay shared. The parser
may add `line`/`column` fields.

- `ct-control-frame-new` `[* | type:any] -> [* | frame:any]`\
  A map with `type` set.
- `ct-control-get` `[*, frame:any | key:any] -> [* | value:any]`\
  The key's value, or nil when absent (`map-get` tells a stored nil).
- `ct-control-set` `[*, frame:a, key:any | value:any] -> [* | frame:a]`\
  Store a value in the map and return that same map.
- `ct-control-push` `[* | frame:any] -> [*]`\
  `ct-control-pop` `[*] -> [* | frame:any]`\
  `ct-control-peek` `[*] -> [* | frame-or-nil:any]`\
  `ct-control-depth` `[*] -> [* | n:int]`\
  Stack operations; pop on an empty stack is an error and changes
  nothing.
- `ct-control-take` `[*, type:any | wanted:any] -> [* | frame:any]`\
  Pop the innermost block's frame, which must be of that type. If it is not, the
  error is the one the language's own words give, at the word being run:
  `'else' needs an open 'if', but the innermost open block is 'let' (opened at
  9:15)`, where wanted is the text after `an open` (`"'if'"`).
- `ct-block-define` `[*] -> [*]`\
  Read the definition of a block word from the text after it, to the `;`
  (`block-word` of core/control.sl; see [Block words](#block-words)).
- `ct-control-add-close-op` `[*, frame:a, op:any | data:any] -> [* | frame:a]`\
  Append the descriptor `{op, data}` to `frame.close_ops`. When `end`
  closes the frame, every descriptor is validated first (exactly the
  keys op and data, op a nonempty string); a bad one leaves the frame
  on the stack and emits nothing. Otherwise the frame is popped and
  each op is appended in order. `data` is kept by reference.

Fields `ct-control-push` reads, for a block in a definition of the
program:

- `locals`: a list of name tokens, `NAME` or `NAME:KIND`. Their values are
  taken from the stack, as `let` takes them, and the names are let locals until
  the frame's `end`.
- `scope`: a nonzero number. The block's body is a scope, whose defers run at its
  end. Nothing in compile-time code.
- `exits`: a nonzero number. A scope the word opening it gives code run at its
  exits (`ct-scope-on-exit`), whatever its text.

The defers run before the close ops, and the locals go after them. Such a frame is
closed by its `end` only (`ct-control-pop` is an error), and `locals` and `exits`
are errors in compile-time code.

#### Block words

`if`, `else`, `elif`, `for`, `while`, `do`, `begin`, `again`, `let`, `defer` and `match` are not
built into the compiler: `stdlib/core/blocks.sl` says what each places, and the compiler reads that
text before a program. With `import core/control.sl` a program defines its own the same
way, and they cost no more than the language's:

```l2
import stdlib.sl
import core/control.sl

# `COND unless ... end`: the block runs when the value on top is zero.
block-word unless as if   word not branch_zero if_false   => label if_false ;

# `repeat ... COND until`: a loop with its test at the end.
block-word repeat loop next done then until   label begin ;
block-word until after repeat   label next branch_zero begin label done ;

word main
    0 unless "zero" puts else "not zero" puts end
    3 repeat dup puti 1 - dup 0 == until drop cr
    0
end
```

```output
zero
321
```

- `block-word NAME [after TYPE] [as TYPE] [loop CONTINUE BREAK] [with LABEL...] [then WORD] [names] [scope] [leave WORD] [later] [clauses] OP... [=> OP...] ;`\
  The operations before `=>` are placed where the word is, those after it where the
  block's `end` is.

| Part | Says |
|---|---|
| `after TYPE` | the word goes on with the innermost block, which must be of that type (`else after if`). A name can have a definition for each type, and one without `after` for everywhere else |
| `as TYPE` | the type of the block it opens (else its own name): `unless as if` takes an `else` |
| `loop CONTINUE BREAK` | the block is a loop, and these are the labels `continue` and `break` go to. A `defer` in it runs at each turn |
| `with LABEL...` | labels made now for the word that goes on with the block |
| `then WORD` | `end` does not close the block: WORD goes on with it |
| `names` | the names after the word, to `in`, are locals in the block, for the values on top (`let`) |
| `scope` | a `defer` in the block runs where the block is left (a loop's does so by itself) |
| `leave WORD` | WORD is called at every way out of the block: its `end`, `ret`, `?ret`, `break`, `continue`, and a throw. The block is a scope. Not in compile-time code |
| `later` | the text after the word, to its `end`, is not run there but where the scope it is in is left (`defer`) |
| `clauses` | the block is `[PATTERN] => BODY` clauses for the value on top (`match`) |
| `label L`, `jump L`, `branch_zero L` | a label placed, a jump to it, a jump when the value on top is zero |
| `for_begin L END`, `for_end L END` | the start and the turn of a counted loop |
| `word NAME` | a call of NAME |

A label belongs to the block: the word that goes on with it means the same label by
the same name. A name that is new, or one it places again, is a new label. A word
that goes on with a block and has no operation after `=>` and no `then` closes it. A
later definition of a name (for the same type) takes the place of the one before it.
A word has at most 8 labels and 12 operations.

Blocks that need code of their own are frames pushed with `ct-control-push`.

- `ct-scope-on-exit` `[* | tokens:any] -> [*]`\
  The tokens are compiled wherever the innermost scope is left (its
  `end`, `ret`, `?ret`, `fail-ret`, `break`, `continue`) and run by a throw that
  leaves it, the latest given first, as a `defer`'s body: they must
  leave the stack as they found it and see the locals of this place.
  The scope is one whose text has the word `defer` (the compiler
  looks ahead for it), or a frame's with `exits`; elsewhere, and
  outside a definition, in compile-time code and in a macro's
  expansion, it is an error (`parser-defer-invalid`) at the word.
- `ct-scope-exit` `[*] -> [* | how:any]`\
  A defer's body is compiled once for each way out of its scope. In an
  immediate word used there this is the way out it is compiled for now:

  | How | The scope is left by |
  |---|---|
  | `"end"` | its `end` (`again` too), or the end of one run of a loop's body |
  | `"ret"` | a `ret` |
  | `"fail"` | an error that `?ret` or `fail-ret` hands on |
  | `"break"` | a `break` |
  | `"continue"` | a `continue` |
  | `"throw"` | a throw (`?fail` too), or the end of an unfinished generator or task |

  nil outside a defer's body. The same for the tokens of
  `ct-scope-on-exit`. It is about the scope of the defer whose body is
  read: a `ret` that leaves three scopes gives "ret" in the defers of each
  of the three, the innermost scope's first. A loop or `let` in
  the body changes nothing, but the body of an inline word or a quotation
  in it is no part of the defer's (nil), and that word's own defers have
  their own scopes' ways out. lang/on_failure.sl's `on-failure` is made with it.
- `ct-op-emit` `[*, op:any | data:any] -> [*]`\
  Append an internal operation to the current body; `data` is kept
  by reference. Unsupported operations fail later, at emission.
- `ct-label-new` `[* | prefix:any] -> [* | label:any]`\
  A fresh `L_<prefix>_<n>` label; the prefix must match
  `[A-Za-z_][A-Za-z0-9_]*`. Unique only among allocated labels.
- `ct-parser-last-line` `[*] -> [* | line:any]`\
  Line of the last parser token, or 0.
- `ct-parser-local-kind` `[* | name:any] -> [* | kind:any]`\
  What the name is in the code being compiled: "let" (a let block's), "let-str"
  (a let block's NAME:str: two cells), "for" (a loop's index), or nil when it is
  no local there.
- `ct-parser-local-type` `[* | name:any] -> [* | type:any]`\
  The type of that let local as a string: the one its `let` gives it
  (`p:Point`), or that of what it holds there; nil when it is not known.
- `ct-kind-define` `[*, name:any, form:any | parts:any] -> [*]`\
  Declare a type, as `type` does: form is "distinct", "enum" or
  "bits" (its base is in parts), "pointer" (`["ptr"]`) or "tuple" (its
  cells' kinds). parts is a list of names of one-cell kinds. The same
  declaration again is accepted, another of that name is an error.
- `ct-kind-info` `[* | name:any] -> [* | map:any]`\
  The kind's name, form ("any", "int", "ptr", "float" or one of the
  above), base, cells (how many) and parts (its cells' kinds, or its
  base), or nil when there is none.
- `ct-kind-top` `[* | depth:int] -> [* | name:any]`\
  In an immediate word: the type of the value depth cells under the top of the code read
  so far (0: the top), as `List(Person)`, or nil when it is not known. `foreach` is made with it.
- `ct-kind-fields` `[*, name:any | word:any] -> [*]`\
  Give the kind words for the fields of its `let` names: on a `let v:NAME`
  the token `v.REST` (a name no word has) runs the immediate word of that
  name with `[*, "v", "NAME" | ".REST"]`, and what it injects
  (`ct-parser-inject`) is compiled in its place. A struct's kind has its
  own. soa.sl's `i ps.x@` is made so.
- `ct-def-set-kinds` `[*, name:any | text:any] -> [* | ok:bool]`\
  Give a word, or a const, the effect in the text, with kinds, as an
  effect above it would: `"[* | c:Color] -> [* | str]"`. The name may
  be defined later (generated code). ok is 0 when text has no effect.
- `ct-struct-record` `[*, name:any, size:any | fields:any] -> [*]`\
  Describe a struct the program has no `struct` for: fields is a list of
  maps `{name offset type}`, the type as in `field NAME TYPE`. The name is
  a pointer type, and its fields have the words of a struct's
  (`NAME.F@`, `NAME.F!`, `NAME.F.addr`, `p.F@` on `let p:NAME`), each made when
  it is used and only when the program has no word of that name; `NAME.size`
  is not one of them. A field's name may have dots. lang/enum.sl's variants
  are described by it.
- `ct-def-kinds` `[* | name:any] -> [* | text:any]`\
  A word's effect with its types and its `own` and `tmp`, from the line above
  the word, its operands, its C declaration or `ct-def-set-kinds`; nil
  when it is not known. Code has its own effect: `f:ptr(int -> )`.
- `ct-def-set-doc` `[*, name:any | text:any] -> [*]`\
  Give a word a description, instead of the comment above it (generated
  code has none): lines without `#`. The name may be defined later. The
  REPL's `:doc` and the language server show it.
- `ct-def-doc` `[* | name:any] -> [* | text:any]`\
  A word's description: that of `ct-def-set-doc`, else the comment
  above the word without the `#`s and without its `#NAME [...] -> [...]`
  line. nil when it has none.
- `ct-parser-register-block-opener` `[* | name:any] -> [*]`\
  `ct-parser-unregister-block-opener` `[* | name:any] -> [*]`\
  Edit the words counted as block openers, besides the language's own, where the
  parser looks ahead for an `end`. This never disables a built-in construct.
- `ct-control-register-override` `[* | name:any] -> [*]`\
  `ct-control-unregister-override` `[* | name:any] -> [*]`\
  Route `if`, `else`, `elif`, `for`, `while`, `do`, `let`, `defer` or `arena-scope`
  (only these) to the immediate word of that name; `defer` and `arena-scope` are
  not in compile-time code. While registered, a missing, runtime-only, or
  non-immediate handler is an error; it never falls back to the
  built-in. The name of a `for NAME in` is read by the compiler: the loop is
  the one of the next `for_begin` operation.

## Parser stream

Compile-time words can read, rewind, and extend the live token
stream while the parser runs. Positions are token indexes in
`[0, token-count]`. Injected tokens are read next and go through the
normal stages again (reader rewrites, token hook, macros, grammar
rewrites); they are never turned back into source text.

- `ct-parser-consume` `[*] -> [* | token:any]`\
  Consume the next token. Raises a parse error at end of input;
  check `ct-parser-eof?` first when input may be exhausted.
- `ct-parser-peek` `[* | offset:any] -> [* | token-or-nil:any]`\
  Look ahead without consuming; 0 is the next token. The offset
  must be a non-negative integer; past the end pushes nil.
- `ct-parser-current` `[*] -> [* | token-or-nil:any]`\
  The most recently consumed token, or nil. Consuming and
  collecting update it; peeking and injecting do not. While an
  immediate word runs it starts as the word's own token, so read it
  before consuming if it should anchor generated tokens.
- `ct-parser-get-pos` `[*] -> [* | position:any]`\
  `ct-parser-remaining` `[*] -> [* | count:int]`\
  `ct-parser-eof?` `[*] -> [* | bool]`\
  `ct-parser-tail` `[*] -> [* | tokens:any]`\
  Inspect the cursor, the number of tokens left, the end-of-input
  state, and a copy of the remaining tokens. None of them consume.
- `ct-parser-set-pos` `[* | position:any] -> [* | old-position:any]`\
  Move the cursor; the current token becomes the token before the
  new position (nil at 0). Out-of-range positions are errors.
- `ct-parser-slice` `[*, start:any | end:any] -> [* | tokens:any]`\
  The tokens between two positions, in stream order (the smaller
  position first), without moving the cursor.
- `ct-parser-inject` `[* | tokens:any] -> [*]`\
  Insert a list of tokens at the cursor, in list order, without
  moving it. Every element must be a token. Build tokens with
  `token-with-lexeme` or `token-from-origin`.
  A token made so (not one read from the program) that names a word of the file
  the running word is in means that word, also when the file was imported
  `as ALIAS`: where no word `NAME` is, it is read as `ALIAS.NAME`.
- `ct-parser-inject-end` `[* | tokens:any] -> [*]`\
  The same at the end of the input: the tokens are compiled after the
  program's text, those of an earlier call first (`q( )` puts the words it
  makes there).
- `ct-parser-top-code` `[*] -> [* | names:any]`\
  From the first call on, code outside of definitions is no error in what is
  read of the program: each line of it, with the blocks it opens, is a word
  `[*, ...] -> [*, ...]`. names are those of the pieces so far, in the order of
  the text. A library makes a program of them: it calls the word when it is
  imported, puts an immediate word of its own at the end
  (`ct-parser-inject-end`), and that one writes `word main` with the names in
  it. A `[ ... ]` right before a definition is not code. In an eval and in the
  REPL, which run such code themselves, it changes nothing and names is empty.
  `ct-def-source` has the text of a piece, the candidate's
  `source-origin` its line.
- `ct-parser-inject-as` `[*, tokens:any, kind:any, name:any | site:any] -> [*]`\
  The same, the tokens being an expansion: they get an ExpansionFrame of
  that kind and name, its call site the token site (`ct-parser-current` at
  the start of the immediate word), added to those of an expansion the
  site is in. Errors and warnings in what is compiled from them are shown
  where the tokens were written, with the note "in KIND 'NAME' at
  FILE:LINE" for the site; a debugger and `--debug` traces show the
  written lines too.
- `ct-parser-collect-until` `[* | delimiter:any] -> [*, tokens:any | found:any]`\
  Consume up to and including the delimiter and return the tokens
  before it. At end of input pushes the tokens read and 0. The
  delimiter must be non-empty.
- `ct-parser-collect-balanced` `[*, open:any | close:any] -> [*, tokens:any | found:any]`\
  Call after consuming the outer opener. Returns the interior,
  nested pairs included, and consumes the matching close. When open
  and close are equal the first match closes (no nesting).
- `ct-parser-collect-block` `[*] -> [*, tokens:any | found:any]`\
  Call in the word that opens a block. Returns the tokens up to the
  `end` that closes it, blocks inside it included (if, for, let, ...
  and the registered block openers), and consumes that `end`. At end
  of input pushes the tokens read and 0.
- `ct-parser-collect-definitions` `[*] -> [*, parts:any | found:any]`\
  The same for a block of definitions: up to the `end` that closes it,
  whatever ends a definition in it (`word ... end`, `struct ... end`,
  `macro ... ;`, `:asm ... { } ;`, `private ... end`, an `extern`'s line),
  and consumes that `end`. parts is a list of lists of tokens: a
  definition or block each, or a single token that starts none (`inline`,
  `const`, a word called at the top level). At end of input pushes the
  parts read and 0.
- `ct-parser-register-definition-form` `[* | form:any] -> [*]`\
  Tells the compiler of a defining word of the library's own: how it is
  written, and which names it defines. form is the word, then `NAME` where
  the name stands, then the names made from it:\
  `"hook NAME"`\
  `"stack NAME:KIND >NAME NAME> NAME@"`\
  `"enum NAME end"`\
  Those names then have what the compiler's own definitions have: `ALIAS.`
  in a file imported `as ALIAS`, `import ... only`, `private` blocks and
  `__NAME`. The prefix is put in the text before the library's word reads
  it, right before NAME (`>m.points`), so the word gets `m.points` or
  `FILE:__points` as its name's token. `NAME.anything` needs no mention.
  `NAME:KIND` says that a kind may follow the name; a word of form before
  `NAME` stands for a token before it.\
  With `end` last, or with the word alone (`"enum"`), the definition goes up
  to the first `end` after it, as a `struct`, and
  `ct-parser-collect-definitions` takes it whole. A form with blocks inside
  is a block opener (`ct-parser-register-block-opener`).\
  With `text` last (`"page NAME text"`) the definition's body is text of any
  kind, which L2 does not read: see [Text in a definition](#text-in-a-definition).\
  Call it in a word the library runs (`compile-time my-forms`), the string
  written right before it: a file's names are looked at before its imports
  are read, and the compiler finds the call in the library's text.
- `ct-parser-definition` `[*] -> [* | name:any]`\
  The definition being compiled, nil at the top level: what an immediate
  word that makes definitions checks first.
- `ct-parser-expected` `[* | expected:any] -> [*, token-or-nil:any | matched:any]`\
  Non-consuming check of the next token against a lexeme, a token,
  or a non-empty list of them. Pushes the token and 1 on a match,
  or nil and 0 on a mismatch or at end of input.
- `ct-parser-checkpoint` `[*] -> [* | checkpoint:any]`\
  `ct-parser-restore` `[* | checkpoint:any] -> [* | restored:any]`\
  A checkpoint is an immutable opaque value holding the cursor and
  current token. Restoring pushes 1, or 0 without changing anything
  when the checkpoint belongs to another parser or its position no
  longer fits the stream. It does not undo injected tokens.
- `ct-parser-session-begin` `[*] -> [* | session:any]`\
  `ct-parser-session-commit` `[* | session:any] -> [* | committed:any]`\
  `ct-parser-session-rollback` `[* | session:any] -> [* | rolled-back:any]`\
  A session saves the token list, cursor, and current token, so a
  rollback also undoes injected tokens. Sessions nest in strict
  LIFO order: commit and rollback push 1 for the open topmost
  session and 0, changing nothing, for any other session. They do
  not undo definitions, rewrites, or other side effects.

### Text in a definition

A form declared with `text` last has a body in another language, HTML for
example, with L2 code in it:

```
"page NAME text" ct-parser-register-definition-form
"page" ct-parser-register-block-opener

page greeting(name:str)
    <p class="big">Don't panic, {name}! # 1</p>
end
```

- It starts at the beginning of a line, or of an indented one in a `private`
  block: the form's word, a name, maybe values in `( )`, which may go on
  over lines, and maybe ` -> ` and more on that line, which the word reads as
  tokens. The body starts on the next line.
- It ends at the first line with nothing but `end` on it, at the same column.
- In it, quotes, `#`, `\` and all else are plain text. `{` starts code, up to
  its `}`. A `{` before a blank, a `}` or a `#` is text, and so is `{{`.

The library's word reads the text as string literals and the code as tokens:
here `greeting ( name:str ) "    <p class=\"big\">Don't panic, " { name } "! # 1</p>" end`.
(`{{` stays as it is in the string.) A token's place, that of a part of a
string too (`token-slice`), is the one in the file, so an error can point at
the character. Names in the code are names of the file: private ones and those
of an `import ... as` work. In a text without `end`, or code without `}`, the
error is `syntax-unterminated-text`.

## Tokenizer and source cursor

The default L2 tokenizer splits text at whitespace (the 25 fixed
Unicode `White_Space` code points) and at configured separators.
String literals, character literals, and # comments are fixed
rules. A backtick is always a token of its own, and a backtick after a
backslash is one escaped-backtick token; both end a word in progress. At each
position the longest matching separator wins over word text, so
with `;` configured, `;end` is `;` then `end`.

- `ct-tokenizer-get-config` `[*] -> [* | config:any]`\
  A detached copy of the configuration map. Its only key is
  separators, a list of non-empty strings, initially
  `( ) { } ; , [ ]`.
- `ct-tokenizer-set-config` `[* | config:any] -> [*]`\
  Validate the complete map and replace the configuration. The
  separators key is required; unknown keys, empty strings, and
  separators containing whitespace, a quote, a backtick, or # are
  errors that leave the configuration unchanged. The setting
  lasts for the rest of the compilation and affects only later
  tokenization: source already read is not split again.
- `ct-tokenizer-run` `[*, text:any | path:any] -> [* | tokens:any]`\
  Tokenize text with the current configuration. Each token's
  origin names path (used as given) and its exact span in text.
  No rewrites, hooks, or macros are applied. Unterminated or
  malformed literals are errors at their source span.
- `ct-tokens-at` `[*, text:any | token:any] -> [* | tokens:any]`\
  The same, but each token stands where `token` does, as
  `token-with-lexeme` makes one: for code a macro writes as text,
  whose errors and definitions belong to the place the macro
  stands at (`text name ct-tokens-at ct-parser-inject`).

A source cursor reads raw text one code point at a time, for
frontends with their own lexical rules. It is a mutable handle:
every reference to it sees the same position. Offsets are 0-based
code-point indexes; LF, CRLF, and lone CR each end one line.

- `source-cursor-new` `[*, text:any | path:any] -> [* | cursor:any]`\
  New cursor at offset 0. path is used as given, without lookup.
- `source-cursor-peek` `[* | cursor:any] -> [* | codepoint:any]`\
  `source-cursor-read` `[* | cursor:a] -> [*, cursor:a | codepoint:any]`\
  The next code point as an integer; read also advances. At end
  of text both raise `source-cursor-eof` without moving.
- `source-cursor-eof?` `[* | cursor:any] -> [* | bool]`\
  `source-cursor-pos` `[* | cursor:any] -> [* | offset:any]`\
  `source-cursor-set-pos` `[*, cursor:a | offset:any] -> [* | cursor:a]`\
  Inspect or move the cursor; set-pos accepts `[0, length]`.
- `source-cursor-slice` `[*, cursor:any, start:any | end:any] -> [* | str:any]`\
  `source-cursor-span` `[*, cursor:any, start:any | end:any] -> [* | origin:any]`\
  The text, or a SourceOrigin with line and column, of the range
  `[start, end)`, without moving the cursor. Bad offsets or ranges
  raise `source-cursor-invalid-argument`.

## Imports and custom frontends

An import request is the token import followed by a string
literal path. A line `import path` in L2 source is that request.
The parser loads the file when it reaches the request, so CT code
that ran earlier (for example `ct-tokenizer-set-config`) applies to
it. Each file is loaded once; relative paths resolve against the
importing file's directory, then the include paths. A request that
is not followed by a string literal raises `import-malformed`; a
missing file raises `import-unresolved`.

A file selects a custom frontend with a header on its first
nonblank line:

```
frontend "my_lang.sl" entry-word   # entry optional
```

The implementation is ordinary L2 source, imported once per
compilation with the default frontend. Its entry word (default
`frontend-parse`) runs at compile time for each file that uses the
frontend:

```
entry   [*, text:any | path:any] -> [* | tokens:any]
```

`text` is the file's exact content, header included (skip it, but
keep offsets into the full text); `path` is its canonical path. It
must leave exactly one list of tokens. The tokens are parsed as
they are: reader rewrites, the token hook, and grammar rewrites do
not apply to them. Each gets an outer expansion frame of kind
frontend naming the entry word. The frontend owns import syntax and
lowers imports to `import "path"` requests; files imported without a
header use the same frontend. Errors use `frontend-header-invalid`,
`frontend-implementation-unavailable`, `frontend-entry-unavailable`,
`frontend-invalid-result`, and `frontend-entry-failed`.

## Quotations and syntax

Backticks quote source as a compile-time value: `1 2 +` is an
immutable Syntax value holding those Tokens. Nothing inside runs
when the value is built. Contents use the ordinary tokenizer
(strings are atomic, comments are dropped); quotations do not
nest. Inside a quotation, `\$name` gives the token `$name`, a backslash and a
backtick give a backtick, and `\\` a backslash; any other escape is an error
(`syntax-escape-invalid`). `$name` splices a macro parameter or match
binding (a Token, or all Tokens of a Syntax); an unbound `$name` is
an error when the quotation is evaluated. A quotation without a
closing backtick is `syntax-unterminated-quotation`. Quotations are
compile-time only: one reached from runtime code is
`syntax-quotation-runtime`, so words holding them are compile-only.
Literal Tokens keep their source origin.

`$( code )` runs compile-time code and splices its value: a Token
or Syntax as is, a string as one word, an integer as a literal,
a list element by element. The value is the top of the stack
afterwards; the code may consume one value below it, so `$( )`
splices (and consumes) the top value and `$(dup)` a copy. Earlier
`$( )` values are already taken off the stack. Text written against it is
pasted on: `get-$(name)` and `$(name)-x` form one token. Quotations
may appear inside `$( )`. Quotations do not nest: a macro that
generates a macro writes the inner quotation with escapes,
a backslash before each inner backtick and `$name`:

```
macro make-adder (name n) `macro $name (x) \` \$x $n + \` emit ;` emit ;
```

Unique names come from `gensym`:

```
`word $("tmp" gensym) 1 end`
```

- `syntax-length` `[* | syntax:any] -> [* | count:int]`\
  `syntax-get` `[*, syntax:any | index:int] -> [* | token:any]`\
  Checked read; negative indices count from the end.
- `syntax-slice` `[*, syntax:a, start:any | end:any] -> [* | syntax:a]`\
  `syntax-concat` `[*, left:any | right:any] -> [* | syntax:any]`\
  `syntax>list` `[* | syntax:any] -> [* | tokens:any]`\
  `list>syntax` `[* | tokens:any] -> [* | syntax:any]`\
  Only a list of Tokens is accepted.
- `emit` `[* | syntax:any] -> [*]`\
  Insert the Syntax's Tokens at the current position of the input
  being compiled, so the parser reads them next. Outside a parse it
  raises `emit-no-input`.

  ```
  [*] -> [*]
  word define_answer `word answer 42 end` emit end
  compile-time define_answer   # answer is defined here
  ```
- `match` `[pattern] => body ... end`\
  Compile-time dispatch on the upcoming input values (Tokens, or a
  whole quotation as one Syntax value). Clauses are tested in order
  without consuming; the first match is consumed and its body runs
  with its `$name` bindings. Elements: literal, `*`, `$name`,
  `$name:type`, `\x`. `[_]` is the default (last; an empty body
  passes input through). The rewrite-only forms `$*name`, `x?`, `x*`,
  `x+` and `!x` are rejected (escape them for literals). Exact duplicate
  patterns warn (`match-duplicate-pattern`). Bad patterns are
  `match-pattern-invalid`; no fitting clause is `match-no-clause`.
  Repetition: `$( elements )*` (zero or more) or `$( ... )+` (one
  or more), with an optional separator written against the
  quantifier (`$( $k, =, $v ),*`). It is greedy and gives back
  iterations the rest of the pattern needs; each name inside binds
  to a list. In a quotation, `$( ... )*` repeats its tokens once per
  element of the repeated names it uses (all of equal length), with
  the separator between: `$( word $k $v end )*`.
- `gensym` `[* | prefix:any] -> [* | name:any]`\
  A fresh identifier: the prefix reduced to `[A-Za-z0-9_]` (`g` if
  empty, `g_` prepended before a digit), then `_N` from a counter
  that only grows, skipping names that are already defined.

## Assembly output control

These compile-only words add trusted assembler fragments to the
output of the current compilation. Fragments are strings emitted
verbatim (no parsing or normalization); between a fragment and its
neighbour one LF is inserted only when neither side already has a
line break there, and empty fragments emit nothing. Set validates
the whole list before changing the buffer.

- `ct-output-append-text-preamble` `[* | fragment:any] -> [*]`\
  `ct-output-set-text-preamble` `[* | fragment-list:any] -> [*]`\
  The .text preamble: emitted after the runtime prelude and before
  word definitions. It never owns the entry point: a program with
  its own `_start` uses `:asm _start { ... } ;`.
- `ct-output-append-data` `[* | fragment:any] -> [*]`\
  `ct-output-set-data` `[* | fragment-list:any] -> [*]`\
  CT .data fragments, emitted after definition data (string
  literals) and before variable storage. Set affects only
  these fragments, never compiler-generated data.
  What one run of compile-time code (an immediate word, a `compile-time` line)
  appends is one piece, and a piece that nothing names is left out of
  the program, here and in the .bss: a piece stays when the program's code or a piece
  that stays has one of its labels, when it has a `global LABEL` line, and when it is
  made at the top level of the file that is compiled or by a plugin once the program is
  read (`program.checked` and later). What an imported file makes at its
  top level (its `global` lines too) stays or goes together. Two labels that are read
  from one to the other belong in one run or at one file's top level. Every piece stays in a library
  (`--artifact`), with `--no-dce`, `--word-table`, `--live` and `--check-threads`, and
  when a line is none of nasm's data lines (`%macro`, `section`).
- `ct-output-append-bss` `[* | fragment:any] -> [*]`\
  `ct-output-set-bss` `[* | fragment-list:any] -> [*]`\
  The runtime BSS buffer, which starts as the standard runtime
  layout (dstack, rstack, `list_capture_*`, `l2_tls_on`, `__tls_main`).
  Append adds to it; set replaces all of it (`list-new`: empties it),
  so a replacement must provide those runtime symbols itself.
  Compiler-generated BSS (for example bss lists) is always emitted
  after the buffer.

## Assertions and errors

- `static-assert` `[* | condition:any] -> [*]`\
  The condition must be a boolean or an integer (other types are a
  type error). False or zero raises `static-assertion-failed`
  (`ct_execution_error`) at the call site.
  At the top level, `static-assert CODE "message" end` runs CODE and
  checks the condition it leaves (see [`static-assert`](programs.md#static-assert)).
- `ct-parser-error` `[* | message:any] -> [*]`, does not come back\
  Abort compilation with the given error message. The error is
  located at the parser's current input (the user code being
  processed); the raising CT code is shown as a related note. A
  message that starts with `[a-code] ` has that code, others
  `ct-parser-error-raised` (`ct-parser-error-at` too).
- `ct-parser-error-at` `[*, message:any, line:int | column:int] -> [*]`, does not come back\
  Like `ct-parser-error`, at a 1-based line and column of the file
  the parser is currently reading.
- `ct-parser-warning` `[* | message:any] -> [*]`\
  A warning (`ct-warning-raised`) at the parser's current input, as
  `ct-parser-error`'s place: an immediate word's use, for one.

## Diagnostics

Every compiler error is a Diagnostic: an immutable value with a
severity (error, warning, or note), a stable code, a category
(errors only, lowercase `snake_case`), an optional phase, a message,
a primary SourceOrigin, and ordered related records. Codes and
categories are stable; message text is not. Built-in codes map to
categories, for example `lexer-unterminated-string` -> `lexer_error`,
`import-unresolved` -> `import_error`, `static-assertion-failed` ->
`ct_execution_error`, `emission-unknown-word` -> `emission_error`.

- `diagnostic-new` `[*, severity:any, code:any, category:any, phase:any, message:any, primary:any | related:any] -> [* | diagnostic:any]`\
  Build a Diagnostic. An error needs a category. A warning's is the
  group it belongs to, or nil: `-W no-GROUP` turns it off, as
  `-W no-CODE` does (`"kinds"`: `-W no-kinds`). A note needs nil. `phase` is a string or nil, `primary` a SourceOrigin, and
  `related` a list of maps with keys kind, optional message, origin.
- `diagnostic-severity` `[* | diagnostic:ptr] -> [* | severity:any]`\
  `diagnostic-code` `[* | diagnostic:ptr] -> [* | code:any]`\
  `diagnostic-category` `[* | diagnostic:any] -> [* | category-or-nil:any]`\
  `diagnostic-phase` `[* | diagnostic:any] -> [* | phase-or-nil:any]`\
  `diagnostic-message` `[* | diagnostic:ptr] -> [* | message:any]`\
  `diagnostic-primary` `[* | diagnostic:any] -> [* | origin:any]`\
  `diagnostic-related` `[* | diagnostic:any] -> [* | records:any]`\
  Read one field. `diagnostic-related` returns fresh maps.
- `ct-diagnostic-raise` `[* | diagnostic:any] -> [*]`, does not come back\
  Raise an error Diagnostic through normal error handling, keeping
  all its fields: it is reported at its primary origin when that is in
  a file of the program, else at the call. Custom frontends report
  syntax errors this way.
- `ct-diagnostic-warning` `[* | message:any] -> [*]`\
  `ct-diagnostic-note` `[* | message:any] -> [*]`\
  Report at the calling CT code's location. The warning and
  note are recorded (codes `ct-warning-raised`, `ct-note-raised`) and
  published as `compile.diagnostic` events. A Diagnostic of that
  severity in place of the message is reported with its own code at
  its primary origin.
- `ct-diagnostic-list` `[*] -> [* | maps:any]`\
  The recorded diagnostics in order, as maps with keys severity,
  code, category, phase, message, primary, and related.

## Definitions

Definitions share one global namespace. A name keeps every
definition registered for it (its candidates). The selected
candidate has the highest priority; equal priorities go to the
newest registration. `priority <int>` sets the next definition's
priority (default 0, no bounds). An equal-priority redefinition
warns; a lower one is kept as a shadowed fallback with a note.
Removing the selected candidate reveals the next one. Built-in
handlers (compile-time, runtime-mode CT, and emission intrinsics)
are per-name baselines, not candidates, so a built-in-only name
has no candidates.

A source definition becomes a candidate only when its body is
complete; CT code cannot see it while it is being parsed. A CT
call keeps the candidate it started with; later lookups see the
current selection. CT invocation and runtime emission both use the
selected candidate: a selected runtime-only candidate cannot run
at compile time and never falls back to a lower one. Emission takes
one snapshot of the selected definitions per attempt.

Each candidate has an opaque DefinitionHandle. Copies compare
equal, handles have no order and are not map keys, and a removed
candidate's handle goes stale forever.

Every word here takes a definition as `def`: its handle, or its name,
which means the candidate the name selects. A name without a
definition is an error (`definition-unknown`); `ct-def-find` tells
whether there is one. Candidates owned by a language pack can be read
but not changed by these words (`definition-owned`; `ct-macro-set`
may). Argument errors
use category `definition_error`. What reads or changes a definition in
other ways is in [User-defined modifiers](#user-defined-modifiers).

- `ct-def-find` `[* | def:any] -> [* | handle:any]`\
  The handle; nil when no definition has the name, or the handle is stale.
- `ct-def-candidates` `[* | name:any] -> [* | records:any]`\
  Immutable DefinitionCandidate maps, highest priority first then
  newest, with keys handle, name, owner, eligible?, priority,
  selected?, kind (`l2`, `assembly`, `external`, `macro`),
  `source-origin`, immediate?, compile-only?, runtime-only?,
  inline?, preserve?, prefer-l2?, compile-time-intrinsic?,
  runtime-intrinsic?, and `emission-intrinsic?`.
- `ct-def-exists?` `[* | name:any] -> [* | bool]`\
  `ct-def-names` `[* | prefix:any] -> [* | names:any]`\
  Names backed by a candidate or a built-in; those that begin with the
  prefix (`""`: all), each once, sorted.
- `ct-def-body` `[* | def:any] -> [* | ops:any]`\
  `ct-def-asm` `[* | def:any] -> [* | text:any]`\
  `ct-def-source` `[* | def:any] -> [* | text:any]`\
  A word's op maps (or a text macro's expansion); an `:asm` body; the
  declaration's exact original text, kept across body edits and by
  clones. nil when the definition has none (generated definitions have
  no source).
- `ct-def-set-asm` `[*, def:any | source:any] -> [*]`\
  Needs an `:asm` definition.
- `ct-def-clone` `[*, def:any | new-name:any] -> [* | handle:any]`\
  Copy a candidate under a name with its priority, a new handle,
  and a new registration position. Built-in handlers are not copied.
- `ct-def-unregister` `[* | def:any] -> [*]`
- `ct-def-register-source` `[* | source:any] -> [* | handles:any]`\
  Parse a fragment of `word` and `:asm` definitions and register
  them in order, returning their handles. Nothing is registered
  when the fragment fails to parse. Needs an active compilation.
  A word followed by immediate or compile-only is so at once: the
  input after the call can use it (its code is compiled after the
  input).
- `ct-def-predeclare-all` `[*] -> [*]` (immediate)\
  Register every later top-level `word` in the parse stream now,
  so CT code can call them early. When parsing reaches one, it
  completes the same candidate.

Events: `definition.candidates.changed` (operation: register,
unregister, rename, `set_priority`, clone, update) carries the
candidate handle, candidate-before/candidate-after records, and
the previous and current selected handles. It is followed by
`definition.selection.changed` (name, previous-handle,
selected-handle, cause) for each name whose selection changed.
A source definition publishes them after `word.compile.end`.

## User-defined modifiers

A modifier is a name written next to a top-level `word` or `:asm`
definition. Its handler, a compile-only word `[* | handle:any] -> [*]`,
runs with the definition's DefinitionHandle. A modifier name at
the top level is the modifier; elsewhere it is an ordinary call.
Its arguments follow it; the handler reads them with the parser
words ([Parser stream](#parser-stream)). See [User-defined modifiers](modifiers.md).

- `ct-modifier-define` `[*, name:any, handler:any, place:any | kinds:any] -> [*]`\
  place: "prefix" (before `word` or `:asm`), "suffix" (after the
  definition's `end` or `;`) or "both" (a suffix on the line of the
  previous definition's end, a prefix elsewhere). kinds: a list of
  `"word"` and `":asm"`, or nil for both. Defining a name again
  replaces its modifier; keywords are refused.

A suffix handler runs on the definition just read. A prefix handler
runs at its token: writes to the handle are applied when the
definition is complete, in the order written (inline, preserve and
priority as the native modifiers are); reading it is
`definition-modifier-invalid` until then.

- `ct-modifier-later` `[*, handle:any | word:any] -> [*]`\
  Run WORD `[* | handle:any] -> [*]` with the handle once the definition
  is read: at once when it is.
- `ct-modifier-name` `[*] -> [* | name:any]`, the running modifier's\
  `ct-modifier-place` `[*] -> [* | place:any]`, "prefix" or "suffix"\
  Nil outside a handler.
- `ct-modifier-error` `[* | message:any] -> [*]`\
  An error at the modifier (`definition-modifier-error`, or the code
  of a `[code] ` prefix).
- `ct-modifier-warning` `[* | message:any] -> [*]`\
  A warning at the modifier (`warning-modifier`).
- `ct-def-name` `[* | def:any] -> [* | name:any]`\
  `ct-def-kind` `[* | def:any] -> [* | kind:any]`, "word" or ":asm"\
  `ct-def-place` `[* | def:any] -> [* | origin:any]`, a source origin\
  `ct-def-tokens` `[* | def:any] -> [* | syntax:any]`\
  The last: a word's body without `word NAME` and `end` (the one set
  last, if any); nil for `:asm`.
- `ct-def-effect` `[* | def:any] -> [*, in:any | out:any]`\
  The counts set by `ct-def-set-effect`, else its effect's, in cells;
  nil nil when neither is known.
- `ct-def-priority` `[* | def:any] -> [* | priority:any]`\
  `ct-def-flag?` `[*, def:any | bool] -> [* | on:any]`\
  flag: inline, preserve, noinline, noreturn, returns-twice,
  must-use, pure, wrapping, takes-format, throws, immediate, compile-only, runtime-only,
  prefer-l2 (its L2 body runs at compile time, not the built-in of its
  name), and implicit-compile-only (one that is compile-only because it calls
  a compile-only word; it cannot be set).
- `ct-tags-of` `[* | def:any] -> [* | map:any]`, tag -> value
- `ct-def-set-flag` `[*, def:any, bool | on:any] -> [*]`\
  immediate and compile-only only on the definition just read.
- `ct-def-set-priority` `[*, def:any | priority:any] -> [*]`\
  `ct-def-rename` `[*, def:any | name:any] -> [*]`: the handle is kept, and the
  definition becomes the newest of that name\
  `ct-def-set-effect` `[*, def:any, in:any | out:any] -> [*]`\
  `ct-def-set-rstack-effect` `[*, def:any, in:any | out:any] -> [*]`: the return
  stack's, as the `R:` part of an effect says it (nil: unknown). The stack
  checks look at both. `stack-effect NAME IN OUT` and `rstack-effect NAME IN OUT`
  (core/core.sl) say them in source\
  `ct-def-set-body` `[*, def:any | body:any] -> [*]`\
  body: a string or Syntax; the word is compiled again from it,
  keeping its flags, priority and effect.
- `ct-def-wrap` `[*, def:any, before:any | after:any] -> [*]`\
  The body becomes `BEFORE defer AFTER end BODY`: AFTER runs wherever
  it is left (`end`, `ret`, `?ret`, `break`, `continue`, a throw). A string,
  Syntax or nil each.
- `ct-def-tag` `[*, def:any, tag:any | value:any] -> [*]`\
  `ct-defs-tagged` `[* | tag:any] -> [* | handles:any]`\
  The definitions tagged so, in the order tagged.

`stdlib/lang/modifiers.sl` has modifiers made so (`tag`, `hot`, `traced`, `timed`,
`leaf`, `nosys`) and `wrap-modifier` and `check-modifier`. A modifier named as one of
the language's takes its place.

- `ct-modifier-word` `[*] -> [*]`\
  The modifier defined by the text after it, to its `;`: one that needs no code
  (`modifier-word` of core/control.sl; see [Modifiers without code](modifiers.md#modifiers-without-code)).

Errors: `definition-modifier-invalid` (a modifier with no definition,
a kind it does not take, a handler that is not defined or leaves the
stack changed, a pending handle read), `definition-argument-type`.

## Eval

An l2s built with `-D L2S_FULL_EVAL` (by hand: the build makes
none) opens itself to compile-time code:

```
selfhost/l2s selfhost/l2s.sl -O3 -D L2S_FULL_EVAL -o l2s-full
```

It carries its own word table (`--word-table`, `--no-dce`: about 4 MB
more), and only compile-time code sees the two below; runtime code
naming them is an unknown word, as is any code in an l2s built
without the define. Without it nothing of this is compiled in.
Compile-time code so can do whatever l2s can: use it only with
sources you trust.

- `l2s.NAME` (the full l2s only)\
  l2s's own word NAME (as in `selfhost/l2s.sl`) called on the
  compile-time stack: a string is passed as its address and length,
  the cells it leaves come back as integers. It runs on l2s's real
  state (the dictionary, the parser, the output).

  ```
  "answer" l2s.find-name   # the entry of the definition, or 0
  ```
- `l2s-replace` `[*, name:str | word:str] -> [*]` (the full l2s only)\
  One of l2s's words is the program's from now on, in this compile; with `""` for the
  word it is l2s's own again. While the program's word runs, `l2s.NAME` is l2s's own, so it
  can do a part and leave the rest to it. These can be replaced, and their names,
  what they take and what they leave stay as they are:

  | Word | What it does |
  | --- | --- |
  | `ir_allocate` `[* \| lower:ptr] -> [*]` | gives each value of a word a register, or a place in the frame (`IrLower`) |
  | `ir_allocate_fp` `[* \| lower:ptr] -> [*]` | the same for doubles |
  | `ir_inline_limit` `[*, place:int \| def:ptr] -> [* \| ops:int]` | the most operations of a word that is copied into a caller |
  | `ir_unroll_copies` `[*, form:ptr \| block:int] -> [* \| n:int]` | how many rounds of a loop go between two tests (`--profile-use`) |
  | `ir_cold_last` `[* \| form:ptr] -> [*]` | the order of the blocks: those seldom run last |
  | `oa-assemble` `[*, addr:ptr, len:int \| object:int] -> [* \| ok:bool]` | the assembler: a program's whole text to its bytes |

  Everything else in l2s may change with any commit, its records too. The steps of the
  optimizer are put in and left out with `ct-optimizer-set-steps`, in any l2s.

  ```
  [*, place:int | def:ptr] -> [* | ops:int]
  word at-most-20 l2s.ir_inline_limit 20 min end
  compile-only
  [*] -> [*]
  word smaller "ir_inline_limit" "at-most-20" l2s-replace end
  compile-only
  compile-time smaller
  ```
- `l2s-eval` (the full l2s only)\
  Takes a string, or an address and a length, and leaves nothing. The text is compiled into the
  program as if it were written there: at the top level (a compile-time directive) at once, so its
  definitions are there for what follows and its compile-time
  directives run; inside a definition (an immediate word) right
  after that definition. Its errors are the compile's, at its
  lines in `<l2s-eval>`.

  ```
  [*] -> [*]
  word gen "word sq dup * end" l2s-eval end
  compile-time gen
  word main 7 sq puti cr 0 end
  ```
- `eval_program` `[*, addr:ptr | len:int] -> [* | status:any]`\
  Compile the L2 program whose source is the len bytes at addr
  and run its main as a program of its own (in a child process);
  status is its exit status, as a shell gives it for the program
  l2s builds from that source: the value main leaves on top (0
  when it leaves none) or the one given to `exit` or
  `exit_process`, its low byte (0 to 255); 70 after an error
  nothing caught; 128 and the signal's number when a signal ended
  it (139: a bad address, or a value taken from an empty stack;
  136: a division by zero). 1 is also the status of a source that
  cannot be built (its errors are on stderr) or has no main, -1
  that of an addr of 0 or a len below 0. It is libl2's function,
  declared `extern eval_program 2 1`.
- `syscall` `[*, ..., count:int | nr:any] -> [* | result:any]`\
  Make Linux system call nr with count (0 to 6) arguments, the
  first deepest; at compile time the compiler's own process makes
  it (as compiled code does at run time).

## Macros

How macros and constants are written and used is in [Quotations and
macros](macros.md). These words look at them and change them.

- `ct-macro-context` `[*] -> [* | map:any]`\
  While a macro body runs (also inside helpers it calls): a fresh
  map with macro, definition-origin, call-site, and expansion-trace
  (maps with the same three keys, outermost first). Elsewhere it is
  `macro-context-unavailable`.
- `ct-macro-get` `[* | def:any] -> [*, record:any | found:any]`\
  A detached record with parameters (list of names), body (the
  body's Syntax), and metadata (a user map); nil 0 when there is no
  such macro.
- `ct-macro-metadata` `[*, def:any | key:any] -> [*, value:any | found:any]`\
  One value of the macro's metadata, a copy of it alone: `ct-macro-get`
  copies all of the metadata. nil 0 without the macro or the key.
- `ct-macro-metadata-set` `[*, def:any, key:any | value:any] -> [* | ok:bool]`\
  Sets one value of the macro's metadata to a copy of `value` and leaves the others
  alone: it costs the same however many there are. 0 without the macro.
- `ct-macro-set` `[*, def:any | patch:any] -> [* | ok:bool]`\
  Update any of parameters, body, and metadata in place (handle,
  priority, and position kept). The patch is validated and the
  body parsed before anything changes; the body is not run. A
  change publishes a definition update event. 0 when there is no such
  macro.
- `ct-lang-register-macro` `[*, language:any | name:any] -> [* | ok:bool]`\
  Adopt the selected unowned macro into a language pack; it is
  then eligible only while the pack is active. 0 when there is no
  such macro.

Events: each finished expansion publishes `macro.expansion` with
macro, call-site, depth (0 at top level), attempt, and status;
success adds the emitted tokens, failure the diagnostic code and
phase. Nothing is built unless something subscribes.

## Language packs

A pack owns token hooks, word and macro candidates, and rewrite
rules. They take part in parsing only while the pack is active;
registering does not activate. Pack names are exact strings; an
unknown pack is an error except for the queries noted below.
[examples/timetable.sl](../../examples/timetable.sl) makes `9:30` and `45min` numbers with one.
A hook that belongs to no language is a pack of its own.

- `ct-lang-create` `[* | name:any] -> [* | created:any]`\
  `ct-lang-remove` `[* | name:any] -> [* | removed:any]`\
  Create an inactive pack (0 if it exists); remove a pack and all
  its resources (0 if absent).
- `ct-lang-activate` `[* | name:any] -> [* | changed:any]`\
  `ct-lang-deactivate` `[* | name:any] -> [* | changed:any]`\
  Turn the pack's resources on or off; 0 when already in that state.
- `ct-lang-exists?` `[* | name:any] -> [* | bool]`\
  `ct-lang-active?` `[* | name:any] -> [* | bool]`\
  `ct-lang-list` `[*] -> [* | names:any]`\
  `ct-lang-list-active` `[*] -> [* | names:any]`\
  Queries; 0 for an unknown pack. Lists are sorted.
- `ct-lang-set-meta` `[*, name:any | metadata:any] -> [* | ok:bool]`\
  `ct-lang-get-meta` `[* | name:any] -> [*, metadata:any | found:any]`\
  Store/read a detached map with string keys of portable data (nil,
  integers, numbers, strings, lists, maps); nil clears it.
- `ct-lang-status` `[* | name:any] -> [*, status:any | found:any]`\
  Map with name, active, metadata, `token_hooks` (handle, handler,
  priority, enabled?, active?, and words when it has some; dispatch
  order), words, macros,
  `reader_rewrites` and `grammar_rewrites` (`{handle, name}`).
- `ct-lang-add-token-hook` `[*, name:any | handler:any] -> [* | handle:any]`\
  `ct-lang-set-token-hook-priority` `[*, handle:any | priority:any] -> [* | found:any]`\
  `ct-lang-set-token-hook-enabled` `[*, handle:any | bool] -> [* | found:any]`\
  `ct-lang-remove-token-hook` `[* | handle:any] -> [* | removed:any]`\
  Pack hooks run while their pack is active and they are enabled:
  higher priority first, later registration first on ties. The
  handler name is resolved at each dispatch. Tokens injected by
  several hooks keep dispatch order.
- `ct-lang-set-token-hook-words` `[*, handle:any | words:any] -> [* | found:any]`\
  The hook runs on these tokens alone: a list of their texts (a
  quotation's is `` "`" ``), or nil for all tokens. A hook runs for
  each token of the program that is compiled, so name the words it
  waits for when there are few: the others then cost nothing.
- `ct-lang-register-word` `[*, name:any | word:any] -> [* | ok:bool]`\
  `ct-lang-set-resource-priority` `[*, name:any, resource:any | priority:any] -> [* | found:any]`\
  `ct-lang-get-resource-priority` `[*, name:any | resource:any] -> [*, priority:any | found:any]`\
  `ct-lang-unregister-resource` `[*, name:any | resource:any] -> [* | removed:any]`\
  Adopt the selected unowned word into the pack (replacing the
  pack's earlier candidate of that name), and manage owned words
  and macros. Generic definition words cannot change them.
- `ct-lang-add-rewrite` `[*, name:any, pattern:any, replacement:any, stage:any | rule:any] -> [* | handle:any]`\
  Register a pack-owned rewrite ([Token stream manipulation](#token-stream-manipulation)); it matches while the pack is
  active and the rule is enabled.

## Other words

- `repr` `[* | value:any] -> [* | text:any]`\
  A readable debug representation of any CT value. Not a stable
  format: do not parse it or base decisions on it.

A definition's source at run time: `lang/meta.sl`'s `meta-runtime-get-source` returns
the selected definition's exact source and its length in bytes, at compile time and,
in a program built with `--source-embed`, at run time (when there is none, `"" 0` at compile time and `0 0` at run time).
