# Changelog

All notable changes to L2 are listed here, newest first. L2 has no version
numbers: a build is the commit it comes from, which the compiler prints with
`--version` (`l2 <commit> (l2s)`, with `-dirty` for a checkout with changes;
l2c's said `(l2c)`).

## Since f7029d114386 (2026-12-01)

- **`-O3` uses the processors that are free**: several processes write the words' code, so lev compiles in 1.8 s in place of 3.8 and the compiler itself in 2.8 s in place of 5.6 with six processors. The program is the same byte for byte; `L2_JOBS=N` sets how many, `L2_JOBS=1` is one ([the compiler](docs/compiler.md)).
- Fixed: a `defer` was not run when the throw that left its scope was put there by a compile-time word and nothing else in the scope could throw: `?fail "MSG"`, a test's asserts, a word of your own.
- Fixed: `?ret`, `?fail` and macros with an `if ... end` of their own can stand in the condition of an `elif` (`elif path file_size ?ret 0 > if`).
- Types are also checked in a word with a call of an unknown effect (a `printf` whose format is no literal) up to that call, and what the call takes at the top: `"x" 5 printf` was not told of. `"a" + "b"` and `for i in 10` get a hint.
- `-W suspicious` tells of values that `main` leaves under its exit code (`"12" parse_int puti` prints whether it was a number, and leaves the number), and of a loop in `main` that leaves something each round (`[ 1 2 ] foreach x in x puti end`).
- The address of a global without a type is a `ptr` for the type check: `G puti` is told of, with `G@`.
- `base64_decode` refuses a text that ends in more than two `=`.
- `regex.sl`: a loop over one byte or set that nothing after it can start with (`[a-z]+[0-9]`, `\d*$`) gives no byte back, and a search goes on after its bytes: such a search takes about an eighth of the time, and a long text is gone through once.
- `unicode.sl`: `str_width` takes about a fifth of the time for text beyond ASCII, and the lookups of a code point are faster (an index of the tables).
- `bigint.sl`: products take about a third of the time, `big_divmod` half.
- A `match` on texts compares four bytes at a time with what it looks for in normal builds too (as -O3 does): some 15 %
  faster.
- async.sl: `async_sleep_ms` no longer returns at once when the process has no descriptor left; tasks start and end in
  11 us instead of 28, and sleeping ones need no descriptor. Commands start without a copy of the process (0.4 ms from
  one of 400 MB instead of 15).
- tui/: the terminal emulator takes colours, UTF-8 and cursor moves about twice as fast; `tui.sl` draws 3 to 14 times as
  fast and writes only what changed in a row; tables of 100,000 rows are sorted in about 11 ms.
- `sort`, `sort8`, `bsearch`, bitset.sl, the string maps and sets, a hash map's `foreach`, lru.sl, `gcd`, `isqrt`, mt.sl and
  ring.sl are faster; sortedmap.sl is a B+ tree and three to six times as fast with a million keys.
- Messages: `0x1G` is told how numbers are written, `5 x !` with no x how a local and a global are made, `6 SIZE !` that SIZE is
  a constant, a struct's `x int` that `field` is missing, `n:integer`, `:string` and the like which type is meant.
  `Color.pink` is told which names Color has, and a loop `foreach x in` that leaves the element that x is its place.
- The compiler tells when a file cannot be written (a full disk) and leaves the old program as it is; `-o DIRECTORY` is an
  error and no longer "built"; a source that starts with a byte-order mark is read; `l2s DIRECTORY` says what is wrong.
- ini.sl: two sections whose names have the same length no longer become one.
- bitset.sl: `bitset_intersect` and `bitset_union` are right for sets of different sizes.
- math.sl: `div_ceil` and `div_round` are right up to the ends of 64 bits; mt.sl: `mt_randrange` and `mt_randint` take ranges of 2^63
  numbers and more; float.sl: `fpow` is exact to the last places for large and negative whole exponents, and right for a negative
  base with an exponent of 2^31 or more.
- compress.sl: `gunzip` checks the header's CRC and refuses reserved flags; encoding.sl: LEB128 numbers of more than 64 bits are
  refused in the tenth byte too; strbuf.sl: `strbuf_append_fixed` with 20 decimals and more; str.sl: `edit_distance` never gives
  more than limit + 1.
- sqlite: a journal or WAL file that cannot be read is an error and stays; it was taken for an empty one. The ACME client does not make a
  new account when the old one's file cannot be read.
- `file_write_atomic` keeps the file's permissions and owner; `copy_file` onto the same file leaves it alone; an error of close after
  writing is told. The line editor's history is written whole or not at all.
- Commands work in a program without stdin, stdout or stderr; `tcp_accept`, `sock_connect` and `unix_connect` go on after a signal.
- `l2 fmt`, `merge`, `migrate`, `learn`, `editor`, `reduce` and the package commands write a file whole or not at all, and write over none they
  cannot read.
- `l2 db --fail` tells of a rename that failed and of a close that lost what was written.
- New: `l2 prof --grow WORD FILE` tells how a word's time grows with its input (not at all, with its length, with the square,
  each one more twice as long ...): texts of many kinds and numbers, each time twice as large, made from the types in its effect.
- Fixed: lev wrote over a file it could not read (no permission, no descriptor left, a disk's error) with what was typed
  into the empty window; `:w` refuses now, `:w!` writes. It says when its clipboard file cannot be written, and what a
  language server changes in files that are not open is written whole or not at all.
- dns.sl: a query that gets lost is sent again, up to three nameservers of resolv.conf are asked, one where nobody
  listens is told at once (ECONNREFUSED), and `dns_resolve_tcp` has its time limit for the connection too.
- Fixed: a scheduler of async.sl went round without a stop when poll() did not take all its descriptors.
- `http_run_workers` gives 1 and says so when it cannot wait for signals.
- Fixed: `l2 fmt -`, `l2 merge -p` and `l2 db --diff` took an input that broke off or a full disk for success. A source
  written over in place gets its old text back when that fails.
- `l2 top --record` says why the last minute was not written, with exit code 1.
- examples/snake.sl gives the terminal back when a signal ends it.
- sqlite: joins and SELECTs inside look rows up by all columns of an index and by ranges, and a LIMIT in a join stops
  early; queries that took seconds take milliseconds. A simple SELECT in FROM is read as its table, `a = 1 OR b = 2`
  uses indexes in tables WITHOUT ROWID too, and `NOT IN (SELECT ...)`, `length()`, LIKE with `_` and the sorting of
  long rows with a LIMIT are faster.
- Fixed: sqlite crashed at `x IN (SELECT ...)` when the inner SELECT uses a value of the outer row.
- A mistake in an `:asm` body (a symbol that is none, a wrong instruction or operand) is told at its place in the
  source, not by the line of the assembly written from it; a mistyped instruction that stands alone (`syscal`) is
  warned about there, as it is taken for a label.
- Fixed: `l2s X.sl -o OUT` said "up to date" when another file had been put in OUT's place.
- `http_get`, `http_fetch`, `https_ask`: an answer that breaks off is an error (-ECONNRESET, -EAGAIN when it stops coming)
  and no longer a shorter body; a whole answer is not waited behind when the server keeps the connection open; connecting
  has the time limit too (-ETIMEDOUT); an answer that only announces the real one (100, 103) is passed over.
- `web/workers.sl`: a worker that cannot be started (no descriptors, processes or memory) is tried again each second.
- `http_run`: gives 1 and says so when no descriptor is left for SIGTERM and SIGINT.
- `async_process.sl`: `process_write` to a program that reads no more gives 0 and does not end the caller; `process_end`
  kills a program that has not ended 5 seconds after SIGTERM.
- `linedit.sl` (`l2 db`, the repl): a signal that ends the program at the prompt gives the terminal back first.
- `l2 mux`: a server out of descriptors does not spin; `new-session`, `new-window`, `split-window` and `respawn-pane` say
  when the program cannot be started (exit 1). `--alone` gives the terminal back when a signal or a fault ends it.
- `l2 dbview`: a table that could not be read for an error of the system is "unread", not "damaged".
- A program that writes into one of its texts is told so when it crashes; a jump into the stack is no "stack overflow".
- `a[0]` is warned about (-W suspicious): it begins a new list, an element is `a 0 arr_get`. Answers to `$ff`, `[char]`,
  `/mod`, `s.length`, `not=`, `const N: 5`, `global n = 5`, `create`, `x &`, `?:` and `{ code }` too, to
  words without blanks between them (`x*2` is `x 2 *`), `!x`, typographic quotes, capitals, `use` and `import str.sl;`.
- Unknown `-!`, `-=`, `++`, `--`, `*=` and the like are answered with what is written here (`1 n-!`, `ADDR n neg +!`).
- bigint.sl: products of very long numbers by a transform: a million digits times a million in 42 ms instead of 577,
  quotients 4 times faster; 1,000 to 100,000 digits 1.2 to 4.5 times faster.
- decimal.sl: long decimals are aligned, rounded and divided 8 to 19 times faster.
- regex.sl: `(?<=text)` at the beginning, `(?=...)` at the end and long repeats such as `.{100,}` are searched for 2.5 to
  180 times faster in long texts.
- diff.sl: texts with many equal lines are compared 3 to 6 times faster.
- ini.sl: `ini_get` is 2.5 to 3.5 times faster in a file of a thousand keys.
- web/highlight.sl: files with many comments are coloured in about five sixths of the time.
- A word of yours that takes the place of one of the standard library: the notice says that the library's own code calls
  yours from then on, and marks the name.
- Fixed: `fork` in a program with threads: the child waited forever for the heap's lock when another thread held it at
  that moment. `cmd_run` and the like had it too under `--check-memory=full`, where the system has no `clone3`.
- Fixed: about one edit in 60 compiled the imports again: what the compile before had kept was not used when the system had
  put the new process's memory where it belongs.
- `l2 fuzz`, `l2 prof --grow` and `l2 compare` make lists too: `xs:List(int)`, `xs:Arr(float)`, `l:List(str)`.
- New: `l2 compare FILE WORD -- PROGRAM` looks for an input for which a word does not do what another program does, and makes it
  small. The program gets the values on its standard input or in its arguments (`{NAME}`).
- `last_index_of` with many places that begin like the text it looks for, and `glob_match?` with many `[` that nothing closes, take time
  that goes with the length, no longer with the square.
- Clearer answers to first programs: a number given to `puts`, a format before its values, a program without `main`, `foreach x in xs`.
- Names of other languages are answered with the word here: some 850 of Python, C, JavaScript and others (`toUpperCase`, `os.path.join`,
  `array_push`, `Math.max`, `unless`), where the word is unknown.
- `--check-memory` reports an index outside of a list (`da_get`, `da_set_at`, `strlist_get`, `arr_get`, `dq_get`, ...): "bad index: 7,
  but the list has 1 element".
- A program that crashes says why in a line also without `--crash-handler`: a division by zero, an address near 0, a bad address.
- `printf` and the like with fewer values than their text has placeholders are told how many it wants, and one without a text
  is an error.
- `-W suspicious` (on by default) tells of a small `alloc` that is freed in the same round of a loop: `halloc` takes a hundredth of
  the time.
- `-v` on large programs: the count of what is emitted no longer takes time by the square.
- `l2s` no longer reads a program from stdin: without arguments it prints its help, with options and no file it is an error.
- A literal format of `printf` and the like with a placeholder there is none of (`%y`, a single `%`), or with `100% sure`, whose
  `% s` takes a value, is warned about: a percent sign is written `%%`.
- `json_get` in objects of up to eight members takes a third less time.
- `import ... as P`, private names: the text of an `:asm` word defines nothing. A comment such as `; from word 32 on` in one
  gave the file's 32 the prefix too (`unknown word 'P.32'`).
- web/: HTTP/2 with many requests at once costs the server half as much, answers in many small pieces a fifth; HTTP/3's small
  requests cost about half, large answers 40 % less. The clients keep their time limits in a program with a timer's
  signals, and no signal breaks a TLS request off. `multipart_text` takes memory for what comes: forms of small fields
  are read about 11 times as fast. Live pages: a change costs a tenth for those who do not wait for it.
- lev: pasted text goes in 7 to 18 times as fast, and in large files a change to a definition's name no longer reads
  everything again. The language server keeps the workspace's symbols until a file changes. `l2 docs` starts a third
  faster, and `--path` no longer crashes on a file with an empty line above a definition. `l2 db` starts in half the time
  on large programs, `l2 db --diff` finds the words both have by a map. linedit.sl draws pasted text once.
  `l2 find PATTERN` says at a terminal when no place in the files is like it.
- The compiler: files with many words that a macro or a compile-time word makes no longer take time by the square of their
  number: 3,000 `test`s compile in a third of the time, 4,000 words made by a macro in a fifteenth.
- sqlite/select.sl: sorting takes about a third of the time and ORDER BY with LIMIT about a fifth; long IN lists are looked
  up, OFFSET skips rows unread; three and more tables are joined in the shorter order, and columns of different types by a
  hash. Rows without ORDER BY may come in another order. sqlite.sl: files with many tables open in about 60 % of the
  time. Fixed: `-0.0` lost its sign; `count(DISTINCT x)` counted -2^63 twice when it was there as integer and as real.
- `--check-memory` costs about half as much, `--check-memory=full` a quarter to a half, and it works together with
  `--profile`; `l2 fuzz` tries three to four times as many inputs in the same time.
- Big enums, matches with many names and many const structs compile in time that grows with their number, not its square;
  a const list can be named in another const. `l2 find`, `--lint` and `build-glob` are faster.
- atomic.sl: `atomic_load`, `atomic_cas` and the others, without the rest of threads.sl (which still has them).
- **Large texts are edited as fast as small ones**: an edit, an undo or a line's place in text.sl no longer slows with the
  number of edits before it. `diff_lines` of thousands of changed lines is 10 to 20 times faster, `fuzzy_order` about 3
  times; `contains_ci?`, `glob_match?` and `utf8_offset` read 16 bytes at a time; base32 is 5 to 8 times faster;
  `str_repeat`, `pad_left` and `pad_right` take half the time or less.
- `l2 fuzz`: a run that took too long once, and not with the same input again, is counted as that and no longer as a
  failure of the word (on a busy machine it was).
- fn.sl beside containers.sl, quot.sl and types with parts: `q( ... )` and `List(int)` are no longer taken for calls (a
  program that imported fn.sl and one of them did not compile); `fn-dsl-enable-calls` turns the calls on again.
- poll.sl: `poller_wait` and `wait_fd` end in time although signals come all the time (each one made them wait for the
  whole time again, so with a timer's signal every 10 ms a wait of 50 ms never ended); the same for `tui_read_key`.
- net.sl: a signal no longer breaks off `sock_send`, `sock_recv`, `sock_wait` and what is made of them: `sock_recv_exact`
  took the first signal for the end of its time, and `sock_send_all` stopped in the middle on a socket with a time limit
  (so did an HTTP request). The limits hold all the same.
- regex.sl: long searches are many times faster: a regex that has searched about 2 KB is looked at once for what every
  match must have and where it can start.
- fs.sl: `listdir`, `rm_tree`, `file_read`, `path_normalize` and `mkdir_p` are faster, with fewer system calls;
  compress.sl unpacks about 25 % faster, SHA-256 is about 20 % and SHA-1 about 33 % faster; search.sl finds what is rare
  faster; elf.sl reads a large program's debug information four times faster.
- Floats are written and read in about 0.1 us whatever their exponent (`%.17g` of a far one took 5 us); every digit is
  still the right one.
- JSON parses about twice as fast, TOML 1.5 times; removing all keys of a large object is no longer quadratic.
- Long big-integer divisions are 2 to 13 times faster, powers about twice.
- Times, UUIDs, short decimals, CSV files and buffered numbers are written or read faster.
- Pages, request heads, addresses and Markdown are read 16 bytes at a time: `html_text` up to 7 times as fast, a
  request's head twice, most Markdown 1.5 to 3 times.
- `routes` finds one of hundreds of addresses about 10 to 19 times as fast.
- HTTP/2 and HTTP/3 headers are packed and read faster (QPACK writing 5 times); pages with many components take 28 %
  less time.
- `json_get` from several threads in one parsed document no longer misses a key that is there.
- A program's word that replaces one of the library and does something else to the stack is told once, where it
  stands, with the library's words that go wrong with it; before, each of those was told.
- `-W suspicious` tells of a word, macro or global named as a number or text is written (`global 5`): nothing can use it.
- A file that ends right after a word that reads on (`global`, `page`, `routes`, a macro) is told at that word, not inside the library.
- Pages: `data-copy` copies over plain http too, where a browser gives a page no clipboard.
- The library: `strlist_sort` is 8 times faster (100,000 strings: 99 -> 12 ms), a large INI file is read in time
  that grows with its length (10,000 keys: 750 -> 5 ms), a line or slice of a text buffer with many edits is found at
  once (88 -> 1 us with 20,000 pieces), and string maps, string sets and JSON objects hash keys eight bytes at a time.
  The order in which a string map or set is walked, never promised, is another.
- The own assembler sizes a program's jumps in some ten passes instead of hundreds: l2s.sl builds about 7 % faster, lev 4 %.
- Every unknown word of a program is told at once (each name once, a missing import once; `--error-limit`), not only the first.
- `here.x@` of a global, a const or a word that gives a struct says what to write (`here@ P.x@`), or that the struct has no such field.
- `csv.sl`: a row of one empty field is written as `""`, not as an empty line, which other programs pass over.
- A type that there is not in `global NAME:TYPE` is told at that line, not at the one after it.
- `web/files.sl` (and `examples/serve`): a link with a `..` in it no longer gives 500 now and then while something on the machine is being renamed.
- Hints for `P{ ... }` without memory before it, `( n -- n )`, the types `string`, `integer` and more, `len`, `read_file`, `write_file`, `push`, `str` and `int`, for `10 for let i in`, for `l 0 []` and for an error that is given where a number belongs.
- Fixed: in a `main` without an effect, a loop that takes what a loop before it left (`n for i in i end n for puti end`) was refused.
- Fixed: a script of `l2 mux` with a clock that asks the server for something (a part of the status line) could stop for good when a command came at the same moment: "it did not answer".
- Fixed: a generator that waits in a `defer` which an error of its own runs went on with the error of another one that failed meanwhile; each now keeps its own.
- Fixed: `[ 1 2 ] foreach` a certain number of tokens after an inline word with an `as TYPE` in it (`checked ?ret drop [ 1 ] foreach`) was refused, or read as that type.
- Fixed: `l2 fmt` with several files: one that ended with `const` changed how the next one's first lists were indented.
- The stack checks look fewer names up, and the time of an event is asked for only when something takes the event: lev takes 2 % less processor time.
- Many library words map no memory for a few bytes any more, they take it from the heap: `uuid4`, `poller_add`/`poller_mod`, `timerfd_set`, `log_info` and the like are about seven times as fast (6 µs less), `listdir` and the web server's look at a file too; `br_new` makes reading many small files line by line three times as fast.
- `-O3`: `x and 0`, `x * 0` and a flag `or 1` are known, and so is a branch on `x or 1` (an inlined word given a fixed flag loses its other side); a comparison handed to an `if` behind a join jumps itself.
- `-O3`: a global read again with no write between is read once (the compiler is 0.5 % faster and 30 KB smaller).
- `-O3`: what is made before an `if` and read on one side only is made on that side: the compiler is 0.8 % faster, `split_ws`, `path_join` and `regex_search` 7 to 9 %.
- `-O3`: a number known before a branch in a `for` loop is known after it too: `"the " streq` and `starts_with?` in a loop compare in place and no longer call `memeq`.
- Fixed: libl2: each eval that failed after its compile-time code had called an `:asm` word with `xmm` registers (`memset`, `memeq`) kept up to half a KB.
- Labels in copied `:asm` bodies, of calls in place and of copied inline words carry the number of the word they are in (`.here@12_1`), so a change in one word leaves the assembly of the others as it was.
- **A global may have a type**: `global here:Point`, `global jobs:List(Job)`, `global on-hit:ptr(int -> int)|0` ([the reference](docs/reference/types.md#globals)). `here@` gives a Point, whose fields a `let` name then has, and `here!` takes one: another value is told, as is a wrong call through `on-hit@`. `global here` is what it was.
- A global's type may have types in types, `global rows:List(List(int))`, and name the values of code, `global f:ptr(n:int -> )`.
- The own assembler knows a line that it has read before again far more often: lev builds a tenth faster.
- `-W suspicious` tells of a swapped `!` after any arithmetic (`mask hits @ bor hits !`), not only after adding a number.
- Fixed: `ct-def-replace` of an inline word that compile-time code made (a global's `NAME@` is one) ended with "unclosed definition at EOF".
- New: `ct-tokens-at` (compile time) reads a text into tokens that all stand at the place of one token: what a macro that writes its code as text did with a loop over `token-with-lexeme`. `format` and the other library words of that kind use it.
- Fixed: a string or character that is not closed in a text read by compile-time code was told at line 1 of the file; the error now stands where the macro does.
- New: `raise_open_files` (fs.sl) lets the process have as many files open as the system allows, not the usual 1024; the web server (`http_run`) does that, so it no longer stops at about 1000 connections where the limit is the usual one.
- Fixed: `-W unused-import` took the `*` of an effect for a use of the word `*`, so that few unused imports were told of; and told of an import that another file needs through this one.
- Programs of 5000 words or more compile up to an eighth faster where a processor is free: the stack checks run in a process beside the one that makes the code. What is told and built is the same; `L2_SPLIT=0` does without, `L2_SPLIT=N` takes another number.
- `-O3` compiles in about 4 % less time (the optimizer's memory is in large pages), and the own assembler reads labels, calls and jumps by a short path.
- Fixed: `--backend nasm` in a directory where the own assembler had left the program's object took that one. nasm's objects no longer name the program's constants (`S0`, `S1`), as the own assembler's do not.
- **The library is faster**, and there is a tool that says so: `build/bench_library` times about seventy of its words next to the same in C. `halloc` and `hfree` put a small block aside and have it back at once (40 % less time; a string made and freed 40 %, a map filled 20 %); an arena that is freed leaves a piece of memory for the next one (a thousand allocations 2.5 us in place of 36), and its chunks get twice as large each; `join` and `path_join` allocate once; `index_of_byte` looks at 64 bytes at a time; a list's first push makes room for 8 elements.
- hma.sl: a freed block of up to 536 bytes is merged with its neighbours only when more than 256 KiB of them wait (64 KiB where the heap would use memory it has not used yet), or before the heap grows; `halloc_dump` shows them under `kept:`.
- `-O3` places the jumps of `:asm` words, and those outside of loops, where Intel's processors before the 10th generation run them fast: `parse_int` takes a third less, a sort a fifth; programs are 0.4 % larger.
- A new tutorial and lesson, [Mending programs](docs/tutorials/mending.md) (`l2 learn mending`): seven small broken programs, first with the compiler's help, then where it says nothing.
- **A word that has something of unknown effect in it is checked all the same** (`sprintf` with a text chosen at run time, `call` of a plain address, a C function of any number of arguments): branches that leave other depths are told before it and after it. Before, nothing in such a word was looked at.
- `-W suspicious` tells of `hits @ 1 + hits !`: what is stored is the address that the value was read from, so the two are swapped; before, such a program only crashed.
- `http_only_to` (web/client.sl): a program asks a word of its own about each address before a request goes there; with net.sl's new `sockaddr_public?` a server that calls addresses others typed reaches no machine of its own network.
- Fixed: libl2: an eval that fails gives back what its compile-time code mapped (`alloc`, large blocks) and the words it had for structs' fields; an `import` of a file with a `table` that failed kept 50 KB each time.
- `-W unreachable` and `--lint` no longer tell of code after `ret` twice (`-W suspicious`, which is on, tells of it too).
- **An `end` too few or too many is looked for**: the error at the end of the file names the `end` that stands further left than the block it closes (``the `end` at 5:1 closes the `if` at 3:5``), and an `end` that closes nothing names the one that ended the definition before. Where a block begins and ends on one line, or all `end`s stand right, nothing is guessed.
- `puts("hi")`, `0..10 for`, `True` and `n 1 + n =` are answered with how it is written here; "redefining word" says where; a text given to `putc` is told once; a word outside of a definition is marked whole.
- The compiler asks the kernel for its memory in large pieces, and code run at compile time no longer makes it share its memory unless it calls a C function or starts a thread: large programs (lev, the compiler itself) compile about a tenth faster, and a saved state of the imports can now be used after such code too.
- -O3: a word that calls itself last and only adds to the result, or multiplies it, is a loop with a running sum: `fib` has one call less (8 % faster), `dup 1 - total +` has none and no longer fills the stack. The optimizer's step is `ir_loop_recursion`. A word marked `noinline` keeps its calls, so `-p trace` still shows each.
- A wrong effect names the loop that leaves something each time round, or the word that takes more than there is; `import string.sl` and others say which file of the library has it.
- Answered with what to write: the name of a `for` or `let` after its `end`, a struct's name used as a word, `COND then`, `const N = 5`, a `match` clause without brackets, `x++`, `+=`, `execute`, `div`, `concat`, `to_string`, `malloc`, `open`, `putf` and `switch`.
- `--script` and `--ct-run-main` say so when the program ended by a signal (`SIGSEGV, it read or wrote memory it may not use`); before, only the exit code 139 told of it.
- sqlite/select.sl: `x IN (1, 2)`, `x IN (SELECT ...)` and `x = 1 OR x = 2` look their rows up by the rowid or an index, one value after the other, where that is less work than reading the table: on 200000 rows under 1 ms in place of 10 to 18.
- sqlite/select.sl: `x = 1 OR y = 2` looks each side up in an index of its own, also where a side is one half of an `AND` (`(x = 1 AND z > 3) OR y = 2`): on 300000 rows 3 ms in place of 280.
- sqlite/select.sl, `l2 dbview`, queries of sqlite/tables.sl: a `SELECT` in `FROM`, also joined with tables and with others: `SELECT max(n) FROM (SELECT count(*) AS n FROM book GROUP BY author)`.
- `"a" "b" + puts` is answered with `str_cat`; where a word takes one cell too many and has `let own x in`, the error says that this makes a local called own.
- `-W memory` also tells when a word frees text that lives in something its caller gave it: `ap "log" ap_get if str_free`. More words of the library say where their text lives: `ap_get`, `req_path`, `req_field`, `form_field`, `git_data`, `vt_title` and others.
- Fixed: `:asm` code run at compile time that divides by zero, is no instruction, or puts other addresses in the registers of the stacks ended the compiler by a signal, without a word. Now it is an error at its place (`ct-argument-invalid`, `ct-memory-fault`).
- Fixed: `tui_wrap`, and moving by words in a text field, read one byte past the end of the text, or before its start.
- **The stack check shows the place**: too few values for a word, a `main` that takes what is not there, branches that leave other depths and the return stack's warnings have their line with a mark under the word, as every other error has, and count as warnings in the last line. What stood before them (`[stack-check]`, `stack effect: word`) is the code now: `error[warning-stack-check]: in 'main': '+' needs 2 values, but only 1 on the stack`.
- What is wrong in a `struct`, an `extern` or a clause of a `match` is named and marked itself (``expected `field` or `end`, got 'y'``), not the start of the block, and has a code for `--explain`. A clause without its `=>` is told how it is written.
- `-W else-if` is silent about an `else` that stores something or leaves a value before its `if`: that is a step, not a condition.
- **Fixed: a word that is defined again was not checked**: a wrong effect or type in the new definition was told only of a word that something calls by name. Called by its address alone, its returns with an error (`?ret`, `fail-ret`) left no zeros under the error, so its caller found too few values.
- Fixed: `-W all` could stop with "its table 'srcbuf' is full" when compile-time code took a word's last `end` and put it in the input again: the word's text was looked for up to another text's place.
- `ptr(int -> int)` as the type of a local or after `as` is answered with what to write; before it was "unknown type '->'".
- Fixed: `scan_skip` with a very large number went on for hours after the text had ended.
- At the prompt `help`, `quit` and `exit` alone are its commands; the first line that leaves values on the stack shows them and says where they are.
- `T|0` as the type of a local or a field is answered with what to write: only an effect says it.
- test.sl: `assert-found`, for a word that may find nothing (0): the value stays, and without one the test ends.
- The body of a `test` is checked as a word that takes and leaves nothing: a value of another type in it is an error when it is compiled, not a crash when it runs, and a test that leaves or takes a value is warned of. (In a suite with `before-each` or `after-each` the body is as it was: it has what they leave.)
- `l2` alone, `l2 help` and `l2 --help` say the commands for every day, in 30 lines; all of them are in `l2 help all`.
- What people write who come from other languages is answered with what to write here: `fn main() { ... }`, `print`, code outside a word, a word before its values (`puts "hi"`), a `for` in `main` without its number.
- Another type stored in a local that has one (`[ 1 2 ] let p:List(int) in`, `7 p!` of a `Point`) is an error, as an argument of another type is; `as` says that it is meant. So is a `main` that takes cells nobody has put there, by itself or by a call (`drop` at its start, a `printf` with too few values): the program would always crash.
- `--leak-check` no longer counts what words that run before main leave, the tables of `prepared` words: it is the program's for as long as it runs.
- An unknown word `Vec.set` of a program that defines `Vec` itself is no longer answered with the library file that has another `Vec`.
- **A word with a `foreach` over a reader, a map, a set or a generator is checked**: its stack effect and the types in it were not looked at, as the word behind such a loop leaves a value and a flag or the flag alone (`[*, value | more:bool] || [* | more:bool]`). The same goes for a word of your own with such an effect when a branch follows the call. `?ret` can be used in these loops.
- The tutorials show today's language: types and owners in every effect, tables made from structs, a site with pages, `parallel`, `prepared`, dependencies and `l2 audit`, a Python module from a library. `l2 learn` has five more lessons: `structs/next`, `containers/countdown`, `database/thick`, `networking/guest-list` and `threads/how-long`.
- An error name without `import errno.sl` (`EINVAL fail-ret`) is told only as the unknown word it is, with the import to add; before it stood an error about cells under it whose number is not known.
- Fixed: `l2 audit` in a project without dependencies said that the compiler cannot be locked in; it says that there are none.
- Fixed: `foreach`, and the choice between `+` and `f+`, did not know the types of what lay on the stack before a struct's size or a quotation: `xs Point.size alloc let xs p in xs foreach ...`, `xs q( higher ) da_sort_by foreach ...`.
- **A start that is already finished**: `word make-table ... end prepared` ([lang/prepared.sl](stdlib/lang/prepared.sl), [the reference](docs/reference/modifiers.md#a-start-that-is-already-finished-langpreparedsl)) runs while the program is compiled, and the memory it made (maps, arrays, arenas, globals) is saved in the executable. What cannot be saved is an error at the word.
- A field `next Nope*` of a type that does not exist is an error; it was taken without a word. Comments written as other languages do (`( )`, `/*`, `--`) are told how they are written in L2.
- A TLS server (`tls_server_ctx`, so also web/server_tls.sl) takes only ciphers with new keys for each connection and a check of each record: with TLS 1.2 no CBC and no RSA key exchange. web/server.sl: `https_only_s`, the header `Strict-Transport-Security`.
- `web/server_log.sl`: a line in a file for each answer of web/server.sl (`http_log_to`: the combined log format, old files kept or dropped by size), and numbers of all worker processes together (`http_count`, `http_numbers`, also for Prometheus).
- web/server.sl: a client that sends a body, or takes an answer, a byte now and then is given up (`slowest`, 240 bytes a second once `move_ms` is used up). It could keep a connection for as long as it liked, and some thirty addresses all of them.
- More of what a first program has is told how it is written: `let x = 5`, a name of the effect used in the word, `6 x !` of a local, `'text'`, `struct P { ... }`, `[1, 2]`.
- `--check-memory` starts its checks before the words that run at the program's start, which may allocate too.
- **Git repositories** ([git.sl](stdlib/git.sl), [the reference](docs/reference/stdlib.md#git-repositories-gitsl)) are read from their files, without the git program: branches and tags, commits, folders and files, the history of all or of one path, the last commit for each entry of a folder, what two commits have different.
- **`l2 audit`** tells what each dependency can reach (files, the network, other programs, C), by which words, and what it runs while the program is compiled. The compiler is locked in meanwhile. **`l2 update`** tells first what the new commits change: words the program uses that are gone or have another effect, and what the dependency can reach now and could not before; it moves nothing when the program does not work with them, but with `--anyway` ([the tools](docs/tools.md#what-a-dependency-can-do)).
- **`l2 python geo.sl`** makes a Python module of a library: functions with the types of the words' effects, classes for structs and enums, lists and texts copied both ways, errors and throws as exceptions ([the reference](docs/reference/c.md#a-python-module)). It is a plugin; `ct-program-c-functions` tells it, and any other, what the C functions of `--emit-header` take and give. A word marked `preserve` that compile-time code adds has such a function too.
- **New libraries**: [toml.sl](stdlib/toml.sl) reads TOML 1.1 into json.sl's tree (all of TOML's own test files), [fuzzy.sl](stdlib/fuzzy.sl) finds what was typed in names, the best first (lev's pickers and the library explorer use it), [lru.sl](stdlib/lru.sl) is a cache with a size limit, and [web/websocket_client.sl](stdlib/web/websocket_client.sl) is the client's end of a WebSocket (`web/websocket_client_tls.sl` for `wss://`).
- Fixed: a peer that hung up while tls.sl wrote to it ended the program with SIGPIPE; it is an error of the write now.
- `-W unused-import` says nothing any more of a file that defines a mark (`ct-modifier-define`).
- **The compiler reads what it used to know.** What a word does with memory, whether it may be left by a throw, which allocator its memory is from: the compiler had lists of the library's words for that, and words of your own were strangers to it. Now it reads the text of `:asm` words, and the rest is said with marks, the same for the library and for you ([marks.sl](stdlib/core/marks.sl), [the reference](docs/reference/modifiers.md#what-the-checks-are-told-allocator-known-as)).
  - `end allocator NAME`: what is `own` in the word's effect is memory of that allocator. `end known-as WORD`: the word does what the library's does (`known-as +`: its overflow is checked too). `end throws`: a call of it may be left by a throw. All the marks there are stand in one file, `stdlib/core/marks.sl` (it was `core/modifier_words.sl`).
  - A mark that is not so is an error: an `:asm` word marked `pure` that stores or makes a system call, a `known-as` of a word with other cells.
  - `l2s --emit-touches FILE` lists what was read off the `:asm` words a program calls.
  - Address 0 given to an `:asm` word of your own, and memory it uses after it was freed, are told as for the library's.
  - New, on by default: `warning-suspicious`, what has the right types and yet cannot be meant: a test that is always true or
    false, both sides of an operator or an `if` the same, `and` with a mask, a local nothing reads, a loop that cannot end, code never reached, an
    `if` with nothing in it, a block read or written past its end (also by a loop's last round) or read before it was written, two arguments in each other's places.
  - `p 0 n memset`, C's order, is told: `memset` takes [addr len value], and with the length 0 it fills nothing.
  - An input that a word frees needs `own` in its effect for `-W memory=marks`, whatever the word is called: names ending in `_free` say nothing any more. The library's have it.
- **`text:ptr in sb`**: a result's effect says in which input's memory it lives ([reference](docs/reference/definitions.md#memory-that-lives-in-another-in)). The compiler warns where it is used or returned after that was freed, also by a `defer`, and where it is freed on its own. `strbuf_str`, `da_data`, `arena_alloc`, `json_get`, `sq_text` and 25 more words of the library have it.
- **What the optimizer did at each line**: `-O3 --opt-notes` prints it, and lev's `:optimizer` and the language server's `l2.optimizer` show it beside the code: which words were copied in, how many rounds of a loop go at once, which call is made once, and what was not done and why ([docs](docs/compiler.md#what-was-done-at-each-line)).
- **The optimizer's steps are a list** a program or a plugin changes: `ct-optimizer-steps` gives it, `ct-optimizer-set-steps` sets it ([reference](docs/reference/compile_time_api.md)). A step left out is off, and a name of a word of the program's is a step of its own.
- **Parts of the compiler replaced by a program**: an l2s built with `-D L2S_FULL_EVAL` has `l2s-replace`, which puts a word of the program in the place of the register allocator, the limit for copying words into their callers, the assembler and three more ([reference](docs/reference/compile_time_api.md#eval)).
- The operations of a `let` block are called `__let_enter_N`, `__let_leave` and `__local_D_K` in `--emit-ir`, `--dump-cfg` and `ct-def-ops`; they were `__with_enter_N`, `__with_leave` and `__wl_D_K`.
- **Loops over all cores**: `xs parallel foreach let x in ... end end` and `0 n parallel range i in ... end` ([parallel.sl](stdlib/parallel.sl), [the reference](docs/reference/control.md#parallel)). A store that all rounds would make in one place is told: an error for a local around the loop, a warning for a global, also in the words the body calls.
- **Laws work on values.** `law $a $b + $b - => $a` ([lang/law.sl](stdlib/lang/law.sl), [the reference](docs/reference/laws.md#on-values-not-only-on-words)) is found wherever a word computes that, with locals, copied words, branches or loops between its parts; before, its words had to stand side by side. In all words at `-O3`, in those with a loop otherwise. For libraries: `ct-value-law`.
- A mark that stands between a word's effect and the word (`[* | n:int] -> [*]`, then `noinline word w`) marked the word above without a message. It is an error now: `end noinline`.
- Words with a `defer`, and most with a `try`, are compiled like all others at `-O3` and where they have a loop: a loop beside `defer xs da_free end` ran at the speed of `-O2`, and is up to 2.5 times faster now. 24 words of lev were left to `-O2`, 2 are.
- Fixed: a throw out of a `foreach` over a generator, in a scope whose `defer`s call nothing that throws, did not run them.
- Fixed: after a `?ret` the types of what was named before it were not known any more, so that a `foreach` over a
  list named above it, or `+` of two such floats, was an error.
- `exists_in?` and `is_file_in?` ([fs.sl](stdlib/fs.sl)): whether a directory has something, or a file, of that name.
- Fixed: 31 places in the tools that lost a path or a text in each round of a loop, found by the new check.
- **One way to fail.** A word of the library that can fail leaves an error on top of its results, an `Err`: 0 when all went well, else a negative number (`-2` for ENOENT). Where it once left a negative number in the place of a value, a flag, or how many bytes it had written, it is now `open_file  # fd err`, `file_read  # addr len err`, `write_all  # err`. The values under an error mean nothing.
  - `?ret` takes the error: 0 is dropped, any other one leaves the word at once, with zeros for its other results, whatever lies on the stack. `ENOENT fail-ret` always leaves it so. `?fail "cannot save"` ([except.sl](stdlib/except.sl)) throws. They are words of the library now ([core.sl](stdlib/core/core.sl)), and work in every block, in `for` loops and inline words too.
  - An `Err` that is dropped right after the call is a warning; `ignore` says that it is meant. The words need no `must-use` for it.
  - `syscall.NAME` leaves what the kernel gives, as before; `checked` takes it apart into the value and the error.
  - `Errno` is `Err`. `strerror` and `errno_name` take an `Err`. `try_alloc`, `try_halloc` and `try_hrealloc` leave the address or 0. Exit codes (`wait_code`, `cmd_run`, `sh` ...) stay one number.
  - `l2 migrate --rule errors` writes a program anew for this as far as the code after a call tells, and lists the other calls. The rule `qret` is gone.
  - New messages: a word that returns with an error and whose effect has no place for it, or where the stack's depth is not known.
- **A whole struct at once** ([lang/fill.sl](stdlib/lang/fill.sl), [the reference](docs/reference/types.md#a-whole-struct-at-once-langfillsl)). `ADDRESS Point{ x: 3  y: 4 }` sets every field and leaves the address; a struct or an array in it is written the same way (`at: Point{ ... }`, `tags: [ 1 2 3 ]`).
  - `field port int = 80` gives a field a value for where it is not named. A field without one that is left out is an error.
  - `const ORIGIN Point{ x: 0  y: 0 }`, `const DAYS [ 31 28 31 ]` and lists of structs are fixed data: made by the compiler, in the program, never set up or freed, and not to be written to.
  - `let { x y }:Point in` makes locals of a struct's fields, `{ x: across }:Point` under another name, among other names too.
  - `l2 fmt` indents what goes on over lines. For libraries: `ct-type-words`, `ct-let-names` and `ct-address-word`, and `value` in the maps of a type's fields.
- **`foreach` goes over everything** ([lang/foreach.sl](stdlib/lang/foreach.sl), [the reference](docs/reference/control.md#foreach)): maps (the key and the value), sets, queues, priority queues, sorted maps, the lines of a `BufReader`, lists of texts. `ages foreach let name:str age in ... end end`.
  - A type of yours has two new ways to say how: `each-with TYPE by STEP`, from one place to the next, and `each-with TYPE through START [FREE]`, by something made for the loop and given back after it, also after a `break`, a `ret` or a `throw`.
  - The types `Set(a)`, `Queue(a)`, `PriorityQueue(a)`, `SortedMap(v)` and `BufReader`. A list of texts alone, `["a" "b"]`, is an `Arr(str)`.
  - The type of what a word with `|| [* | more:bool]` leaves is known after it.
  - Gone: `da_each`, `strlist_each`, `hm_each`, `smap_each`, `iset_each`, `sset_each`, `dq_each`, `pq_each`, `sm_each`, `gen_each` and the templates' `.each`. `xs q( BODY ) da_each` is `xs foreach BODY end`. (`gen_each` freed the generator too: `gen_free` after the loop.)
- `16 base during ... end` ([lang/during.sl](stdlib/lang/during.sl)): a global has another value while a block runs, and its old one again however the block is left.
- An error that is given a name with `let` and never looked at is a warning too (`must-use`).
- Fixed: that warning came for a name that is looked at after a loop inside the `let`.
- Fixed: a second context of libl2 found the library's constant tables empty.
- Fixed: `?ret` and `fail-ret` in a `defer` are refused with the message that says why. `--explain` said of three warnings that are on that they are off.
- The stack check follows a `call` and a `qcall` where a type says what the code does: an input `what:ptr(int -> int)` or `q:(int -> )`, a field, a result. Words that call something so were not checked before.
- `l2s --help` lists the options of every day; `--help-all` lists all of them. A metaprogram's options are in both (`option_everyday` in [meta/options.sl](stdlib/meta/options.sl) puts one of the compiler's in the first).
- libl2: a failed `eval` gives back its memory where a module it imported renames the library's words or changes the rewrite rules (`async_uring.sl`, `async_test.sl`, `sqlite/tables.sl`: up to 47 MB each time), and the words it renamed have their names again: after a failed import of `async_uring.sl` there was no `close`.
- `-W unused-import` is fast in a program of many files, and passes by code that was made under the name of no file.
- Fixed: `q( &v | ... match ... end )` was refused whatever its clauses; only a clause that names `v` is. A name twice before the `|` is told where it stands.
- Fixed at -O3: code that nothing reaches, whose loops lead only to one another, could make the compiler recurse without end.
- The words of compile-time code that did one job under several names are one word each (396 of them, now 359). A definition's words are all `ct-def-…` and take its handle or its name; a name without a definition is an error (`definition-unknown`), what is not there is nil, and there are no found flags or handles beside the result. See [docs/reference/compile_time_api.md](docs/reference/compile_time_api.md#definitions). The old names are gone:

  | Was | Now |
  |---|---|
  | `ct-definition-get(-by-name)` | `ct-def-find` for the handle, `ct-def-candidates` for the record |
  | `ct-definition-X(-by-name)` (asm, body, source, clone, rename, unregister, set-asm, set-body, set-priority, set-effect, set-rstack-effect, effect) | `ct-def-X` |
  | `ct-definition-X` (exists?, candidates, register-source, predeclare-all, kinds, set-kinds, doc, set-doc) | `ct-def-X` |
  | `ct-definition-set-flags(-by-name)`, `ct-definition-prefer-l2(-by-name)` | `DEF "inline" 1 ct-def-set-flag`, `DEF "prefer-l2" 1 ct-def-set-flag` |
  | `ct-definition-list-names`, `ct-definition-list-names-prefix` | `"" ct-def-names`, `PREFIX ct-def-names` |
  | `ct-macro-get-by-name`, `ct-macro-set-by-name` | `ct-macro-get`, `ct-macro-set` |
  | `ct-rewrite-add-reader(-named)`, `ct-rewrite-add-grammar(-named)` | `PATTERN REPLACEMENT "reader" NAME ct-rewrite-add` (nil: no name) |
  | `ct-rewrite-clear-reader`, `ct-rewrite-list-reader`, `…-grammar` | `"reader" ct-rewrite-clear`, `"reader" ct-rewrite-list` |
  | `ct-lang-add-reader-rewrite-named`, `ct-lang-add-grammar-rewrite-named` | `PACK PATTERN REPLACEMENT "reader" NAME ct-lang-add-rewrite` |
  | `ct-control-get?` (and `ct-control-get` with its flag) | `ct-control-get` |
  | `ct-output-clear-data`, `-bss`, `-text-preamble` | `list-new ct-output-set-data` … |
  | `ct-diagnostic-error`, `ct-diagnostic-error-at` | `ct-parser-error`, `ct-parser-error-at` |
  | `lexeme` | `token-lexeme` |
  | `"hook" ct-parser-set-token-hook`, `ct-parser-clear-token-hook` | a pack: `"p" ct-lang-create drop "p" "hook" ct-lang-add-token-hook drop "p" ct-lang-activate drop`, `"p" ct-lang-deactivate drop` |
- Three examples of what compile-time code can do: [timetable.sl](examples/timetable.sl) (tokens of your own), [powers.sl](examples/powers.sl) (rewrite rules with a guard), [icons.sl](examples/icons.sl) (a handler that repairs an error).
- regex.sl: `regex_fullmatch` finds a match of the whole text also when a shorter one is tried first (`a|ab` for "ab"), and `regex_replace` (and regex_words.sl's `replace`) replaces the matches that `regex_find_all` finds, as Python's `re.sub`.
- sqlite/tables.sl: a query that is asked again is not read again: what was read of its text is kept with the open file (64 of them), which takes about 40 % off a small query.
- lev, as vim: an operator's motion that ends at a line's start ends at the line before (`d}`, `y}`); `dw` on an empty line; `ge`, `b` with nowhere to go do nothing; counts of `iw` `aw`; `i(` and the like from before the bracket; `*` on words with letters past ASCII; `gE` no longer turns the next `w` into `W`; `j` `k` keep the column a change left; Enter takes the spaces after the cursor with autoindent.
- Fixed at -O3: a division's results in the copied end of a word could be another's; a loop over an array that counts with an unsigned test past 0 was done some elements at a time beyond its end; with `--no-dce` an entry of the crash handler's table could point to another place; with `--profile-use` a constant of an unrolled loop could change. A call's result could be lost when it decided a branch both of whose ways begin with the same work, or was put in a vector with another of its results; a loop over an array from -1, or to a number past the largest one, did not end.
- elf.sl reads damaged programs without a crash (the debugger, the profiler), and `elf_of` a program that is in memory.
- Fixed: a form with files (`web/multipart.sl`) whose heads named thousands of values in quotes took gigabytes of memory.
- Programs with much compile-time code (pages, tables, routes) compile about a fifth faster: what such code does most has a short way, and the fields of structs are looked up once. `ct-program-type` gives one type by its name.
- Fixed: in the REPL and `eval`, compile-time code read a struct's fields at their old places after the struct was typed again.
- Fixed: `--profile` recorded nothing for a program that runs compile-time code (`eval`, the compiler itself).
- The compiler tells of memory that is freed with another allocator's word (`48 halloc 48 free`), also through the words in between. It is a part of the memory check that is always on.
- `&total @` and `&total 5 !` of a global are told: `&total` is the address of the word's code (`warning-global-code`).
- Fixed: lev wrote a new file in the place of a symbolic link and left the link's file as it was; now that one is written. text.sl: `tb_save`, `tb_save_copy`.
- lev opens files of any size at once, also ones larger than the memory: from 64 MB on (`:set largefile=N`) a file is mapped and read where one looks. Moving, searching, changing and writing work; line numbers are counted while nothing is typed. `{N}%` goes to the line N% down any file. See [docs/tools.md](docs/tools.md#lev-the-editor).
- file_lines.sl: the lines of a file of any size. text.sl: `tb_open_large`, a text to edit made of such a file. map_guard.sl: a mapped file that is cut shorter does not end the program. See [docs/reference/stdlib.md](docs/reference/stdlib.md#files-larger-than-the-memory-file_linessl).
- regex.sl: a search for a pattern that begins with several plain characters, also after `\b`, is many times faster.
- `web/acme.sl` gets certificates for public IP addresses too, not only for names (Let's Encrypt's, good for six days).
- `--check-memory` tells of `free` given a block that is not `alloc`'s (`halloc`'s, for one: that took the page away with all that was in it) or an address inside a mapping.
- HTTP/2 and HTTP/3 take the h2spec and h3spec test suites: a request that names no host is malformed, a setting said twice is an error whatever its number, HTTP/3 keeps the streams that have to stay until the client was told why a connection ends, and data for a request the client gave up ends an HTTP/2 connection. What h3spec still finds is in OpenSSL.
- `web/websocket.sl` compresses messages (permessage-deflate), and refuses text that cannot become UTF-8 at once, not at its end; it passes all cases of the Autobahn test suite. str.sl has `utf8_whole`, for text that comes in pieces.
- `web/server.sl` is as fast as nginx or faster, in what it takes of the processor for each request: files that are asked for again, HTTP/2, large files, new connections with and without TLS, thousands of clients at once. A connection that waits for its next request keeps no buffers; workers share new connections evenly, and TLS sessions. async.sl has `await_drained` for a descriptor that has no more now, and `await_shared` for a listening socket of several processes. See [docs/reference/stdlib.md](docs/reference/stdlib.md#files-and-packed-answers).
- The library has folders, and `libs/` is gone: `import lang/enum.sl`, `import web/server.sl`, `import tui/tui.sl`, `import sqlite/sqlite.sl`. `str.sl`, `fs.sl`, `json.sl` and others that many programs use are where they were. `l2 migrate --rule folders --write .` changes a program's imports. The C header and the Python module are in `bindings/`. See [docs/tools.md](docs/migrate.md#the-librarys-folders).
- `s.tags[]@` and `s.tags[]!` are errors that name the right form, `s.tags@[]`: they read or wrote 8 bytes whatever the element's size was.
- `./bin/test --changed` runs only the suites and test programs that use a changed file, and the nasm backend's only when the compiler changed. See [CONTRIBUTING.md](CONTRIBUTING.md#the-tests).
- http_files.sl: files of a folder (`resp_from`), bytes of the program (`resp_embedded`) and packed answers (`resp_pack`) for `http_server.sl`: marks and 304, parts of a file, gzip. See [docs/reference/stdlib.md](docs/reference/stdlib.md#files-and-packed-answers).
- compress.sl is as fast as zlib or faster, both ways, with files of the same size: it packs texts in about three quarters of zlib's time. `crc32` uses the processor's pclmulqdq.
- websocket.sl: WebSockets for `http_server.sl`: `x &talk ws_serve`, `ws_next`, `ws_send`. See [docs/reference/stdlib.md](docs/reference/stdlib.md#websockets).
- `req_foreign?` is in http_server.sl (it was in web.sl, which imports it). Fixed: `--check-memory=full` could crash a program with tasks that calls C.
- http3.sl: HTTP/3 over QUIC for `http_server.sl`: `s http3_serve` (OpenSSL 3.5 or newer). See [docs/reference/stdlib.md](docs/reference/stdlib.md#http3).
- http2.sl: HTTP/2 for `http_server.sl`: `s http2_serve`, and handlers stay as they are. hpack.sl packs and unpacks its headers. See [docs/reference/stdlib.md](docs/reference/stdlib.md#http2).
- A struct's field `Map(str Row*)` or `List(Rwo)`, with a name in its brackets that is no type, is an error; it counted as an int without a word.
- `l2 cov --lcov FILE` and `l2cov PROGRAM --lcov FILE` write which lines ran in the format of lcov, for editors and other programs.
- `l2 run --debug` of a web application: what is saved in its files is in the running program at once, and the browsers show it; what is wrong is shown over the page. See [docs/tools.md](docs/tools.md#a-web-application-l2-run---debug).
- `l2 run -- ARGS` gives a project's program its arguments (they went to the compiler, or were lost). `flags "--live"` in a file works (the compiler crashed).
- Fixed: a text refused by a program built with `--live`, or by `eval`, left structs of its names changed, so a right one after it was refused too; a file with a `table` can be given again.
- component.sl, sqlite_tables.sl: a program with hundreds of components and tables needs a third of the compiler's memory.
- **Moved:** the libraries for the web are in `libs/` and no longer in the standard library: `import libs/html.sl`. These are http_server.sl, http_head.sl, http_tls.sl, http_workers.sl, acme.sl, http.sl, http_async.sl, https.sl, html.sl, web.sl, live_web.sl, component.sl, web_parts.sl, login.sl, multipart.sl, markdown.sl, highlight.sl and metrics_http.sl. Import one by its old name, or use a word of a library in `libs/` without an import, and the error says what to write.
- `l2 new --web NAME` makes a web application to start from: accounts, a list with a search, a form, a style in black and white ([examples/web/app](examples/web/app/main.sl)).
- web_parts.sl: tabs, long lists in pieces, a search as one types, dialogs and short messages for pages. See [docs/reference/stdlib.md](docs/reference/stdlib.md#ready-made-parts-webpartssl).
- login.sl: people log in to a site and stay so: sessions in a SQLite file, a limit for wrong tries, and the way to the login page and back. See [docs/reference/stdlib.md](docs/reference/stdlib.md#logging-in-webloginsl).
- component.sl: parts of a page with a state of their own, and words that change it (`do="more"`, `bind="title"`), with no script to write and nothing kept on the server; forms that say what is wrong. See [docs/reference/stdlib.md](docs/reference/stdlib.md#components-webcomponentsl).
- highlight.sl: `highlight_html_with` lets the program write the names in the code itself, for links to where they are defined.
- multipart.sl: a form with files (`multipart/form-data`) is read piece by piece, with 64 KB of memory for files of any size (`multipart_open`, `multipart_next`, `multipart_read`, `multipart_text`).
- sqlite_select.sl: values that the WHERE has for the first columns of an index, the range of the next one, and the order after them say which part of the index is read (before: of the first column only, and all of its rows were sorted). `max(n)` and `ORDER BY n DESC LIMIT 1` with `WHERE g = 7` read one row.
- A word named as a keyword (`again`, `end`, `match`, ...) is an error where it is made, `parser-definition-name-reserved`: it could not be called.
- Fixed: sqlite_tables.sl: a table whose key is a field called as a word of L2 that no local can have (`word`) did not compile. live_web.sl: `live_changed` crashed in a program without a server; nothing happens there.
- `ct-macro-metadata-set` sets one value of a macro's metadata. `ct-store-set` uses it: what is kept there was copied as a whole each time, which filled the compiler's memory for programs with many tables and queries.
- sqlite_tables.sl: the tables are read once for all queries of a program and not again for each file with queries: a program with 40 tables and 200 queries compiles three times as fast.
- Fixed: `http_tell` cut a text over 4096 bytes for the other processes of the server without a word. It throws `-EMSGSIZE` now, also with one process.
- Fixed: http_server.sl: an `on_error` page that takes memory of the request (`arena_current`, `req_alloc`, an html.sl page) crashed the server when the request was so broken that no handler saw it.
- acme.sl: an HTTPS server gets its certificate from Let's Encrypt by itself and renews it (`https_listen_acme`). http_tls.sl takes a certificate file that changed without a restart.
- The address of a text where a struct is asked for is an error (`warning-kinds`): `swap` had taken one of the text's two cells for all of it, and the program crashed.
- html.sl: a page's value may be nothing: `page p(owner:User|0)`, asked for with `{owner if}`. An effect that a library gives a word is read for `-W maybe` as a written one is.
- sandbox.sl: programs run locked in, without root: they see only the files they are shown, have no network and limits, and leave no process behind (`sandbox_new`, `cmd_sandbox`). process.sl has `cmd_error`. See [docs/reference/stdlib.md](docs/reference/stdlib.md#programs-locked-in-sandboxsl).
- highlight.sl: source code as HTML with its keywords, strings, comments, names and more in spans, for 31 languages (`highlight_html`, `highlight_lines`), and which language a file is in (`language_of`). `language NAME ... end` adds one in some lines. See [docs/reference/stdlib.md](docs/reference/stdlib.md#source-code-as-html-webhighlightsl).
- sqlite_write.sl: an `sq-transaction` in another one is a part of it (it was an error), so a word that has one can be used by a larger change.
- sqlite_select.sl, and `query`, `sq_select`, UPDATE and DELETE with it: a SELECT inside another, as a value, in `IN (SELECT ...)` and in `EXISTS`, with columns of the outer one.
- The values of a literal format are checked: `n name "%s: %d" printf` with the two in the wrong order is told while compiling (it read a number as an address).
- markdown.sl: `markdown_html` makes HTML of Markdown (CommonMark and what GitHub adds) that is safe to show on a site, whoever wrote the text. With `block` a program puts something of its own in the place of a code block. See [docs/reference/stdlib.md](docs/reference/stdlib.md#markdown-webmarkdownsl).
- sqlite_tables.sl: `table NAME of STRUCT` makes a table of a SQLite file from a struct, with words that add, get, change and delete its rows, and `tables_ready` brings an older file up to date. `query NAME(VALUES) -> RESULT` makes a word of a statement; its tables, columns and types are checked while compiling. See [docs/reference/stdlib.md](docs/reference/stdlib.md#tables-from-structs-sqlitetablessl).
- sqlite_select.sl: `SELECT` on a SQLite file without SQLite's library, with joins, groups, order and values for `?`. sqlite_write.sl has `sq_add_column`.
- async_process.sl: programs that run beside the tasks of async.sl. password.sl: passwords kept with Argon2id. totp.sl: the codes of a login app. secret.sl has `secret_text` and `secret_bytes`, encoding.sl base32, hash.sl `hmac_sha1`, compress.sl `gunzip_most`, sqlite_write.sl `sq_backup`; https.sl: `https_ask` makes requests over TLS, with headers; in html.sl `checked="{BOOL}"` leaves the attribute out when it is false; `HttpServer.per_second` limits the requests from one address.
- html.sl: `{content}` may stand in a page around it, so one layout can be made of another. live_web.sl: `live_at!` moves its two addresses. http_server.sl: `http_done` ends a handler with the answer as it is.
- http_server.sl: a handler runs in an `arena-scope` that lasts until its answer is out. arena.sl: `ar arena-scope-in ... end` is one in an arena that is there already.
- arena.sl: `arena_memory` lets a container live in an arena, with nothing to free. str.sl: `cut_char` splits a text at the first of a character.
- Compile-time code: the operations that take a string take one that is in a `let` local, a field or a word's result of type `str` too. The head of a word defined with text may be `NAME -> ...`, without `( )`.
- Fixed: `l2 fmt` took a value called `test` at the start of a line for a test, and moved the rest of the file to the right.
- Fixed: `l2 fmt` took the text of a query without values (`query NAME -> int`) for code and moved its lines.
- Fixed: code that a library's words make did not find the words of its own file when that was imported under a prefix.
- live_web.sl: pages that change in place, on top of html.sl and web.sl: links and forms without a new page, parts of a page answered alone (`data-live`, `data-when`), and pages that follow what changes on the server (`data-on`, `live_changed`). It needs no script of yours, and the pages work without scripts. See [docs/reference/stdlib.md](docs/reference/stdlib.md#pages-that-change-in-place-weblive_pagessl).
- web.sl: an address in a page that no line of `routes` answers is a warning, `address-unanswered`.
- http_server.sl: a handler can wait for another (`http_wait`, `http_wake`), and `http_tell` says a text to every process of the server.
- What compile-time code sees of types: the number of a `for` loop is an int, and so is what is computed from ints, so `{i 1 +}` works in a page.
- Fixed: after an error in a word with locals, the next word was told that it uses them.
- Fixed: libl2: a block word (`arena-scope` for example) crashed when it was first defined by an eval that failed.
- html.sl: `page NAME(VALUE:TYPE, ...)` makes a word of an HTML text with L2 code in `{ }`; values are escaped by where they stand, and the HTML is checked at compile time. web.sl: `routes NAME` says which word answers which address, with the values in it; forms, cookies, and requests from other sites refused. See [docs/reference/stdlib.md](docs/reference/stdlib.md#pages-and-routes-webhtmlsl-webroutessl).
- http_server.sl: an HTTP/1.1 server for the internet, a task a connection, with limits for size, time and connections, answers in pieces, files and a clean end; http_head.sl reads its requests strictly, http_tls.sl adds HTTPS, http_workers.sl several processes and new versions without a lost request. See [docs/reference/stdlib.md](docs/reference/stdlib.md#a-web-server-webserversl).
- A library's defining word can have text of another language in its body, HTML for example, with L2 code in `{ }`: `"page NAME text" ct-parser-register-definition-form`. The library gets strings and tokens with their places in the file. See [docs/reference/compile_time_api.md](docs/reference/compile_time_api.md#text-in-a-definition).
- Fixed: the line and column of a part of a string literal (`token-slice`) were wrong after a line end in it.
- Fixed: `-W memory` did not see that a new string given to `strbuf_append` is never freed. It found 40 in the tools, `l2 find` and the heap report; they are freed now.
- http_server.sl: `req_alloc` gives memory that is good until the handler returns.
- users.sl: `become_user` gives root's rights up for good, `user_group_id` is a user's own group.
- taskgroup.sl: `cancel_task` cancels a task of a group from outside. A task of async.sl has larger stacks (OpenSSL's handshake did not fit); they take memory only where they are used.
- match_pattern.sl: patterns of your own for `match`, made in a line (`match-pattern re str str regex_matches?`) and used as `[re "[0-9]+" | "none"] =>`; it has `starts`, `ends`, `contains`, `above` and `below`. See [docs/reference/control.md](docs/reference/control.md#patterns-of-your-own-in-a-match).
- `match` is a block word of `stdlib/blocks.sl` too (`clauses`), so a program can give it another name; its code and its speed are the same.
- lock_guards.sl: `lock-guards jobs_lock jobs jobs_n` says which lock protects which data (globals, or fields of a struct), and a use without the lock is a warning at compile time; `needs-lock LOCK` marks a word whose caller holds it. See [docs/reference/modifiers.md](docs/reference/modifiers.md#data-that-belongs-to-a-lock-langlock_guardssl).
- `V NAME-!` subtracts from a `let` local, `V p.x-!` from a field by the local's name and `V total-!` from a global, as `+!` adds; the fields of a `format` and of a `soa` have it too.
- `if`, `else`, `elif`, `for`, `while`, `do`, `begin`, `again`, `let` and `defer` are written in L2 now: `stdlib/blocks.sl` says what each places, and the compiler reads it before a program; `arena-scope` is made the same way in arena.sl. Programs are the same. `block-word` of control.sl makes words of your own that way (`unless`, `repeat ... until`), as fast as the language's; control.sl's old words (`ct-if-open`, `if-base`, ...) are gone. For blocks that need code there is `ct-control-take`: it pops the innermost block, which must be of the type given.
- A block word of your own can take names as `let` does (`names`), be a block a `defer` belongs to (`scope`), have a word called at every way out, a throw too (`leave WORD`), or keep its text for the scope's end as `defer` does (`later`). scopes_builtin.sl is gone; what an immediate word needs for that is in scope_words.sl (`scope-names`, `scope-body`).
- The language's modifiers (`inline`, `priority`, `noinline`, `must-use`, `immediate`, ...) are defined in L2 too, in `stdlib/modifier_words.sl`, and `modifier-word NAME [before [WORD...] | after] sets FLAG... ;` of control.sl makes one of your own in a line, without code. It takes the place of modifiers.sl's `flags-modifier`; modifiers_builtin.sl is gone.
- Fixed: one mistake in a block of a compile-time word was followed by a second error at the end of the file.
- Fixed: a program built with `--live`, or one that calls L2 words of libl2s, could crash at the first text sent, by where its data was placed.
- Fixed: an eval that failed after it imported max_stack.sl, typeinfo.sl, async_uring.sl or async_test.sl kept 3 to 12 MB in a program with libl2; now some KB.
- Fixed: regex.sl took many times as long for each `*` more in `.****a`; a repetition of a repetition is one.
- Fixed: `import match_name.sl as P` was an error at the first `match`.
- Fixed: in a file imported under a prefix, a local with the name of one of the file's own words was an error, and a struct's field named `word` or `macro` made the type after it one of the file's names (`import quot.sl as P`, `values.sl`, `sqlite_sql.sl`); a local named as a private `__word` too.
- Fixed: `l2 fmt` took a name after `block-opener` and two spaces as an opener the second time only.
- A program's own block words count as the language's do wherever the compiler reads ahead: in source compile-time code registers, in `ct-definition-predeclare-all`, `ct-parser-collect-definitions` and `ct-def-tree`; a loop's body in its own `while`-like word is a `defer`'s scope.
- `break` and `continue` may stand in a `defer`'s body, for a loop that is in the body too; in a body scope_words.sl's `scope-body` reads as well.
- quot.sl: `q( &list x | list x da_push list! )` works with the local itself, so a list that moves as it grows stays right outside; a captured name keeps its type (`q( p | p.x@ )`). `ct-parser-local-type` gives compile-time code the type of a `let` name.
- Fixed: after a failed eval whose `match` tested a name nothing defined, whose `pure` word was not pure, or that came after a `priority` alone, evals without a mistake failed too, with the old error; an impure `pure` word is told by the eval that defines it.
- Fixed: `libs/tui.sl` crashed at the 65th different grapheme cluster (a letter with a combining mark, an emoji of several characters) drawn; the editor's picker wrote to freed memory for a query that matched more than 8 bytes.
- Fixed: `l2fmt` took the backtick in `'['..'`'` for the start of a quotation, and lost the indentation of what came after it.
- Fixed: `l2fmt` did not see `block-opener NAME`, `block-word NAME` or `word range` with a tab or several spaces in it, so formatting a second time changed the text again.
- Fixed: a thread that freed the heap's last block freed the io_uring ring the main thread keeps for its next scheduler too, which the main thread could be taking at that moment.
- Fixed: after a failed eval, the next one could not use `NAME@` and `NAME-!` of a global it defined itself.
- Fixed: in an eval, `ct-output-set-data`, `ct-output-clear-data` and those of the bss and the preamble took what earlier evals had put there with it, and set the globals back to 0; now they reach only what the eval itself put out.
- Fixed: a failed eval kept its records of calls with a literal format (about 5 KB for `import sqlite.sl`), which a later eval's call in the same place could be taken for.
- Fixed: a block word of a program's own that goes on with another word as `while` does with `do`, that closes a block as `again` does, or that waits for a test as `elif` does, made the end of a `defer`'s body, a macro or a `match` around it be found too early or too late. The REPL reads a `block-word` or `modifier-word` definition over more lines to its `;`. `l2 fmt` lays out such definitions and the blocks of such words.
- Fixed: `--check` told a wrong effect for a compile-time word with a `break` out of a `let` in a loop of control.sl's.
- Fixed: the fields of a `let` name whose struct is known from its value (`q.x@`, `v q.x+!`) were unknown words in a word where no `let` name has a written type.
- Simple loops over arrays are done 2, 4, 8 or 16 elements at once in xmm registers by themselves, at `-O3` and in words with loops: loops over bytes are 8 to 13 times faster, over 32-bit numbers 2 to 4 times, over cells and doubles up to 2 times.
- Fixed: `salloc_dump` read the stack allocator's tables, and `--check-threads`' `thread_free` the checker's, without their lock.
- Fixed: compile-time code with a `for i` was not checked against its effect at all; now it is, and a string given to a word of a program (one value there, two cells here) makes the check of that word stop instead of saying something wrong.
- Fixed: an eval that failed after it declared a definition form (`import enum.sl`) kept a little memory each time.
- Fixed: a law with an open side whose code takes more than its inputs say ended in a stack error instead of the message.
- A control frame with `locals` can be pushed in compile-time code too.
- Compiling with the two warnings below costs about 5 % instead of 15 %, and the rest of a compile is a little faster.
- Two warnings are on by themselves now: memory that is freed twice, used after it was freed or not freed on one way through a word (`-W memory` adds what a loop never frees), and a result that may be 0 or an error used without a test (`maybe`). `-W no-memory` and `-W no-maybe` turn them off. Whether a word takes such a result, its effect says (`T|0`, `T|Errno`).
- A `List` or a `Map` in an effect that does not say what it holds is told without an option (`-W no-bare-types` turns it off); a plain `ptr` still only with `-W bare-types`.
- `thread_join`, `thread_done?` and `thread_free` take what `thread_spawn` gives when the thread could not be made: `thread_join` leaves the errno.
- Fixed: a `break` or `continue` out of a loop that compile-time code made (control.sl's) with more on the stack than at the loop's end was told as a wrong effect.
- Fixed: with control.sl a `ret` out of a `for` in compile-time code left its counter behind, and with `--no-dce` a compile-only word with an `if` was an error.
- Fixed: `-W memory` took the address of a callback (`order.cb`) for a call of it.
- A `let` name without a type has the fields of the struct in it, when that is known: `points 0 da_get let p in p.x@` with `points:List(Point)`.
- Faster code for doubles: what is computed the same way for two of them next to each other in memory (the x and y of a point) is computed for both at once, at `-O3` and in words with loops. `nbody` takes 1.06 times C's time, 1.26 before.
- Fixed: a `defer` whose code names a `let` read a for loop's index of the same name when its scope was left (`ret`, `break`) from inside that loop.
- Fixed: `foreach` did not know its list's type in code that is never reached, as in a `defer` of a loop that ends in `break`.
- A metaprogram has options of its own: `option_new` and the words after it, and `option_remove` (`meta/options.sl`), `default-take`, `default-take-value` and `default-add` (`meta/default.sl`); they are in its `--help`, which is the metaprogram's now.
- The compiler's options are one table, `stdlib/meta/compiler_options.sl`: `--help` lists them under headings, and `meta/options.sl` lets a metaprogram read it, add options and take some away. What options do not go with is in it too.
- `--watch` and `--clean` are libraries a metaprogram can use: `watch_build` (`meta/watch.sl`) and `clean_temp` (`meta/clean.sl`).
- `--completion bash` prints what makes the shell complete the compiler's options and their values.
- Fixed: `--time-report` could crash when a `static-assert` ran compile-time code.
- Fixed: an `as TYPE` after a `defer` could be taken for the type of a `foreach` in the `defer`'s code.
- `l2 db --diff OLD NEW [ARGS]` runs two versions of a program with the same input and shows the first call where they do something different, with the values.
- A number times a power of two is shifted at `-O3` and in words with loops, also above 8.
- A short loop over structs no longer multiplies its index by the struct's size on each round: the address goes on by the size.
- Fixed: two halves of a vector stored one by one, the second one first, stored only one of them at `-O3` and in words with loops.
- A struct's field needs no size: `struct Node field value field next Node* end`. `field value` alone is a cell of 8 bytes, as `field value 8` is.
- A struct's field may be a text, `field name str`, only with str.sl imported: the error without it says so now.
- `l2 mux`: `l2 CODE` lost the last line the code printed now and then.
- Fixed: `foreach` did not know its list's type when a global had been used before the `let` that names the list.
- The tutorials, and with them the lessons of `l2 learn`, teach the recommended ways and what is new: `List(Person)`, `ptr(float)`, `foreach`, results that may be missing (`|0`, `|Errno`, `-W maybe`), `l2 db --fail`, `l2 test --stress` and `l2 reduce`; two more exercises.
- Types say what they hold: `List(Person)`, `Map(str int)`, `ptr(float)`, in effects, `let`, `as` and a struct's fields, checked in every call: a `Dog` pushed on a `List(Person)`
  is an error, and what `da_get` gives is a `Person`. `type NAME(a) BASE` makes one of your own. The brackets may be left out (`-W bare-types` tells where). See [docs/reference/kinds.md](docs/reference/kinds.md).
- One `foreach` for every kind of list: `[1 2 3]`, a `dyn_arr`, a string list, a `Vec`, a generator. `da_foreach`, `strlist_foreach`, `foreach_gen` and `NAME.foreach` are gone: `l2 migrate --write FILES`
  rewrites them. Where the type is not known, `xs as List foreach` says it; `each-with TYPE LEN GET` lets `foreach` go over a type of yours.
- `ct-kind-top`: an immediate word asks for the type of what is on the stack.
- An error that compile-time code raises at a token inside another block word's body (`foreach` in a `foreach`) is told at that token's line.
- [docs/recommended.md](docs/recommended.md): one page with the recommended way for each job.
- lev: `g[` (or `:effect`) writes the effect of the word at the cursor above it, as the compiler finds it.
- `l2 stack`, lev's stack line and the language server show the types of numbers, texts and `let` names too: `[p:ptr n:int 1.5:float]`.
- `l2 db --fail FILE` runs a program many times, each with another system call that fails (no such file, a full disk, no memory, half a write), and tells where it crashes, hangs, or ends as if nothing had happened. `--save`, for it and `--order`, makes a test of what was found.
- A result that may be an error (`Fd|Errno` in the effect) thrown away with `drop` is told as one of a `must-use` word is: handle it, or `ignore` it.
- `:stack` at the prompt shows the types: `<4> 3:int 1.5:float "ab":str` (a value whose type is not known has none).
- `l2 test --stress` runs each test 100 times (`--runs N`), on all CPUs and on one, with and without load, and says which pass only sometimes, with the first run that failed.
- `l2 test --order SEED:N` runs each test with threads in N orders of them and compares the output of each; `l2db --order` has `--expect FILE` for that.
- An `:asm` word's registers are in the effect above it only: `:asm f [* | a:rax] -> [*] { }` is an error that says so.
- `-W unused-import` is quiet about a file that another file of the program needs and does not import itself.
- One way per job: `with`, `upto` and `foreachwith` are gone. `let` names values and `&x` is a local's address; `N for i in ... end` is the counted loop. Each old form is an error that says what to write (`parser-form-removed`), and `l2 migrate --write FILES` rewrites a program: it runs these rules without being asked now. A program may define words of these names. The rule `let` of `l2 migrate` is gone, `with` does all of it.
- The older names of the library's words are gone: `c@` and `c!` (`u8@`, `u8!`), `da_set`, `hm_get`, `bitset_set`, `NAME.get` of a `Map` and the 30 others. The error for one says its new name and, where the order or what stays on the stack changed, the call that does the same; `l2 migrate --write FILES` writes programs anew.
- `range` needs a name: `A B range i in ... end`. It pushes nothing.
- In a quotation with copies, `q( a b | ... )`, `a` is the value, as everywhere: `a @` was needed before. `-D L2_QUOT_LET` is gone. A global in the list is copied by its value.
- `l2 effects` names a word's inputs by the `let` it begins with, with their kinds (`with` before).
- Stack effects are part of the language: `[*, dst:ptr, src:ptr | int] -> [* | ptr]` on the lines above a word, types with names where they help. A wrong
  one is an error, as is a type that there is none of, and one written otherwise is answered with the line written right. `(int int -> int)` is code with its effect, `R: [* | int] -> [*]` the return stack's, `T|Errno`
  a value or an error in one cell. A struct's field can be code too: `field done ptr(Table -> )`. A word without one is a warning, a line a file; `--no-effects`, or the line `no-effects` in the
  file, turns that off. An effect in a comment, `#name [*, a | b] -> [* | c]`, is no longer read: `l2 migrate --rule effects FILES` writes it above the word, and the warning about the missing effect says so.
- A wrong argument is an error, not a warning: `1.5 puti`, `5 @`, `7 total !`, an `Fd` where a `Pid` is asked, `q( )` where the word calls its code with two cells. `as T` says that the value is one; an address given as a number is `0xb8000 as ptr`. What the compiler does not know for sure it does not tell, and the REPL only warns.
- A module's interface (`--artifact module`, `NAME.l2i`) has the effects above its words, with `any` for a type of the module's own. The REPL's `:doc` names the word in front of its effect, and `:type` shows the effect.
- `node Node.n@` beside a local `node`, with a private struct `Node` in a file `node.sl`, was read as a field of the local: an error.
- `./l2` in a checkout no longer builds its driver again at each run after a change of tools/l2.sl that leaves it the same.
- `ct-definition-kinds` writes an input or output that is code with its effect, `f:ptr(int -> )` (`f:WordAddr` before).
- `l2 stack`, the hover and lev's stack line follow a value through `dup`, `swap` and other words whose effect has it as a letter: after `n dup` they show `[n n]`, not `[x x]`.
- lev and `l2 lsp` colour an effect above a word as one (its `*` and `int` are not the words of those names), and a completion shows an `:asm` word's without
  its registers; `K` and the hover show them.
- A letter in an effect is one type: with `[*, a | a] -> [* | bool]` above `same`, `1.5 3 same` is told, and a word that leaves an `int` for its input's `a` has a wrong effect.
- Errors of an effect are all `effect-wrong`, come in the order of the words and mark the type or the side that is wrong, with the types of what
  the word leaves. A loop of any number of rounds that leaves cells is told when the effect says how many (in a comment too: a warning); `...` is
  any number. The REPL checks each input: a word with a wrong effect is not defined, a call with a wrong type is a warning.
- `kind Errno int error`: a kind whose values say that something failed. `bool` is another name of `flag`, and `type NAME BASE` of `kind NAME BASE`.
- `puti`, `putu`, `memeq`, the hash words and others in assembly check what they are given: `1.5 puti`, a printed address and a printed `Fd` are told (`fd as int puti`).
- `kind Pid int` in `linux.sl`: a process's or thread's id (`fork`, `waitpid`, `kill`, `cmd_spawn`, ...). A number from a text or a file is one with `as Pid`.
- `--emit-types` prints the types of what each word takes and leaves, found in its code and its callers.
- The stack check and the kinds follow a `match` through each of its clauses, and a call with a literal format (`"%d of %s" printf`) by what the format takes: a word with one was taken at its comment's word before. That
  found mistakes here: `l2 extract` could not take a list `[ a b ]` out of a word, and what a sandboxed `fuzz.sl` run tells of a system call it has no name for was wrong.
- `l2 db`: a recording that starts with the program keeps what `rdtsc` gave (it was read anew in the past, so what depended on it could differ, in every C program too); `where` and `locals` are right after a `step` into a word inlined where the program is; a program with none but DWARF 5 lines (C) counts as one without lines, `step` ran to its end.
- `record order SEED` in `l2 db`: a random number says which thread goes on, at each system call and before each lock, unlock and atomic change (of `threads.sl` or the C library, in any build), and `record order SEED:N` tries N seeds until one crashes, ends with another exit code than 0 or in a deadlock, which can then be gone back in. That finds lost wakeups and locks taken in two orders. `record` now tells a deadlock instead of waiting: for each thread the line where it waits, for which lock, condition or thread, and (with `record order`) who holds that lock since where. `threads` adds the line of your own files that led to each thread's place, and `thread N` works in a recorded program. See [going back](docs/tools.md#going-back).
- `--check-threads=order`: a program with a place before each load and store (`atomic_load`, `atomic_store` and `atomic_xchg` too) where `record order` of `l2 db` can change from one thread to another. So it finds a lost update (`n @ 1 + n!` in two threads) within a few seeds, and one can go back in that run. See [other orders](docs/tools.md#going-back).
- `l2 db --order 1:200 FILE` does all that in one command, for scripts and CI too: the program built with `--check-threads=order` and run in 200 orders of its threads until one goes wrong, said in one line (`seed 7 of 200: deadlock: thread 2 waits for a lock that thread 3 holds, ...`), with what that run wrote, the loads and stores that nothing orders, and exit status 1 (0: none went wrong). The output of the runs before is hidden, as `record order SEED:N` does now (`SEED:N show` shows it).
- `l2 db`: a C program with several threads could get a SIGSEGV in the past that it never had, now and then on a busy machine with Linux 7 (the kernel checks a thread's `rseq` area, and one process plays all threads there).
- `l2 db`: a recording did not keep what `pselect6` (glibc's `select`), `epoll_pwait2` and `sched_getparam` wrote, with one thread too: the past went another way after them. With several threads, what `readv`, `recvmsg`, `recvmmsg`, `select`, `waitid` and `sigtimedwait` get comes when it is the thread's turn, as with `read`.
- `--check-threads` names the line that uses a global's `NAME@`; it named the global's own line, and with `--debug` a struct's for its fields' words.
- `l2 db`: `rstack` of a thread that had just started could say `underflow` with a huge number while recording.
- `l2 db`: SIGINT that came while the program stood still between two steps (`finish` and `next` over much, a condition to be computed) was lost, and the debugger ran on.
- `l2 db`: Ctrl-C was lost while recording when it came just as a thread went into a system call that waits; the next one ended the debugger ("the program does not answer"). A second Ctrl-C soon after the first also waited a second and ended it, though the program had stopped.
- `until LINE` in `l2 db` left breakpoints behind when the line was at several places (a macro's): the program stopped there later without a word.
- `-O3` and the words `-O2` writes in this form call an `:asm` word with two results with both in registers, as one with one result: 19 words of the stdlib, among them `u/mod`, `um*`, `checked+`, `parse_base`, `uint>str`, the probe of `hashmap.sl` and the numbers of `json.sl`.
- `hashmap.sl`: growing a map is no longer copied into the loop that fills it (`hm_set` at `-O3` 4% faster).
- An immediate word in a text that is read on its own (a compile-only word's body, a line at the prompt) sees the tokens before it with `ct-parser-slice`, as elsewhere; it got others or none, and `&show is r` at the prompt failed with a memory fault.
- Numbers go into a string builder about 1.4 times as fast: `strbuf_append_int` takes the length from the end of what it wrote and not from counting the digits first, and `uint>buf` copies four at a time.
- `build/bench_runtime --vs-c` compares the benchmarks with the same programs in C (`tools/bench/c`, now one for each), built with `gcc -O2` or the compiler `CC` names.
- `l2 reduce FILE.sl -- COMMAND` makes a small program out of a large one that still fails in the same way; also `--error CODE`, `--crash`, `--hangs SECONDS`, `--differs -O0 -O3`, and `--fine-with L2S` for a compiler's bug. Each try runs where it can change no file and reach no other process. `l2 fuzz --save` tells the line for a crash it found. See [docs/tools.md](docs/tools.md#a-small-program-that-still-fails).
- Fixed: `l2 extract` crashed when the code it was to take out had a list of values (`[1 2 3]`). `l2 fuzz` told the wrong number of a system call it has no name for.
- `-W maybe` warns where a result that may be 0 or an error, as its word's effect says (`[* | key:int] -> [* | ptr|0]`, `[* | path:str] -> [* | Fd|Errno]`), is used before it was tested. `as T` says that it is there. Off by default and not in `-W all`. See "A result that may be missing" in docs/reference/compilation.md.
- Fixed: `gcore` in `l2 db` said that a core file was written when the program's memory could not be read; `l2 fuzz` went on without its stack when there was no memory for it; `tools/matrix.sl` and `l2 migrate` ran on when a log could not be written.
- Fixed: an `:asm` word that has the buffer of a system call just below the stack pointer (`mov [rsp - 8], al`) wrote other bytes with `--check-memory=full`, and at compile time and at the prompt without it.
- `--check-memory=full` looks at the memory a system call reads or fills, and at what `memcpy`, `memeq`, `strlen` and the like use. A text that was printed after its free wrote garbage and the program ended with 0; now it is told, with the system call's name.
- `l2 mux`: a file given as `~//x` is in the home directory (it was `/x`).
- `libs/bpf.sl`: small programs that the Linux kernel runs (eBPF), written in L2 in the same file as the rest: `bpf-program "tracepoint/..."` after a word, `bpf-map` for the tables, `bpf_attach`, `bpf_add_at`, `bpf_each`. They hook tracepoints, functions of the kernel and a cgroup's packets. What such a program cannot use is an error at its line, and when the kernel refuses one, `bpf_error` tells the line of L2 and what to change. The compiler did not change.
- `libs/bpf_net.sl`: how many bytes each program sends and receives (tcp and udp), counted in the kernel.
- `sudo l2 top` shows what each program sends and receives: in the network view, as the columns SEND/s and RECV/s on a wide screen, by `--sort send` and `--sort receive`, and as `sent` and `received` in `--json`. Without root it says in a line why not; `--no-bpf` turns it off.
- Fixed: `--debug` failed with `out of room: its table 'ct-heap' is full` when a `ret` or `break` in a `foreach` (or another library loop) left a scope with a `defer`.
- Fixed: at compile time and at the prompt a generator or a task whose word has a macro in it (`syscall.getpid` is one) lost its caller's values: `stack underflow in 'dup'`.
- Fixed: at compile time and at the prompt, the index of a `for NAME in` or `loop-index` was wrong after a generator, a task or a callback in the loop had run a loop of its own.
- Fixed: at the prompt, a `defer` or `arena-scope` block over several lines ended the definition too early.
- At the prompt, `immediate`, `compile-only`, `noinline` and the like may stand on the line after the definition, as in a file.
- `l2 migrate --rule short` writes conditions `A if B else 0 end` and `A if 1 else B end` as `A and-if B end` and `A or-if B end` and adds the import. A value (`n if n 1 - else 0 end`) stays an `if`. `build/asm_same --labels` compares the code made without the names of its labels.
- Fixed: the body of an `upto`, `range` or `foreach` ended too early when it held a block of a word that registered as an opener (`and-if`, `task-group`).
- Fixed: `ct-parser-restore` read the rest of the file to go back, and failed where an `:asm` body's comment had an apostrophe.
- Fixed: `and-if`, `or-if` and other words that look ahead and go back (`ct-parser-restore`) failed in a `compile-only` word.
- Many labels made by compile-time code (`ct-label-new`: `and-if`, macros of your own) no longer make the compiler slow: 3,000 `and-if`s and `or-if`s took 0.28 s, now 0.10.
- Fixed: the compiler crashed (`a memory fault`) when a program that begins with `import match_name.sl` had a `match` in two quotations or more.
- `record` in `l2 db` records programs with several threads, also C's: one runs at a time, the order is part of the recording, and going back is the same each time. `threads` lists them in the past too, `rstep` stays in its thread, `last-write` finds the write of any of them. See [going back](docs/tools.md#going-back) for the limits.
- `V n+!` adds to a `let` name and `V p.x+!` to a field of a struct through one, as `V total+!` does to a global. The code is that of `n V + n!`. Of two floats it is `f+` where `+` is (with `float.sl`). It also works for the fields of `soa.sl` and `format.sl`, in compile-time code, in eval and in the REPL. Inside the block it comes before a word of that name.
- `is.sl`: `c is? [' ' | '\t' | '0'..'9']` leaves whether the value is one of some: numbers, characters, ranges, constants, locals, or strings (`a n is? ["if" | "for"]`). It has no jumps for numbers and costs no more than `c A == c B == or`, less with ranges and with four or more elements close to each other. `l2 migrate --rule is` writes such chains anew; it runs only when named.
- `l2 fmt` and a character literal right after a bracket (`match ['"'] =>`, `is? ['"' | '`']`): it was taken for the start of a string, and the lines of a later string or comment were moved.
- The language server and `lev` (`gr`, `:rename`) find and rename a local in its own block only, with its `n!`, `n+!`, `&n`, `n.x@` and its copy in a quotation. They took every token of that name in all files, and left `n!` as it was.
- `l2 top --record` writes what the machine does to a SQLite file, and `l2 top` goes back in time through it: `[` `]` a sample, `@` a time such as `yesterday 3:00`, `+` `-` charts of 10 minutes to 30 days, `w` the programs of all that time; `l2 top --at 3:00`, also with `--once` and `--json`. Nothing is recorded unless you start it. Programs' arguments are kept only with `--arguments`. The file has a limit (`--limit`, 32 MB): what gets older is joined to minutes, then to hours. `libs/l2top_history.sl` is the library.
- `l2 top` shows how much each process reads from and writes to disks (READ/s, WRITE/s on a wide screen, `--sort read`, `--sort write`, `read` and `written` in `--json`).
- Fixed: a thread that compile-time code starts and that loops without an end made the compile hang now and then: such a loop gives way to a thread that waits.
- A pointer that one side of an `and` or `or` tests and the other reads (`p 0 != p Node.next@ 0 != and`) is a warning, `warning-null-read`: both sides always run, so it is read when it is 0. The fix writes `and-if` or `or-if`. On by default, `-W no-null-read` turns it off.
- `argc@`, where the word before the `@` leaves a number, no longer gets the help "write `argc @`": it says that `argc` leaves an int and to write `argc`.
- An `else` where `elsedef` was meant, in the text an `ifdef` or `ifndef` leaves out, is a warning with a fix (`warning-skipped-else`); neither branch was compiled, without a word.
- `peg.sl`: a choice in a rule with a value left a cell too much or too few when one way ended in an action that leaves nothing and another in a repetition after a value with a name.
- `field rows Row ...`, the last field of a `struct` (`cfield` of a `cstruct`): an array of open length, C's flexible array member. `S.size` is the size without it, `n S.size_for` with n elements (a `cstruct`'s COUNT of 0 and a cimported `T x[]` have it too). What would need to know how many there are (`.count`, `S.[]`, the struct as a field of another, `derive eq`) is an error that says so.
- A crash in a program built with `--crash-handler` or `--debug` is reported with the file and line, of each caller too, and with the address: `segmentation fault in word get at a.sl:4: reading address 8 (a null pointer?)`. It says whether the address was read, written or executed, and what it may be; a division by zero (`arithmetic error` before), a quotient that does not fit, a stack that ran over and an illegal instruction are called that. Words copied into their callers and, with `--debug`, macros are named. A word that calls itself is one line with a count. The report goes on when the stack or the tables are damaged. `_start` is no longer in it. See [what a crash says](docs/compiler.md#what-a-crash-says).
- `crash_brief` (`process.sl`): of such a report, what happened and in which word.
- Fixed: `l2 fuzz` said nothing when it could not run the compiler.
- An effect written after a word's name (`word get [* | p] -> [* | n] ...`) is answered with where it goes, a comment before the word; the message for its `|` said to write `bor`.
- A program with many `and-if` and `or-if`, or many globals, compiles faster: each took longer the more there were, and a `global` costs a third less.
- Fixed: a modifier that can stand before or after a definition (`test`) was taken for one after it when it stood some lines below a macro or an immediate word whose text has that many lines.
- lev: scripts have `and-if` and `or-if`.
- libl2: an eval that imports a file after a failed one imported others no longer crashes at times.
- `l2 migrate --rule else-if` writes `else A if B end end` as `elif A if B end`, what the warning `else-if` tells.
- `l2 migrate --rule add` writes `x V + x!`, `x 3 - x!` and `p.f@ V + p.f!` as `V x+!`, `-3 x+!` and `V p.f+!`. It runs only when named, and lists the places where the code between may change `x`. `x A + 1 + x!` is `A 1 + x+!`, and a global of `gvars.sl` has `G @ V + G!` as `V G+!`. The rules that read blocks (`add`, `is`, `with`, `range` ...) know `and-if` and `or-if`.
- `l2 migrate` has the rules `with`, `upto` and `range`: `with` blocks as `let` blocks, and a name for the loops of `upto` and `range`.
- A store in a local that a quotation captured (`q( a | a x da_push a! )`) changes the copy of that call only. When nothing in the body reads it, that is a warning now, `quotation-capture-store`, which says to capture the address.
- `x 3 + x!`, `x y - x!`, `3 x+!` and the like on a `let` local that is in memory are one add or subtract there, as `&x 3 +!` is, and a local of an outer block is read and set in registers, not through the stack.
- An option that writes a file does not write over a source: `l2s --events-stream app.sl` and `l2s x.sl -o app.sl` replaced `app.sl`, and `l2s app -o app` its own source; each is an error now that says the right order. `--events-stream` and `--emit-model` also leave a file alone that has something else than JSON in it.
- A token hook made while another one is active (two libraries with hooks in one program) no longer compiles every word read so far for compile time: a `defer` or an `arena-scope` in one was an error. A hook may go back (`ct-parser-restore`) in such a body, an import's too.
- `match_name.sl`: a `match` clause can name the value: `['0'..'9' c] => c '0' -`, `[* n] when n 900 >= => ...`, `[_ s] => s.len`. The name is a local in the body and the guard; the code is that of a `let` around the match.
- What `l2 run`, `l2 find`, build scripts and compile-time C functions keep in `~/.cache/l2` and `~/.cache/l2s` has a limit now, one for all of it: `L2_CACHE_MAX_MB`, 512 MB when it is not set. What was not used for the longest time goes first, looked at once an hour at most; nothing goes that a program has in use. Files that only earlier versions made (`peephole-v1-....pack`) and what killed compilers left in the folder for temporary files go too.
- `l2 clean --cache` empties these caches, and `l2 clean --leftovers` removes what killed programs of L2 left behind; `-n` only lists it. `l2 doctor` names these commands instead of a long `rm`.
- `l2 live` also removes the socket of a killed program whose process id another process has now. The benchmarks and `tools/asm_same.sl` remove the temporary folders of their earlier runs that were killed.
- Fixed: compiling in a folder that cannot be written to ended with "failed to remove build/.l2cache/l2s", though the output was for elsewhere.
- `l2 doctor` and `l2 db` name the smaller way first where the kernel refuses to have a program debugged, and say that `kernel.yama.ptrace_scope=0` weakens the whole machine. `l2 doctor` runs its small programs beside the other checks.
- A new warning, on by default: `NAME!` in a `let` block sets the local NAME while a word `NAME!` exists too, of a library, the program or a global: "`cell!` sets the local `cell` here; name it otherwise if the word is meant". `-W no-local-hides-word` turns it off, `l2s --explain warning-local-hides-word` tells more.
- `da_set_at`, `arr_set_at`, `NAME.set_at` of a `Vec` or a `Soa`, `v2f_set_lane` and the other simd types' take the index before the value, `arr_addr` the list before the index: object, place, value, as every other word has it. They are for `da_set`, `arr_set`, `NAME.set`, `v2f_set` ... and `arr_item_ptr`, which had it the other way round; `dq_set_at` and a `Queue`'s `NAME.set_at` are new names only. `l2 migrate --write .` writes programs anew.
- A word that only asks a container takes it off the stack, one that changes it leaves it: `m key hm_find if ... end` where it was `m key hm_get rot drop if ... end`. New names for the words that had it otherwise: `hm_find`, `sm_find`, `smap_find`, `sset_slot`, `intern_id` and `..._contains?` (for `hm_get` ..., `sset_find`, `intern_find` and `..._has?`), `.find` and `.contains?` of a `Map`, `StrMap` and `Set`; `bitset_add`, `bitset_remove`, `bitset_toggle` (for `bitset_set`, `_clear`, `_flip`), `ring_add`, `ring_reset`, `strs_reset`, `strs_remove_at`, `strs_take_at`. `l2 migrate --write .` writes programs anew, with the `dup`, `nip` and `drop` around the calls gone.
- Fixed: the compiler crashed on an unknown word whose name is near to several of the stdlib's (`bitset_get`).
- `u8@` and `u8!` read and write a byte: the names of `c@` and `c!` from now on, as `u16@` and `u32@` have them. With a local `c` in scope `c!` sets the local and writes no byte, which hid mistakes.
- `l2 migrate .` shows what the changes of the language make of a program, in its `.sl` and Markdown files, `l2 migrate --write .` writes it, all in one run: `c@` and `c!` become `u8@` and `u8!` (a `c!` that sets a local stays, and one that sets a local where a byte was meant is listed), `da_set` and its like get their new names and order. See "Changes of the language" in `docs/tools.md`.
- Fixed: `build/l2migrate` took the text of an `:asm` word with its operands in brackets for L2 code.
- `path_join` always joins: `"/usr" "/tools" path_join` is `/usr/tools` (it was `/tools`), with one `/` at the seam, and `"a" ""` is `a` (it was `a/`). `"" "/etc"` is `/etc` as before. For a path that may be absolute and then stands for itself (an import, an argument, a line of a configuration) there is `path_from`: `dir path path_from`. `l2 migrate` cannot tell which one a program means: look at each `path_join` whose second part is not a text in the code.
- `short_circuit.sl`: `A and-if B end` and `A or-if B end`, conditions whose second half runs only when it matters. The compiler's code is that of `A if B else 0 end` and `A if 1 else B end`.
- `ct-parser-restore` works in an immediate word that runs in a body read for compile time (an immediate or compile-only word's).
- Fixed: with `--debug`, `--check-rstack`, `--check-dstack` or `--annotate-asm`, code before a later definition of an inline or
  `:asm` word that replaces it (`priority 1`) kept the earlier one. Every mode now uses the one that a normal build uses.
- `ct-parser-top-code`: a library can take the code outside of definitions of the program that imports it, and make `main` of it.
- Fixed: when the last line of an imported file put tokens at the end of the input (`ct-parser-inject-end`), the next ones that were injected went there too.
- `&x`, where `x` is a `let` name, is the address of the local's cell, for system calls, C functions and words that write a result: `17 5 &q &r divmod`. It works in the program, in compile-time code, in eval and in the REPL, and l2db's `print` knows it. A local whose address is not taken compiles as before. `&s` of a `str` local is an error (`&s.ptr` and `&s.len` are the addresses of its cells), and so is `&i` of a `for` loop's index. Before, `&x` in the scope of a local `x` was the address of the word `x`.
- `warning-local-address`: the address of a local is still on the stack where its block ends. It goes with the kind warnings (`-W no-kinds`). `&p` where the struct in `p` is asked is a kind warning.
- `l2 doctor [--json]` checks an installation and says what is wrong and how to mend it: missing or mixed parts, an older `l2` that comes first in `PATH`, `L2_...` variables and what they change, programs of the system, whether small programs compile and run, what the kernel allows, caches, and what the tools left behind. It only looks.
- Fixed: when the build cache had an assembly that was not written to its end (a full disk, a crash), each build used it, and the program crashed or did not link. Now its size is checked, and the source is compiled again.
- Fixed: l2db waited for ever when a SIGCONT came to a program it records (`timeout` sends one with its SIGTERM), and a recorded program with a timer faster than the debugger never got on. A second signal that came while a copy was made is no longer lost.
- l2db ends with SIGTERM and SIGHUP in every wait, and the program it started and its copies end with it; a program attached to goes on without the breakpoints, also when it cannot stop. A SIGINT sent to l2db alone stops the program that runs, as Ctrl-C does.
- `--check` (and `l2 check`) checks a file without `main` as a library, all its words, and says so in one line; it stopped with "missing 'main' definition". A `main` written wrongly (`Main`, `mian`) is named, in the error of the other modes too.
- Warnings are told in every file of a program, imported ones too, but no longer in the installed `stdlib/` and `libs/`, unless the program is itself below that install. A directory of your own called `stdlib` counts as yours for the lints.
- `match` in a word of the program tests its value also when compile-time code runs the word (it tested the input's tokens there, and took the `[_]` clause without a word); a match on a variant works there too. `ct-control-depth` and `ct-control-peek` count the compiler's own blocks in compile-time code as in a program's words.
- `l2 find` tries what it found with other values too: words that do not agree on them are shown in groups, each with an example of what only it does, and the line to type for one more example. What is probably an accident comes last and says why; a word whose result depends on addresses or on the room of a list is left out (`[1 2 3] -> 6` gave `da_cap`).
- Fixed: `l2 find` said nothing when it could not run the compiler.
- String and character literals have the escapes `\xHH` (any byte), `\u{H...}` (a character by its code point), `\a`, `\b`, `\f` and `\v`; the error for another one lists them. The patterns of `regex_words.sl`, `peg.sl` and `format.sl` read them too, `str_unescape` has `\u{H...}`, and `vals_quote` writes any text as one literal.
- Messages say what to write where a word of Forth or C is unknown here: `=` (`==`), `<>`, `&&`, `||`, `>>`, `<<`, `&`, `|`, `^`, `~`, `0=`, `1+`, `mod`, `return`, `.`, `emit`, `type`, `." text"`, `: NAME ... ;`, `variable`, `5 constant five`, `begin ... while ... repeat`, `do ... loop`. `then` for `end` is told at the `then`, not at the end of the file. A program's own words of these names are called as before.
- `3 for i ... end` without `in`: "the `for` at 2:13 has no counter: write `for i in`". `NAME@` and `NAME!` of a local, a const or a word that has none say what to write.
- An `import` that is not found is shown where it stands, with the file whose name is nearest (`import jsn.sl`: "did you mean 'json.sl'?"). Mistyped options and commands are answered the same way by l2s, `l2`, its tools, lev and programs that use `argparse.sl`.
- The messages that know the right text carry it as a fix (`--diagnostics-format json` and `sarif`, the language server's quick fixes, `g.` in lev). `"certain":true` marks the ones that can be made without asking; the language server calls these preferred. A name and its import are one fix now, and its title says what it does ("write `puti`").
- An unknown word's message no longer repeats itself in a note, and names the definition being emitted only where the line shown does not: for code that a macro, compile-time code or another file made.
- `nearest_in` and `did_you_mean` (`str.sl`): the name nearest to a mistyped one, for messages.
- `global total` and `sized_global` (`import gvars.sl`) also give `total@`, the value: the same code as `total @`, in the program, in compile-time code, in eval and in the REPL. A word `total@` of your own is the one that is called. It is made only when it is used, so a global costs no more to compile.
- The language server and lev know a global's `total@`, `total!` and `total+!`: hover, definition, references and completion, and renaming the global renames them (it left them as they were).
- `l2 mux`: several terminals in one, with the keys and commands of tmux: panes, windows, layouts, zoom, a status line, a history for each pane that is searched and copied from with vi's or Emacs's keys or the mouse, also into the terminal's clipboard. The configuration is `~/.config/l2/mux.sl`, a program in L2: options, keys and mouse actions with quotations, commands for `:` and the shell, events, clocks, parts of the status line, sessions and panes read and made (`libs/mux_api.sl`, examples in `examples/mux`). Each file is a process of its own, so a script that crashes or hangs takes no shell along; one that fails gives way to the version before. A tmux.conf is read with `"~/.tmux.conf" source-tmux`. A session and a window can have options of their own. A server keeps the shells when the terminal is closed (`l2 mux attach`); several terminals can show one session. See "Several terminals in one" in `docs/tools.md` and the tutorial `docs/tutorials/mux.md`.
- lev: scripts have `every` (a quotation again and again) and `run-out` (a shell command's output and exit code for a quotation, without waiting), under the names they have in `l2 mux`. Both go with the script.
- `ev_events` (`evloop.sl`): what a descriptor's watcher waits for, changed.
- `libs/vt.sl`, the terminal emulation under lev's `:term`, is written anew and does what programs expect of an xterm: 24-bit colours, all kinds of underline, combining marks and joined emoji, links (OSC 8), the clipboard (OSC 52), tab stops, origin mode, `CSI b`, the mouse in all its encodings, focus events, cursor shapes, synchronized output, colour and mode queries. `vt_resize` wraps long lines again at the new width, `vt_history_limit` keeps a history with its colours, and screens can share a pool of styles (`vt_new_in`). What a program sends has limits everywhere, and no answer has text of the program's in it. It reads about 180 MB of text a second.
- lev: `:term` shows crossed-out text, wavy and double underlines, and wraps long lines again when the window's width changes.
- Removed: the compile-time word `i`, which gave the index of the innermost `for`. To port: write `N for i in ... end` where the loop was `N for ... i ... end`; it is the same in the program and in compile-time code, and an outer loop's name is seen in the inner one.
- `tools/try_packages.sh` installs, uses, upgrades and removes the Debian and the Arch package with `apt-get` and `pacman`, in roots that are thrown away.
- Fixed: an installed `lev` had the path of the directory it was built in, and an install took Python's `__pycache__` along.
- Fixed: the Arch package had no static library (makepkg takes `.a` files out), so programs with `eval.sl` could not be linked.
- Fixed: `l2s --script` and `--ct-run-main` could not link a program that uses `eval.sl` (`undefined reference to l2s_eval`).
- `sqlite.sl` and `sqlite_write.sl` are faster, and take no more of the processor's time than SQLite's own library (`build/bench_sqlite` measures both): scans and lookups 1.2 to 3 times, changes and new indexes 1.1 to 2.6 times. A row in a transaction of its own still waits for the disk once more than SQLite's; `sq_full_sync` leaves that wait out, and then a power cut can undo the last commit, as with SQLite's default.
- `l2 dbview`: queries over a million rows are up to 14 times faster (`count(*)`, `DISTINCT`, `ORDER BY`, `LIKE`, joins, sums). An index is used that has the order or all the columns asked for, that has the groups of a `GROUP BY` one after the other, or that has the few rows between two ends (`a > 5`, `a BETWEEN 1 AND 9`), also of a table that is joined. Joins take about as long as in `sqlite3` or less: each key is looked for from the place of the last one, and the tables are taken in the order that needs the fewest pages.
- `sqlite_write.sl`: tables with `AUTOINCREMENT` can be made and take new rows; `sqlite_sequence` is kept as SQLite does. `sq_refusal` says why a table is not written to (`has triggers`), or gives `""`.
- Fixed: `sqlite_write.sl` gave an index that names the `INTEGER PRIMARY KEY` a NULL for a rowid that the library had chosen. `REINDEX` in sqlite3 repairs such an index.
- Fixed: `sqlite.sl` could not read or write a table with `REFERENCES ... ON DELETE NO ACTION` or `ON UPDATE NO ACTION` ("the statement is not understood").
- Fixed: `sqlite.sl` printed some reals with another last digit than sqlite3 (137.25 / 62).
- `sqlite.sl`: `sq_start` gives the first bytes of a value without reading the rest of it, `sq_skip` goes many rows on at once; a row's long values are read only as far as they are asked for.
- `ct-lang-set-token-hook-words`: a language pack's token hook can name the tokens it waits for, and is not run for the others. `enum.sl` does: every program with an enum, a variant or a library that has one compiles faster, `l2db` by 13 %, an import of `sqlite.sl` by 12 %.
- `sqlite_write.sl`: writes SQLite database files without SQLite: `sq_create`, `sq_define` (`CREATE TABLE`, `CREATE INDEX`), `db "users" sq-insert name:str age:int in "Ann" 30 end`, `sq-update`, `sq_delete`, and `db sq-transaction ... end`, whose changes are in the file together or not at all, also after a crash. sqlite3 can use the file at the same time. Tables with triggers or `CHECK` are refused, not written wrongly; `REFERENCES` are checked after `1 db.foreign_keys!`, as in SQLite after `PRAGMA foreign_keys=ON`, but `ON DELETE CASCADE` and its like are refused then, not done. An index for rows that are there is sorted before it is written. See [Writing](docs/reference/stdlib.md#writing-sqlitewritesl) and the new tutorial [A database file](docs/tutorials/database.md).
- `sqlite.sl`: reads SQLite database files without SQLite: tables in order, a row by its rowid, rows by an index, in all page sizes and encodings, with WAL files and SQLite's locks. `db "users" sq_rows sq-each name:str age:int in ... end` runs its body for each row. A damaged file gives an error that says where. See [SQLite files](docs/reference/stdlib.md#sqlite-files-sqlitesqlitesl) and `examples/dbview.sl`.
- `err_copy` (`except.sl`): an error record with a copy of its text.
- `peg.sl`: `~"select"` in a token is the text in either case (ASCII), for languages such as SQL.
- Fixed: `peg.sl`: a value with a name in a group (`("as" n:name)?`) was also given to the action after the group, on the stack; an unknown escape in a class (`\f`) was taken for the letter and is an error now.
- `realpath` (fs.sl) of a path that does not exist gives address 0 and length 0, with nothing to free (it was an empty string of its own, which callers lost).
- `-W memory` warns about memory that is used after it was freed, freed twice, freed on one way through a word but not on another, or lost in each round of a loop (also in `main`, unless the loop has fewer than 16 rounds), and about a word's own buffer (`int>str`'s result) or a string literal that is freed; `-W memory=all` also about what is never freed at all, and it says at the end how many words it could not follow (which and why with `-v`). Both are off by default. See "Memory" in docs/reference/compilation.md.
- Effect comments can say who frees a value: `own` in front of a result's name (the caller has to) or an input's (the caller gives it away), `tmp` for a result that a later call overwrites. See "Who frees it" in docs/reference/definitions.md.
- The build cache keeps programs that warn, and `--check`: the warnings are shown again, the same text in the same order. Before, one
  warning made every compile a full one.
- An edited program is compiled without reading again what comes before the edit: l2s goes on from an image of its memory there or
  after the program's first imports, kept in the build cache. This holds for an edit in an imported file too: lev, after an edit in
  one of its own files, takes 950 ms of processor time instead of 1180. A program of 366 lines with `process.sl`, `json.sl` and `libs/tui.sl` takes 26 ms of processor time
  instead of 69, `l2db` 231 instead of 313. `L2_PREFIX_IMAGE=off` does without, `L2_PREFIX_IMAGE=check` compares with a compile from
  nothing, `L2_PREFIX_IMAGE=why` (and `-v 1`) tells why an image is used or not. See "The cache" in docs/compiler.md.
- Fixed: with `async_uring.sl`, `--debug` or `--check-rstack`, a read given up just as its bytes came lost them; `--check-threads` reported the rings of two threads as a race.
- `async.sl`, `taskgroup.sl`: a task that starts, ends, is cancelled or has a time limit costs about the same however many others wait. With 5000 idle connections `examples/http_server_async.sl` takes 0.1 ms of processor time for a request on a new connection, 3 ms before.
- `ev_sched_run` (`evloop.sl`) costs what `sched_run` does, a third to a half of before, and goes over to `epoll` as it does. A task may wait for a descriptor that the loop watches too.
- The servers in `examples/` let 4096 clients wait to be accepted (`tcp_listen`'s backlog; 16 to 128 before). When more came at once than fit, the rest were kept waiting for a second.
- Fixed: with `--check-memory`, a program could crash when a task ended from outside freed memory in its outermost word.
- `async.sl`: `sched_run` goes over from `poll` to `epoll` by itself when many tasks wait and few are ready at a time. A server with 5000 connections of which 50 are busy takes a quarter of the processor time for a request. Nothing changes for few descriptors.
- Fixed: a test that hung stayed for ever when the runner was killed (`test.sl`).
- Fixed: a program did not assemble at `-O3` when compile-time code cloned or renamed an `:asm` word of the library (`symbol ... not defined`).
- `import async_uring.sl`: the tasks of `async.sl` run on the kernel's io_uring. Their words stay the same; a server with 100 connections takes a third less processor time for a request, one with 5000 of which few are busy an eighth. Where the kernel forbids it they run as before.
- Files that do not hold up the other tasks, with it: `async_file_read`, `async_file_write`, `async_open`, `async_read_at`, `async_write_at`, `async_fsync`, `async_stat`.
- `uring.sl`: io_uring's queues, for other operations. `async_connect` (`async.sl`): a socket connected without holding up the other tasks.
- `sock_close` (`net.sl`) goes through `close`.
- Fixed: `ct-definition-rename-by-name` and `ct-definition-clone-by-name` of a word of the standard library in `eval`: the new name was unknown ("the code cannot be assembled").
- `ct-parser-inject-end` for compile-time code: tokens put at the end of the program, as `q( )` does with its words.
- `regex NAME "PATTERN"` (`import regex_words.sl`): a regular expression that is known when the program is compiled becomes words with code of its own: `NAME.matches?`, `.search`, `.next`, `.count`, `.find_all`, `.split`, `.replace`. The groups are the fields of a struct (`m.year@` for `(?P<year>...)`). A wrong pattern is an error at its place in the string. The matches are `regex.sl`'s, found about 2 to 60 times faster.
- `regex.sl`: a pattern with a look-around that has no choice and no group in it, as `(?=a)`, no longer gives up on a long text; `\d`, `\w` and `\s` compile faster.
- A program or shared library built with `--debug` has a build id (`NT_GNU_BUILD_ID`), computed from its contents, so that gdb, `coredumpctl` and `l2 db --core` know whether a core file is its own. Programs without `--debug` are as they were.
- `elf_build_id` in `libs/elf.sl`.
- Fixed: `--debug --pie` programs that call C functions could not be linked ("relocation R_X86_64_32 against .debug_frame"): an object without strings in `.rodata` got a copy of `.debug_frame` there, `--debug` programs that are no PIE too.
- `l2 find '3 4 -> 7'`: the words that do what an example says, of the library and of your program: `'"hello" -> "HELLO"'`, `'[3 1 2] -> [1 2 3]'`; short programs when no word does it (`3 4 -> 14` is `+ 2 *`); several examples with `;` between them. Words that touch files, processes or anything else outside are not tried, and the tries run where the kernel lets them do nothing. Also `:find` in the REPL, and in `l2 docs`. See `docs/reference/find.md`.
- The REPL: a line of comment belongs to the definition typed after it, so `:doc` and `:effect` show it.
- The stack effect check sees a loop whose body takes or leaves cells (`n for let x in ... end`, where `for` pushes nothing): it says at the loop how many cells a round takes or leaves. It was silent about the whole word before. The rounds of a `for` after a literal are counted, so `3 for i in i end` leaves three cells. A word that takes or leaves as many cells as a count says has `...` in its comment, and nothing is told.
- Fixed, found by it: the fix of a missing import was put after the first import, not the last; lev's Ctrl-W r left cells on the stack; `skip-test`, `abort-test` and `fail-test` are `noreturn` for the checks.
- A word whose code does not do what its comment says is told of once: its callers are checked with the comment, and are not told of too.
- Code given to a word is checked against what the word calls it with. The comment says it, after the name of the input:
  `# Sorts by cmp [*, a | b] -> [* | order:int]`, or behind a struct's field: `field cells Quot*  # [*, row:int | col:int] -> [* | n:int]`.
  `xs n q( drop drop ) sort_by` warns that the quotation leaves no cell where one is asked, and `&WORD` is checked with its kinds. The
  words of the library say it. See "Code given to a word" in docs/reference/kinds.md.
- `hook.sl`: `is` is checked in the same way, also for a handler without a comment. A handler with another number of cells is a warning
  (`warning-stack-effect`, an error under `--check`) in place of the error `hook-effect`, and `hook-kinds` is `warning-kinds`.
- A warning about a word's cells or kinds says when a store in it sets a local that hides a word: "line 3: `c!` sets the local `c` here".
- Fixed, found by it: five timers of lev left a cell on the stack each time they ran.
- Fixed: `-O3 --check-rstack` unrolled a loop whose body calls a word that reads the loop's counter with `r@`: the word read 0.
- `test.sl`: a failed check on a line with a macro shows the line as it is written, not what the macro made too.
- Fixed: `import core.sl as c` did not compile since `fail-ret`.
- New `ring.sl`: the last N cells of a series, for charts and averages. New `strs.sl`: a string list that owns its strings, so that
  one word frees them all. New `scan.sl`: words, numbers and lines taken from the front of a text. New `users.sl`: the names of users
  and groups by number. `fs.sl`: `strbuf_read_fd` reads a descriptor to its end into a buffer that is there.
- `http.sl`: `http_read_next` (and `http_read_next_async`) reads the next request of a connection, also one the client sent before
  the last was answered: `http_read` begins anew and drops it. `http_async.sl`: `http_read_body_async`.
- Fixed: an eval of a text that ends in `q( ... )` left no quotation (lev's `:l2` then missed a script's fault).
- An address that is certainly 0 is told where a word reads or writes there (`0 @`, `0 let p:Point in p.x@ end`, `memcpy`): `warning-address-zero`.
  `7 0 /` is told too: `warning-divide-by-zero`. `0 as ptr` and `0 as int` are not checked, for where it is meant.
- `0 total !` says that address and value are swapped, and what to write: `total 0 !` or `0 total!`. The same for `c!`, `+!` and the like.
- `"text" puti` says that the word takes a number and the text's address stays on the stack; `"a" "b" ==` says to use `streq`.
- A `main` that takes a cell nobody has put there is told also where a `let`, a `with`, a `for` or an `if` takes it.
- A word or a quotation that should leave nothing and leaves a cell, or a loop that leaves one a round: the message says which line leaves it, where that is certain.
- `q( ... )` is the quotation also where a local is called `q` (it was the error "unknown word '('"); the language server and lev colour it so.
- `-W elif-condition` also tells an elif whose `if` stands at the very end (`elif A B if end`), so that its body is part of the condition.
- Fixed: with `scopes_builtin.sl`, an `if` in a `let` in an elif's condition was taken for the elif's own.
- Fixed: `l2 mux`: a style with an empty item (`fg=red,,bold`) was refused.
- Fixed: lev: a map for Alt and a letter (`<M-h>`) in normal or visual mode never ran.
- Fixed: `import math.sl only next_pow2` (and `as`) put the prefix before `cmp` in the library's `:asm` bodies too, because `math.sl` has a word of that name: the assembler refused it. The same for registers and `byte`, `qword`: nothing in an `:asm` body is renamed.
- `-W elif-condition` (and `--lint`): an `if` that was meant to be in an elif's condition, `elif A if B else C end if`, where the elif takes the first `if` and the last one stands after the chain. `--explain warning-elif-condition` shows how to write it.
- `ENOENT fail-ret` (`core.sl`): leaves the word with the error -ENOENT, so that a `defer on-failure` runs, and the stack check knows that no code follows. `res fail-ret` returns a negative result.
- `l2 db --dap`: the debugger in an editor, by the Debug Adapter Protocol: VS Code (F5 in a `.sl` file, after `l2 editor vscode`), Neovim (nvim-dap), Emacs (dape, dap-mode). Breakpoints with conditions, hit counts and log points, values that open and can be changed, threads, errors, attaching, core files, and going back. See "In an editor" in `docs/tools.md`.
- `lsp_frame_find`, `lsp_frame` in `libs/lsp.sl`: the framing of messages (`Content-Length`) for other protocols that have it.
- Fixed: `rnext` in l2db, from the first line of a word, went into the call before it and not back to the caller's line.
- Fixed: compile-time code that gives a string to a library word written in L2 (`"q.txt" exists?`, `"a" "b" path_join`): the word gets the address and the length its comment names. Before, only words that began with an `:asm` word worked, others stopped with `ct-stack-underflow`. The stack check no longer warns about such calls in a compile-only word.
- `l2 dbview FILE`: a SQLite database file in the terminal: tables, views and indexes, the rows of a table with a million of them at once, a row as a card, search, only the rows with a value (by an index when there is one), sorting, foreign keys followed, values copied. It shows what other programs write to the file. See [A SQLite file](docs/tools.md#a-sqlite-file-l2-dbview).
- `l2 dbview` answers queries: `3` has a line for a `SELECT` with Tab for names and the queries before, and `l2 dbview FILE --query SQL` prints the answer in columns, as `--csv` or `--json` (a table's name in place of the query prints the table). Expressions, joins, `GROUP BY` and the plain functions give SQLite's answers; what is not supported is refused. See [Queries](docs/tools.md#queries).
- `l2 dbview` changes rows: `e` a value, `a` a new row, `d` deletes one. `4` lists the changes with the old and the new values. `W` tries them and asks; `y` writes all of them in one transaction, or nothing when another program changed one of the rows. What foreign keys will refer to nothing is said before. `--no-history` does not keep the queries. See [Changes](docs/tools.md#changes).
- `l2 top`: what the machine does, in the terminal: processor, memory, disks, network and the processes, sorted, filtered, as a tree, with details and signals, and charts of the last minutes. `--once` prints it and `--json` gives all of it to a script. It is made of `libs/proc.sl` (reading `/proc`) and `libs/l2top.sl`.
- `libs/tui_chart.sl`: `tui_chart` draws a chart of `chart.sl` on a `tui.sl` screen, `tui_put_sgr` a text with colour sequences.
- A `const` can be the count of a struct's array field: `field cells u16 ROOM`.
- `contains_ci?` (`str.sl`), `signal_number` (`process.sl`: "TERM" or "SIGTERM" to 15) and names for all function keys, `TUI_KEY_F1` to `TUI_KEY_F12`.
- Fixed: `kill -TSTP` on a program that uses `libs/tui.sl` (lev too) stopped it with the terminal still in its hands; the terminal is given back until it goes on, and then the program draws everything anew.
- `test-async` (`import async_test.sl`): a test of a program with tasks. Its body runs in 100 orders, on a clock that stands still while a task can run and then jumps to the next timer, so an hour of waiting takes no time. A failing test shows the shortest failing run with the steps of its tasks and a seed that repeats it; a deadlock says what each task waits for. `mem_pair`, `mem_listener` and `mem_connect` stand in for the network. See [Tests of tasks](docs/reference/stdlib.md#tests-of-tasks-async_testsl).
- Fixed: `q( a b | ... )` with two captures or more leaked memory: `qfree` freed only the last of the blocks it was made of. It is one block now, and made faster.
- Fixed: `http_send_async` and `http_respond_async` leaked the answer when their task was cancelled while the client was slow.
- Fixed: `evloop.sl`: a one-shot timer or a child's watcher whose quotation threw stayed in the loop, which then never ended; `ev_run_once` called by a quotation of the loop read freed memory.
- Fixed: a word that compile-time code renamed or cloned: with `-O3` a call of the old `:asm` word ran the new word of its name, and a clone whose original was not used stopped the build ("symbol not defined").
- lev: `gc` comments lines out and back, as vim's commentary: `gcc`, `gc` with a motion or a text object, in visual mode, `:[range]comment`, with a count and `.`; the sign is the file type's, `:set cms=//` or a script's `comment-sign` changes it.
- lev: `g.` makes the fix that the message on the line knows (the compiler's, or the language server's quick fixes), with a list when there are several; the message says when there is one. `:fix` does the same, and checks a changed text first. `:fixall` makes all the certain ones in the file, as one change for `u`.
- `libs/text.sl`: `tb_undo_join` makes the last two changes one for undo.
- lev: `:set list` shows tabs, spaces at a line's end and no-break spaces, `:set listchars=` with which signs (vim's parts). `:set` takes `\ ` as a space in a value.
- lev: `/` in the help searches all of it, with a list as you type: any words in any order, their beginnings, words for the same thing (`copy` finds yank), keys as people write them (`ctrl-w`, `^W`, `shift f7`), typing mistakes. Enter goes to the line, `n` and `N` go on across the pages, Ctrl-O comes back to the list. `:help SOME WORDS` opens the same list in place of the error "no help for"; `?` searches the page alone. Scripts add words with `help-same`. Several help texts say more (`:grep`, `gr`, `G`, `:mksession`, ...), and a long command's description is no longer squeezed at the right edge.
- lev: the help's search knows what people call things: each key, command, option and page has the words other editors and beginners use for it (`command palette`, `format document`, `go to file`, `turn off line numbers`, `hover`), the usual keys and commands come first, what lev shows beside a program's text (`12.0%  39 ms`) comes last, and where only a word like `show` is left of a question it says that nothing has the rest.
- `libs/search.sl`: the index under it, for any program's help: names, headings and texts, ranked, with what matched to highlight; `search_also` adds what else people call an entry. See `docs/reference/stdlib.md`.
- `l2 db --core FILE [PROGRAM]`: a program that crashed, from its core file: the signal and the address, the place, the stacks, locals, memory and all threads; `run` starts it anew with the arguments it had. `gcore [FILE]` in l2db writes a core file of a stopped program. See `docs/tools.md`.
- `l2db`: `x` says that an address cannot be read; it showed 0.
- `l2 trace WORD... [-- FILE [ARGS]]`: every call of a word while the program runs, with its inputs and results by the names and kinds of its effect comment, calls inside others indented, throws, and the time each took. `--if EXPR`, `--failed`, `--first N`, `--summary`, and `--attach PID` for a program that runs. The plugin `-p trace=WORD,...` keeps the words out of line. See `docs/tools.md`.
- `l2db` and `l2 trace` show an address with its length beside it (`name len`, `buf n`, `path path_len`) as the text that is there; `l2 trace WORD... FILE.sl` needs no `--` before a FILE at the end.
- Fixed: at `-O3` a word that compile-time code took `inline` from (`"inline" 0 ct-def-set-flag`) was still put in place of its calls.
- `build/bench_runtime` does not judge a program that runs less than 5 ms with both compilers (`--min-ms N`); it says so. The benchmarks `calls` and `loop_sum`, which had become constants, are `word_calls` and `counted_loop` now and do work the optimizer cannot remove.
- `match`: ranges of characters, `['0'..'9'] => ...`, in the program and in compile-time code. A range with a name at an end has a message of its own, at the range. The check that a match on an enum has all members counts numbers, characters and ranges.
- Fixed: a build script (`build.sl`) that was stopped or ended before `compilation-free` left `l2build-*` and `l2build-time-*` in the directory for temporary files. Source text, the file importing several sources and the time report are files in memory now; messages name them `/proc/PID/fd/N`.
- `defer on-failure ... end` (`import on_failure.sl`): cleaning up only when the scope fails, by a throw, a `?fail` or a `?ret` of a negative value, in one order with the other defers. A plain `ret` is no failure: return an error with `ENOENT fail-ret`. See `examples/on_failure.sl`.
- `ct-scope-exit`: an immediate word in a defer's body is told which way out of the scope the body is compiled for: `"end"`, `"ret"`, `"?ret"`, `"break"`, `"continue"`, `"throw"`.
- `libs/tui_table.sl`: a table for `libs/tui.sl`'s programs: columns with titles, widths that are fixed, fitted or what is left, sorted by a click on a title (numbers as numbers), filtered, scrolled both ways; the selection stays on its row when the rows change. The program gives a cell's text when it is drawn, so 100,000 rows cost nothing until they are shown, and rows can be read a part at a time. See `docs/reference/stdlib.md`.
- Fixed: `tui_text` read a byte before its buffer when the screen's first row was empty.
- The build cache keeps programs with a `compile-time NAME` at the top level (`lev`, `l2db`, l2s itself and every program that imports
  a library with one): built again unchanged, `lev` takes 40 ms instead of 1.3 s. What compile-time code reads of the outside is
  looked for more strictly: a file, a directory, the clock, random numbers, a process, a socket, a file mapped to memory, an event's
  time or the processor's own counters make the program be compiled again each time, and so does `ct-file-write`.
- Fixed: a source changed while the compile that read it ran was taken for the one compiled by the build cache.
- `l2 fuzz` and `law` show the plain NaN (`0x7ff8000000000000`) when any NaN makes a word fail, not the one they happened to find.
- `build/bench_compile`, `tools/perf_gate.sh compile` and the speed history compile fixed copies in
  `tools/bench/compile` in place of programs of `examples/`, which change; `--ab` gives a base without
  the copies this tree's, so that both compilers get the same files.
- Fixed: `--events-stream` kept every event in memory, so a program with millions of compile-time calls stopped with "its table 'ct-heap' is full". An event no handler took is free again once it is written.
- Fixed: `--check-threads` reported races that are none: now and then when several threads used `salloc`, `srealloc` or `slab_realloc` (the allocator's own tables), a `slab_allocator`, or memory mapped with `syscall.mmap` or `syscall.mremap` where another thread's had been.
- A library that is imported and not used adds nothing to the program, its data neither: the globals and tables of an imported file none of whose data is used, the cells of `q( ... )` in dropped words, and the `{ }` lists and floats of dropped code are left out when nothing names them. A program that does not use a library's callback starts as one without. (`tls.sl` still links OpenSSL.) See `ct-output-append-data` in `docs/reference/compile_time_api.md`.
- Fixed: `getenv`, `envp` and starting a command in compile-time code read address 0; they have l2s's environment, and the build cache compiles again when a variable `getenv` was asked for changed. There are no arguments: `argv` and `argv@` are errors (`ct-runtime-only-target`).
- `cells>string`: compile-time code makes a string of an address and a length.
- Compiling is faster at every level with the same code made: lev in 29 % less time, l2s in 18 %, a small program in 2 to 6 %. `ct-macro-metadata` reads one value of a macro's metadata without copying the rest (ct_store.sl uses it).
- The REPL: `:save FILE` writes the session to a file, `:open FILE` or `l2 repl FILE` goes on with it exactly: definitions, imports, kinds, the stack and all memory. Only the same build of l2s opens it.
- The REPL: `:build FILE [WORD]` makes a program that starts at the word with the session's values as they are.
- Fixed: the REPL: `getenv`, `envp` and `argc` read address 0; now they give l2s's environment and the arguments after `--`.
- Fixed: the REPL and eval: a line starting with a macro that emits code (`syscall.getpid`) stopped with "its table 'pool' is full".
- Fixed: the REPL: an `:asm` definition typed at the prompt was taken for the `:asm` command.
- lev's results as you type and `l2 learn` count the CPU time of a program, not the time on the clock: a right solution on a slow or busy machine is not stopped any more. Compiling has a limit of its own, a test's `@timeout` counts, a run that waits is told from one that works, one that prints without an end is stopped also when `l2 learn` or lev was started by a Python script (which ignores SIGXFSZ), and after a second the line says `still compiling ...` or `still running ...`.
- Fixed: with a limit for files (`ulimit -f`) `l2s` ended with SIGXFSZ on kernels before Linux 6.7, and an exercise that compiles did so in `l2 learn`.
- `test.sl`: `--cpu-time`, the time limits count the CPU time a test uses. `process.sl`: `process_cpu_ns`, `process_waits?` (it waits, with all its threads and children) and `process_late` (it has had its time, on a machine as busy as it may be).
- Fixed: `"text" assert-stderr ( 3 assert-exits ( CODE ) )` failed: what the code wrote was lost to the check around it (`test.sl`; also for `assert-raises`, `assert-signal`, and in `assert-stdout`, `capture-stdout` and `capture-stderr`).
- A program of an exercise runs in a directory of its own, in `l2 learn` and in lev's lessons: a file it writes is gone with it.
- Fixed: on a busy machine lev's results as you type could leave out that a program is still compiling or running.
- Fixed: `l2 learn` and lev's `:learn` said path and reason in the wrong order when a file could not be written.
- `peg.sl`: `grammar Calc ... end` makes a parser from a grammar in the source: ordered choice, repetition, looks ahead, captures without copies, actions in L2, operators with precedence, values or a tree, errors such as `line 1:10: expected '-' or a number, got the end of the text`. Left recursion and ways that are never taken are errors of the compiler. See `docs/reference/stdlib.md` and `examples/grammars.sl`.
- `errors.sl`: `exit_if_error`, from `import_data.sl`; `str@` and `str!`, a string kept in memory, in `strbuf.sl`.
- The REPL waits for the `end` of a library's blocks (`grammar`, `format`, `foreach`).
- `import_data.sl`: `import-json "config.json" as Config` (and `import-csv`, `import-ini`) makes struct types from a data file while compiling, and `Config.load`, `Config.parse`, `Config.save`, `Config.text`: files read into them, with errors that name the field, the line and what was expected, and written back. `with` corrects what the sample cannot say, `show` prints the structs, `data-words` makes the words for structs written by hand. See `docs/reference/stdlib.md`.
- Fixed: a modifier after a word that a library's compile-time code emits (`` `word $(n) ... end immediate` emit ``) was refused in a program that imports it.
- Fixed: a library that defines names (`stack`, `hook`) could not be used through `import ... as ALIAS` in a file that is itself imported as something: the names `ALIAS.stack` defines were not known.
- Fixed: `--ct-profile` ended with a memory fault when only compile-time code used a struct's fields.
- `l2 learn` builds programs too: a project is one of the examples in small steps, each with tests, hints and a solution, and each goes on with what one wrote in the step before (`:learn take`, `--take`: with the page's program). There are 14, from `l2 learn wordfreq` to a web server; the examples they build are written anew where they were in an old style, and take odd input better.
- `l2 learn`: the 24 tutorials as lessons with 135 exercises, in lev, with the tests' results as you type, hints, solutions, what went wrong in plain words, and what is done kept; `l2 learn --plain` does the same with any other editor. Page and lesson are one file: an exercise is a "Try it" section of the tutorial.
- lev: `:learn` lists and opens the lessons; `gh` a hint, `]e` and `[e` the next exercise and the one before.
- lev: `:live` on a `test-each` shows the first row that failed, and a failed test only what was expected and what came.
- Fixed: once a program had an `enum` or `bits`, each `const` without a kind lost what a literal may be: `x F_INF ==` on a float was a warning, also inside float.sl.
- `l2 COMMAND --help`, `-h` and `l2 help COMMAND` print the help of every command, also without a project (`l2 new --help` made a directory `--help`), and `l2 help options` the compiler's options. An option a command has not is an error that names the command.
- `l2db`: `help` lists the commands in groups: running, looking, going back.
- `l2 fuzz --same` and the laws compare what is left in the globals too, with the memory they lead to; each run starts from the same state. A global that changes by itself (the time) is left out, and named. `l2 extract` says so too.
- `l2db` goes back: `record` (or `record at WORD|FILE:LINE`), and then `rstep`, `rnext`, `rfinish`, `rcontinue` and `goto N` to where the program was, with the memory, the stacks and the locals of then; `last-write EXPR` goes to the line that last wrote a local, a global, a field or an address. After a crash as well. One thread, 512 MB at most (`record limit MB`). See docs/tools.md.
- lev: the same with Shift-F7 (record), F7, Ctrl-F10 to Ctrl-F12 and Shift-F8 (who wrote the name under the cursor); the line is marked `◀` in the past.
- Fixed: format.sl: `T.fields` of a fixed format that ends in a short array read up to 15 bytes past the input; a length like `( n 4 * )` whose product is over 64 bits was taken for the small number it wraps to; one divided by a 0 of the input ended the program. All are errors of the input now, also with `--check-overflow`.
- law.sl: rewrite rules that test themselves. `law $x 0 + => $x`: the compiler puts the right side in place of the left one in the program's own words, and `l2 test` and `l2 fuzz --laws` run both sides with the same random inputs. A law nothing can test is told and not used (`trusted-law` is), one that never ends is told and switched off. `-p law=show`, `-p law=cost`, `-p law=off`. See docs/reference/laws.md.
- str_laws.sl: 21 laws for the words of texts (`strcmp 0 ==` is `streq`, `split strlist_len` makes no list), opt-in: `import str_laws.sl` or `-p ./stdlib/str_laws.sl`.
- Fixed: `c@` and `c!` had no effect comment under `--check-memory=full`.
- lev: `:hex FILE` shows a binary file of any size, `:hex FILE FORMAT` with the fields of a format described with format.sl in colours, listed beside with their values.
- lev: a view (the help, the quickfix list, a directory, `:expand`, the debugger's panel, a terminal, ...) is never a file's buffer: `:w FILE` writes a copy of its text and refuses a file that is open, also with `!`; `:hex` refuses every `:w`.
- Fixed: lev's `:w! OTHER` took a file's permissions away (0600 after it); a new file by `:w OTHER` had 0600 too.
- Fixed: `compile-only`, `immediate`, `runtime-only` and `noinline` after an `:asm` definition changed the word before it instead (or were an error when a `compile-time` line stood before).
- format.sl: binary formats described once, in a block that reads like a struct: byte order, bit fields, magic values, lengths and counts from other fields, optional parts, variants by a tag, offsets, check sums. From it come `T.parse` (every length checked, no copies), `T.write` (lengths, offsets and sums filled in), the field words, `T.show` and errors that name the field and its place. A fixed format costs what a struct does.
- `libs/formats.sl`: ELF files, PNG, gzip's header, ZIP and DNS messages described with format.sl.
- Fixed: `-O3` programs that store an `f32` made each 0 with `mov` instead of `xor`: a flag of the compiler shared its place with a table's length.
- Reading a clock (`monotonic_ns`, `realtime`, `time`, `elapsed_ms`, ...) takes some 45 ns, not a system call's 1600 to 2400 (measured here): the kernel's vDSO is used, where there is one. `clock_read` reads any clock. `l2 prof` calls code outside the program (a C library's, the vDSO's) `[outside]`.
- `l2 extract --repeated FILE`: the code that is in a file several times, and number N of it made a word NAME: the diff, written with `--write`. The words it touches are compared with what they were: the same code with the new word inlined, else no difference found by `l2 fuzz --same`, else why it was not checked. `l2 extract FILE LINES NAME` does it for any code, `l2 extract --check OLD NEW` compares two texts of a file.
- lev: `:repeated` lists that code, `gR` its places, `gX` makes it a word everywhere in the file, and the words are compared in the background (`:same` tells more, also after `:extract`).
- `l2 lsp -W NAME` turns a lint on; a diagnostic's other places are its `relatedInformation`, and repeated code has a quick fix that makes it a word.
- Fixed: a private `callback` (`callback void __on_exit(int sig)`) in a file whose name begins with a dot or a digit (an editor's or a tool's copy, `.part.sl`) was refused with "callback expects a C signature".
- Fixed: `str>float`, `dec_to_float` and float literals read 20 digits that are a multiple of 2^64 (`18446744073709551616`) as 0.
- Fixed: chart.sl wrote numbers above 10^15 with all their digits (300 for a double), which made rows wider than the chart; they have an exponent now. A line chart of numbers far outside its axis took seconds.
- Fixed: with modifiers_builtin.sl a new body given at the input's end (`ct-def-set-body`, a law) was the error "'priority' must be followed by a definition".
- Fixed: `S.open` of relptr.sl says "Is a directory" for one, and `print_any` of a value of no type (`"Nope" type_find`) prints that instead of a memory fault.
- format.sl: a number that does not fit in its field (`field k u8 = 256`) and a value a `match` has twice are errors.
- taskgroup.sl: a task that takes values it was not given (`5 q( puti ) task_start`) ends the program with a message; it read a 0.
- Fixed: an unknown word outside a definition, in a file with a law or a plugin that asks for `ct-def-callers`, was told as a memory fault of compile-time code.
- Fixed: `l2 stack-depth` and max-stack's messages never ended for a program where words call each other on the deepest way (any task-group).
- Fixed: a program that imports typeinfo.sl and has type info of no type did not assemble with `--no-dce`, `--artifact obj` and `--artifact shared` ("symbol `l2_type_info' not defined").
- `--leak-check` with `--profile` or `--coverage` is refused; it told their own file and memory as the program's leaks.
- Messages: `ps.len` on a Soa says to write `ps Points.len`, a variant's `case rect w int h int` that a field's kind is written `h:int`.
- Fixed: `print` in `l2 db --ct` changed the compile it looked at (its lists, its memory; it could then fail with strange errors) when compile-time code before it had mapped memory, forked or called C.
- Fixed: `./build.sh` made a tool again only when some of the files of libs/ it imports had changed (not for l2heap.sl or l2source.sl); it reads the imports now.
- Fixed: `l2prof --heap` faulted on a profile that was cut or changed.
- max_stack.sl: a limit can be a const (`max-stack BUDGET`), as the size of a `stack` can.
- Messages: `import lib.sl only Shape Shape.circle` says that `only Shape` brings its words.
- Fixed: `l2 rewrite PATTERN FILE.sl`, the replacement forgotten, replaced each place by the file's name in the whole project; it is an error now.
- `q( a b | ... )` where a is no local warns, and says how to name what a quotation takes from the stack.
- An unknown word, kind or block (`halloc`, `q(`, `format ... end`, `d:Dec`) that a file of stdlib/ defines names the import: "'halloc' is defined in hma.sl: add `import hma.sl`", also in eval and the REPL, and for a name nearly right. Editors with `l2 lsp` and lev's `:fix` add it.
- Messages: an `end` too many after a definition that has none says so: "'f' has no `end`: the `import` at line 4 is in it".
- lev: `:hex` opens a file with spaces in its name, and a search in it says that only the bytes shown are searched.
- `l2 learn`: a solution with a `main` of its own is told that its tests did not run, and why.
- `l2 db`: `rnext` from the end of a recorded program goes to the last line of main, not back to the start.
- No warnings about hidden library files when an installed l2s compiles in a checkout of L2 (28 for a small program); `./l2` run in such a directory builds its driver with its own stdlib.
- `l2 --version`; `l2 upgrade` cuts commit subjects that are long texts.
- Fixed: the compiler as a library kept a little memory for each definition with locals it compiled (about 2 KB for an eval that imports json.sl).
- decimal.sl: a 0 in place of a Dec (what `dec_parse` leaves for another text, and `dec_div` by zero) ends the program with a message, not a memory fault.
- Fixed: lev's quickfix window did not follow the entry `:cn` went to when that was below its last line.
- metrics.sl: counters, gauges and histograms with labels, counted by any thread at once without a lock (about 2 ns), percentiles within 3.2 %, `q( ... ) timed`; `metrics_text` for Prometheus, `metrics_report` for a terminal. metrics_http.sl answers a server's `/metrics`. examples/serve shows its own at `/_metrics`.
- chart.sl: charts made of text: bars, columns, lines (braille, blocks or ASCII), histograms, heat maps, and small lines of bars inside a text; round axes, units for times and bytes, colours only on a terminal. `l2 prof --time` shows with it when the busiest words ran, and on a terminal `l2 prof` and `l2 prof --heap` have a bar on each line.
- `l2 rewrite PATTERN REPLACEMENT [FILE|DIR]...`: search and replace by structure over a project: `l2 rewrite 'dup 0 ==' '0=?'`. Holes: `$x` one token, `$x:int` one of a kind, `$$body` whole nodes. It shows a diff; `--write` changes the files, `-i` asks for each place, `--check` compiles them and compares stack effects. Comments, line breaks and formatting stay. `l2 find PATTERN` only searches.
- lev: `:rewrite 'PATTERN' 'REPLACEMENT'` does the same over the project's files, with the list of all places first; one undo for each file.
- diff.sl: `diff_unified` writes the hunks of a unified diff (`diff -u`), `diff_keep_lines` cuts a text into lines with their newlines.
- Fixed: a compile-only word with a local named as a word that opens blocks (`let range in`, with arr.sl) was compiled for the program too: an error with `--no-dce`.
- Fixed: `l2 fmt` took a vertical tab or form feed for part of a token (a block opener before one did not indent), and the bytes 0x1c to 0x1f for whitespace.
- Fixed: `iso8601>unix` read up to 6 bytes past the end of a text shorter than a time.
- Fixed: `pad_left` and `pad_right` with the smallest width ended the program for lack of memory.
- Fixed: `diff_write` and `diff_text` read outside the edits with a context of 2^62 or more.
- Fixed: `path_base`, `path_dir`, `path_ext` and `path_stem` read a byte before or after an empty path.
- Fixed: `tz_from_tzif` read outside a damaged zone file whose header has a count below 0.
- `l2 fuzz FILE WORD`: finds inputs that make a word crash, leave the wrong number of cells, use memory wrongly, hang or end the program, from the kinds in its effect comment, thousands a second and led by the code they reach; the failure is made small and printed as a call, `--save` makes a test of it. `l2 fuzz --same OLD NEW FILE` finds inputs for which two words differ.
- values.sl: values of any kinds as a library: drawn, changed, built in memory whose end is guarded, made smaller while something still fails, and written as L2 source.
- test.sl: in a program built with `--check-memory` a test fails when that reports an error.
- `ct-program-point-blocks`: a plugin's points (`ct-program-point-code`) also at the start of each block of the code, so the ways through one line are told apart.
- `token-comment` also takes a token of `token-from-origin`: the comment above any definition is `NAME handle ct-def-place token-from-origin token-comment`.
- Fixed: `flags "--check-memory"` in a file did not link (`__l2_crash_word not defined`), and `=full` there did not check the accesses.
- `--check-threads`: reports data races (two threads use the same memory with nothing that orders them) and locks taken in different orders, also when the run went well, with both places, their threads and the locks held; a mutex locked twice or unlocked by another thread too. The `thread_note_` words of threads.sl tell it about locks of the program's own.
- `l2 merge`: a merge driver for git that merges L2 files by their definitions; `l2 merge --install` sets it up for a repository. Words both sides add at one place, changes to words beside each other and new entries of a long string's table no longer conflict.
- `-W repeated`: a lint for code that is there several times and could be a word (or is one): the places, the stack effect the word would have and the tokens it saves. Asked for by name, not in `-W all`.
- `ct-lint-warn`'s place may say where it ends and what other places are related (`end_line`, `end_column`, `related`): a note, and keys of `--diagnostics-format json` and `sarif`. `ct-def-repeats` finds what bodies have more than once, `ct-def-tokens-effect` the stack effect of a part of one.
- Fixed: a `const` in a plugin or lint with a dash in its name was an error, and in a file imported `as` a name a struct's field could not have the name of a word of the file.
- `l2 db --ct FILE.sl` and lev's `:debug --ct`: macros, compile-time words, event handlers and rewrites debugged like a program: breakpoints with conditions, `step`, `next`, `finish`, the stacks, locals and callers, expressions, and at each stop the line of the source the compiler is reading, a text macro's expansion and the text emitted. An error in compile-time code stops there, before it is reported.
- max_stack.sl: `word handler ... end max-stack 512` proves at compile time how many bytes of its stacks a word can take, with all it calls; `stack-need WORD` gives the sizes to `thread_spawn_sized`. `trust` vouches for what cannot be followed.
- `l2 stack-depth FILE [WORD]`: how much of each stack main, the threads' and the tasks' words can take, and what adds the most.
- `ct-program-code`: a `program.emitted` handler reads the program's assembly.
- never.sl: a promise holds or breaks the same with every option (`--check-memory=full` could not prove one that reads memory). In an eval and the REPL, `trust` and the words called may come later in the same text.
- The event `eval.checked`: an eval's text or an input of the REPL is read, and its code has not run.
- Fixed: after `import control.sl` in an eval, a word using an immediate word whose body has an `if` failed (`is compile-time only and cannot be used at runtime`).
- soa.sl: structs of arrays: `make Points Soa(Point)` keeps all x together, then all y; `ps i Points.x@` and `Points.x!` cost what the same access written by hand costs, `Points.x.column` is the column as an array, aligned for `simd.sl`.
- soa.sl: on a `let ps:Points` the fields are the name's: `i ps.x@`, `v i ps.x!`, `ps.x.column`. `ct-kind-fields` lets any library say what `name.field` is on a `let` name of its kind.
- relptr.sl: relative pointers: in a `relative struct` a field `next rel Node` is kept as a distance, so a tree or a table is saved to a file as it is (`Node.save`) and mapped and used without loading (`Node.open`); files made with other structs are refused, and `Node.open_checked` checks every pointer of a file that may be damaged.
- `f32@` (and each `f32` field) no longer waits for what the register held before: loops over `f32` take a third to a quarter of the time. `int>float` neither, where it does not go through the SSA form (which knew): a loop with two of them takes a third of the time at `-O1`.
- `--heap-profile`: the program counts what it allocates by the calls that led there, in `l2heap.out`; `l2 prof --heap` (`l2prof --heap PROGRAM`) shows for each source line the bytes and blocks, the peak and what was never freed, `--paths` the ways there, `--leaks` only what stayed. `l2 prof --heap --attach PID` shows what has grown in a program that runs since the last look.
- lev: `:heap` shows what each line allocated and did not free beside it, `:heap leaks` lists the lines with blocks never freed.
- `l2 db --attach PID`: the debugger on a program that runs: where it is, breakpoints, steps, and `detach` leaves it running unharmed; without `--debug` by its words' names. It says why when it cannot (another user's, `ptrace_scope`, not an L2 program) and when the file was built again since.
- `l2db`: programs with threads: a stop is of the whole program, `threads` lists them, `thread N` looks at one, a step moves only one. `--pie` programs can be debugged.
- lev: `:debug --attach PID` debugs a program that runs; the panel lists the threads, Shift-F5 leaves it running.
- compress.sl: `deflate`, `zlib_compress` and `gzip` compress, about as small as gzip does; the same data always gives the same bytes.
- `l2 bisect GOOD [BAD] -- COMMAND`: finds the commit that broke a command, or with `--time` and `--bench FILE.sl` the one that made it slower, in a worktree of its own; it says so when the difference is too small to tell.
- `./build.sh deb` and `./build.sh arch`: a Debian package and a PKGBUILD, made without tools of theirs. `SHARE=DIR` for `install` puts the stdlib and tools elsewhere than `PREFIX/share/l2`.
- `l2 version` of an installation inside some other git repository named that repository's commit; `l2` beside an install's `l2s` runs that one, not the one `PREFIX/bin` leads to.
- `l2 upgrade`: a newer version from the git repository the installation came from, with what is new; it is built and tried beside the old one, which is kept for `l2 upgrade --rollback`.
- `ct-program-call-lines`: for a plugin, the frame table with return addresses that tell the word and line of their calls at every `-O`.
- Fixed: a plugin that listens to events (`--coverage`) took the notes and hints from the compiler's error messages.
- lev: `gx` on a selection (or `:extract NAME`) makes it a word of its own before the one it is in, with its stack effect and the locals it needs; other places with the same code can be replaced too, and what cannot be a word says why.
- `l2 lsp`: the code action `refactor.extract` does the same in other editors (`libs/l2extract.sl`).
- Fixed: `l2 lsp`, `l2 stack` and lev: an effect's `NAME:str` is two cells, a local named `kind` compared at a line's start and a field named `struct` start no definition.
- Fixed: `l2 fmt`: a struct's field may be called `word`, `if` or as any other word that opens a block.
- typeinfo.sl: types a program can read while it runs, only those asked for: `type-info Point`, or `--type-info` for all of the program's own; `print_any` prints a value of any of them (`Point(x: 1, y: 2)`), and a struct's fields, an enum's names and a variant's cases are data (`type-of Point`, `type_find`). Without either the program is the same byte for byte. The table's format is documented for other tools (typetable.sl).
- The REPL's `:stack` and lev's `:live` write values by their kinds too: `<2> Point(x: 1, y: 2) Color.red`. `--emit-model`: `leaves`, the kinds of what each of the program's own words leaves.
- l2db and lev's debugger write values by their types, as `derive show` does: `Point(x: 1, y: 2)`, `Color.red`, `Perm.r|Perm.x`, `Shape.rect(w: 2, h: 0.5)`, a `char*` or a pointer with its length as text. `--debug` describes enums, bits and variants, so gdb prints them by name too.
- `ct-program-types` and `--emit-model`: `own?` of a type, whether it is one of the program's own files.
- Fixed: a variant's field of a struct field's type (`case box h:f64`) ended the compiler with a memory fault; it is an error that names the kind to write, and an unknown kind in an effect compile-time code gives a word is the usual warning, at the word.
- Fixed: after `import control.sl` a `for NAME in` failed (`unknown word 'in'`), also in the libraries read after it (never.sl, template.sl): a for with a name is the compiler's own, whatever replaces `for`.
- taskgroup.sl: groups of async.sl's tasks: `task-group ... end` is left when all tasks started in it have ended; when one fails the others are cancelled and its error is thrown at the `end`. `task-group-ms` has a time limit, `task_call` and `task_result` give results, `task_group_cancel` ends a group from anywhere. In `main` a group needs no scheduler.
- except.sl: any number of tasks and generators can each have a `try` open (the 257th ended the program). In each other 256 can be open, as before.
- async.sl: `task_park` and `task_wake`, for tasks that wait for each other; tasks that all do so end the program with a message. A task's `yield` takes 0.8 to 0.9 of the time without `-O3`.
- The REPL: `:mark [NAME]` remembers the session, `:forget [NAME]` goes back to it: definitions, imports, kinds, the stack and the values of globals are as they were; `:marks` lists the marks.
- The REPL: `global`, `enum`, `bits`, `variant`, `kind`, `derive` and `priority` lines are in `:show` and `:edit`'s source, and go to the program after `:attach`, as other definitions; they were left out.
- secret.sl: `secret_eq?` compares tokens and passwords in a time that does not show where they differ, `secret_wipe` clears memory and is never optimized away; `hmac_sha256` uses it.
- decimal.sl: exact decimal numbers for amounts: `dec_parse`, `dec_add`, `dec_mul`, ...; `dec_div` and `dec_round` take the number of digits and one of seven rounding modes. Up to 16 digits need no allocation.
- stack.sl: stacks of the program's own: `stack points 64` gives `>points`, `points>`, `points@`, `points.depth` and `points.clear`, `stack points:Point 64` with a kind; `--debug`, `--check-memory` and `-D L2_CHECK_STACKS` check for full and empty.
- hook.sl: words whose meaning is set while the program runs: `hook on-error` and `&log_error is on-error`; the handler's effect is checked against the hook's.
- `import ... as`, `import ... only`, `private` and `__NAME` hold for the names a library's defining words make: `stack points 64` in a file imported `as m` is `m.points`, `>m.points`, `m.points>`. A library declares them, `"stack NAME >NAME NAME>" ct-parser-register-definition-form`; hook.sl, stack.sl, enum.sl, template.sl and libs/fn.sl do. `import ... only NAME` also brings a global's `NAME!` and `NAME+!`.
- `--check-dstack` (and `--debug`) defines `__L2_CHECK_DSTACK`, for a library's checks; stack.sl's are on with it.
- `-W no-GROUP` and `-W no-CODE` turn a library's warnings off: a warning's category (`diagnostic-new`) is its group. `-W no-kinds` silences hook.sl's `hook-kinds`.
- Fixed: `q( ... )` failed in the REPL and in a word compile-time code runs (`unknown word 'quot_1_qb'`).
- Quotations have a kind, `Quot`, and words' addresses one, `WordAddr`: `&fetch task_start`, `5 qcall` and `q( fetch ) call` are kind warnings that say what to write (they crashed, with nothing said). The inputs after an effect's `...` are checked too.
- never.sl: promises about what a word calls, checked at compile time at no cost in the program: `word mix ... end no-alloc`, `never WORD`, `never syscall`; an error shows the way (`mix -> push_sample -> da_push -> ...`), and `trust NAME no-alloc` vouches for what cannot be followed (a call of an address, a C function).
- Without an `-O` the words with loops are compiled through `-O3`'s SSA form, so a program that spends its time in them runs about as fast as at `-O3` (nbody takes a tenth of the time it took, sorting a fifth); the compiler itself builds 7 % slower, a program of some hundred lines up to 40 ms. `-O2` does the same with twice as many words. `-O1` compiles as the default did.
- Fixed: `--word-table` with `-O2` or `-O3` listed the copies of words made for a word's address (`sort_by[cmp]`), and eval failed in the program.
- lev: results as you type: `gl` on a word, a test or a selected expression (or `:live EXPR`) shows its stack, its output's first line or why it fails beside it, run again after each pause in typing, in a process with a time and a memory limit.
- lev: a letter typed into a long file that git has takes 1.2 ms, not 7 (22000 lines): git's signs are found anew in the pause.
- template.sl: templates (generics) as a library: `template Stack(T) ... end` keeps definitions, `make Points Stack(Point)` compiles them for a type, with its kinds, documentation and, by `needs T.eq`, a check that the type has the words used.
- containers.sl: `Vec`, `Queue`, `Map`, `StrMap`, `Set` and `PriorityQueue` of one type, compiled to the same code as the `da_`, `dq_`, `hm_`, `smap_`, `iset_` and `pq_` words on cells.
- Compile-time words for libraries that make definitions: `ct-parser-collect-definitions`, `ct-parser-register-definition-form`, `ct-parser-inject-as`, `ct-parser-definition`, `token-comment`, `ct-definition-set-doc`, `ct-definition-doc`, `string-slice`.
- `--emit-model`: `doc` and `written` of a word compile-time code made; the language server shows that documentation and jumps to the template's word.
- `-O2`: the last call of an `inline` word used at the end of a word is a jump, as one written there.
- The effects of compile-time built-ins are looked up by a hash: a program with much compile-time code compiles faster (`import template.sl` 6.5 -> 3.4 ms).
- `l2 fmt`: `derive ... for TYPE` opens no block.
- The REPL reads `enum`, `bits`, `variant`, `struct` and `private` over several lines.
- Fixed: a struct made by compile-time code with a pointer field (`field next Node*`) could end the compiler.
- lev: `:profile` runs the L2 file (or its tests) and shows at each hot line and word its share of the time, `:coverage` the lines that did not run; the words are on the quickfix list.
- lev: git's signs and the breakpoints of a file of more than 4096 lines stay right with changes far apart (`diff_lines` finds a few changes in long texts, of any length).
- `test.sl`: a test program built with `--profile` samples its tests too, which run in processes of their own.
- `libs/l2prof.sl`, `libs/l2cov.sl`: the samples and the points for another program (`l2prof_load`, `l2prof_line_keys`, `l2cov_load`).
- lev: debugging in the text: breakpoints by F9 or a click in the margin (with a condition: Shift-F9), F5 runs the file; at a stop the line, the locals' values beside the text and a panel with the calls, the locals, watched expressions and the stacks; `:debug`, `:dbg`, `:breaks`, `:help debugging`.
- lev: `:break` sets a breakpoint of lev's own (and sends it to a `:db` window, as before).
- `l2db`: a signal that only tells something (SIGCHLD, SIGALRM, SIGWINCH ...) does not stop the program any more.
- `l2db`: `locals`, `print EXPR`, `watch EXPR`, `frame N` (a caller's locals), `until LINE`, and `break PLACE if EXPR`; an expression is L2's words on the program's stack, `b.at.x@ 3 >`.
- `l2db --control IN,OUT PROGRAM`: commands and JSON answers on two descriptors, for an editor.
- `--debug`: the locals of `with` and `let` and the index of a named `for` are in the debug information, in the callers' frames too: gdb's `info locals` and `print NAME` show them, and `print *p` the struct a `p:Point` has the address of.
- Fixed: `--debug`: the words of a struct's fields had lines of the program at random (a breakpoint at a line could stop in one); they have none now.
- simd.sl: vectors of 128 bits as values: `v2f`, `v4f`, `v2i`, `v4i` and `v16b`, with loads, arithmetic, masks, shuffles and conversions; at `-O3` they stay in xmm registers (a dot product, a blur and a Mandelbrot set take the time of the same program in C with intrinsics).
- An `:asm` word can declare an operand of a kind of two cells in an xmm register (`x:v4f:xmm1`): all 128 bits.
- A struct's field can be a kind of two cells K that has words `K@` and `K!` (`field pos v4f`).
- `-O3`: a sum in a loop, `row i + base +`, adds up what does not change in the loop before it, and an address is left with one register and the index (a 3x3 blur takes 35 % less time, the game of life and a 5-point stencil 13 %).
- `-O3`: a compare that a branch asks is done last, flags are joined in their bytes, and a compare whose result is a value reads memory itself (l2s is 0.7 % smaller, parsing takes 3 % less time).
- `-O3`: a value kept in the frame and used several times in a row is loaded once (l2s is 0.2 % smaller).
- `-O3`: each way through a loop ends with the loop's own test, not with a jump to it (decoding UTF-8 takes 28 % less time).
- `-O3`: `streq` with a literal of up to 16 bytes, and `memeq` of a known length up to 16, compare the bytes in place (a chain of `streq`s that looks up keywords takes 35 % less time).
- `-O3`: `memmove` and `memcpy` of a known length up to 32 bytes (a literal's up to 16, a small struct) are loads and stores in place of a call (moving 24-byte records about and putting short texts together takes a third of the time).
- `-O3`: a match on strings compares their last bytes 4 or 2 at a time, not one by one (looking up keywords takes 12 % less time).
- lev: typing in a large L2 file keeps only the undo history (0.16 KB a letter in a file of 5000 lines, 12 before).
- The language server (`l2 lsp`) no longer grows with each change and request (14 KB a change in a file of 5000 lines before).
- Fixed: the language server ended after some tens of outlines (documentSymbol) of a large file.
- bigint.sl: `big_mul` of two numbers over 200 digits works by halves (Karatsuba): 0.6 of the time at 1000 digits, a fourth at 10,000, a seventh at 45,000; large `big_pow`s gain as much.
- Entering and leaving a `try` takes half the time (28 -> 13 ns), a throw that is caught 0.5 to 0.7.
- A task's `yield` takes 0.55 of the time (40 -> 23 ns), a generator's `gen_yield` 0.7.
- async.sl: `sched_spawn` and `sched_spawn_arg` run a task on the stacks of a finished one when there is one (24 -> 0.15 us), and no longer look at every slot (20,000 tasks at once: quadratic before).
- `-O3`: a word of a middling size called from one place in the program, in a loop, is compiled into the loop (a loop adding records to a table takes 40 % less time).
- `-O3`: a short `if` on a number (`x 1 band if 1 + end`), not only on a compare, is a conditional move where it chooses values, so a flag that can't be guessed costs no wrong guesses (counting bits of random numbers takes 35 % less time).
- `-O3`: what a branch on an equal value sets before the code goes on is written out of the way of the other values (counting words in text takes 35 % less time).
- `-O3`: a match in a loop goes from the end of a case to the next one through its table at once, not by a jump back to the loop's top (a small bytecode interpreter takes 45 % less time).
- threads.sl: `cond_signal` and `cond_broadcast` make no system call when no thread waits, so `chan_put` and `chan_get` take 25 ns where they took 700; between threads channels are 2 to 14 times as fast. `mutex_lock` looks at a held mutex for a microsecond or two before it sleeps.
- `str_width`, `grapheme_count` and `grapheme_len` take a fifth of the time, plain ASCII text a fiftieth.
- `inflate`, `zlib_decompress` and `gunzip` take a fifth of the time or less. bigint.sl: `big_mul`, `big_add` and `big_parse` take a third of the time, `big_divmod` 0.6, large powers a fifth.
- `strbuf_append` takes 0.4 to 0.65 of the time and `strbuf_append_char` a fourth at `-O3` (about as before without it), `str_cat` a fourth, `json_emit` 0.8.
- String maps, string sets and sorted maps are faster: a growing `smap_set` takes half the time, `sset_add` and `smap_get` 0.9, `sm_get` half, `sm_set` two thirds; `smap_free` no longer reads the whole table. A small map's table comes from the heap, not from a mapping of its own.
- Regular expressions match 1.5 to 3 times as fast, and a search no longer takes exponential or quadratic time (`(a*)*b`, `[a-z]+@` on a long text without an @) unless the pattern has a look-around or a back-reference: choices that failed are noted and not taken again. A few searches that gave up now find their match.
- `csv_parse` and `diff_lines` take a fourth of the time (the diff's table also a fourth of the memory), `str_copy` and `str_cat` less.
- `str>float` takes a third of the time, and as little for a number of 17 to 19 digits (5 us -> 0.07); `f>str`, `f>str_f` and `f>str_e` of common numbers take a tenth, `f>str_short` a fourth (0.1) to a fortieth (1/3: 17 -> 0.4 us).
- Fixed: `f>str_short` of some powers of 2 had a digit too many (2^-44 is `5.684341886080802e-14`, as Python writes it).
- `pq_push` and `pq_pop` take a third of the time, `sort_by`, `da_sort_by` and `sort_records` two thirds (and runs already in order are only copied), `da_find`, `arr_find`, `arr_contains?` and `da_reverse` a tenth, `br_int` a tenth (150 -> 16 ns a number), `bw_int`, `bw_uint` and `bw_hex` an eighth, `sprintf` and the words like it a half.
- `base64_encode`, `base64_decode`, `from_hex`, `hex_decode`, `hex_encode`, `url_encode` and `url_decode` take a tenth to a fiftieth of the time (base64: 14 -> 0.3 ns a byte), `adler32` a fortieth, `crc32` a third, `hmac_sha256` a fourth, `sha256`, `sha512` and `sha1` three quarters to two thirds. A program that imports hash.sl is 1 KB smaller.
- The REPL no longer gets slower with each input or keeps a process for each: after 400 of them the next took 0.15 s, now 6 ms as at the start.
- An eval that defines a word keeps about 2.5 KB in a program with the eval library, 30 KB before.
- l2s compiles faster at its default level: large programs (lev, l2s itself) take 40 % less CPU time and 6 to 8 % less memory, a small one a quarter less. A program whose compile-time code asks for the places of tokens (`token-origin`) no longer takes time by the square of its file's length: lev's test suite compiles in 0.3 s for 6.4 before.
- `-O2` and `-O3`: a call with a word's address on top (`a n &sq each-sum`) calls a copy of the word, `each-sum[&sq]`, whose `call`s of it are calls of that word, inlined or with register arguments as any (a sum of squares and halves through `call` takes 17 ms instead of 130 at `-O3`, 65 instead of 96 at `-O2`); before, only quotations had such copies.
- `-O3`: a value's two shifts put together (`x 13 shl x 51 shr bor`) are one rotate instruction (a hash of 8-byte words takes 29 % less time); `rol` and `ror` work in registers and don't keep a word on the data stack.
- `-O3`: a loop with no call and no loop in it starts at a 32-byte boundary, so its time no longer depends on where the code before it ends (a sort, a scan of text and a match in a loop were 15 to 50 % slower at the other half of the places), and code no return is reached from (an error's message and exit) is written after a word's other code.
- Fixed: `-O3`: the call chains of `--check-memory`, the crash handler and the profiler stopped at a word whose code follows a call that does not return.
- l2s `-O3` compiles faster and in less memory: building lev or l2s itself takes 38 % less CPU time, and l2s 663 MB where it took 1110 MB.
- `-O3`: a loop's jumps are placed off 32-byte boundaries (own assembler only), where Intel's processors before the 10th generation run them slowly: loops that had one there are 8 to 20 % faster, and their time no longer changes with unrelated code before them.
- `-O3`: loads and stores of 1, 2 and 4 bytes (`i32@`, `u16!`, struct fields of those types) are optimized as cells' are (`r.b@ 1 - r.b!` is one `add dword [r], -1`), and shorter instructions are used for zeros, low-bit tests, masks and sign extensions: programs are 1.4 % smaller.
- The heap keeps its free blocks in lists by size: `halloc` and `hfree` take about 0.6 of the time (0.8 at `-O3`), and no longer more with many free blocks of other sizes (random sizes, 20,000 blocks at `-O3`: 145 -> 65 ns a pair); `hrealloc` in place two thirds. Programs with blocks of mixed sizes need up to a fourth less memory.
- Fixed: a `const` whose value is another const's name was taken for a float by the kind warnings.
- Numbers are written faster: `int>str`, `int>hex`, `uint>buf` and `strbuf_append_uint` take a sixth to a sixteenth of the time (12 ns for 5 digits), `strbuf_append_int` and `parse_int` half to a third. So do the string words: `index_of`, `contains?`, `replace`, `count_byte`, `last_index_of`, `split`, `lines`, `to_upper`, `to_lower`, `strcasecmp`, `indent`, `utf8_count`, `utf8_valid?`; `json_parse` and `json_emit` take half the time.
- Fixed: `int>str` of a negative number wrote its `-` over the last digit of the thread's last `uint>str`.
- Fixed: `getenv` and `env_lookup` could read past the end of the environment for a name of 8 bytes or more.
- The block memory words work 16 bytes at a time: `memmove` to a higher overlapping address (an insert at the start of an array) takes a tenth of the time, `memcpy` of 64 to 500 bytes half, `index_of_byte` a fourth to a twentieth (a line's end in a text), `strlen` a fourth, `memcmp` and `memeq` two thirds.
- `-O3`: a word that calls `halloc`, `alloc`, `die`, `qcall` or anything that calls them gets its arguments in registers too (98 % of l2s's words, 82 % before): l2s and lev are 6 % smaller.
- `-O3`: values of a word's frame that do not live at once share its cells (smaller frames, 2 % less code). Fixed: a cell changed in place (`p @ n + ... p !`) could read `n` after its register was taken by a value made between, in words with more values than registers.
- lev is fast in big files: in one of 80,000 lines (3 MB) it opens in 0.07 s of CPU time (1.05 before), a typed letter takes 2 ms (1,040 before) and a move of the cursor under 1 ms (31 before). A change reads only the lines around it again, colours are found for the lines shown, and lev, the language server and the other tools are built with `-O3`.
- The language server is fast in big files: in one of 80,000 lines a completion after a change takes 55 ms of CPU time (1.5 s before), a hover 1 ms (11), inlay hints 7 ms (1.4 s), the semantic tokens 0.2 s and the outline 0.02 s (over a minute before).
- Fixed: lev and the language server did not come back from a file with a struct that has a field of its own type (`struct P field x P`).
- Fixed: `--word-table` with `-O2` listed copies of words the program does not have as such, and eval failed in it.
- `--live` works in containers: its thread is made with descriptors of its
  own, where it called unshare(2) before, which Docker's default seccomp
  profile refuses.  `bench_runtime --ab` and `tools/perf_gate.sh` leave out
  a program the base's compiler cannot build.
- C functions are called by their address: `extern int (*visit)(const char *name, size_t len, void *user)` makes a word that takes the arguments and, on top, the function's address (docs/reference/c.md). The c_library tutorial needs no C file any more.
- `must-use` (and the other modifiers after a definition) after an `extern` is the extern's. It was an error, or went to the definition before it.
- Fixed: `l2 stack` and the editors' stack hints were wrong after a call of an `extern` in C form: its signature's text was taken for stack cells.
- Fixed: `&NAME` of an extern, passed on or stored, was an undefined symbol (`w_NAME`). A parameter that is a function pointer (`int (*f)(int)`) is an error that says to write `void*`.
- Fixed: an eval that failed left the files it had imported marked as imported (a later import of them defined nothing), and its structs, enum names, token hooks, rewrite rules and language packs in force, which could break every eval after it (also in the REPL). They are undone with its words.
- Fixed: a program with an unchanged source stayed "up to date" when the file a `-l` stands for changed, or another came before it (a libNAME.so made next to libNAME.a, a library in an earlier `-L`). It is linked again now.
- Fixed: `l2 stack` (and the editors' stack hints) showed `?` after a `for NAME in`, a `defer`, a `match`'s clause, a constant or a global. It follows named loops and the foreach words, defer bodies, clauses with their names and guards, `try`, and the ways of an `if`: a branch starts from the stack the `if` had, and code after a `ret` or `break` has no lines.
- Fixed: `--preview`'s transformed source left out the definitions compile-time code made in the file (a top-level immediate word's, a macro's) and those with a dash or a dot in their name.
- Fixed: `import build.sl` in a file next to or under a project's build script (or in the working directory's) took the script for the library ("redefining word main"): a file that defines `main` no longer hides a stdlib module of its name. `./build.sl` still names the script.
- Fixed: a program built with `--source-embed` whose text, or a module it imports, reads a loop's index (`for NAME in`) had none of its words in eval.
- Fixed: a space (or another character of the shell's) in `-L DIR` and in `-l`'s name broke the link: `-L "my libs"` made `libs` a file to link.
- Removed: main.c, the frozen compiler in C (`l2c`) and its library `libl2c`, with what only they used: tools/l2c_main.c, tools/sanitize_sweep.sl, `bench_runtime --l2c` and the Makefile, whose other targets were `./build.sh`'s (`make matrix MATRIX_ARGS="-j 8"` is `./build.sh matrix -- -j 8`). l2s, built from selfhost/seed/l2s, is the compiler.
- `str>float` reads a number of up to 18 digits (below 2^53, with a power of ten up to 22) with one operation on doubles in place of big integers: `12.3` took 2.7 us, a program reading 2 million such lines 6.0 s and now 0.7 s. The results are the same bits.
- A call of a `pure` word whose arguments are literals is made at compile time when the word has a `for` loop too (`36 6 power` is `2176782336`): such a word was always called.
- Fixed: the lint `unused` read an `:asm` body as L2 text, so a quote in one of its comments hid the uses after it (and `ct-file-words` missed names); `unused-import` says nothing of the import of a file with a `preserve` word.
- The documentation has a map, docs/README.md. The language reference is a folder of chapters, docs/reference/, each to be read alone; the compile-time reference is its chapter compile_time_api.md; the Q&A and the philosophy are docs/faq.md and docs/philosophy.md. `./build.sh install` installs all of docs/, `l2 docs` reads the chapters, and test_docs_links checks every link.
- test.sl: a property that fails for some integers only (the odd ones) is shrunk to its smallest input too: where halving finds no more, the values around are tried one by one (at most 2000 tries a property, as before).
- The documentation has a map, docs/README.md. The language reference is a folder of chapters, docs/reference/, each to be read alone; the compile-time reference is its chapter compile_time_api.md; the Q&A and the philosophy are docs/faq.md and docs/philosophy.md. README.md is an introduction, and what it had on options and tools is in docs/compiler.md and docs/tools.md. `./build.sh install` installs all of docs/, `l2 docs` reads the chapters, and test_docs_links checks every link.
- Fixed: an `as` right after a checkpoint (`#: [* | n:Cents]` and then `as int`) changed the kind the checkpoint saw: it warned where it held, and said nothing where it did not. The kind warnings write "a User", not "an User".
- New tutorials: docs/tutorials/kinds.md (a till: kinds, enums, bits, C handles) and docs/tutorials/structs.md (a scene: structs, variants, `derive`, one of your own).
- printf's `%v` prints a value by its kind, known to the compiler where the format is a literal: numbers, addresses and strings, a type with `derive show` as that writes it, an enum's or a bit set's value by its name. All of fmt.sl's words take it, in evals and the REPL too. The new modifier `takes-format` gives it to a word of one's own.
- Fixed: in the REPL a `match` in a word of the program, or in the input's code, read the input's tokens and not the value on the stack, so `printf` and others failed there.
- `l2s --live`: a development build whose words can be given new definitions while it runs, by its own user only (a socket of mode 0600 in `XDG_RUNTIME_DIR`; the kernel says who connected). `l2 live PID FILE` sends a file, `:attach PID` in the REPL what is typed, `:patch` in lev the definition at the cursor, with the errors in place. Another stack effect or struct layout is refused. A build without `--live` is byte for byte what it was. New stdlib/live.sl and live_client.sl.
- `l2_build_*` in libs/l2.h (libl2.so, libl2s-full.a): programs compiled from texts in memory, imports among them, their diagnostics as structs, with a timeout; the compile runs in a child process, which a crash or an endless loop in compile-time code does not leave. stdlib/l2build.sl has the same words for L2 programs.
- Fixed: an installed l2s could not link a program that uses eval.sl: its library was not looked for where `./build.sh install` puts it.
- Fixed: `l2_cli` called after an eval compiled with the session's leftovers (an internal error, or none of its own words found). It starts afresh now, and the host's SIGCHLD handler no longer hears of its child.
- New stdlib/derive.sl: `derive show eq hash json` after a struct, enum, bits type, variant or kind makes `T.show`, `T.eq`, `T.hash`, `T.json` and `T.from-json` from its fields; `derive-register` adds names of one's own.
- `ct-program-types` works while the program is read (the types so far), and a field's map tells its `kind`, `holds`, `array?` and `signed?`. New: `ct-type-last` and `ct-program-events?`.
- `ct-diagnostic-raise` reports at the Diagnostic's own origin, and `ct-diagnostic-warning` and `ct-diagnostic-note` take a Diagnostic too.
- Fixed: in the REPL, an immediate word used at a line's top level ran twice, the second time with its strings as addresses and lengths, so `enum` and others failed there.
- Fixed: a struct's field of a variant's kind was read as the record itself, not as its address.
- L2 is built by a build script of its own, build.sl: `./build.sh [-f] [-j N] [TARGET...]` (`--help`, `--list`) builds, tests and installs it: `./build.sh lev`, `./build.sh matrix -- --only lints`, `./build.sh install PREFIX=/usr DESTDIR=/tmp/pkg`. What is up to date is skipped, compilations run at once, and make is not needed. The Makefile has main.c's targets (`l2c`, `asan`, `warnings`) and hands `all`, `man`, `test`, `matrix`, `bench`, `libl2s-full`, `install`, `uninstall` and `clean` to it; its `build/NAME` targets are `./build.sh NAME`. `make all` now builds an l2s older than its sources again (`KEEP=1` keeps it).
- build.sl: `target-compile`, a target made by a compilation, those next to each other run at once; a target is also out of date when a dependency's output is newer; a target that only groups others is up to date when none of them ran. `target-force`, `targets-force`, `targets-main`'s `-f`; `build-option` (`NAME=VALUE` arguments) and `build-arguments` (those after a second `--`); `compilation-expect` leaves a known message out of the results. A dependency that is up to date is no longer listed.
- Fixed: a build script or metaprogram whose program came from the cache was ended by SIGPROF ("Profiling timer expired") after 0.1 s of CPU time.
- Fixed: `import build.sl` in a project's build.sl took the working directory's build.sl, when there was another, for the library: in a file, an import of its own name searches the working directory and the compiler's directory last. `--metaprogram default` works in a project with a build.sl.
- l2s: a body read later (an inline word's, a compile-time word's) is read with the rewriting rules, the token hooks and the language packs of its definition, however they changed since: the error "l2s cannot read this body" is gone. A word whose own body changes them reads its rest with the new ones.
- l2s: a token hook on a quotation gets its backtick with the parser right after it: it can read on, look ahead and put text there, and leave the backtick (the quotation is then what is left of it). It was an error when it took the backtick, and else read past the quotation. A hook can also go back to where it was (`ct-parser-set-pos`) in the body of a compile-time word.
- l2s: the lints are plugins, `stdlib/plugins/lint/NAME.sl`, loaded only when `-W NAME` (or `-W all`, `--lint`) asks for them; `plugins/lint/NAME.sl` in the program's directory is one of your own. New words for them: `ct-lint-define`, `ct-lint-warn`, `ct-def-find-ops` (operations that match a pattern, `"%int exit"`), `ct-file-words`, `ct-source-token` and `ct-def-made-by`. Their warnings are told together, sorted by place, `--lint` takes about half the time on tools/lev.sl, and a `-W` name that is no lint is an error (`plugin-not-found`).
- New lints: `syscall-names` (a system call by number that linux.sl has a name for), `stack-juggling` (three or more of `rot -rot swap over pick` in a row) and `else-if` (`else COND if ... end end`, which `elif` writes with one `end`).
- `-W unused` reads `&f` as a use of `f`, and says nothing of the structs of C headers.
- Compile-time maps with 16 keys or more are looked up through an index (a map of 6000 keys: 0.02 s in place of 0.11 s).
- `ct-program-imports` gives an import's `column`, `ct-def-ops` of a `const` its literal, `ct-def-flag?` knows `implicit-compile-only`.
- Fixed: a word that native code called by its address (`&NAME`) at compile time returned a string with the first bytes of its text as the address.
- Fixed: `import core.sl as NAME` failed (the `*` of its effect comments was read as a word).
- Fixed: the operations of a macro of another file (`ct-def-ops`, the lints) had lines counted on from the call; they are at the call.
- Fixed: `ct-def-place` of a struct's word was nil once the struct was read, and `ct-def-reached?` was 1 for every word with `--no-dce`.
- Fixed: `ct-def-replace` of a word of another file failed when the word had a modifier (`noreturn` and others) or was inline and used by a word written before it; `wrapping` was lost.
- `ct-def-replace`: the quotations and other words made for the old body are left out of the program with it, and `ct-def-made-by` of a made word with a new body still tells what made it.
- Fixed: a word of the program with the name of a compile-time built-in (`map-get`) gave compile-time code read before it wrong stack effect warnings.
- build.sl: without `-j N`, `compilation-run-all` runs as many compilations at once as there are CPUs and as the free memory has room for (a container's limit too; `L2_BUILD_MEMORY`, in MB, sets it): `build-jobs` is 0 then, and `build-memory` gives the memory. Ctrl-C or SIGTERM ends the compilers and all they started, then the script, and a script that is killed takes its compilers with it (they went on alone).
- `--emit-header[=FILE]`, with `--c-abi`: a library's own words are C functions with types, under their own names (`double area(double w, double h)`), in place of the variadic `l2_NAME` wrappers of every word. The types come from the kinds of the effect comments; the header defines the structs, enums, bits and kinds they name; results below the top one are written through pointers. Any thread can call them, and C they call can call them again. `--emit-header-prefix P` puts P before each name. New errors: `c-header-name` (a name C has), `c-header-effect` (an effect comment the code does not bear out).
- l2s: `ct-parser-set-pos` and the other words that move the parser reach every position before it, also those inside a quotation, a constant's value, a `with`'s names and an `:asm` body ("l2s cannot move to position"). Gone back, `ct-parser-remaining`, `ct-parser-peek` and `ct-parser-consume` count and give the same tokens again, and the parser left there reads them.
- l2s: the tokens of an `:asm` word's operand declaration count as tokens read (`ct-parser-get-pos`).
- l2s: an import's name after `as` that no source could write (made by a rule) is refused with its own error.
- l2s: a rewriting rule, a macro or compile-time code can give any token: one with quotes, backticks, spaces, newlines or control characters in it is read as that token (it was an error, or read as several), and one that only starts with a quote is a word, not an "unterminated string literal". A rule can give a quotation (`` "`" ... "`" ``).
- Fixed: a control character (bytes 1 to 31 that are no white space) in a source file ended the reading there ("unclosed definition at EOF") or hid the text after it; it is a character of a word.
- Fixed: at `-O3` an `:asm` word whose operand is in rbx or r14, but whose code does not name that register, overwrote a value the caller's caller kept there. Such a word is now called as an ordinary one; the stdlib's hot words use other registers.
- Fixed: the `l2_NAME` wrappers of `--sysv-wrappers` did not keep the C caller's r14 and r15.
- l2s: 32 of its tables had a fixed number of entries and most dropped what came after them without a word. They grow now, each in a mapping of its own (no memory until it is used) that ends in a guard page: a full one stops l2s with the table's name. So the names after the 256th of an `import ... only` are checked, and a REPL input of more than 1 MiB keeps all its lines.
- `--profile` is a plugin now (`stdlib/plugins/profile.sl`; `-p profile` is the same), with the same `l2prof.out`. What it is made of is there for other plugins: `ct-program-at-start [* | name]` has the program call a word before `main`, and `ct-program-frame-table` gives it the tables a stack walk reads.
- `--coverage` is a plugin too (`stdlib/plugins/coverage.sl`), with the same `.covmap` and `l2cov.out`. `ct-program-point-code [*, code | size]` writes a plugin's assembly at each source line, placed by the compiler in the optimized code, and `ct-program-points` lists the points: the reference has a plugin that counts how often each line runs. `ct-file-write [*, path | text] -> [* | errno]` writes a file at compile time, and `program.emitted` has the `artifact`'s path. `--leak-check` stays in the compiler: it puts nothing in the program, whose system calls it reads from outside.
- l2s: the tables left with a fixed size grow too or fail with an error. Fixed with them: past 65,536 tokens given by compile-time code (tools/lev.sl has 35,377) errors were reported at another line; the 65th `?ret` of a word and those after it were not checked, nor the stack effect and kinds of a word of some 800,000 ops; `defer` was refused inside more than 4,000 open blocks; files imported inside more than 4,096 `ifdef`s had no import events; `--leak-check` stopped at 65,536 mappings, mixed up descriptors past 16,384 and wrote over its memory past 4,096 call sites; `--time-report` and `--ct-profile` left out what was past 4,096 phases or 64 callers; `--watch` followed at most 8 MiB of file names. Eval'd code that fills the stack a C host lends it ends that eval, not the host.
- l2s: native code calling compile-time words through a pointer at compile time (generators, callbacks) keeps the call's stacks for the next one: 100,000 calls take 0.09 s instead of 2.4. Each of those stacks has a guard page.
- A program with an eval no longer carries l2s's command line: the static library (`build/libl2s.a`, `build/libl2.a`) has all of libs/l2.h but `l2_cli`, whose words were a fifth of its code. With the shorter symbol table such a program is 4.4 MB instead of 9.5. `libl2.so` has `l2_cli` as before; for an L2 program that calls it, `make libl2s-full` (or `tools/build_libl2s.sh --full`) builds `build/libl2s-full.a`, and `L2S_LIB=build/libl2s-full.a` makes l2s link it.
- Removed: `make libl2s-l2`, `tools/build_libl2s.sh --l2-only` and `build/libl2s-l2.a`, the library without its C API: `build/libl2s.a` is now almost as small.
- An executable, object or library has only its words in the symbol table, not the labels of the code blocks inside them (branches, loops, `qcall`, `syscall`, the checks), which were most of it: l2s itself is 5.3 MB instead of 9.3, a program with an eval less than half of what it was. perf, and gdb without debugging information, name the code by its words. `--debug` keeps the labels, `--strip` leaves out the whole table as before. nasm's objects leave out the same ones (with binutils' objcopy).
- An executable, object or library has only its words in the symbol table, not the labels of the code blocks inside them, which were most of it: l2s itself is 5.3 MB instead of 9.3, a program with an eval less than half of what it was. perf, and gdb without debugging information, name the code by its words. `--debug` keeps the labels, `--strip` leaves out the whole table as before. nasm's objects leave out the same ones (with binutils' objcopy).
- l2s `-O3`: doubles stay in xmm registers between operations, in locals and across loops and joins, in place of a general register or the stack after each one; the results are the same bits as at `-O0`. User time, before and now (cc -O2): nbody 0.82 to 0.20 s (0.16), mandelbrot 0.48 to 0.18 s (0.19), matmul 0.27 to 0.09 s (0.09). Programs without doubles get the code they had, and programs that change the rounding mode too. `L2_IR_OFF=ir_float_regs` turns it off, `ir_float_loads` only the loads made in the operation.
- l2s `-O3`: a word called with its arguments in registers takes and gives the doubles among them in xmm registers (a loop of two such calls: 1.82 to 1.45 s). `L2_IR_OFF=ir_float_calls` turns it off.
- `--check-overflow` stops the program where signed arithmetic does not fit in 64 bits (`+ - * neg abs inc dec shl sal +!`), with exit status 134 and `error: integer overflow in word: f (area.sl:12): 9223372036854775807 + 1`; a `shl` may reach the sign bit but not lose bits. It works at every `-O` level, with `--debug` and the other checks. The new modifier `wrapping` after a word's end marks code that wraps on purpose; the stdlib's hashes, random numbers and unsigned number formatting have it. Without the option the code built is the same.
- l2s: data in an `:asm` body after a `jmp` or `ret`, with its label on the same line (`tbl: dq 1, 2`) or in another section, is kept; the assembly optimizer dropped it as code never reached, and the build failed with `symbol 'tbl' not defined`.
- l2s: string and float literals are in `.rodata`, read-only: a store into one (`"abc" drop 65 c!`) is a segmentation fault, where it changed every use of that text. Copy one to change it (`str_copy`). In compile-time code and `eval` they are still in writable memory. At `-O3` a load of a literal's bytes at a constant place, its NUL included, is the constant (`L2_IR_OFF=ir_fold_literals` turns that off). The own assembler takes `align` in `.rodata`.
- l2s `-O3`: an `:asm` word that declares its operands and takes room on the native stack (`sub rsp, N ... add rsp, N`) has a register entry `wr_NAME` too, so `write_buf`, `ewrite_buf`, `putc`, `puti`, `isatty`, `monotonic_ns` and the allocators' out-of-memory message are called with their arguments in registers. In lev the calls of `:asm` words through the data stack go from 7,492 to 946 (most of the rest are `qcall`); the code is 19% smaller in minigrep, 14% in l2db, 12% in l2fmt and 3% in lev.
- `-W unused` no longer names the words an enum, a variant or another macro makes and names (a name given to the macro is still told), nor those with test.sl's `test` after their end; a word tagged `used` (`ct-def-tag`) is left out too.
- examples/serve: a file server written in the language as it is now (directory pages, content types, ranges, `If-Modified-Since`, an access log, `/_status`; only 127.0.0.1 unless `-b` says otherwise; `openat2` keeps every path in the directory). `l2s -O3 examples/serve/serve.sl -o serve`.
- `--debug`: a macro's code has the lines of the macro's body and is a function inlined at the macro's call (DWARF), so gdb, `l2 db` and lev's debugger show the macro as a frame, `step` goes into it and `next` over it, and `break` takes a macro's name or a line of it. `step` stopped only at the call's line before; `next` still goes over the macro.
- libs/elf.sl: `elf_inlines` reads those functions. l2db: a line that is only a call of a macro takes a breakpoint, and a line of a macro has one in each expansion.
- An `inline :asm` word with labels in its body can be used more than once in a word (the assembler said that the label was redefined): each copy after the first gets names of its own for the labels the body defines. The word's own body, written when its address is taken, counts as one too (a label that was not a `.local` one was defined twice).
- Fixed: a macro's backtick argument in the body of `foreach`, `foreachwith`, `da_foreach`, `upto` or `range` (an unterminated quotation error); `ct-parser-eof?` and `ct-parser-peek` read a quotation `ct-parser-consume` is in as it does.
- Fixed: at `-O3` a program that read a string literal or an embedded file at a constant offset alone (`"abc" + c@`) did not build (its label was not defined).
- `l2 editor NAME` installs L2 support in vim, nvim, emacs, vscode or helix, with the language server: one command, nothing downloaded. `make install` installs editors/ for it. The VS Code extension has its own LSP client (editors/vscode/client.js), so it needs no npm; Neovim, Emacs (eglot) and Vim's LSP plugins find the server by themselves.
- editors/: `returns-twice`, `private` blocks, `VALUE as KIND`, `import ... only NAMES` and a local's `:KIND` are highlighted (and `private` indented) in every editor.
- l2s: handlers of `program.checked` (and `program.parsed`) can rewrite words: `ct-def-tree` gives a body as a tree of nodes, `ct-def-replace` a new body (a tree, a Syntax or text), and the checks run again on it; `ct-def-ops` gives a body's operations. stdlib/tree.sl walks trees.
- Fixed: a body given in a `program.parsed` handler (`ct-definition-set-body`, `ct-def-wrap`, ...) was dropped without a word when no source was added in the same round; one given once the code is made is an error.
- Fixed: `ct-def-wrap` and the modifiers built on it (`traced`, ...) failed on a word of a file imported `as` a name, or of a `private` block, that calls the file's other words ("unknown word"). Errors in a body given by compile-time code are at the token's own place, or at the word's name, not at an unrelated line.
- Fixed: a second new body for a word in one round dropped the bodies given to other words after the first.
- `l2s --metaprogram FILE ARGS...` compiles the program FILE into the cache and runs it in place of the compiler with the other arguments; it decides what is compiled, with stdlib/build.sl's words. `--metaprogram default` (stdlib/meta/default.sl) does what the plain command line does. build.sl: `compilation-exec` (the compiler on the program's own terminal) and `compilation-argument` (one argument as it is).
- `l2 build` runs a build script through `l2s --build`, so both keep its program in `~/.cache/l2s`. Two builds of one script at the same time wait for each other's compile.
- Fixed: with an argument commented out (`l2s --/strip app.sl`) l2s saw no environment variables (`PATH`, `L2_CACHE_DIR`, ...).
- async.sl: `task_free` of a task that waits or has yielded, and `sched_free` with such tasks, run its open defers, finally parts and arena-scopes, as `gen_free` does; an error of theirs that nothing in the task catches is thrown once it is freed. A task freed in a scheduler leaves its record there, done (the scheduler read freed memory). Freeing the running task, and a yield with no scheduler running (in a defer of a task being freed, too), end the program with a message. `async_sleep_ms` closes its timer when its task is freed; `sched_run` in a task gives the task its scheduler back.
- `l2s --check` takes less than half the time (tools/lev.sl 1.15 s of CPU before, 0.47 s now; a small program on the stdlib 0.08 s before, 0.05 s now): it no longer makes the program's code, a definition's effect comment is read once and not at each call of it, and smaller savings. The errors and warnings are the same.
- l2lsp answers requests while the compiler checks a document; a change ends the check of the text before, and a document is checked once nothing was typed for 150 ms. lsp.sl: `lsp_on_wait` (a handler for a descriptor or a time while the server waits for a message), `lsp_ending?`. lev: a `:w` while the check of the text before runs ends that one (it was not checked itself), and another file's waits for its turn.
- Fixed: `flags "--ct-run-main"` in a source compiled to an object or a library ran the object as a program (a crash); it is the error it is on the command line, and `--check` checks the file.
- A scope with a `defer` a throw may leave costs half as much in an executable (0.8 ns in place of 1.6): its code finds the thread's chain of scopes through GS, which such a program's start now sets for the main thread (one system call). `--no-gs` turns it off; libraries never do it. Code that starts threads of its own: a thread's block must now be 128 bytes after its header (core.sl's `tls`), as the ones threads.sl and callbacks make are.
- New stdlib/fault.sl: `stack_guard` makes the lowest page of the data and return stacks inaccessible, so an overflow faults at once and overwrites nothing; `signal_handle_fault` runs a fault's handler on stacks with room, and `fault_stack` names the stack that overflowed. tui.sl uses them: lev says `lev: crashed (data stack overflow)` and saves the changes (it ended with no message and lost them), and a script that overflows a stack stops with an error.
- Fixed: a signal handler that interrupted a `callback` word called from C ran on the stacks as they were at the C call, over that word's own cells.
- l2s: plugins: `-p NAME[=ARG]` (`--plugin`) loads compile-time code before a program, whose source stays as it is; `ct-plugin-arg` gives it ARG. `-p test` runs a program's tests whatever its `main`; `plugins/registry.sl` makes a table of commands from the words marked `command "NAME"`.
- stdlib/test.sl: `test` after a word's end (`word adds 2 2 + 4 assert= end test`) makes it a test of the builds with `-p test`.
- l2s: a program with any event handler compiles about as fast as one without: the maps of the events of each definition were made though nothing took them (lev with one handler: 18.2 s, now 2.7 s).
- Fixed: source that a modifier's handler emitted was read only when another modifier of the program ran, else lost. It is read after the definition's last modifier.
- Fixed: `ct-modifier-define`, `ct-modifier-later` and `ct-event-subscribe` did not find a handler in a file imported `as` a name.
- stdlib/metaprogram.sl: `compiler-loop NAME` runs a compile-only word beside the compile, which takes the `program.*` events with `compiler-next-message` in one loop. `ct-event-current` gives the event whose handler runs; the events after the parse say whether they are the `last` of the compile.
- Fixed: a `global` or `sized_global` after data of an odd size was at an unaligned address, where a mutex, condition variable or semaphore in it spun at full CPU instead of sleeping. Every global, the stdlib's own cells and the compiler's tables are now at a multiple of 8, with both assemblers. threads.sl's mutex, cond, sem, `once` and `futex_wait` words end the program with an error for an address that is no multiple of 4.
- l2s `-O2` and `-O3`: a call with a known quotation on top (`&cmp quot sort_by`, `q( ... ) da_sort_by`) calls a copy of the word, `sort_by[cmp]`, whose `qcall`s of it are calls of the quotation's word, inlined or with register arguments as any; so for the words it passes the quotation on to. The word must bind the quotation at once in a `with` or `let` and only run it or pass it on. Sorting 1M cells with `sort_by`: 232 to 116 ms at `-O3`, 330 to 286 ms at `-O2`; lev grows by 0.2%. `L2_OPT_DISABLE=quotation-copies` turns it off.
- `must-use` warns by default: a result dropped right after the call is `warning-must-use` in a plain build too (`-W no-must-use` turns it off; still an error under `--check`). More of the stdlib is marked: words that allocate what they return (`alloc`, `halloc`, `strbuf_new`, `da_new`, `hm_new`, `gen_new`, ...), and the thread, async, poll, inotify, signalfd, pty and DNS words whose negative errno is easily missed.
- Fixed, found by it: a command whose stdin text could not be written ran without it (it now fails with the errno); `cmd_capture` hid an error reading the stderr back; `tls_write_all` tried for ever when waiting on the socket failed; test.sl took output it could not read back for the whole.
- `--o3-fallbacks` lists the words `-O3` left as `-O2`'s code, a line each on stderr (`FILE:LINE: 'WORD' is compiled as at -O2: REASON`), and how many of the program's words they are; without it a build says nothing about them, as before.
- `--profile-use l2prof.out` steers `-O3` by the profile a program built with `-O3 --profile` wrote. Words of up to 160 ops (64 otherwise) are inlined where the program was found in them, and the one-block loops it was found in that count by 1 are unrolled 2 or 4 rounds at a time (not one that divides and is all in registers). The bench programs, trained on one input and timed on another where they take one: wordfreq -19%, sort -32%, json -13%, strbuild -31% (short, it varies from run to run), hashmap -4%; sieve, arith and minigrep the same; summing an array of 10000 cells -40%. `--profile-layout` also writes the blocks the program never ran in after the rest of their word: off by default, it gains nothing on average with the other two on and lost 10% on wordfreq. Such a `--profile` build notes its code's source lines, and `l2prof.out` has them before the samples (its first cell is `L2PROF\0\3` then; l2prof reads both).
- l2lsp: completion, hover ("made by `mk` at FILE:LINE") and definition know the words compile-time code makes, from the last compile that got through its checks.
- l2s: handlers of the `program.*` events can read the program: `ct-program-defs`, `ct-program-types`, `ct-program-imports`, `ct-program-files`, `ct-def-callees`, `ct-def-callers`, `ct-def-reached?`, `ct-def-own?`; `--emit-model FILE` writes it as JSON, with what made each definition that compile-time code, a struct or a macro made. The macros nothing expanded stay for these handlers.
- `--emit-effects` (and `l2 effects`) finds the cells a word takes when it calls an `:asm` word whose code does not tell them: by that word's effect comment (`halloc` and its callers had too few).
- Changed: a `ret` (or `?ret`) in an `inline` word leaves that word only, at every level, as it already did when the word was called through a pointer or a quotation. It returned from the word the inline word was used in, leaving that one's `with`, `let` and `for` frames on the return stack and its defers not run. `-O3` compiles the callers of such words through the SSA form. A chain of inline words that use one another may be 5000 long and more (some 4000 ended the compiler with a memory fault).
- `:asm` words that declare their operands (l2s): `:asm f+ [*, a:xmm1 | b:xmm0] -> [* | c:xmm1] { addsd xmm1, xmm0 } ;` names each cell's register (general ones but rsp, rbp, r12 and r13, and xmm0-15); the compiler writes the loads from the data stack and the stores to it, and the declaration is the word's effect. At -O3 a call puts the inputs in their registers: a small body is copied in place, a larger one is called at a second entry `wr_NAME` without the loads and the stores; an xmm operand rides in a general register. New errors `parser-asm-operand-register`, `parser-asm-operand-count` and `parser-asm-operand-clash` (with --explain). An operand may carry its kind before the register (`a:float:xmm0`), kept for later. The plain `:asm` form is unchanged. The `:asm` words of the stdlib (245) and of l2s (1,452) that fit are written this way: the same code at -O0 and -O2, less at -O3. l2fmt lays out a declaration over several lines and leaves the body alone (a `{` on its own line after `:asm NAME` had its body reformatted), hover shows the operands' registers, and lev, the language server and the editors colour the operands.
- `build/asm_same --code`: compares the instructions and the data alone, so comments and spacing copied from `:asm` bodies are no difference.
- l2s: programs can watch their own compilation: the events `program.parsed`, `program.checked`, `program.emitted` and `program.built` (`on-event`), and `ct-program-add-source`, which adds source in a `program.parsed` handler (the event is published again after each round that added some, 100 at most: `program-rounds-exceeded`). A failing handler is named in the error; errors in added source show it as `<added by HANDLER>`.
- lev: a crash always ends the process at once. A fault inside the allocator left its lock held, and the crash handler's own allocation then waited for it for ever, at full CPU. Now nothing in the handler uses the program's heap: each buffer's changes are written by a process of its own (a damaged buffer costs no other one its changes), a time limit ends the rest, and the message names every buffer and where its changes are, or says that there were none; a buffer without a file is saved too. A script's fault in the allocator no longer locks the editor.
- lev without a terminal ends when a language server hangs, floods or never reads (it is stopped after `g_lsp_wait_ms`, 30 s); a server that writes no messages is stopped; a script that runs without end is stopped by a hangup or SIGTERM; the recovery copies are kept when the terminal goes away.
- Fixed: threads waiting for the heap's lock (hma.sl, sma.sl, slab.sl, regex.sl, tz.sl) spun at full CPU instead of sleeping when the lock's cell was not 4-byte aligned, as a `global`'s often is not.
- process.sl and pty.sl start a command with no signal blocked (one started by a program with an evloop.sl signal watcher ignored SIGTERM and SIGHUP); new: `cmd_tied` (the command is killed when the program ends, however it ends). hma.sl: `heap_abandon`, `hlock_reset` and `hlocked?`, for signal handlers. tui.sl: a fault signal sent with kill ends the program too.
- The fields of a `let` name with a struct's kind by the name: on `let p:Shape`, `p.pos.x@`, `v p.pos.x!`, `p.pos.addr`, `i p.tags@[]`, `i v p.tags![]`; on `let s:Shape` of a variant, `s.rect.w@`. New: `ct-struct-record` describes a struct that compile-time code lays out. The code is that of the struct's words; a field the struct does not have is the error `let-field-unknown`. `l2 lsp` completes and explains these words and the structs'.
- lev, l2test and asm_same use the fields of their structs through typed `let` names; their code differs only in the order of some loads and a few register moves.
- Fixed: `VALUE as any` and `let NAME:any` kept the value's kind; now the value fits everywhere.
- Struct fields of more types: a struct in a struct (`field pos Point`, its words `S.pos.x@`, `S.pos.x!`, ... at any depth), a pointer to a struct (`field next Node*`), a kind (`field fd Fd`) and arrays (`field tags u32 16`, `S.tags.count`, `s i S.tags@[]`, `s i v S.tags![]`, `s i S.tags[]`; `a i S.[]` is struct i of an array of S). The fields of a `cstruct`, a `cunion` and cimport's structs of 1, 2 and 4 bytes, their arrays and structs have the same words, with the signs of their C types. A `[]` right after a word is a part of the word now. Their words are made when they are used. A field in a struct twice is an error, and an unknown word that begins with a struct's name says what the struct has.
- `l2s --emit-structs FILE` lists a program's structs, cstructs and cunions: their sizes and their fields' offsets, sizes, counts and types.
- Kinds: `kind NAME BASE` and `kind NAME (K1 K2 ...)` name what a stack cell (or several) holds, `VALUE as KIND` and `let NAME:KIND` say it of a value, and the item `s:str` of an effect comment counts as its two cells. They make no code. A kind that is not defined in `let NAME:KIND` is an error now. `--emit-kinds` lists a program's kinds.
- Kinds are checked: the stack check follows the kinds of the cells and warns where one does not fit (`warning-kinds`; `-W no-kinds`, an error under `--check`), on integer operators given a float, on the sum of two addresses and on a float tested by `if`. It takes the place of the `typed-effects` lint (`-W typed-effects` is `-W kinds`).
- `#: [*, a | b:KIND]` in a word is a stack checkpoint: the compiler warns (`warning-stack-checkpoint`) when the word's cells there are others, by count or by kind.
- `+ - * /` and the comparisons of two values known to be floats are the float words (`f+`, `f<`, ...) when float.sl is imported; an integer operator found on two floats later is an error (`kind-float-late`, `kind-float-word`). float.sl's words have the kind `float` in their effects.
- The types of an `extern`'s C declaration, and the enums a `cimport` reads, are kinds for the stack check. Fixed: in a module imported `as` a name, `const TYPE` in an extern's parameters renamed the type, so a `const double` was passed as an integer.
- `ct-definition-set-kinds` gives a word or const its effect with kinds as a text (`"[* | c:Color] -> [* | s:str]"`) and `ct-definition-kinds` gives a word's; `enum.sl`'s words and values have kinds.
- tools/l2tests/test_feature_fuzz.sl: random programs that combine the block words (defer, let, with, match, try/catch/finally, arena-scope, generators, quotations with captures, enums, bits, variants, loops, inline and pure words), checked at every level and under the stack checks against the output the generator works out itself; a failure prints its seed and the program made small. `L2_FUZZ_SECONDS=N` runs new seeds.
- `defer` and `arena-scope` work right in an `upto`, `range` or `foreach` loop's body (they were refused as a macro's expansion), and a defer in a scope a macro opens (`foreach_gen drop defer ... end`) runs when a throw leaves it (it did not).
- Fixed, found by random programs: a defer's body with a `foreach_gen` loop ended at the loop's `end`; a match clause's `|` in a quotation (`q( match [1 | 2] => ... end )`) was taken for the one after captured names; a small word calling an `inline` word with a `ret` was copied into its own callers at -O1 and up, so the ret returned from them; `ignore` can be used in `pure` words; a `foreach_gen` loop in a named `range` or `upto` loop's body ended that body at its own `end`; the error 1 was lost in a `finally` part; a defer that throws at its scope's normal end skipped the scope's earlier defers; an `inline` word with a block of its own used in a clause of a match on an enum or a variant ended the match for enum.sl (a false warning, or an error at the next clause); at -O3 a throw to a `try` over cells `>r` moved (`5 >r try ... end r>`) could find them written over (such a word is left at -O2 now); a match whose first clause is `[*] when` could take a clause of a match inside it for its own past an `upto`, `range`, `foreach` or `try` block (`a match tests numbers or strings, not both`); a macro's body ended at the `end` of an `upto`, `range` or `foreach` block in it.
- l2s `--check-memory` and `--check-memory=full`: checking allocators (stdlib/memcheck.sl, by the define `__L2_CHECK_MEMORY`). The blocks of halloc, salloc, blk_alloc and arena_alloc get guard bytes on both sides; freed blocks are filled with 0xfd and quarantined (8 MiB or 32768 blocks). Overruns, underruns, writes after a free, double frees, invalid and mismatched frees are reported at the free and at exit, with the allocation and free call chains (the crash handler's tables), and the program exits 1. `=full` also checks every `@`, `!`, `c@`, `c!` and `+!` on a guard's or freed block's page as it happens (built as -O0). A program only (a library is built as without it); code run at compile time uses the plain allocators. Normal builds are byte for byte the same. In a program that calls C functions C's malloc, calloc, realloc and free are checked too, the libraries' own calls with them. tools/matrix.sl runs the corpus under both; a case that cannot hold under a flag says so in its .meta.json (`"skip_flags": {"--check-memory": "why"}`).
- Fixed: `--crash-handler` (and `--debug`): after its report the program ends by the signal, as without the handler, not by an exit with 128 + it, so `catch_runtime_error`, test.sl's `assert-signal` and a parent see the signal (a shell's `$?` is the same).
- Fixed: the assembly pass made `jcc L; jmp [mem]; L:` (or through a register) in an `:asm` body one jcc, which does not exist (nasm refused it).
- Fixed: `--stack-guard` (and `--crash-handler`, `--debug`) builds whose data stack top fell on a page boundary crashed: optimized code reads the cell at the top of an empty data stack, which was the return stack's guard page. A cache line now sits between them.
- Fixed: after a list literal (or, in programs with callbacks or `--check-rstack`, a C call) the frame table did not know a word's stack distance, so `--profile`'s call chains, the unwind information and `--check-memory`'s reports could stop at that word; nor at -O3 with `--check-rstack` in a word reached by a tail call.
- Fixed: json_free of a heap node read the node's flags after freeing it (a stray arena_free when the freed memory had bit 512 set); `--check-memory=full` found it.
- Fixed tests: blk_containers reallocated with an address as the old size, and sma_many stored its grown blocks' addresses into the blocks (`swap !`), so it freed the old ones twice; `--check-memory` found both.
- `l2s --build [DIR|FILE] [-- ARGS]` compiles and runs a build script as `l2 build` does, without the `l2` tool: in the script's directory, with `L2S` the compiler, kept in `~/.cache/l2s` until something it is made from changes.
- A throw nothing catches names the word that threw it in a `--debug` program: `  thrown in word NAME` after `uncaught error: ...` (the first throw, when `rethrow` or a `finally` threw the error again). There a call of a word that does not return is never a jump, so backtraces have its caller.
- `enum`, `bits` and `variant` (enum.sl) in a `private` block are the file's own, and `import FILE as P` (or `only NAME`) renames them as it does structs: `P.Shape.circle`, also in a `match`.
- `embed NAME "path"`: the bytes of a file in the program's read-only data, `NAME [*] -> [*, addr | len]`, a NUL after them; the path is searched as an import's, and the build cache and `--watch` follow the file. The own assembler takes `section .rodata` and `incbin "path"[, skip[, length]]` for it. A generated inline word whose text has a block scope is read to its own end (the scan for `defer` went past it).
- `private` and `import ... as P` leave the text of a string over several lines alone: definitions and a `private` block in it counted as the file's, and its names were renamed.
- stdlib/scopes_builtin.sl (opt-in): `let`, `defer` and `arena-scope` written with the compile-time words, so a program can redefine or extend them (the reference has a `defer` that says when it runs); the native ones stay the default. `tools/l2tests/test_scopes_builtin.sl` builds every program with stdlib.sl importing it and compares the assembly and the messages with the native forms'. New for it: the control frame fields `locals`, `scope` and `exits`, `ct-scope-on-exit` (tokens run wherever the innermost scope is left), `ct-parser-collect-block` (the tokens to a block's `end`), `let`, `defer` and `arena-scope` in `ct-control-register-override`, and a `ct-parser-error` message that starts with "[code] " has that code. Fixed on the way: a word named `defer` or `arena-scope` took the form's place; with control.sl, a `defer` in its loops was refused and a `break` or `continue` out of one ran no defers; a block compile-time code opened that the input's end leaves open is reported as any other (`parser-control-unclosed`).
- Fixed: `-l :FILE` (the exact file name, as ld's) reached the linker as `-l::FILE`, which none finds.
- The own linker defines `__start_NAME` and `__stop_NAME` for a section named as a C identifier, whose parts it keeps together, as ld does (they were undefined, 0 when weak).
- Fixed in the own linker: C constructors and destructors with a priority (`.init_array.N`, `.fini_array.N`) ran in the inputs' order; they are sorted as ld sorts them. Old `.ctors` and `.dtors` sections are left to ld (they were not run).
- tools/bench_history.sl (`make build/bench_history`): `record` appends the CPU time of each compile and benchmark to a history, `trend` flags a slow drift over several runs. A nightly CI job runs `./bin/test`, the fuzzers with a new seed (tools/nightly_fuzz.sh) and records the history.
- `-W unreachable` no longer reports the closing `end` of a `let`, `with`, `defer`, `arena-scope`, `try` or `finally` after a call that does not return; a word written after the block is still reported.
- `-W unused` no longer reports the words a struct, cstruct or cunion makes (`P.x.size`, `P.x@`, ...) one by one: a struct none of whose words the program names is reported once (`struct 'P' is never used`).
- `static-assert CODE "message" end` at the top level: CODE runs at compile time and the compilation stops with the message when the condition it leaves is false; nothing is added to the program. `condition static-assert` in compile-time code is as before. The formatter, the language server, lev and the editor files know the block.
- l2s `-O3`: calls of a `pure` word with the same arguments are one call, and one whose arguments a loop does not change is made once before it when the loop's first round is sure to make it (nothing before it may be another call, a syscall or a way out: the word may divide by 0 or not return); values loaded from memory stay known across such a call. A small pure word with a loop is put in place only where no call of it was merged or moved. Words that take and leave their cells on the stack (over 6 in, 4 out, or not taken by the form) are called as before.
- l2s `-O3` compiles words that read a for loop's index (`for i in`, `K loop-index`) and words with a `ret` inside a for loop through the SSA form; they were left at -O2 (the ops of a loop that keeps its count for the index, of the read and of the ret's drop of the counters were not translated).
- l2s `-O3`: a `match` on integers, or an if/elif chain testing one value against constants, is a bounds check and a jump through a table when it has at least 5 values spanning at most 4 times as many (`L2_IR_JT_MIN=N` sets the 5, for measuring; it is part of the build cache's key).
- Fixed: l2s `-O3 --coverage` could stop with a memory fault on a `match` with a `[_]` clause (a cell of the clause's record was not set).
- Fixed in the own linker: C++ exceptions thrown and caught in linked C++ code ended the program (`terminate`): it wrote no `.eh_frame_hdr`, its sorted table and `PT_GNU_EH_FRAME`, now as ld's (`--linker ld` passes `--eh-frame-hdr`: a shared library had none). With `--libc`, a library or a symbol the own linker does not find is left to cc, which has libraries of its own (`-l stdc++`, libgcc); it was an error. An IFUNC symbol is left to ld: its callers called its resolver.
- Compile-time code can `throw`: a try around it there catches the error (it was a `ct-memory-fault`), also through words native code calls and from generators; one nothing catches is `error[ct-uncaught-throw]` at the call that threw it, with the error's message. `throw_msg` and `err_new` take a string literal in compile-time code.
- Generators (gen.sl) keep their own tries, defers, arena-scopes and finally parts: a throw in the caller no longer runs a suspended generator's defers, and `arena_current` after a yield is the caller's. A throw that leaves a generator goes on from the `gen_next` that ran it, on the caller's stacks (so a caller's defer may free the generator), and marks the generator done; a scope whose only call is `gen_next` runs its defers on such a throw. `gen_free` of a suspended generator runs the defers, finally parts and arena-scopes it has open, the innermost first, as Python's `close()` does (its catch parts are passed over; an error one of them throws and nothing in the generator catches is thrown by `gen_free`, the generator freed; a `gen_yield` there, or freeing a running generator, is an error); one that is done or never ran costs nothing more.
- A `defer` body with words that inject tokens (`q( a | ... )`, an immediate word using `ct-parser-inject`) is compiled right at every place it runs: from the second on, what the place before injected was compiled too (a crash after a throw).
- Compile-only words run inside a generator or task at compile time find their places again (a `ct-diagnostic-note` there ended in `ct-memory-fault`): the table of places is one for all stacks.
- A throw keeps its error while the defers on its way run (a defer with a try ... catch of its own, or one that yields, replaced it), and a defer that throws goes to the same try with its own error. `timed` takes a word with a `q( ... )` in a program that has a word named q.
- `q( a | ... )` captures a `let` local (a `str`'s two cells too) and a `for i in` index by value; it took them for addresses and crashed. The compile-time word it asks: `ct-parser-local-kind [* | name] -> [* | kind]` ("with", "let", "let-str", "for" or nil).
- async.sl's tasks each have their own running generator and finally parts across `yield` (two tasks yielding in finally parts swapped their errors). `gen_next`, `gen_yield` and `yield` may be called in a `for i in` loop that reads i.
- l2s `-O3 --check-rstack` and `-O3 --check-dstack` compile through the SSA form (they were -O2, with a note, the last options to be): each checked word gets the checks at its label, the reports -O2's. --check-dstack's is the test of the cells its effect comment names, as -O2's (words take their cells on the data stack then, none in registers); --check-rstack's keeps r13 as it is to be at the returns and puts the address of its check, written after the program's code (past `__l2_text_end`, so the crash handler's walk names no word for it), as the body's return address, so every way out of the body is checked, tail calls too. As at -O2 no word is inlined then, and a word calling one of `R: ?` is not checked. The -O2 fallback note is gone; tools/matrix.sl runs the return-stack check at -O3 too.
- l2s `-O3 --annotate-asm` compiles through the SSA form (it was -O2, with a note): each value of the form keeps the place of the op it was made for, and its code has that line's comment before it, as -O2's (`; file.sl:12  dup *`), when it is not the line of the code before; the code is the one written without the comments. Words the form does not take have their comments from their ops' places.
- l2s `-O3 --coverage` compiles through the SSA form (it was -O2, with a note): each point is the code the plain build writes for the op, made a call of an :asm word of no cells, which the form keeps in place (it writes memory) and never merges; a match's tests' points are made where the form tests each clause. The lines reported are -O2's, but where -O2 writes a call as a jump (a call in tail position) the labels after it (an if's `end`) are reached when it returns at -O3.
- stdlib/build.sl, for build scripts: compilations (`compilation-new`, `compilation-add-file`, `compilation-add-source`, options for the output, artifact kind, -O level, debug, include dirs, defines, libraries, link options, other flags as text, a metaprogram and plugins) run by l2s in a child process (`compilation-run`), with the results kept as records: the exit status, the artifact's path, the diagnostics (`Diagnostic`, from `--diagnostics-format json`), the error and warning counts, the other output, the wall time and the compile's own (from `--time-report-format json`). `compilation-run-all` runs a list of them up to `-j N` at once (`build-jobs`: the script's `-j`, else the CPU count) and prints each one's report in the list's order. Helpers: `build-run`, `build-sh`, `build-mtime`, `build-newest`, `build-stale?` and `build-older?` (rebuild when an output is older than an input), `build-glob` (`*`, `?`, `[...]`, `**`), `build-copy`; a target table (`targets-new`, `target-add`, `target-dep`, `target-input`, `target-output`, `targets-run`, `targets-main`) runs targets after their dependencies and skips those up to date. `l2 build [DIR|FILE] [-- ARGS]` compiles and runs a `build.sl` in its directory with ARGS (`L2S` names the compiler); another file is compiled as before. examples/build_demo, tools/l2tests/test_build.sl, docs/tutorials/build.md.
- tools/l2test.sl, asm_same.sl, l2db.sl, migrate.sl and examples/bf.sl name their kinds, modes and results with enums, the code the same.
- The tools and editors know `enum`, `bits` and `variant`: `l2 fmt`, Vim and Emacs indent their bodies (at the top level or in a `private` block; elsewhere the three are a program's own words; Vim and Emacs indent `private` blocks too); the language server completes, outlines and finds the types, their members, cases and fields' words, and its hover has a type's source and a member's value; lev highlights and folds them; the Vim, Emacs, VS Code and tree-sitter files have them.
- enum.sl: `variant Shape case circle r:int case rect w:int h:int end`, a pointer to a record of a tag and the case's fields: `Shape.rect` (allocates), `Shape.rect.at` (fills given memory), `Shape.rect.w@`/`!`, `Shape.rect.tag`, `Shape.rect.size`, `Shape.tag`, `Shape.size`, `Shape.count`, `Shape.free`. A match whose first clause names a case goes by the tag; `[Shape.rect w h] =>` binds the fields as let locals (`_` skips one, no names binds none), `[Shape.circle | Shape.dot] =>` takes several cases, and cases without a clause or `[_]` warn. A wrong number of names, a `when` guard, an unknown case, a clause after `[_]`, a case or field twice and a `str` field are errors at the token.
- enum.sl: `bits Perm read write exec end` defines `Perm.read` (1), `Perm.write` (2) and `Perm.exec` (4) (a power of two after a member sets its bit, the next members take the next ones, up to bit 62), `Perm.all`, `Perm.count`, `Perm.bit` (the i-th member's bit and name) and `Perm.name` (`read|exec`, other bits as `0x8`, `0` for 0, in the type's buffer). The record lists bor, band and bxor as taking two of the type and giving one, for the kinds. A bit not a power of two, past bit 62 or taken twice is an error.
- stdlib/enum.sl: `enum Color red green 5 blue end` defines the constants `Color.red` (0), `Color.green` (5) and `Color.blue` (6) (a number after a member sets its value, the next ones count on), `Color.count` and `Color.name` (`[* | c] -> [*, addr | len]`, a static string, `""` for no member's value), written as compile-time code. A match whose first clause names a member warns at its `end` about the members no unguarded clause has, unless it has `[_]`. A member twice, two members of one value, a value with no member before it, another token, a missing `end` and a type name taken are errors at the token. The checks are one token hook that stays on, so inline words defined between matches are used as any other. Each type is recorded in ct_store.sl's store (`enum.types`, `enum.type:NAME`, `enum.case:NAME.MEMBER`) for the kinds.
- The seed made again: it knows `must-use` and `pure`.
- A suffix modifier (`immediate`, `noreturn`, `pure`, a ct-modifier-define one, ...) with no definition before it in its own file is an error (`definition-modifier-invalid`: "must follow a definition in this file"); it took an import's last definition before.
- `pure`: a word that reads and writes only its locals, makes no list and calls only pure words (`word ... end pure`), checked: `definition-pure-error` names the op that is not. With folding on, a call whose arguments are integer literals runs at compile time (`10 fib` is `55`; a word with an effect comment, at most a million ops). core.sl's integer, comparison and stack words are pure; an `:asm` word's `pure` is taken as written. The modifier API, the language server and the editors know it;
- `must-use`: a word whose result must be used (`word ... end must-use`); `-W must-use` (in `-W all`) warns where a `drop` or `2drop` right after its call throws the result away (`warning-must-use`, at the drop), `--check` makes that an error. The stdlib's I/O, file, network and process words that return a negative errno are marked (70: `read`, `close`, `open_file`, `file_write`, `sock_send`, `fork`, `kill`, ...). `ignore` (core.sl) drops on purpose; every drop of such a result in the repository is an `ignore` now (the same code). The modifier API knows it (`"must-use" ct-def-set-flag`); the language server and the editors highlight it.
- stdlib/modifiers_builtin.sl (opt-in): `inline`, `preserve`, `priority`, `noinline`, `noreturn`, `returns-twice`, `immediate`, `compile-only`, `runtime-only` and `runtime` written with `ct-modifier-define`; the native ones stay the default. `tools/l2tests/test_modifiers_builtin.sl` builds every program with stdlib.sl importing it and compares the assembly and the messages with the native modifiers' (`build/asm_same --messages`: the compiler's output of builds that succeed compared too). A priority alone before `extern`, `macro` or `const` works through a modifier as natively.
- stdlib/modifiers.sl: `tag KEY VALUE`, `hot` (inline), `traced` and `timed` (on stderr), `leaf` (calls no word that is not inline or `:asm`) and `nosys` (no chain of calls reaches a syscall), made with `flags-modifier`, `wrap-modifier` and `check-modifier`, which make more. The reference's worked examples: `test`, `export "cname"`, `command "name"`, `memoize`, `traced`, `deprecated "use X"`. New: `ct-parser-warning` (a warning at the parser's input). Fixed: a word `ct-definition-register-source` registered with `immediate` or `compile-only` after it was neither until the end of the input (its use before then was a call of a missing word).
- User-defined modifiers (l2s): `ct-modifier-define [*, name, handler, place | kinds]` makes a name written before a definition (`"prefix"`, as `inline`), after its `end` (`"suffix"`, as `noinline`) or either a modifier whose compile-only handler runs with the definition's handle and reads its own arguments. The handle's words read the name, kind, place, body tokens, effect, priority, flags and tags (`ct-def-name`, `ct-def-kind`, `ct-def-place`, `ct-def-tokens`, `ct-def-effect`, `ct-def-priority`, `ct-def-flag?`, `ct-tags-of`) and change them (`ct-def-set-flag`, `ct-def-set-priority`, `ct-def-rename`, `ct-def-set-effect`, `ct-def-set-body`, `ct-def-wrap` on defer's machinery, `ct-def-tag`); `ct-defs-tagged`, `ct-modifier-later` (a prefix handler's reads), `ct-modifier-name`, `ct-modifier-place`, `ct-modifier-error` (`definition-modifier-error`) and `ct-modifier-warning` (`warning-modifier`) at the modifier. A program without one compiles as fast as before. Fixed on the way: `ct-definition-register-source` refused a source with `runtime-only`; a word compiled again by `ct-definition-set-body` lost its effect comment; a defer in a body set so was refused as a macro's. The language server marks `let`, `defer`, `arena-scope`, `runtime-only` and `returns-twice` as keywords.
- regex.sl: `regex_search_pieces` (an array of address, length pairs) and `regex_search_chunks` (a quotation handing the chunks out) search text held in pieces as if joined, without joining it: `^`, `$`, `\b`, look-behind, back-references and the first-byte skip work across the borders, and `regex_group` gives positions in the joined text; contiguous searches run as fast as before. `regex_skips?` tells whether a regex can skip to where a match may start. text.sl's `tb_regex_find` uses the chunks for a large edited buffer and a skipping pattern (no copy: 5 searches of a 50 MB file after 2000 edits, 349 to 155 ms), and copies a small buffer or a pattern that tries every position, which is quicker.
- The own linker's `-Wl` options: `--no-undefined` and `-z defs` (an undefined symbol of a shared library is an error), `--hash-style=sysv|gnu|both`, `--disable-new-dtags` (`DT_RPATH`), `-Bstatic`/`-Bdynamic`, `-z nodelete`, `-z origin`, `-z text`/`notext`, `-L DIR` and `-l NAME` as two parts, `--start-group`/`--end-group`; `--export-dynamic` exports an executable's `__bss_start`, `_edata` and `_end` as ld does (in their sections, so a PIE's move). Any other option is still left to ld, an error with `--linker own`.
- The own linker links REL objects (addends in the relocated bytes), text relocations of a shared library or PIE (`DT_TEXTREL` and `DF_TEXTREL`, with ld's warning; `-z text` makes them an error, `-z notext` quiet), and reads linker scripts' `SEARCH_DIR`, `OUTPUT_ARCH` and a file named without a directory that the library directories have, as ld does; any other script command is left to ld (it was read past). A shared library's weak object that a program or library refers to has its global name in `.dynsym` too, as ld's output has (`environ` and `__environ`).
- The own linker's output has a `DT_GNU_HASH` table beside `DT_HASH`, records the versions of the symbols it binds to versioned libraries (`.gnu.version`, `.gnu.version_r`, as ld's: `puts@GLIBC_2.2.5`), and has a `PT_GNU_RELRO` that makes the GOT read-only once it is relocated (all of `.got.plt` too with `-z now`; `-z norelro` turns it off); `.data.rel.ro` is in it. Fixed: an `-Wl,` option on the command line went to ld as it was (`ld: unrecognized option '-Wl,...'`) with `--linker ld` and when the own linker left the link to ld; ld now gets its options.
- The own linker links thread-local storage: `.tdata`, `.tbss` and `PT_TLS` as ld lays them out, an executable's general and local dynamic code and TLS descriptors relaxed as ld relaxes them (initial exec through a GOT entry and `R_X86_64_TPOFF64` for a shared library's variable, else local exec), a shared library's `DTPMOD64`/`DTPOFF64` pairs, `TLSDESC` and initial exec entries (`DF_STATIC_TLS`), TLS symbols' values as offsets, `DTPOFF` in debug info. It no longer leaves such programs to ld.
- `arena-scope BODY end` (with arena.sl): a block with an arena of its own (`arena_current`), freed wherever it is left (its end, ret, break, continue, a throw), built on defer's machinery; scopes nest; each thread and async task has its own (thread block cell 32, task + 120: tasks are 128 bytes). `1 arena_redirect` makes `alloc`, `free` and `realloc` take the arena's memory until the scope ends; the new `map_alloc`, `map_free` and `map_realloc` never do (blk.sl, threads.sl, async.sl and gen.sl use them). `arena_owns?`, `arena_quot`, `arena_scope_open`, `arena_scope_close`. The formatter, the language server, lev and the editors know `arena-scope`.
- defer's throw analysis no longer hangs on import order: a call through a pointer or quotation, or of a word not yet defined, may throw whether except.sl is in yet or not (arena_quot's scope is linked wherever it is compiled); a linked scope's link and unlink are written out in place (9 and 6 instructions, no call; they were a call each: about 19 and 10); core.sl has `_dfr_link` and `_dfr_head!` now. A defer's body is checked as `[*] -> [*]`: `parser-defer-effect` at the defer.
- `defer BODY end`: code run where the scope it is in is left (the definition's body, a with or let block, one run of a loop's body), the latest first, at its end, ret, ?ret, break and continue, and on a throw that leaves it; inside an if it runs when the if ran it. Its tokens are compiled at each way out; a scope whose defers may not all have run, or with a defer and a call that may throw (found from the words compiled before it), keeps a three-cell frame linked on the thread's chain, which except.sl's throw runs (async.sl's tasks have a chain each). `parser-defer-invalid` for a ret, break, continue or defer in its body, or one outside a definition, in compile-time code or in a macro's expansion. stdlib/defer.sl is gone (port: `l2 migrate --rule defer`, `func NAME ... &W defer ... fend` -> `word NAME ... defer W end ... end`); the formatter, the language server, lev and the editors know `defer`; the formatter's func ... fend support goes with defer.sl.
- `let a b in ... end`: locals whose names push their values (one load), in the frame `with` uses; `NAME!` sets one inside its block; `NAME:KIND` notes a kind (`p:Point n:int`), and `s:str` takes two cells (`s`, `s.ptr`, `s.len`, `s!`). `let` and `with` nest, ret, break and continue leave both; compile-time code has them too. A malformed block is `parser-let-invalid`. `l2 migrate --rule let` writes the `with` blocks whose names are only read as `let` blocks; the repository outside the compiler and its stdlib closure is written so (the code built is the same). The formatter, the language server (completion and hover of the names), lev and the editors know `let`; `let`, `defer` and `arena-scope` are no longer valid local names.
- l2s `--macro-profile` is a view of `--time-report`'s call tree, as `--ct-profile` is: each macro's expansions and constants' values are timed there (the time report lists them, `(macro)`, under the line that used them) and the profile adds them up by macro. Its times are the expansions' own, no longer the expansion event's (re-reading the expansion's tokens and making its records took most of what it showed).
- l2s links programs and libraries itself: `--linker own|ld|cc` (`L2_LINKER`),
  own by default. The own linker writes dynamically linked executables, PIEs
  (with `--libc` too, without the C compiler's start files) and shared
  libraries (`--c-abi` exports included), with a lazy PLT, a GOT and copy
  relocations, from objects, archives, shared libraries and GNU linker
  scripts, and writes `--artifact static`'s archives with their symbol
  index; ld, cc and ar are needed only for `--linker ld` or `cc`, and for
  what the own linker leaves to ld (thread-local storage, unknown `-Wl`
  options; an error with `--linker own`). The programs `--ct-run-main` and
  `--leak-check` run are linked by it too. `tools/l2tests/test_own_linker.sl`
  compares its output with ld's and ar's.
- l2s's own assembler reads its text faster (the same bytes out): a line without a `$` or a %define's first byte skips those scans, the equs' pass runs only when there is an equ (or a %define's value has one), the line scan reads a class table; the dead-code scan and the peephole's jump counts too. The self-build's backend went from about 1010 to 790 ms. `--time-report` shows the SSA form's setup and register plan as a phase of its own (about a fifth of an -O3 self-build).
- l2s `--time-report [PATH]` (`--time-report-format text|json`, `--time-report-stacks PATH`): where the compile's time went. The phases as a tree with time, share and own time (startup; the parse, each file with the imports it pulled in and its lexing, compile-time code and macros; the checks; each optimizer pass; the emission, the SSA form's share at -O3; the backend's encoding, layout, fixups and writing, or nasm and ld), the 20 definitions slowest to parse and emit, and compile-time code's call tree: each word's calls, own and total time and callers, macros and immediate words charged to the line that used them, and collapsed stacks for flame graph tools. `--ct-profile` is now a view of that call tree (a recursive call's time counted once). `-v`'s "parse and code emission" line is now two: "parse" and "checks, optimization and code emission". Without the options nothing reads a clock for it (the self-build's time is unchanged).
- l2s: qcall is written in place where calls are copied into their callers: a quotation of no cells is called through its code, one with cells by the stdlib's qcall (sort_by of 1M cells 306 ms to 286 ms; with call and a word's address it was 278). A quotation the code makes just before its qcall (`q( ... ) qcall`, `&NAME quot qcall`) is a call of its word.
- Fixed: a program's own word named `q` broke every `q( ... )` after it (its q replaced quot.sl's, then `(` was an unknown word). l2s reads `q(`, the q right before its parenthesis, as quot.sl's `_q-open`, whatever q names.
- `l2 effects [--write] FILE...`: the `#NAME [..] -> [..]` comments the file's definitions lack, made from the effects the stack check infers (a leading `with`'s names, else a b ... and x y ...), printed or (`--write`) put above the definitions; l2s `--emit-effects` (not in the usage text) prints `NAME IN OUT FILE:LINE [commented]` for each definition the check follows, building nothing. The stdlib's four definitions without one have one.
- stdlib: debug.sl's `exec_word_ptr` is gone: it was `call` (port: `exec_word_ptr` -> `call`); compile-time code no longer knows it by name.
- keystone is gone: `--backend keystone` (and `L2_BACKEND=keystone`), its matrix row, tools/fetch_keystone.sh, tools/build_keystone_static.sh and tools/vendor; build.sh, `make matrix` and CI no longer fetch or build it (CI no longer installs cmake, ninja, python3 or unzip). The `:asm` bodies compile-time code runs are assembled by the own assembler alone (no keystone, no nasm): an instruction it rejects is the `ct-asm-failed` error naming it, in a body naming labels or calling words too; the compile-time helper is always the one l2s writes itself.
- stdlib: containers take an allocator (a record of alloc, free and realloc quotations): `da_new_in`, `hm_new_in`, `pq_new_in`, `dq_new_in`, `strbuf_new_in`, with `allocator_hma`, `arena_allocator`, `pool_allocator`, `slab_allocator` and `allocator_free`; the plain constructors are the same words with allocator 0 (the headers of dyn_arr, hashmap, pq, deque and strbuf grew by a cell); fixed: lev's `:sort! u` read a cell past its lines.
- stdlib: blk.sl (`blk_alloc`, `blk_free`, `blk_realloc`): the containers' blocks come from hma up to 256 KiB and are a mapping of their own above, grown with mremap (growing a dyn_arr to 100M cells: 1.6 s and 1 GB peak, now 0.9 s and 760 MB); dyn_arr and hashmap no longer map a page per container; `pq_pop` leaves the queue on the stack (`[* | pq] -> [*, pq, priority | value]`); fixed: `strbuf_append` of a part of its own buffer read freed memory when the buffer moved.
- l2s `--docs` leaves out a file's private `__NAME` words (shown for a
  `--docs-query` starting with `__`); `--clean` says how many files it
  removed, whether the build cache went and whether the directory went
  (the cache counted as a file); `--check` prints no `--no-artifact` line;
  in a host (libl2s's `l2_cli`), `--watch`, the REPL, `--version` and the
  build cache use the tree's `selfhost/l2s`, not the host's executable.
- l2s: an unknown option, a second input file, a bad `--artifact` kind or
  stack size are usage errors as the others: `[error] ...` and exit status
  2 (they were `l2s: ...` and 1); the `l2s: error:` prefix of a bad count
  or `--diagnostics-format` is `[error]` too.
- `--ct-time-limit` is 60 s by default (was 300) and counts the CPU time
  of compile-time code only: the parse, time asleep or waiting, the
  programs it starts and the parse of text it compiles do not count.  At
  the limit the error is at the op running, with the compile-time words
  running, as other compile-time errors.
- A plain `ret` inside `for` loops drops their counters, as `?ret` does
  (it left them, so a word returning from a loop needed `rdrop ret`); in
  compile-time code too.  The stdlib's `rdrop ret` exits from loops are now
  `ret`.  Code that drops the counter itself before `ret` must drop it no
  more.
- l2s: a library's `--c-abi` wrappers (`l2_NAME`) are FUNC symbols and the
  runtime's buffers (`dstack`, `rstack`, `sys_argc`, `__tls_main`, ...) and
  `l2_word_table`/`l2_source_embed` OBJECT ones (all were NOTYPE), with the
  own assembler and nasm; the own assembler reads `global NAME:data weak`.
- l2s, `--check-rstack`: compile-time code's `>r r> r@ rdrop rpick rswap`
  have their return stack effects (they had none, so an unbalanced
  compile-time word was not reported); a path ends at a word marked
  `noreturn` or a compile-time built-in that aborts or raises (the names
  were listed by hand, `ct-recovery-jump`, which returns, among them); an
  `:asm` word's declared `R:` effect is taken over the one read from its
  code; `R: ?` marks a word after which the return stack is not known
  (stdlib's `jmp`, which the checks named before).
- l2s: the stack checker follows a `qcall` of a quotation it sees made (a
  `q( ... )` literal or `&W quot`, moved since only by literals and stack
  words) with the effect of the quotation's word; before, every `qcall` ended
  the check of its path.
- l2s: `ct-memory-fault` is reported at the op of compile-time code that
  faulted, with the compile-time words running (it had no place and no
  stack). A compile-time stack of more than 20 words shows the first 10 and
  the last 10, and how many are left out.
- l2s: `-O3` works with `--profile` and `--leak-check` (it was silently `-O2`
  with them; a leak's call chain names a register body `wr_X` as `X`, and
  leak-check builds make no tail jumps at any level). With `--coverage`,
  `--annotate-asm`, `--check-rstack` and `--check-dstack`, whose code is the
  parse's, it is still `-O2`, and a note says so.
- l2s: `--crash-handler` puts `--stack-guard`'s guard pages below the stacks
  too. Without them a data stack overflow wrote over the handler's tables
  and the program's data below the stack before it faulted, and the report
  was garbage.
- stdlib: `strlen` reads eight bytes at a time (about 9 times faster on a long string); `isatty` needs no
  allocation (one system call); `term_goto` writes its escape sequence at once, `fmt.sl`'s padding in
  one fill; the digit loops of bufio, fmt and bigint use `uint>buf`; `gen_pull` is a word over
  `gen_next` (no second copy of its code); json.sl has no heap-parse branches (a parse is always in
  an arena); the hand-written 32-bit reads (`open_pipe`, `socketpair`, `pty_open`, test.sl, l2prof)
  use `u32@`.
- stdlib: sma.sl finds a block by a hash table (`sfree` of 20000 blocks took 2.3 s, now a few
  milliseconds); fixed: a freed block's entry stayed in the table and the last live one was
  forgotten (the entries were copied the wrong way), and a resize of the table read its new size
  from under its own arguments.
- stdlib: regex.sl: back-references `\1` to `\9` (what a group matched; the match fails when the group
  took no part in it; either case with REGEX_ICASE); one to a group not opened yet is an error.
- stdlib: `da_foreach` and `strlist_foreach`, block words like `foreach` over a dynamic array and a
  string list (the element, or addr and len, on top); `da_foreach NAME in ... end` names the index.
- stdlib: the words that take a callback (`map`, `sort_by`, `sort_records`, `da_each`, `da_map`,
  `da_filter`, `da_sort_by`, `dq_each`, `walk`, `gen_each`, `hm_each`, `iset_each`, `sset_each`,
  `smap_each`, `sm_each`, `sm_new_cmp`, `strlist_each`, `once`, `le_set_completer`) take a quotation,
  run with `qcall`: `q( name )`, a static block that is never freed, not `&name`.
- stdlib: tls.sl's result codes (`TLS_WANT_READ`, `TLS_WANT_WRITE`, `TLS_ERROR_SSL`,
  `TLS_ERROR_SYSCALL`, `TLS_ERROR`) are -2001 to -2005, not -1 to -6, which were errno numbers
  (dns.sl's `DNS_E_` codes are -1001 to -1007).
- stdlib: `sized_global`, `stack-effect` and `rstack-effect` reject a malformed number
  (`12x`) with an error at the token; `meta-collect-until` and `-including` name the stop
  lexeme at the end of the input; `br_read` keeps the error of a direct large read.
- stdlib: `is_native_stack_addr?` counts the frames of the callers and the argument,
  environment and program-path strings as on the stack, and with no stack limit
  (`ulimit -s unlimited`) takes the range from the stack pointer up, not false.
- stdlib: `getc` retries a read interrupted by a signal and returns -errno on an error (-1 is
  only the end of the input); `write_buf`, `ewrite_buf`, `putc` and `puti` write all they are
  given, retrying short writes and EINTR and waiting for the descriptor on EAGAIN.
- stdlib: `alloc`, `realloc`, `halloc` and `hrealloc` no longer return a failure: when no
  memory can be had they call the out-of-memory handler (`&word oom_handler!`, a word
  `[*] -> [*]`) if one is set, try once more, then print `out of memory: N bytes in WORD` to
  standard error and exit with status 1. `try_alloc` (address or -errno), `try_halloc`
  (pointer or -12) and `try_hrealloc` (0 on failure, the old block kept) never end the program.
- l2s: a `struct` field's width is honoured. `field NAME 1`, `2`, `4` or `8`,
  or `field NAME TYPE` with TYPE one of `i8 u8 i16 u16 i32 u32 i64 u64 ptr f32
  f64`: its `@` and `!` read and write that width (zero-extended, the signed
  types sign-extended, `f32` converted from and to a double) and nothing past
  it; before, every field's `@` and `!` read and wrote 8 bytes. A field of
  another width (3 bytes, 16 bytes) has no `@` or `!` but `NAME.FIELD.addr`,
  its address; calling its `@` or `!` is an unknown word with a help saying so.
  Every field in the repository is 8 bytes and is compiled as before. mem.sl
  has `f32@` and `f32!`.
- l2s: the warning `warning-implicit-compile-only` (`-W
  implicit-compile-only`), on by default: a word made compile-only only by a
  compile-only word it calls (not marked `compile-only`, `immediate` or
  `runtime-only`), which the program does not reach, is reported at that
  call; where the program
  reaches it, the call is the error, as before. Using an immediate word does
  not count, only the code it emits; a compile-only word in that code is
  reported at the immediate word, with a note naming it, and so is the error
  (it was at column 1 of the line). `-W no-NAME` turns a warning or lint off.
  The tests' compile-time helper words are marked `compile-only`.
- gvars.sl: every `global NAME` and `sized_global NAME BYTES` also defines
  `NAME!` (`[* | v] -> [*]`, stores v) and `NAME+!` (`[* | n] -> [*]`, adds
  n), one instruction each after the value; `v counter!` is `counter v !`.
  A global whose `NAME!` is another word's name replaces that word, as any
  definition does (a test's `global cell` is `futex-cell` now: `cell!` is
  core's). l2s compiles them as the stores and adds they are (`5 g!` is
  `mov qword [rel g], 5`, at -O3 too), and a private global's (`__g`, or one
  in a `private` block) are private with it. The repository's stores to its
  globals use them (`build/l2migrate --rule gvars`).
- `elif`: `c1 if A elif c2 if B else C end`, one `end` closing the chain;
  the condition between an `elif` and its `if` may hold whole blocks. An
  `elif` with no `if` after it, or outside an `if`'s block, is an error.
  control.sl has its own `elif` (`elif` can be overridden like `else`).
- The layout rule for else-chains is gone: an `if` after an `else` is
  always a block of its own with its own `end` (an `if` on an `else`'s line
  continued its chain, and the parser counted the `end`s that followed and
  adapted to them). A definition left an `end` short by such an `if` gets
  the help "did you mean `elif`?". The repo's code was ported with
  build/l2migrate, which rewrites old chains into `elif` ones as the old
  parser read them (it needs an l2s from before the change), and
  build/asm_same checked that every program's assembly stayed the same.
- The tools and editors take an `if` after an `else`, on its line too, as
  a block of its own with its own `end`, as the compilers do: `l2 fmt`,
  the Vim and Emacs indentation and `l2 docs` count no `end`s ahead, and
  the tree-sitter grammar has no `else_if_clause` (an `else_clause` holds
  the `if_block`, and an `if_block` its `elif_clause`s before its
  `else_clause`). An else-if chain is an `elif` chain.
- The tools and editors know `elif`: `l2 fmt` puts it at its block's level
  as `else` and takes the first `if` after it in its block as the chain's
  (a block in the condition has its own `if`s), one `end` closing the
  chain; the Vim and Emacs indentation do the same; the tree-sitter grammar
  reads an `elif_clause`, and it, Vim, Emacs, VS Code, lev, `l2 docs` and
  the language server highlight it; the language server's completion and
  VS Code have an if-elif-else snippet, and `l2 stack` and lev's stack at
  the cursor go on past it. `l2 docs` also counts the
  blocks of a line with an `else` better (an `if` after an `else` block's
  `end` on its line opens one).
- `build/asm_same` (`tools/asm_same.sl`) checks that two trees, or two
  compilers on one tree, write the same assembly for every program of the
  corpus, the tools, the libraries and l2s, every word of each (`--no-dce`):
  a check for a rewrite of the sources or a change to the compiler that must
  leave the code as it was.
- `build/l2migrate` (`tools/migrate.sl`) rewrites L2 source for a change of
  the syntax, token by token, every other byte as it was (`--check`, the
  default, lists the changes; `--diff`; `--write`), and lists what it cannot
  decide. Its rule `elif` turns the else-if chains the layout rule made
  into `elif` chains, as l2s's parser reads them.
- A `for` loop's index, counting up from 0: `N for NAME in ... end`
  names it (NAME pushes it), and `K loop-index` reads the loop K out from
  the innermost, named or not, through `with` blocks, `>r` cells, `match`,
  `try`, `if` and other loops; arr.sl's `upto` and `range` take a name the
  same way. A loop whose index nothing reads compiles as before.
  `?ret` returns a negative value from the word at once (dropping the
  counters of the loops it is in), `?fail "MSG"` throws one as an
  except.sl error record with the message. arr.sl's blocks (`foreach`,
  `upto`, `range`) count a `try` in their body as a block: its `end` closed
  theirs.
- l2c, the compiler in C (`main.c`), is retired: nothing in the build, the
  tests or CI builds or runs it, and `l2s` is L2's only compiler:
  - `selfhost/seed/` holds l2s's seed, committed: `l2s`, a static executable
    (l2s.sl's fixed point at `-O3`), and `l2s.asm`, its assembly, from which
    nasm and ld make the same compiler. `tools/bootstrap_l2s.sh` builds
    `selfhost/l2s` from it (each stage builds the next until one builds
    itself), and `tools/refresh_seed.sh` makes a new seed, needed only before
    `l2s.sl` uses syntax or a word the seed lacks. `selfhost/l2s`, built from
    it, is ignored by git;
  - `./build.sh` and `make` build `selfhost/l2s` from the seed, then the
    libraries (`libl2` is l2s's library; `L2_LIB_FROM` is gone), the tools,
    the benchmarks and the test runners with it (`make` needs no C
    compiler). `bin/l2c` is no longer made, and `make install` installs `l2s`
    and its man page `l2s(1)`, not `l2c`;
  - `./bin/test` and `make matrix` run one matrix, l2s's, with `test_seed`
    among its suites (`--target l2s` is taken, any other target refused);
    the suites that compared l2s with l2c compare it with results recorded
    in `tools/goldens/`. CI runs that matrix, and its timing jobs time l2s;
    the warnings and ASan jobs are gone;
  - `main.c` stays for now: `make l2c` (`build/l2c`, `build/libl2c.*`), `make
    asan` and `make warnings` build it by hand.
- `--debug` builds the program unoptimized in both compilers, as `-O0`
  whatever `-O` level is given: l2c folded constants, inlined small words
  and unrolled loops under it (a word gdb was to break in or step into
  could be gone into its callers), and both ran the assembly pass.
- Nothing about threads, coroutines or compile-time printing is tied to the
  stdlib's names any more:
  - at -O3 a called `:asm` word that writes rsp (a stack switch, as a
    coroutine library of a program's own does) keeps no value of its caller
    in a register across it; before, the values in the registers its body
    did not name were taken as kept and came back changed;
  - l2c no longer runs words named `puti`, `putu`, `putc`, `write_buf` and
    `ewrite_buf` at compile time by their names (a program's own word of
    one of those names was not run): their code runs, as l2s does;
  - eval catches a throw its code leaves through `eval_guard`, a word an
    exception library defines (except.sl does; eval.sl's gives none), not
    by looking up except.sl's internal names;
  - `depth`, `stack_bounds` and `is_stack_addr?` measure the data stack the
    code runs on: inside a generator or an async task they measured the
    thread's (depth gave numbers like -16092497601005). mem.sl's
    `stack_bounds_set` is how a coroutine library, the stdlib's or a
    program's own, tells them about its stacks; gen.sl and async.sl use
    it, and a `throw` caught outside a generator puts the `try`'s back;
  - a callback runs on any thread: threads.sl's threads each record their
    own C calls' stacks (two threads in `qsort` at once crashed), and a
    thread C started (`pthread_create`'s) gets a header and stacks of its
    own at its first callback (it crashed). The thread header is public:
    core.sl's `TLS_HDR_` constants and `tls_header`, for a threads library
    of a program's own.
- An l2s built by hand with `-D L2S_FULL_EVAL` opens itself to compile-time
  code: `l2s.NAME` calls l2s's own word NAME, and `l2s-eval` compiles a text
  into the program where it is called (at the top level at once, in a
  definition right after it). It carries its word table (about 1.5 MB more)
  and is as fast; the normal l2s has none of it and is unchanged. Compile-time
  code then does anything l2s can do, so build it only for sources you trust.
  The compile-time reference's `eval`, which neither compiler has, is gone
  from it.
- build.sh builds keystone (tools/build_keystone_static.sh) when
  tools/vendor/libkeystone.a is missing, so a fresh clone's tests of the
  keystone backend pass.
- Private names, in both compilers: a name a file defines is its own when it
  starts with `__` or is defined in a `private ... end` block (`private`
  alone on its line, its definitions indented). Other files cannot see it and
  may define one of the same name; macros expanding in other files still
  find their file's. `import PATH only A B` (and `import PATH as P only A
  B`) brings in only the names listed. The stdlib's names that are shared
  between its files but not part of its interface now start with one `_`
  (`_tls_lock`, `_try_push`, `_meta-runtime-source`, ...). l2fmt indents a
  private block, and the LSP finds the definitions in one. Fixed on the
  way: a `callback` in a file imported under a prefix defined `P.NAME.cb`
  while the file's references stayed `NAME.cb`.
- build.sh also puts the editor and the debugger in bin/ (bin/lev, bin/l2db).
- lev: windows are sized and moved as in vim: Ctrl-W `+ - < > _ |` (with a
  count before or after Ctrl-W) and `=`, `:res [N]` and `:vert res [N]`
  (`:vert sp` splits as `:vs`); Ctrl-W `x` exchanges a window with the next,
  `r` and `R` rotate the ones in a row or column, `K J H L` move one to an
  edge of the screen. Each window keeps its share of its row or column when
  the terminal changes size and is never less than a line of text and its
  status line high (a column wide); a split without room for two is refused.
  Fixed on the way: the │ beside a split window on the left was drawn along
  its last window only, a count before Ctrl-W was dropped, Ctrl-W h j k l
  typed ahead of a redraw went by the windows' old places, and a status
  line's cut name ran into the cursor's position.
- lev: `:help [TOPIC]` (`:h`, F1) shows the help in the window, q puts back
  what it showed: the modes, each mode's keys and the `:` commands listed
  from the keymaps and the command table (a script's with what `key-doc` and
  `command-doc` say), the script words from lev's source; `:help gU`, `:help
  :w`, `:help cursor!` go to their lines. Fixed on the way: insert mode's
  Ctrl-U read memory at the cursor's offset, `<Insert>` mapped nothing, `:e!`
  freed the jump list's marks, and f or Ctrl-W in a terminal's window took
  the next key as a key typed to its program.
- The stdlib is thread-safe. What it kept in static memory is in a block of
  each thread's own, `tls` (core.sl, TLS_SIZE bytes): the innermost try and
  the deferred words, rand's state, the running async scheduler and
  generator, the buffers of int>str, uint>str, utc_string and the path,
  stat, float and sha256 words, json's and regex's last error, getc's byte,
  bw_stdout's writer and the process, pty and signalfd scratch. List
  literals are built on a capture stack of the thread's, and depth,
  stack_bounds and is_stack_addr? measure the thread's data stack. hma.sl's
  heap, slab.sl, sma.sl and regex's compiler and matcher take a lock, and
  tz.sl's first zone load too. Until the first thread_spawn none of it
  costs more than a test of a flag (`l2_tls_on`, which the compilers
  emit); after it each thread's GS base is a header of its own
  (threads.sl). puti, putu and putc build their text on the native stack.
- Removed: `mem` and the runtime's `persistent` and `print_buf` buffers
  (and `list_capture_tmp`): their users are on `tls` now. The runtime
  reserves the main thread's block, `__tls_main`, with the stacks.
- -O3 (l2c and l2s): a word with a register body reached through its stack
  wrapper (`&w call`, thread_spawn, a quotation) counted its arguments'
  cells in `depth`: the wrapper now pops them before the call.
- l2c's keystone backend: an fs:/gs: operand lost its segment (keystone
  makes the absolute address rip-relative): such an instruction is encoded
  by the native encoder (l2s's keystone path keeps the native bytes).
- tests/general/threads_state.sl: eight threads at once through the
  stdlib's per-thread state.
- l2s: an apostrophe in an `:asm` body's comment after a definition with a
  `with` around a loop, or with an `if`, was an unterminated character
  literal: the scans matching blocks' ends went on past a `preserve` or
  `priority` line into the body, and the rstack check's lexed the body as
  tokens. tests/general/asm_comment_after_block.sl.
- libl2s: `l2_words_mark` and `l2_words_forget FROM TO` (libs/l2.h): the
  definitions made between two marks taken away, later evals seeing the ones
  they hid (libl2c: stubs, 0). lev's `:unload` (and a failed `:source`) takes
  away the words the script defined.
- evloop.sl: `ev_sched_run [loop sched] -> [sched]` runs async.sl's tasks on
  the loop (in place of sched_run): a task waiting on a descriptor or timer
  waits in epoll, the loop's other watchers run meanwhile and may spawn
  tasks; a descriptor epoll refuses (a regular file) is ready at once.
- libl2s's eval: a throw its code does not catch ends that eval
  ("[error] eval: uncaught error: MSG", l2_eval_last_failed set), not the
  program (exit 70). The eval's code runs inside a try of the program's
  except.sl (found in its word table), whose catch is in lib-run, so the
  library's state is put back as after an exit. lev: one thrown at a script
  file's top level is reported and what the script registered is undone.
  (libl2c's eval, frozen, still ends the program.)
- l2s: a library a flags pragma's `-l` names by its path (lev's
  `-l ../build/libl2.a`) is among the output's inputs: changed, the program
  is linked again (it stayed "up to date").
- Packages: `l2 add URL [NAME] [--ref REF]` (a git repository cloned into
  `deps/NAME`, a `# dep` line and `flags "-I deps"` in project.sl), `l2.lock`
  (each dependency's commit), `l2 deps`, `l2 update [NAME...]`, `l2 remove
  NAME`; a build fetches what deps/ lacks; a dependency's own dependencies
  go to the same deps/. tools/l2tests/test_packages.sl.
- `l2 db`: l2db, a debugger written in L2 (`tools/l2db.sl`) on ptrace:
  breakpoints on words and lines, run, continue, step, next, finish, stepi,
  where, the data and return stacks, regs, x, list. `libs/elf.sl` reads an
  ELF program's sections, symbols and DWARF line table, and decodes L2's
  labels (`elf_word_name`, l2prof's before). tools/l2tests/test_l2db.sl.
- lev: scripts' modes (`mode-define`, `mode-map`, `mode-enter`, `mode-leave`,
  `mode`: a mode's keys first, the others normal mode's, Esc leaves it) and
  `keys` (keys handled as if typed). An error thrown by `:l2` code is
  reported (the code runs as a quotation inside a try, as a map's); it ended
  lev before.
- lev: `:db [ARGS]` (the file in l2db, in a window; each stop shown in the
  file's window, by an OSC 51 `show` request), `:break` (a breakpoint at the
  cursor's line, sent to it).
- `l2 lev`: lev, a modal editor in L2 (`tools/lev.sl`). Normal, insert and
  visual modes with vi's keys: counts, motions, operators on motions and
  text objects, the undo tree, `.`, registers, marks, macros, search and
  `:s` with regex.sl, split windows, the ex commands for files and
  buffers, L2 highlighting. Keymaps map key sequences to quotations.
  `--screen`/`--keys` run it without a terminal; tools/l2tests/test_lev.sl.
- lev knows L2 files through libs/l2lsp.sl's analysis: the stack at the
  cursor, the compiler's diagnostics checked in the background as the typing
  pauses (`:check`, `]d`, `[d`), `K` (a word's effect, place and comment),
  `gd` and Ctrl-O, `:fmt`.
- lev is scripted in L2: built with l2s's eval and `--word-table`, it evaluates
  `~/.config/lev/init.sl` and `plugins/*.sl` (`-u FILE`), `:source`, `:l2`;
  scripts map keys (`nmap`, `vmap`, `omap`), define commands (`command`,
  `cmd-arg`), set timers (`after`) and edit through the editor's words; their
  output is shown, their errors reported.
- lev runs programs in windows on pseudo-terminals: `:term`, `:repl`,
  `:run`, `:test`; typing to them in insert mode, Enter on a FILE:LINE:COL
  line goes there; `:doc WORD` shows a word's effect, place, comment and
  source; `:send` types the definition at the cursor (or a range) to the
  REPL. text.sl: `tb_mark_saved`.
- lev: Esc or Enter on a line autoindent indented, with nothing typed
  after the indentation, takes it away; `i{` of a block whose braces end
  and start lines is linewise (`di{` leaves `{` and `}`); `:>` and `:<`;
  a jump list (Ctrl-O back, Tab forward, over `G gg / ? n N * # % { } H M
  L`, marks, `:N` and `gd`), its places marks that follow the edits;
  a script's maps, commands and timers are recorded as its own: sourcing
  it again replaces them, `:unload FILE` (or an error in the script) takes
  them away and puts back the ones they replaced.
- l2docs: `E` opens the entry's file at its line in lev, `R` runs an
  example (the terminal handed to it; under `--screen` its output is
  shown under its entry).
- lev: scripts' hooks (`"write" q( ... ) on`, and `"open"`: a file's buffer
  first shown), owned as their maps are; `pane` (a window of text) and
  `run` (a program in a terminal window) for scripts; `:docs [QUERY]` runs
  l2docs in a window, its `E` opening the entry's file in lev (an OSC 51
  request, vt.sl's `vt_take_requests`, when `LEV_TERM` is set: lev's
  terminals set it, and `TERM=xterm-256color`).
- `libs/vt.sl`: a terminal emulator's screen. xterm's escape sequences
  (cursor moves, erasing, insert and delete, scroll regions, SGR colours
  in 16, 256 and 24 bits, the alternate screen, the modes, the reports) on a
  grid of cells, UTF-8 with wide characters, a resize, the lines that scroll
  off kept, the screen as text. lev's terminal windows draw through it, in
  the program's colours, so full-screen programs run in them; they show no
  line numbers, and their programs are told the window's size (they were
  not after a split).
- The REPL's `:autostack [on|off]` (or `L2_REPL_STACK=1`) shows the stack
  after each line run, in l2c and l2s; lev's `:repl` turns it on.
- lev: `:expand` shows the line's macro expansions, `:rename NEW` renames the word at the cursor in the L2 buffers open
  (uses, `&NAME`, the definition, its effect comment), `:fix` applies the
  compiler's fix (`--diagnostics-format json`'s `fixes`) on the line.
- text.sl keeps where its lines start, as far as asked for, forgetting
  the lines after an edit: `tb_line_start` is O(1) and `tb_line_of` a
  binary search once known (lev drew line 60000 of main.c in 1 s, now
  in 20 ms). lev keeps the highlighter's state at every 256th line,
  `keyword?` is a map, and in a text over 100 KB the stack line waits
  for the typing to pause.
- tree-sitter-l2: `try_block` (except.sl's `try`, with a `catch_clause` or
  a `finally_clause`), highlighted, folded and indented.
- l2c's eval library lets the compile-time VM's lock go when an eval
  returns to the program that linked it: a quotation or a word eval made,
  called by the program's native code between evals, waited for the lock
  for ever (test_eval_calls.sl).
- l2c's eval library: a stub for a word pointer no longer makes its page
  writable while another thread may be running a stub on it (a crash of
  threads under eval, now and then under load); the stubs read their words
  from a writable page beside the code.
- A flags pragma's `-L` directories, and `-l` libraries named by a relative
  path with a `/`, are relative to the file (as `-I` already was), in l2c and
  l2s.
- text.sl: an undo group open with no change yet does not make the text
  modified (`tb_modified?`, and what `tb_save` records as saved).
- `libs/tui.sl`: the mouse's three buttons, releases and drags with the
  modifiers (`tui_mouse_button`); bracketed paste (`tui_paste`), focus
  reports (`tui_focus`) and the kitty keyboard protocol
  (`tui_kitty_keys`: Ctrl-I apart from Tab); 24-bit colours (`tui_rgb`,
  written as the 256-colour palette's nearest unless COLORTERM says
  otherwise, `tui_truecolor`); `TUI_STRIKE`, `TUI_UNDERCURL`,
  `TUI_UNDERLINE2`; the cursor's shape (`tui_cursor_shape`); the window's
  title and the clipboard over OSC 52 (`tui_title`, `tui_clipboard`);
  widths from unicode.sl; `tui_split`, `tui_percent`, `tui_hline`,
  `tui_vline`, `tui_popup`, `tui_menu_place` and `tui_menu_draw`.
  `libs/tui_ev.sl` gives the keys, resizes and a lone Esc from an
  evloop.sl loop.
- `libs/text.sl`: a text buffer for an editor. A piece table (the file as
  read and an append buffer) with the newlines of each piece, so edits and
  line <-> position cost O(pieces); marks with a gravity that follow
  edits; an undo tree (`tb_undo`, `tb_redo`, `tb_redo_branch`, groups);
  listeners called with each change (for an LSP client); `tb_find` and
  `tb_regex_find`; `tb_save` writes beside the file and renames it over,
  keeping its mode and owner, and `tb_changed_on_disk?` notices another
  writer.
- `stdlib/pty.sl`: pseudo-terminals. `pty_spawn` runs a process.sl command
  on a new one of the size given (its own session, the slave as its
  terminal), `pty_resize` and `pty_size`, `pty_read_all` reads its output
  until it ends, `pty_open` gives the two descriptors.
- poll.sl's `wait_fd`, `timerfd_read` and `eventfd_signal` keep their
  buffers in locals, and evloop.sl empties its list of ended watchers in
  place: no mapping made and freed for each wait or each turn of the loop
  (the leak checker's counts no longer depend on timing).
- `stdlib/evloop.sl`: an event loop on epoll that runs a quotation per
  event: descriptors (`ev_on_fd`), timers (`ev_timer`, one-shot or
  repeating), signals (`ev_signal`), file changes (`ev_watch`) and children
  (`ev_child`); `ev_cancel`, `ev_run`, `ev_run_once`, `ev_stop`. Under it,
  `stdlib/signalfd.sl` (`sig_block`, `sig_unblock`, `signalfd_new`,
  `signalfd_read`), `stdlib/inotify.sl` (`inotify_add`, `inotify_read`,
  `inotify_next`, the `IN_` bits) and process.sl's `pidfd_open` and
  `pidfd_reap`. async.sl's `async_sleep_ms` waits on a timer.
- libl2c's eval: `pick` in a word native code called (a quotation reached
  through `qcall`'s jump) read 0 below the word's own cells; it reads the
  native stack's, as the other stack words do.
- `l2 fmt`, Vim and Emacs indent the body of a `q( ... )` quotation.
- `stdlib/unicode.sl`: terminal widths (`uc_width`, `str_width`), extended
  grapheme clusters (`grapheme_len`, `grapheme_next`, `grapheme_count`,
  `grapheme_width`; every case of GraphemeBreakTest.txt passes) and the
  simple case mappings (`uc_upper`, `uc_lower`, `uc_fold`, `utf8_upper`,
  `utf8_lower`, `utf8_fold`, `utf8_eq_ci`). `tools/gen_unicode.sl` writes
  its tables (`stdlib/unicode_tables.sl`, Unicode 15.1) from the Unicode
  Character Database, and with `--break-test` the conformance test.
- `stdlib/quot.sl`: quotations, code with the values it captured.
  `q( BODY )` is static (no allocation, nothing to free); `q( a b | BODY )`
  copies the with locals named into it; `curry`, `compose`, `quot` (a word
  pointer), `qcall`, `qlen`, `qfree`; boxes (`box_new`, `box@`, `box!`,
  `box_free`) to share a value that changes.
- `stdlib/except.sl`: `try ... catch ... end`, `try ... finally ... end` and
  `throw` as library words (the compile-time control-frame API; no compiler
  change for the blocks). A throw goes back to the innermost running try
  from any depth with the data, return and native stacks as they were at
  its `try`, after running the deferred words of the defer.sl funcs it
  leaves; errors are codes or records (`err_new`, `throw_msg`, `err_code`,
  `err_msg`, `err_is?`, `err_free`), `rethrow`, an uncaught error is
  reported and exits 70. async.sl tasks each have their own innermost try.
  defer.sl's count of running funcs moved to core's persistent cell 24.
  `l2 fmt`, Vim and Emacs indent `try`/`catch`/`finally` in a file naming
  except.sl and defer.sl's `func ... fend` in one naming defer.sl; the
  highlighters know the words.
- A `returns-twice` modifier marks a word whose call may be gone on from
  again (core's `get_addr`, except.sl's `__try_save`): `-O3` compiles a
  word calling one as `-O2`, in l2c and l2s (it knew `get_addr` by name).
  `noinline`, `noreturn` and `returns-twice` are allowed in a
  `ct-definition-register-source` text.
- debug.sl's `try` (a word run in a forked child, as a flag) is renamed
  `try_call`, leaving `try` to except.sl.
- A `noreturn` modifier after a definition (`word ... end noreturn`,
  `:asm ... ; noreturn`) says a call of the word ends its path: the stack
  effect check, `--check-rstack` and the `unreachable` lint read it, in l2c
  and l2s. The stdlib marks `exit`, `die`, `abort` and `abort_msg` so; the
  compilers no longer know those four by name (a program's own fatal-error
  word is now followed as they are).
- l2s is the main compiler: the `l2` command runs it (l2c when there is
  no l2s; `--compiler l2c`, `--l2c`, `L2_COMPILER=l2c` or a `# compiler: l2c`
  line in project.sl choose l2c) and `make` builds the tools with it. l2c is
  frozen (bug fixes; new features go into l2s) and builds l2s from a fresh
  checkout.
- `l2 fmt` knows the test library's blocks (`test`, `test-each`, `property`,
  the fixtures) and the words a file makes block openers, so the test
  suites format cleanly; a line opening several blocks is one level, a
  match clause's body is one level in from its pattern, an else-if chain
  closed by several `end`s is read as the compilers read it (nested ifs),
  `begin` closes only with `again`, `'"'` starts no string, and the spaces
  ending a line inside a string are kept (they were stripped, changing
  the string). The Vim and Emacs indentation follow the same rules. The
  test suites are formatted.
- An unknown word's "did you mean" hint no longer offers a word that
  replaces every character of it (`K`: "did you mean '!'?"), in l2c and
  l2s.
- `l2 docs` has a Files tab (the library's files by their header comments,
  each one's entries as links) and an Examples tab (`examples/*.sl`: the
  header, the library words it uses, the source in colour), both in the
  search over every tab and off a terminal (`--tab files`, `--tab
  examples`); `y` and `n`, `e` or `f` copy the entry's name, effect or
  file and line to the terminal's clipboard (OSC 52); `--query TEXT`
  starts with a search; the tab bar uses short names when the long ones
  do not fit.
- `l2 docs` navigation: `{` `}` go to the previous or next file (the
  library), category, section or tab (Everything), and in a text or an
  entry to the previous or next heading; `m` and a letter set a mark, `'`
  and the letter go back to it; `:` goes to an entry by its name; the
  library's names in the references' entries and in a word's description
  are links too. The mouse switch moved from `m` to `M`.
- `l2 docs` on a terminal 150 columns wide or more shows the list and the
  selected entry side by side; `--theme dark|light|none` chooses the
  colours (none, bold, dim, underline and reverse only, is the default
  when `NO_COLOR` is set); the status line ends with the selection's
  place in the list.
- `l2 docs`'s detail view of a word: the source in syntax colours
  (keywords, strings, numbers, comments, stack effects), the stack effect
  drawn as two columns (what it takes and leaves, the top first), and links:
  the library words it calls, those that call it and its file's other
  words; Tab and Shift-Tab select one, Enter follows it, Backspace goes
  back. `libs/tui.sl`'s views take spans of their own attribute in a line
  (`tui_view_span`, `tui_view_span_clear`).
- `l2 docs`: the library knows more kinds (inline words, compile-time words,
  consts, globals, structs and externs besides words, macros and `:asm`
  words), shown in a kind bar over the list with each kind's count (`<` `>`
  or a click choose one; `kind:` matches a kind's name exactly). A search
  that finds nothing matches names loosely (`strcat` finds `str_cat`,
  its letters highlighted, `(fuzzy)` in the header); Up and Down in the
  search line go through the searches before; a seventh tab, Everything,
  searches every tab at once (a text's lines too), also off a terminal
  with `--tab all`.
- l2c reports an unknown word for a const used before its declaration
  when a later use has made its macro, as l2s does (it emitted a call nasm
  could not resolve).
- `l2test --flags` leaves an `-O1`, `-O2` or `-O3` out for a case built
  with `--fast-build` (which the compilers refuse with them), so the
  matrix's -O2 and -O3 runs pass again.
- An object's or a library's `--debug` build (`--artifact obj`, `shared`,
  `static`, `module`) carries its own DWARF information, as a program's
  does: its words named (`.debug_info`), their source lines
  (`.debug_line`) and `.debug_frame`, with their relocations, written by
  the own assembler (native or keystone) instead of going to `nasm -g`;
  gdb finds a linked module's lines as with nasm's. Both compilers.
  l2s's crash table of a library no longer names `_start`, and a program
  is linked again when an imported module's object changed (l2s said it
  was up to date).
- l2s's `--backend keystone` assembles with keystone for real (it went to
  nasm, "l2s has no keystone encoder"): its own assembler has keystone
  encode each instruction that names no symbol, as l2c does, through the
  helper that calls C at compile time (linked with
  `tools/vendor/libkeystone.a`); without keystone it goes to nasm, saying
  why. The matrix runs the corpus with `L2_BACKEND=keystone` for both
  compilers.
- l2c takes `--library-dce` (a library holds only the words its preserved
  words reach) and `--extern-runtime` (a library's runtime labels, the
  stacks, `print_buf` and the rest, are the program's that links it), as
  l2s does; both are in its build cache key. The help lists of the two
  compilers now name the same options: l2c's gained `-L`, `-Wl,`,
  `--library-dce` and `--extern-runtime`, l2s's `--sysv-wrappers`,
  `--verbose` and `-O1` to `-O3`; `--docs`, `--no-cache`,
  `--no-auto-inline`, `--no-events-json`, `--temp-dir`, `--fast-build` and
  `--c-abi` (module too) say what they do. The README's options paragraphs
  follow the option changes above.
- `--help` with another option (before or after it) prints that option's
  detailed help, with what it is used with and examples, instead of the
  list: `l2c --help --check`, `l2s -O3 --help`; `--help --help` is
  `--help`'s own, and an option there is none of is refused (exit 2). The
  texts are the same in both compilers (test_c_flags checks every option
  `--help` lists). `--check-references` (so `--check`) dropped the warnings
  reported before it, lints included, even when it found nothing; they stay
  now. l2c's `--help` had a stray line of `--events-ring`'s. Both compilers.
- `--events-ring` is gone from both compilers, their help and the docs (it
  was checked and ignored: neither keeps a replay ring); it is an unknown
  option now.
- `--check` checks everything that is checked without running the
  program: every definition's words (as `--check-references`) and the
  return stack's effects (as `--check-rstack`), with the stack effects and
  C functions' arguments, checked always. It refuses the options that build
  or run (`-o`, `--emit-asm`, `--emit-ir`, `--emit-tokens`,
  `--ct-run-main`, `--script`, `--leak-check`, `--watch`) and the ones that
  turn its checks off (`--no-stack-check`, `--no-extern-type-check`,
  `--fast-build`). Warnings leave its exit status 0, unless `--Werror`.
  l2test gives no output path to the cases it compiles with `--check`.
  Both compilers.
- The last `-O` given counts (`-O0` won over any other before, wherever
  it came), and `-O4` and the like are unknown options in l2s as in l2c.
  `--fast-build` with `-O1`, `-O2` or `-O3` is refused, and so is
  `--hot-words` with `--fast-build`, `-O0` or `--no-auto-inline`, where
  nothing is inlined (it was read and ignored). Both compilers.
- The options that print something and exit win over the rest of the
  command line, whose options are then not checked, in a fixed order:
  `--help`, `--version`, `--explain`, `--check-integrity`, `--docs` (and
  `--docs-query`), `--clean` (the first one given won before, and a build
  option's error before it stopped it). `--docs FILE` lists the documented
  words of FILE and of the files it imports (looked for as a compile looks
  for them), instead of the stdlib's. Both compilers.
- `--clean [SOURCE]` removes only the files the compilers write in the temp
  directory: the build cache (`.l2cache`), the REPL's `repl.sl`, and per
  stem `.asm`, `.lock`, `.ctrun`, `.ctrun.asm`, `.ctrun.o`, `.cfg.dot`,
  `.link_src`, the parallel assembly's `.partN` files, and `.o` (when the
  stem's `.asm` is beside it). With SOURCE, only that source's files. The
  directory goes when nothing is left in it. It removed everything but a
  short list before: at the repository's root, the libraries and tools in
  `build/`.
- `-v` alone is `-v 1` (it took the next argument as its level: `-v
  --no-cache` failed), `-v N` and `--verbose N` take N only when it is a
  number, `-vv`, `-vvv` and `-vvvv` are the levels 2 to 4, and a level
  outside 0 to 4 is refused. `--docs-query Q` alone is `--docs` with the
  query (it was ignored), and the last query given counts, before or after
  `--docs`. Both compilers.
- Options that contradict each other, or mean nothing with the artifact
  asked for, are refused by both compilers alike (exit status 2, `[error] A
  cannot be used with B: REASON`), where one side was dropped before:
  `--strip`/`--small` with `--debug`; `--run`/`--dbg` with `--emit-asm`,
  `--emit-ir`, `--emit-tokens` or `--leak-check`; `--dbg` with `--run`;
  `--profile` and `--pie` with a library or an object; `--strip`, `-l`,
  `-L`, `-Wl,` and link files with `--artifact obj`, `static` or `module`;
  `--repl` with the options that build or run; `--ct-argv` without
  `--ct-run-main`, `--script` or `--leak-check`; `--extern-runtime` and
  `--library-dce` with a program. l2s's `--ct-run-main --artifact shared`
  crashed (exit 139) and is refused as in l2c. `--c-abi` names `module` among
  the artifacts it takes. A flags pragma's options are not checked.
- The REPL (both compilers) keeps output that ends without a newline: `1 1 +
  puti` printed `2` and the prompt's redraw wrote over it. The line editor
  (main.c's and `stdlib/linedit.sl`'s, so any program on it) starts the
  prompt on a line of its own when the cursor is not at the start of one. In
  l2s's REPL a string is its address and length, as in a program and in
  l2c's REPL: `"ab" drop c@`, `str_copy` and `str_cat` failed there with a
  stack underflow.
- `libs/tui.sl` is a library for terminal interfaces: raw mode (restored by
  tui_end, on SIGINT, SIGTERM, SIGHUP and SIGQUIT and around Ctrl-Z), the
  alternate screen, the terminal's size and SIGWINCH, keys decoded (arrows,
  PgUp/PgDn, Home/End, F1-F12, modifiers, Alt, UTF-8, SGR mouse clicks and
  the wheel), a screen of cells with attributes and colors that a render
  redraws where it changed, display widths (wide and combining characters,
  tabs), word wrapping, and widgets: a list with a selection and a
  scrollbar, a wrapped text view with highlighted search, a line editor,
  tabs, bars with key hints and boxes. `l2 docs` is now the documentation
  explorer on it (`tools/l2docs.sl`, `build/l2docs`, installed with the
  other tools and the texts it shows), as the Python compiler's was: tabs
  for the library's words, the language reference, the compile-time
  reference, the Q&A, the philosophy and the license; a search as you type
  (field terms, `-TERM`, phrases), a detail view (the word's effect, cells,
  file and line, comment and source; a section's text), filters by kind,
  cells and file, `$EDITOR` at the word's line. Piped, it prints the
  entries the query finds, a line each; `--screen ROWSxCOLS --keys KEYS`
  prints the screen after the keys, without a terminal. `l2c --docs` and
  `l2s --docs` are unchanged.
- `./build.sh` (new, in the root) builds `bin/l2c`, `bin/l2s` (to its fixed
  point, when its sources or the stdlib changed) and `bin/test`, each only when
  its inputs changed; `./bin/test` (`tools/testsuite.sl`) runs the whole test suite, the
  matrix with l2c and then with l2s, after `build.sh` (`--no-build` skips it;
  `--target l2c|l2s|both` and the matrix's options). It compiles itself again
  when `tools/testsuite.sl`, the stdlib or `build/l2c` is newer than it, and runs the new
  build with the same arguments.
- README, CONTRIBUTING, docs/reference.md, the tutorials and selfhost/README
  describe two compilers, l2c and l2s: the Python compiler's sections (its
  daemon, its documentation server, its asm cache, `L2_CT_RUN_VM`) are gone,
  and Python is optional (gdb's helper and libl2's Python bindings; their test
  is skipped without Python). `--events-ring N`'s help says what it does in
  both compilers: the value is checked and ignored, as no events are kept for
  replay.
- The Python compiler is gone: `main.py`, `l2_main.py`, `l2_client.py` and
  `docs.py` are deleted (frozen since 2026-12-06, run by no test or CI job
  since 2026-12-18). Its compile-time reference, Q&A and philosophy texts are
  `docs/compile_time_reference.txt`, `docs/faq.txt` and `docs/philosophy.txt`;
  test_c_stack_check reads the effects it documents from the first.
  `--docs-serve` and `--docs-html` are unknown options to l2c and l2s now
  (they pointed to `main.py`), `l2 --compiler python` says the compiler is
  gone, and l2c's help describes `--check-integrity` as what it checks.
- `l2 fmt`, and the vim and emacs indentation, take an `if` after an `else`
  on its line as the chain's (`else COND if`, closed by one `end`) only in
  the else's own block, as the tree-sitter scanner does: the `if` of `1 if 2
  else 3 end 4 if` opens a block of its own, which they missed before
  (`stdlib/argparse.sl`, `bigint.sl`, `csv.sl`, `time.sl` and `url.sl` are
  format-clean now).
- `selfhost/l2s_ssa_c.sl` (l2c's SSA form and table encoder in L2) is
  source, edited by hand alongside main.c: `tools/gen_l2s_ssa.py` and
  `tools/l2s_ssa/` (its C-to-L2 translator, on pycparser) are gone, and so is
  test_selfhost's check that the file is the translation of main.c.
- `build/l2tests/l2test --golden-asm PROGRAM.asm SOURCE.sl` prints the view a
  `NAME.asm.golden` file holds, as `tools/golden_asm.py`, now gone, did;
  `tools/golden.py`, which no test used any more, is gone too.
- `tools/gen_x86_table.sl` writes main.c's x86-64 instruction and register
  tables from a NASM 2.16.03 source tree (`--nasm-src DIR`, `--check`,
  `--print`), as `gen_x86_table.py`, now gone, did: the same tables, byte for
  byte.
- `tools/gen_linux_sl.sl` writes `stdlib/linux.sl` from `syscall_64.tbl`, the
  same file `gen_linux_sl.py`, now gone, wrote.
- `make man` runs `tools/gen_man.sl` (built into `build/gen_man`), which
  replaces `gen_man.py`: l2c(1) comes from `build/l2c --help` (no longer from
  the Python driver's options), l2(1) from `build/l2 --help`, with a
  command's continuation lines joined to it (`l2 debug`, missing before, is
  there). `make install` needs no Python. `gen_l2c_help.py` and
  `gen_diag_codes.py` are gone: main.c's help and diagnostic tables, and
  l2s.sl's, are edited by hand.
- No test or CI job needs Python. `test.py` is gone (`tools/l2test.sl`,
  `build/l2tests/l2test`, is the corpus runner), and so is
  `requirements.txt` (`tools/fetch_keystone.sh` vendors libkeystone). The
  sanitizer sweep and the benchmarks are L2 programs: `tools/sanitize_sweep.sl`,
  `tools/bench_runtime.sl` and `tools/bench_compile.sl` (`make
  build/sanitize_sweep build/bench_runtime build/bench_compile`), with the
  options and output of the Python ones they replace (`bench_runtime` still
  takes `--l2c`, and ignores it). CI runs on `buildpack-deps:trixie`, without
  pip, and runs the matrix through l2s as well as l2c.
- The `l2` driver is an L2 program, `tools/l2.sl` (built into `build/l2` by
  `make`; the checkout's `./l2` is a shell script that runs it, building it
  with `build/l2c` when it is missing or older than its source), and has no
  Python left. It takes the compiler from `--compiler l2c|l2s|PATH` (or
  `--l2c`, `--l2s`), `L2_COMPILER`, or a `# compiler: l2s` line in
  `project.sl`, and l2c without them; it no longer runs `main.py`. `make
  install` installs the driver, and l2s beside the stdlib (`PREFIX/bin/l2s`;
  its `--version` reads the install's `COMMIT`, as l2c's does). In a checkout,
  `l2 test` without arguments outside a project runs the repository's suite.
  `process.sl` has `cmd_exec`, which replaces the program with a command,
  and `cmd_spawn_fds`, which starts one with the descriptors given as its
  stdin, stdout and stderr.
- `regex.sl` has look-arounds, `(?=...)`, `(?!...)`, `(?<=...)` and `(?<!...)`
  (a look-behind of a fixed width, as Python's), and `(?P<name>...)` groups.
  `tools/l2tests/test_editors.sl` checks the VS Code grammar's patterns with
  it, no longer with Python's `re`. `l2 fmt`, and the vim, emacs, VS Code and
  tree-sitter support, indent `upto` and `range` blocks.
- `make matrix` runs `tools/matrix.sl` (built into `build/l2matrix`), which
  replaces `run_test_matrix.py`: the same suites, options (`--target l2s`,
  `-j`, `--only`, `--timeout`, `--list`, `-v`; `MATRIX_ARGS` in make) and
  table. Each suite's output goes to `build/matrix/logs/NAME.log` while it
  runs, kept when the suite does not pass.
- The language server, the formatter and the coverage and profile reports
  are L2 (`libs/lsp.sl`, a library for language servers, with
  `libs/l2lsp.sl`; `libs/l2fmt.sl`, `libs/l2cov.sl`, `libs/l2prof.sl`), in
  place of the Python tools. l2c's columns count characters, as l2s's do.

- Return stack effects, continued: a `...` named after the data stack's top
  input counts that many cells (`#rpick [* | n] -> [* | x]  R: [*, n ... | x]
  -> [*, n ... | x]`), known where a literal comes before the call (`2 rpick`
  reaches 3 cells; before, rpick reached none as far as the check knew, and
  fn.sl's two words that read their caller's list now say so). Under
  `--check-rstack` a word's prologue adjusts the r13 it saves by its declared
  effect (`sub qword [rsp], 8`), and its returns compare without adjusting
  r13. In l2s, a `rstack-effect` after the word's code writes that
  adjustment into the code: it used to turn the word's check off. l2s also
  reads a word's own R: effect again after following its callees, which
  could leave a callee's. `l2 fmt` keeps an R: effect's two spaces and tidies
  its sides.
- Return stack effects: a word that uses its caller's return stack says so in
  its comment, with an `R:` effect after the data stack's
  (`#>r [* | x] -> [*]  R: [*] -> [* | x]`, `#index [*] -> [* | n]  R: [* | n]
  -> [* | n]`), or in cells with `rstack-effect NAME IN OUT`
  (`ct-definition-set-rstack-effect`); `...` makes it unknown. l2c's and l2s's
  `--check-rstack` check each word, `:asm` ones too, against it: the net change
  and how far into its caller's return stack it reaches (an `r@` of the caller's
  loop counter, `rswap`), which a word without an `R:` effect must not do. A
  call is followed with the callee's effect, the run-time check lets a return
  leave what the word declares, and the compile-time VM keeps those cells (l2s's
  dropped every cell a word left). core.sl's `>r`, `r>`, `r@`, `rdrop`, `rswap`
  and `rpick` declare theirs, in place of the fixed list of names the checkers
  and the loop unroller had. The Python compiler reads none of it.
- nasm builds of programs that import meta.sl (`--backend nasm`, and
  `--leak-check`, which assembles with nasm): l2c and l2s define
  `l2_source_catalog` in the file, so meta.sl's `extern l2_source_catalog:weak`
  is made a comment there (NASM 2.16 stopped with "label inconsistently
  redefined").
- l2s reads as l2c in two places it stopped at: ct-parser-set-pos back into
  an import the parse has finished reads it again from there and then each
  importer's text after its import (each import keeps its importer's state
  after it, and the reader put back in its text has them below it: an
  input's frame names the file read after it); an inline word's body the
  rewrite rules in force at its definition would change is made, when the
  rules change, the text they make of it, which its uses and a run at
  compile time read with none (it was an error: "l2s cannot read this
  body").  An inline word read while token hooks run is still that error
  when the packs or hooks change.
- libl2c's eval gives back an eval's top-level code once it ran, as
  libl2s's does (its `<top>` definitions, their ops' names and labels, its
  tokens, the parser's copy of its text, its path and file spans: about
  0.5 KB an eval was kept) when reading it changed no word, ran no
  compile-time code and expanded nothing; the names' cached lookups are
  forgotten.  The eval leak test allows 256 bytes an eval (it was 1 KB).
- Fixes in l2c and l2s: the optimizer's rules put in or take out only the
  stdlib's words of their names (a word of the program's own named `inc`,
  `dec`, `dup`, ...: `word inc 1 + end` had its `1 +` rewritten to a call
  of itself); a word's effect comment on its own line is read past its
  string and character literals (a `#name [..] -> [..]` in a string there
  was taken for it); `--leak-check`'s tracer passes a SIGTRAP on to the
  program (an `int3` ended nothing: the program went on), in a process it
  forks too (exec stops are the tracer's events).  In l2c: compile-time asm
  calls a function its body declares `extern` at its address in the
  compiler (eval.sl's words run at compile time with `-l build/libl2s.a`);
  `--artifact obj --backend native` lays out a short jump after a jump
  table itself (each instruction was sized at 0 with its labels placed: a
  `loop` out of reach, the object left to nasm).  In l2s: a control word's
  override is the name's (an `else` defined after control.sl's ran l2s's
  own else, which cannot close control.sl's if frame).
- l2c runs a program's own `:asm _start` at compile time as the kernel
  starts a program (`--ct-run-main`, `--script`): entered as native code on
  a process's initial stack (argc, argv, envp), its `call main` running main
  in the VM (a word called by its own name in compile-time asm is its stub,
  as `call w_NAME`); compile-time asm has the runtime's `rstack` and
  `rstack_top`.  `start_override` runs at compile time too.
- l2c's compile-time VM is several times faster (a loop in compile-time
  code about 6 to 8 times, one in `--script`'s main about 5 times): a word's name class (fast dispatch,
  operator, stack effect) is worked out once per word instead of searched
  by name at each call; an operation's word lookup is cached until the
  dictionary changes; an integer value is made without zeroing a token's
  room; an :asm call no longer asks for its thread's id (a system call
  each time), scans its body once, keeps a small stack's cells on the C
  stack, and runs a body that cannot call back, block or switch stacks
  without the lock, guard and context bookkeeping a native call needs.
- l2s at compile time as l2c: C functions read and write the memory
  compile-time code maps (`alloc`, `realloc`; an anonymous private mmap,
  its munmap and mremap, served from a heap in the memfd the helper calling
  C maps too, through a trap the code's `syscall`s call), so `qsort` sorts
  a buffer `alloc` made, and a callback (`NAME.cb`) given to C runs the word
  when C calls it (the helper asks l2s, which runs it on the native stacks
  C called it with); `call NAME` and `call w_NAME` in compile-time asm call
  the word (a stub within a 32-bit call's reach, its label `w_` and the
  name as put-name writes it). Fixes in l2s: a process compile-time code
  forks has a copy of l2s's memory of its own (it shared the memfd with
  its parent: the parent read the child's 0 as fork's result, and a child
  that went on ran the parent's code); the stack checks of a compile-time
  word read its integers (a constant branch took the other way, a syscall's
  literal count was 0: false stack-effect warnings); libl2s's eval lets the
  VM's lock go while compile-time code's C function runs (a callback C
  called there waited for the lock its own thread held); libl2s's eval gives
  back an eval's top-level code once it ran (its words, their records, its
  text and code: about 1 KB an eval was kept) when its text read nothing
  that may outlive it (a definition, declaration, import, directive or
  compile-time call; a string, data, float, alias or macro expansion) and
  nothing was added after it (l2s counts such forms in kept-n). Its calls of `:asm` words
  are about 4 times faster (a body's stack needs and whether it can call
  out read once, the runtime's stack labels looked up once, a body that
  cannot call back run without the lock and context bookkeeping).
- The test suite is written in L2. Every Python test the matrix ran
  (`tools/test_*.py` but the Python compiler's frozen ones, and
  `test_sysv_wrappers.py`) is a suite in `tools/l2tests/` now, with the same
  checks, and is gone: the build cache, the CLI tools and options, the
  diagnostics, lints, stack, leak and event checks and the compile-time VM
  against `tools/goldens` (read and recorded as `tools/golden.py` does, the
  files unchanged), the random program suites (`test_stack_cache`, `test_ir`,
  `test_fold_property`, `test_diff_fuzz`, which make the Python tests'
  programs through `stdlib/mt.sl`, CPython's generator), the own assembler
  against nasm, DWARF, gdb, the profiler and coverage, libl2's API, contexts and
  eval, `l2 fmt`, the editors, the examples and `test_selfhost` (stage 0 to 2
  of both self-hosted compilers in a scratch directory). Each suite runs with
  l2c and, built by l2s, with `L2_TARGET=l2s`.  `tools/l2tests/support.sl`
  chooses the compiler as `tools/l2_target.py` did (`l2c-path`, `lib-so`,
  `lib-a`, `require`), keeps a run's Python-style status (`rc`), compares with
  and records the goldens (`golden`, `L2_UPDATE_GOLDENS=1`) and writes JSON as
  Python's `json.dumps` does (`py-json`); `run.sh` shows a suite's build
  warnings and takes `--build-only`. The random suites' Python options are
  environment variables (`L2_FUZZ_SEED`, `L2_IR_N`, `L2_FOLD_SEED`,
  `L2_MUTATION_RULES`, ...).
- `tools/l2test.sl` does what `test.py` does, and the matrix runs the corpus
  with it in every mode (built once, before the suites): `--libl2 l2s|l2c`
  (the library built when stale, as `test.py` builds it), `--compiler`
  defaulting to `$L2C`, else `build/l2c` (it was main.py), `requires` looked
  up with Python, qemu on an ARM host, an external caller's time limit,
  commands run in `--root`. `make test` runs it. `test.py` stays, unused by the
  matrix.
- New tests: `test_options` (what `-I`, `--include`, `-D`, `--rstack-size`,
  `--stack-size`, `--no-dce`, `--align`, `--no-string-dedup`, `--word-table`,
  `--dump-ir`, each optimizer switch, `--strip`, `--small`, `--source-embed`,
  `--check`, `--run`, `--force`, `--temp-dir`, `--no-stack-check`,
  `--no-extern-type-check`, `--watch`, `--docs-query`, l2s's `--library-dce`,
  `--extern-runtime` and `-L` do), `test_tutorials` (the debugging, embedding
  and testing tutorials' examples built and run, their output checked against
  the text the tutorial shows), and corpus tests for the stdlib words no test
  called (str, hash, encoding, bigint, bitset, core, csv, mt, uuid, fs, io,
  fmt, log, time, tz, process, net, dns, http, http_async, tls, poll, async,
  threads, termios, bufio, diff, mem, debug, gen, meta, eval, lambda, control,
  test.sl's own words, libs/fn.sl).
- Fixes the new tests found: l2c took a `with` local named `here` for the
  source position (the program crashed); l2c's compile-time data cells: a
  data line naming a symbol (meta.sl's `__meta_source_catalog`) left its
  fixup waiting, and the next data label's cell (a `global` declared after
  `import meta.sl`) was overwritten with the symbol's address before each
  `:asm` word ran under `--ct-run-main` and `--script`; l2c's `--emit-ir`
  wrote a compile-only redefinition's earlier body; l2s linked a program
  importing `eval.sl` with `<root>/../build/libl2s.a` (since its stdlib moved
  to the root's) and warned of a local file hiding a stdlib module only from
  the repository's root; `http_parse_request_line` looked for its spaces past
  the request line (a line with none took the headers into the path);
  `ct-executing?` was always 0 (it is `CT` now); an else-if chain closed by
  one `end` before a `test` (or `test-each`, `property`, a fixture) counted
  the test's ends as its own (`test.sl` registers them as block openers).

- Native code at compile time runs as in a program, in l2c and l2s: a word
  pointer compile-time code makes (`&name`) is the address of a stub native
  code can call (the word runs in the VM), and an `:asm` word that switches
  stacks (gen.sl's `gen_next` and `gen_yield`, async.sl's tasks, a program's
  own coroutines) runs as native code: a word native code calls runs in a
  context of its own (a C stack, the VM's state) on the native stacks it was
  called with, values below its own taken from the native data stack, and a
  native call that comes back to another context puts that context's state
  in the VM.  OS threads (threads.sl) run with the VM under a lock every
  native call lets go of (`exit` in a thread ends it alone, as natively);
  C functions call `callback` words (l2c: its C calls let go of the lock
  too), signal handlers included.  Nothing in the compilers knows those
  libraries' words.  `gen_compile_time`, `ct_own_coroutine` (a fiber
  library of the test's own) and the async, generator, thread, callback and
  signal tests run at compile time too (`native_only` gone from them), as
  does `tools/test_ct_run_native.py`'s async HTTP server under `--script`.
  l2c's own `call w_NAME` stubs for callbacks gave way to the same stubs.
- `arr.sl`'s `foreach` keeps the list's data, the index and the length in a
  `with` frame of its own, as `upto` and `range` do: the body sees the
  caller's stack right under the element (no more two loop cells to `pick`
  past), and `ret`, `break` and `continue` in it need nothing dropped (a `ret`
  left the two cells on the data stack and the loop's counter on the return
  stack, which `--check-rstack` and `L2_CHECK_RSTACK=1` reported).
- `meta.sl`'s `meta-runtime-get-source-embedded` looks the catalog up itself
  (in L2, as l2s's runtime does), reading `--source-embed`'s
  `l2_source_catalog` through a weak reference: no `extern` of l2c's C
  `l2_source_catalog_lookup`, and no libl2 linked for it (0 0 without the
  catalog).  l2c no longer takes an `extern l2_source_catalog:weak` line for
  the catalog itself (it left the catalog out), and its compile-time VM
  writes a symbol's address into a data cell naming it (`dq NAME`, before
  :asm code runs, as a linker does): `l2_source_catalog` is the catalog of
  the program it runs.
- Fixes found by the matrix: l2s's `--check-references` checks macro bodies
  too (as l2c: a macro of code compiled for it, its unknown names placed);
  libl2s's eval ends only the thread when a thread its code started runs
  `exit` (it jumped onto the eval's thread's stack), and its thunks for C
  functions start below the code region's guard page (more than 256 of them,
  three system headers' worth, faulted); `test.py` and `tools/l2test.sl` skip
  the `.asm.forbid`/`.asm.require` patterns under `L2_CHECK_RSTACK` (as the
  golden asm: l2s writes each word's code as it is there);
  `test_runtime_checks` expects a thread's 8184 data stack cells (64 KiB less
  the 64 bytes threads.sl keeps free), `test_ct_run_native` either compiler's
  place for a bad munmap; the byte comparisons with nasm run with NASM 2.x
  only (the table's and CI's version: NASM 3 encodes differently).
- `-l A|B|...` (on the command line, in a `flags` line, in a test's `libs`)
  links the first of the libraries that is installed, in l2c and l2s;
  `tls.sl` names `libssl.so.3|libssl.so.4` and `libcrypto.so.3|libcrypto.so.4`,
  so it works where OpenSSL 4 is installed instead of 3.
- l2s: its links of nasm's objects take `-z noexecstack` (no ld warning of
  an executable stack, as with its own assembler's objects and l2c's),
  `--macro-profile` makes its file's directories (as l2c), and its assembler
  for eval and compile-time code takes an undefined weak symbol in a data
  cell as 0, as a linker does (meta.sl's `l2_source_catalog`).
- `l2c` and `l2s` with `--artifact obj` (or `module`) and `-o` naming the
  object the build writes (`TEMP_DIR/STEM.o`) no longer fail with `cp`'s
  "are the same file".
- `mt.sl` imports `arr.sl` (it uses `upto`): a program importing only
  `stdlib.sl` and `mt.sl` did not parse. `examples/http_server_async.sl` no
  longer redefines `net.sl`'s `SHUT_RD`.
- `slab.sl`: `slab_reset` gives back all of slab's memory (its chunks, its
  power-of-two blocks in use or free, its lists); slab remembers what it got
  from `halloc` for it.
- `--leak-check` passes on the whole suite: the tests free what they
  allocate (`slab_reset`, `hshutdown` for the allocators' own memory), and
  closing an fd twice or `-1` to show `EBADF` (an anomaly to the fd check) is
  gone from `stdlib_helpers_test` and the systems tutorial (`lseek` on `-1`).
- The Python compiler (`main.py`, `l2_main.py`) is frozen completely: no
  features, no fixes, and no test runs it. `test.py` tests `build/l2c` by
  default (`$L2C` or `--compiler` for another); `run_test_matrix.py` and CI
  drop its suites (the runtime suite in each mode, its native and keystone
  backends, `--check-integrity`) and the tools tests of its internals, daemon,
  CT VM and the tools built on it (`FROZEN_PYTHON_COMPILER_TESTS`), and the
  docs job that built the HTML reference with it. `tools/l2_target.py`'s
  `compilers()` gives the compiler under test alone. The tests that compared
  `l2c` with it compare `l2c` with its own output recorded while the two
  agreed (`tools/goldens/`, `tools/golden.py`; `L2_UPDATE_GOLDENS=1` records
  again); those that only checked the same assembly, program output or events
  are out of the matrix. `tools/bench_compile.py` and `tools/bench_runtime.py`
  time `l2c` (the CI gates build it in both checkouts).
- `selfhost/stdlib/`, the copy of `stdlib/` that l2s read, is gone: l2s finds
  the repository's `stdlib/` by looking up from its executable (`L2_ROOT`
  names another tree), `selfhost/tests/` import `../../stdlib/stdlib.sl`, and
  `tools/test_selfhost.py` gives the stage-0 and stage-1 compilers it builds
  in temporary directories `L2_ROOT`.
- `dyn_arr.sl`: `da_slice` (a new array of a range, clamped), `da_map` and
  `da_filter` (new arrays; the function sees the caller's stack under the
  element, as `da_each`'s), `da_get_or` (a default outside the array).
  `float.sl`: `ffloordivmod`, `ffloordiv` and `ffloormod`, Python's `divmod`,
  `//` and `%` on doubles, worked out from `fmod` as Python does (`1.0 0.1
  ffloordiv` is 9.0, not `f/ ffloor`'s 10.0). `fmt.sl`: `dief`, `die` with a
  printf-style message.
- Options can be commented out with a `/` after their dashes: `--/help` is not
  `--help`, and `-/o FILE`, `--/jobs 4` drop the value too (`--/jobs=4` carries its
  own; the optional values of `--dump-cfg`, `--macro-profile` and `--ct-profile`
  go as the options take them). Only the arguments before `--` count. l2c and l2s
  (both `--help` say so), `argparse.sl`, `test.sl`'s runner (and `L2TEST_OPTS`),
  `tools/l2test.sl` and the examples (on io.sl's new `active_argc` and
  `active_arg`; `arg_commented?` and `arg_comments_out?` for a parser of its own)
  read their command lines this way. An option's own value is never taken for a
  comment (`--ct-argv --/x` gives main `--/x`). The Python compiler is frozen and
  does not have it.
- More stdlib words for what programs wrote by hand:
  - `str.sl`: `str_cut`, `strip_prefix`, `strip_suffix`, `strcasecmp`,
    `streq_ci`, `split_ws`, `edit_distance` (bounded, with swaps),
    `str_repeat`, `pad_left`, `pad_right`, `indent`, `dedent`,
    `str_escape`, `str_unescape`, `utf8_offset`, `utf8_truncate`,
    `digit_value`; string lists: `strlist_index_of`, `strlist_has?`,
    `strlist_each`, `strlist_extend`, `strlist_sort`.
  - `encoding.sl` (new): `to_hex`, `from_hex`, `hex_decode` and
    `hex_encode` (moved from hash.sl), base64 and base64url, `url_encode`,
    `url_decode`, LEB128 (`strbuf_append_uleb`, `_sleb`, `uleb_decode`,
    `sleb_decode`).
  - `mem.sl`: `uint>buf`, the one unsigned-number writer (time.sl, net.sl
    and `int>base` use it), and `hex_char` and `hex_digit_value` (moved
    from str.sl; json.sl's, net.sl's and regex.sl's copies are gone).
  - `strbuf.sl`: `strbuf_append_uint`, `_hex`, `_fixed`, `_le`, `_be`,
    `_zeros`, `strbuf_pad_to`, `strbuf_truncate`, `strbuf_insert`.
  - `fmt.sl`: `bprintf`, snprintf into a buffer.
  - `float.sl`: `f>str_short`, the shortest text that reads back as the
    same double (Python's repr).
  - `json.sl`: `json_new_float`, `json_float`, `json_remove`,
    `json_to_str`, `json_emit_pretty`.
  - `dyn_arr.sl`: `da_insert`, `da_remove`, `da_swap_remove`, `da_clear`,
    `da_truncate`, `da_last`, `da_extend`, `da_find`, `da_reverse`,
    `da_each`, `da_sort_by`; `arr.sl`: `arr_put`.
  - `io.sl`: `space`, `spaces`, `putiln`, `putuln`, `put_cells`, `arg`;
    `getenv` and `env_lookup` moved here from process.sl.
  - `fs.sl`: `getcwd`, `chdir`, `is_absolute?`, `path_normalize`,
    `path_abs`, `realpath`, `path_relative`, `is_symlink?`,
    `file_mtime_ns`, `chmod`, `copy_file`, `rm_tree`, `walk`, `mkdtemp`,
    `temp_file`, `file_write_atomic`.
  - `process.sl`: commands take `cmd_env`, `cmd_unset_env`, `cmd_cwd`,
    `cmd_stdin` and `cmd_timeout` (the command layout grew to 56 bytes);
    `shell_quote` and `strbuf_append_shell_quoted`.
  - `threads.sl`: bounded channels (`chan_new`, `chan_put`, `chan_get`,
    `chan_try_get`, `chan_close`), wait groups, `once`, read-write locks.
  - `math.sl`: `div_round`, `mix64` (rand.sl and hashmap.sl use it);
    `net.sl`: `unix_listen`, `unix_connect`, `sock_set_timeout`,
    `tcp_nodelay`, `sock_shutdown`; `hash.sl`: `hmac_sha256`;
    `argparse.sl`: `ap_get_all`.
- New stdlib modules: `bigint.sl` (integers of any size, Python's
  arithmetic), `mt.sl` (the Mersenne Twister, Python's `random` sequence),
  `tz.sl` (time zones: TZif files, POSIX TZ strings, the local time),
  `poll.sl` (epoll, timerfd, eventfd), `url.sl`, `http.sl` and
  `http_async.sl` (moved from libs/, with a client: `http_get`,
  `http_fetch`; `http_headers_done?`, `http_wants_more?`), `compress.sl`
  (inflate, zlib, gzip), `csv.sl`, `ini.sl`, `diff.sl`, `log.sl`,
  `bitset.sl`, `uuid.sl`, `slab.sl`.  `time.sl` formats and reads times
  (`strbuf_append_time`, `time_format`, `rfc3339`, `iso8601>unix`);
  `regex.sl` has `regex_escape`, `regex_split` and `regex_find_all`;
  `hash.sl` Adler-32; `term.sl` `term_size`, `term_color?` and the SGR
  colours.  test.sl's diffs and colour check are diff.sl's and term.sl's.
- `+!`, the sized loads and stores (`u16@`, `u32@`, `i32@`, `i16@`, `i8@`,
  `u16!`, `u32!`), `cell@` and `cell!` compile to register code at -O1 and
  -O2 in l2c, l2s and the Python compiler, as `@` and `!` do (they went
  through the data stack): `i 1 +!` on a local is
  `add qword [rbp - 8], 1`. At -O3 the IR takes `+!` as a load, an add
  and a store, so a local's count stays in a register.
- tools/l2test: a test whose assembly lacks a `.asm.require` pattern, or
  has a `.asm.forbid` one, fails with the patterns listed (the case's
  process stopped with no result).
- l2s is written with more of the stdlib: float literals are read by
  float.sl's `str>float` (its own big-integer reader is gone), event
  patterns matched by str.sl's `glob_match?`, and `starts_with?`,
  `index_of_from`, `index_of_byte`, `is_space?`, `is_digit?`, `is_alpha?`,
  `is_alnum?`, `char_lower`, `strcmp`, `hex_char`, `hex_digit_value`,
  `div_round` and `getenv` take the place of its own copies.
  `glob_match?` takes `[^x]` as well as `[!x]`, as fnmatch does.
- l2s compiles faster (its own build: 1.42 s to 1.37 s, at -O3 4.60 s to
  4.51 s): a token is looked up in the records of the text compile-time
  code emitted only when one covers its address (each token went through
  every record once a module's compile-time code had emitted text), string
  literals are deduplicated through a hash of their bytes, a word's loop
  heads are found in one pass, and a token's column is counted in asm.
- l2c: a nil stored in a `with` local by compile-time code reads back as
  nil (it read 0), as in l2s and the Python compiler.
- l2c and l2s: a build the cache serves keeps what the source's `flags`
  lines give (`-l`, `-L`, `-o`): the second build of a file with
  `flags "-l libsqlite3.so.0"` failed to link.
- `&name call`, `&name jmp` and `&name exec_word_ptr` in compile-time code
  run the word in l2s and the Python compiler, as in l2c (l2s did not know
  `&name` there; the Python compiler's `call` stopped with a memory fault
  and its `jmp` went on with the word that jumped).
- libl2 (l2s's): the block openers `ct-parser-register-block-opener`
  registers belong to the context that registered them. The library's
  build fails when libl2s.sl defines a word of l2s.sl's name by chance.
- The examples, tests and tools use the stdlib's words for what they wrote
  by hand: `+!`, `space`, `shell_quote`, `memcpy`; tools/l2test.sl's own
  string, glob, sort and file helpers are gone (str.sl's, fs.sl's,
  threads.sl's `cpu_count`). The tutorials count with `+!`.
- l2s: compile-time code may hand a local's address to an `:asm` word
  (`+!`, `c@`, `c!`, `u32@`, ...) and do arithmetic on it, as in l2c (it
  stopped with a memory fault, or a type error for `+`).
- An else-if chain before an `upto`, `range` or `foreach` block at the same
  level compiles: arr.sl registers its block words with
  `ct-parser-register-block-opener`, which l2c and l2s now honour as the
  Python compiler did (their scans ahead for an `end` count the words).
  l2s keeps the lines of the tokens compile-time code injects, so an `if`
  on the line after an `else` in an `upto` body is a block of its own, as
  in l2c; `--emit-ir` lists a word an `extern` took over at the extern's
  place, as l2c does.  The Python compiler's `with` hands `ret` inside a
  block word's body to the word as written, as l2c and l2s do.
- New stdlib words for what programs wrote by hand:
  - `core.sl`: `+!` (add to a cell), `cells`, `cell@` and `cell!` (cell i
    of an array).
  - `mem.sl`: sized loads and stores, `u16@ i16@ u32@ i32@ i8@ u16! u32!`,
    and `sext8 sext16 sext32 zext32`. l2s uses them in place of its own
    `u16@` and `u32@`.
  - `arr.sl`: the counted loops `N upto ... end` and `A B range ... end`
    (i pushed each iteration, the counters in a `with` frame);
    `sort_by` (a stable merge sort by a comparator), `sort_records`
    (records of any size), `lower_bound` and `upper_bound`.
  - `float.sl`: `f<= f>= f!= fnan? finf?`, `F_INF F_NAN F_PI F_E`, `fabs
    fsqrt fmin fmax ffloor fceil ftrunc fround fmod fsin fcos ftan fatan
    fatan2 fexp flog flog2 flog10 fpow`; correctly rounded `f>str_f`,
    `f>str_e` and `f>str_g` (`f>str` is `6 f>str_f`); `str>float`, which
    reads what strtod reads (decimal) and `inf`/`nan`, correctly rounded.
  - `fmt.sl`: `%f %e %g` and `%F %E %G` for doubles.
  - `smap.sl` (new): a hash map keyed by strings, keeping copies of the
    keys (`smap_new`) or the caller's (`smap_new_borrowed`).
  - `errno.sl` (new): the errno constants, `errno_name` and `strerror`;
    `async.sl`, `termios.sl` and `threads.sl` take their constants from it.
  - `io.sl`'s `close` and `seek`, `fs.sl`'s `open_file` (was private),
    `net.sl`'s `socketpair`; `linux.sl` has more constants: `O_DIRECTORY`,
    `O_NOFOLLOW`, `O_PATH`, the `fcntl` ones, `AT_*`, `CLOCK_*`, `POLL*`,
    `EPOLL*` and `MSG_*`.
  - Programs that defined these names themselves were renamed: l2test's
    `strerror` is `errno-text`, and the optimizer test's `cells` is
    `sum_cells`.
- Helpers that modules kept to themselves are public stdlib words, and the
  modules' private copies of them are gone:
  - `mem.sl`: `last_index_of_byte`, `cells_swap`, and the byte-order words
    `be16@`/`be16!` beside `be32@`, `be32!`, `be64@` and `be64!` (moved from
    `hash.sl`).
  - `str.sl`: `glob_match?` (from the test runner), `lines`, `hex_digit_value`,
    `hex_char`.
  - `math.sl`: `cmp`, `align_up`, `align_down`, `div_ceil`, `floordiv`,
    `floormod`.
  - `io.sl`: `open_pipe`. `fs.sl`: `fd_read_all` and `read_stdin` (a `str_free`
    string and the error, if any).
  - `process.sl`: `which` (a PATH lookup) and `signal_name`.
  - `net.sl`: `sock_send_all` and `sock_recv_exact`. `json.sl`:
    `json_emit_string`.
  - `test.sl` uses `isatty` and `cpu_count` instead of copies of its own;
    `examples/json_query.sl` and `examples/minigrep.sl` read standard input
    with `read_stdin`. `tools/l2test.sl`'s own `which` is `find-program`.
- The standard library has one naming and ownership scheme
  ([docs/stdlib_conventions.md](docs/stdlib_conventions.md)), and the old names are
  gone (no aliases):
  - `utils.sl` is removed and `stdlib.sl` imports `core.sl`, `mem.sl` and `io.sl`
    only. `strlen`, `streq`, `strcmp` and `index_of_byte` (was `indexof`) are in
    `mem.sl`, `nrot` in `core.sl`, and `is_space?`, `trim`, `ltrim` and `rtrim` in
    `str.sl` (now imported by name). utils' duplicates of str.sl's words map onto
    them:

    | Old | New |
    |---|---|
    | `startswith`, `prefix=` | `starts_with?` |
    | `endswith` | `ends_with?` |
    | `find`, `rfind` | `index_of`, `last_index_of` |
    | `contains` | `contains?` |
    | `count_char_in_str` | `count_byte` (leaves only the count) |
    | `splitby`, `splitby_str`, `splitby_char` | `split`, `split_char` (a string list) |
    | `strconcat` | `str_cat` (freed with `str_free`) |
    | `strdup` | `2dup str_copy` |
    | `tostr` | `int>str` (static buffer; `str_copy` keeps it) |
    | `toint?`, `toint` | `parse_int`, `parse_int drop` |

    `format`, `format1`, `format1s`, `format1i`, `formats`, `formati` and their
    helpers are removed: `fmt.sl`'s `sprintf` and `printf` do it all, with the
    arguments in placeholder order. `digitsN>num`, `count_digits`, `toascii`,
    `rm_zero_len_str` and `emit_strs` are removed.
  - Dynamic arrays use `da_`: `da_new`, `da_len`, `da_cap`, `da_data`,
    `da_push`, `da_pop`, `da_reserve`, `da_get`, `da_set`, `da_free`, `da_clone`,
    `da_sort`, `da_sorted`, `arr>da` (were `arr_new` ... `arr_to_dyn` and
    `dyn_arr_get` ... `dyn_arr_sorted`). List literals keep `arr_`: `list_len`,
    `list_data`, `list_head`, `list_last`, `list_empty` and `arr_contains` are
    `arr_len`, `arr_data`, `arr_first`, `arr_last`, `arr_empty?` and
    `arr_contains?`.
  - Containers: sizes are `_len` (`hm_len`, `sm_len`, `iset_len`, `sset_len`,
    `intern_len`, `pool_len`, `dl_len`, `strlist_len`, `ap_pos_len`), removal is
    `_remove` (`hm_remove`, `sm_remove`, `ct-store-remove`), predicates end in
    `?` (`hm_has?`, `sm_has?`, `iset_has?`, `sset_has?`, `dq_empty?`,
    `pq_empty?`), and getters have no `@` (`strbuf_len`, `strbuf_data`,
    `strbuf_cap`, `hm_cap`).
  - Other renames: `is_stack_addr?`, `is_mmap_addr?`, `is_brk_heap_addr?`,
    `is_native_stack_addr?`, `is_pow2?`; `u>str` is `uint>str`; fs.sl's
    `basename`, `dirname` and `extension` are `path_base`, `path_dir` and
    `path_ext`; time.sl's `sleep` (a timespec) is `nanosleep`, and `wait` and
    `sleep_one_second` are removed (`sleep_ns`, `1 sleep_seconds`); hma.sl's and
    sma.sl's `dump_blocks` are `halloc_dump` and `salloc_dump`, and
    `h_alloc_count@` is `halloc_count`.
  - Helpers that were public by accident have a `__` prefix: hma.sl's `h_*`,
    sma.sl's block helpers, pq.sl's entry and sift words, arr.sl's `fw-*`.
  - io.sl's `read_file`, `write_file` and `read_file_size` (NUL-terminated paths)
    are removed: fs.sl's new `file_read_into` (a file into a buffer, no
    allocation), `file_write` and `file_size` take the same arguments.
  - test.sl's in-program tally (`assert_eq`, `assert_true`, `test_group`,
    `test_summary`, ...) is removed; the runner's checks (`assert=`,
    `assert-true`, ...) replace it.
  - The reference documents name clashes: a program word named like a stdlib
    word replaces it inside the stdlib too; `import MODULE as P` keeps both and
    `priority 1` replaces one on purpose.
- The stack checkers' warnings (stack effect, call sites, extern types,
  return stack) have codes (`warning-stack-effect`, `warning-stack-check`,
  `warning-extern-type-check`, `warning-return-stack`) and places: in
  `--diagnostics-format json` and `sarif` they are records with their path,
  line and column, and `--Werror` makes them errors, in all three compilers.
- The call-site checks read each definition as it was written, before the
  optimizer: `0 +` is still reported, and a `drop drop` is named so, not
  `2drop`.
- An effect comment whose `||` alternatives leave different numbers of values
  (gen.sl's `gen_pull`) has varying outputs: a word looping with
  `foreach_gen` gets no false stack-effect warning.
- l2c: a data line with no label continues the label before it in the
  compile-time VM (`--script`, `--ct-run-main`, asm run while compiling), as
  the assembler lays it out (`tbl: dq 11` then `dq 22`: `[tbl + 8]` read 0);
  the Python compiler's compile-time VM lays such data out the same way.
- l2c: a callback handed to C by code the compile-time VM runs (qsort's
  comparison under `--ct-run-main`) runs its word in the VM (it failed with
  `ct-asm-failed`); an asm word that switches stacks (gen.sl's, async.sl's)
  fails there with an error that says so (it crashed the compiler).
- l2s's library: a fault in eval'd code (a division by zero, a bad address,
  calls too deep, a value taken from the empty stack) fails the eval with an
  error on stderr instead of ending the host, as libs/l2.h says.
- l2s: a compile-only word at the top level is reported as l2c and the
  Python compiler report it (`emission-top-level-form`); `--leak-check`
  counts the fds left open per group of its own (it reported "2 fds (open:
  3)").
- The Python compiler: a `with` block's locals are known in a quotation's
  `$( )` code, and a word a quotation in a `with` block defines has its
  source (`--source-embed`), as in l2c and l2s.
- l2c: an `:asm` body `ct-definition-register-source` reads keeps its text
  as written (its first line lost its indentation); a word marked
  `compile-only` that eval'd code runs fails the eval, as it fails in a
  compiled program (main.c's eval ran it).
- stdlib/ct_store.sl: its header says what a read gives, a copy (it said the
  stored value itself).
- `l2 cov` counts a word as run when any line of it ran (an inlined word was
  listed as never run); `l2 prof` tells what is missing when the program or
  the profile is not there, without a traceback.

- Documentation: README, CONTRIBUTING, docs/reference.md, selfhost/README.md
  and the tutorials describe the compilers as they are (l2c and l2s, the
  Python compiler frozen as the reference, the own assembler by default);
  new tutorials getting_started, data_and_strings, systems and debugging;
  nine new examples (wordfreq, json_query, calc, bf, mandelbrot, minigrep,
  primes, state_machine, kvstore) and examples/README.md, each run by the
  test suite.
- The `[stack-check]` and `[extern-type-check]` warnings go to stderr with
  the other warnings, in all three compilers (on stdout they ended up in the
  assembly `--emit-asm -o -` writes).
- `--check-dstack` (and `--debug`): a word whose effect comment takes cells
  is called, not inlined, so its check runs (l2c and the Python compiler
  inlined a small one, and its underflow went unreported).
- l2c: the build cache keys on `-O3` (an `-O3` build after an `-O2` one got
  the `-O2` code); a list literal in an unrolled constant `for` gets labels of
  its own in each copy (the build failed); `--help` gives l2c's own
  `--ct-run-main` and leaves out `--docs-html`, which is the Python
  compiler's.
- l2s: `CT` is 1 in the program `--ct-run-main`, `--script` and
  `--leak-check` run; an unclosed character literal is
  `lexer-unterminated-char` at its quote, as in l2c; a `ret` in tokens
  compile-time code injected (a `foreach` body) is reported at its own line;
  `--help` tells what `--no-cache` and `--force` do.
- The Python compiler: a quotation in a `with` block is text (the blocks and
  names in it are not the block's); `foreach` and `foreachwith` in a `with`
  block end at their own `end`, and the block's locals are there in them and
  after them.
- stdlib/threads.sl: a thread's data stack starts 64 bytes below the end of
  its mapping, so a read above an empty stack (optimized code makes one) does
  not reach the next mapping (a thread crashed when the one mapped above it
  was freed).
- tools/build_l2_lib.sh `--rebuild` (or `-f`): builds selfhost/l2s again even
  when there is one: l2c builds it, then each l2s builds the next until two are
  the same, and that one is installed.
- l2c's own assembler: a `db`, `dw`, `dd` or `dq` line keeps all its values;
  it kept the first 4096 and dropped the rest, so a string literal over 4096
  bytes ended in zeros. An l2s built by l2c (as tools/build_l2_lib.sh builds
  it in a fresh clone) wrote its 4377-byte crash handler cut short and failed
  five tests; one l2s built by itself did not.
- stdlib/test.sl: with `--no-fork`, a test that takes values it was not given
  fails without taking the runner's (it crashed the runner); one that takes
  before-each's values is told so. `fail-test`, `abort-test` and `skip-test`
  in the code of assert-exits, assert-raises or assert-signal end that child
  (status 1 after fail-test), not run the test's teardown there. A property
  failing by fail-test, or by taking values it was not given, is reported
  with its message and input (the message was empty). A failed check in a
  before-all or after-all fails the run. A one-line test's message shows its
  own source, not the tokens the runner made. skip-test after a failed check
  is a failure; `@timeout 0` is no limit; equal values (inf and inf) pass
  assert-float~; capture-stdout and capture-stderr put the fd back when the
  test ends inside them.
- stdlib/core.sl: `depth` is below 0 after the stack underflowed (it was a
  huge number).
- stdlib/dns.sl: only answers for the question's name, or for the names its
  CNAME answers give, are taken (any A or AAAA record in the answer section
  was); a response whose question is for another type is DNS_E_ID, not this
  query's answer. `dns_hosts_lookup` reads all of /etc/hosts (it read the
  first 64 KiB).
- stdlib/gen.sl, stdlib/async.sl: a generator's and a task's data, return and
  native stacks each have an inaccessible page before them, so going past one
  faults instead of writing over the next stack.
- `--debug` and `--crash-handler` programs carry `.debug_info`: each word is a
  function named as the word (its -O3 register body and its plain one alike), so
  gdb's `bt` names the words and not internal labels (`L_ir1_0`,
  `L_if_false_153`), and `break WORD` stops at the word. `--debug`'s source lines
  are a `.debug_line` of the compilers' own: `break FILE.sl:LINE`, `list`, `step`
  and `next` go by the L2 source lines, and the code the compiler made (the
  runtime, `_start`) has no line, so `step` goes past it. l2c and l2s write it all
  as data in the assembly, the same text from each, with the frame table: the own
  assemblers write `.debug_info`, `.debug_abbrev` and `.debug_line` (and their
  relocations in an object), so a `--debug` program no longer goes to nasm, and
  nasm, when asked for, runs without `-g` (an object's or a library's `--debug`
  build still goes to nasm with `-g`). A `--profile` build is as before. gdb's
  `bt` now stops at `main` (`set backtrace past-main on` shows `_start`).
- l2s: the file of a `--debug` build's `%line` has its `\` and `"` escaped, as
  l2c's.
- stdlib/regex.sl: a repetition iteration that matches nothing ends the
  repetition and the match goes on after it, as in Python (`(|a)*` on "aab"
  matches "", `(a|)*` leaves group 1 empty); it backtracked instead. `[\b]`
  is a backspace. A pattern that would make over 100000 instructions
  (`a{1000}{1000}{1000}`) is refused, not built until memory runs out, and a
  count of any length is read without overflowing (`a{9223372036854775808}`
  matched ""). A search's step budget grows with the text (50 million steps
  and 64 a byte): a digit at the end of 30 MB of text is found. Memory that
  cannot be had ends the compile or the search instead of being written
  through.
- stdlib/arr.sl: `foreach` and `foreachwith` find the end of their body as
  the compiler does: a `match` inside, an `else ... if` chain on one line
  (one `end`) and `begin ... again` no longer end the body early or make it
  unterminated.
- l2c: in compile-time code a `with` local keeps a string (and a token or a
  list) as it is, as the Python compiler and l2s do; a string read back from
  one was a number.
- stdlib/lambda.sl: a lambda's word is named as gensym made it, which no other
  word has (the `_`s dropped from it made names like `lambda1` that a user's
  own word could already have).
- stdlib/time.sl: `sleep_ns`, `sleep_us` and `sleep_ms` of a duration below 0
  do not sleep (one below 0 slept for about 584 years); it imports
  stdlib.sl itself.
- stdlib/rand.sl: `rng_range` with the bounds the other way round swaps them
  (it gave numbers outside both).
- stdlib/io.sl: `geti` skips spaces and tabs before the number, so " -5" is
  -5 (the '-' after a space was dropped).
- stdlib/termios.sl: `isatty` answers 1 for a terminal (it passed the fd as
  the ioctl's buffer, so it always answered 0).
- stdlib/utils.sl: `find`, `rfind` and `contains` look only within the text
  (they read past its end and found matches there); an empty string occurs
  at 0 (`rfind`: at the end). `count_digits` counts a negative number's digits
  and `tostr` writes it with its '-' (it gave ""), so utils' `format` prints
  negative `%i`s. `toint` reads a leading '-' and gives 0 for a string that is
  not a number (it is `toint? drop`).
- stdlib/debug.sl: `catch_runtime_error` gives 256 + the status for a child
  exiting with a status other than 0, so `try` fails for `abort`, a failed
  `assert` or `1 exit` (they counted as success).
- stdlib/test.sl: options given as `--name=value` are read (every one was an
  unknown option).
- stdlib/defer.sl: frames nest as deep as funcs do (the buffer of frames
  never grew: a third nested func wrote past it, a fourth crashed); a new
  frame starts with no deferred words whatever its memory held; a header.
- stdlib/hma.sl: `hinit` while blocks of an earlier heap live leaves the
  static region theirs even after the new heap empties and shuts down (it was
  handed out again under them); a size over 2^62 gives no block (it
  overflowed to a 32-byte one); `hrealloc` to a size below 0 fails, keeping
  the block (it wrecked it). Its comments on alignment, initialization and the
  spare region say what the code does.
- stdlib/json.sl: freeing an inner node of a parsed tree leaves it empty, so
  freeing the root later does not free its heap nodes again; `json_set` of a
  member to the value it holds keeps it (it freed it); `json_set` on
  anything but an object and `json_push` on anything but an array change
  nothing (they wrote items of the wrong size).
- stdlib/mem.sl: `memcpy`, `memmove` and `memset_bytes` do nothing for a
  length below 0, as `memcmp` and `memeq` (they crashed).
- stdlib/arena.sl: a size below 0 or over 2^62 gives 0 (one below 0 moved
  the arena back over earlier allocations), as does a chunk that cannot be
  had (it was written through); `arena_new` and `arena_new_heap` give 0 then.
- stdlib/strbuf.sl: a buffer that cannot grow ends the program with
  "strbuf: out of memory" (the failed `hrealloc`'s 0 became its memory).
- stdlib/fmt.sl: widths and precisions over 16777216 count as 16777216, and a
  `*` width of INT64_MIN as none (they padded until memory ran out).
- stdlib/str.sl: `int>base` of a base outside 2 to 36 is "" (base 1 wrote
  past its buffer without end, base 0 divided by zero).
- stdlib/fs.sl: `path_join` with an empty second path given as 0 0 no longer
  reads address 0. stdlib/arr.sl: `sorted` and `sorted8` of 0 elements give
  memory, not -22.
- stdlib/dns.sl: a name longer than 255 bytes is refused before any of it is
  written (it was written past the 512-byte message buffer first).
- stdlib/process.sl: a command not found in PATH fails (exit 127) instead of
  running a file of that name in the current directory; a directory of the
  command's name in PATH no longer stops the search.
- stdlib/net.sl: sending to a peer that closed its end gives -EPIPE instead of
  the SIGPIPE that ended the program (MSG_NOSIGNAL; dns.sl's TCP queries too);
  sockets and accepted sockets are closed on exec (async.sl's accepts and
  fs.sl's written files too), so started programs do not inherit them.
- stdlib/tls.sl: `tls_ctx_verify 1` on a server refuses a client without a
  certificate (it only asked for one); a client connection is not made when
  its host name cannot be set for checking; the error queue is cleared before
  each handshake, read and write (an old error made `SSL_get_error` misread
  a want-read); reads and writes take at most 2^31 - 1 bytes at a time.
- stdlib/fs.sl: a path holding a NUL byte fails with -22 (EINVAL) instead of
  being cut at it (`unlink` of "a\0x" removed "a").
- stdlib/json.sl: a parsed array or object lives in an arena of its own (from
  the heap, a chunk sized by the text), which `json_free` of the root gives
  back at once; strings and numbers keep their text in the node; an array's or
  object's items go to memory of their exact size when it closes (kept on a
  stack while it is parsed); strings are copied a run of plain bytes at a time.
  A node of a parsed tree is not freed by itself (`json_free` of it, or
  `json_set` replacing it, frees what it holds from the heap); the rest goes
  with the root. New `json_parse_in` parses into an arena of the caller's. The
  json benchmark: 17% less time at -O3, 11% at the default level; 27% at -O3
  with `json_parse_in` and an arena reset each round.
- stdlib/arena.sl: `arena_new_heap` makes an arena taking its chunks from
  hma.sl's heap instead of mapping them (no system call for a small arena).
  `arena_release` to a mark at a chunk's end no longer keeps a new chunk mapped
  right after it as the current one (its allocations then overwrote its header).
- l2s: a call in tail position is a jump in the builds not plain too (`--debug`,
  `--profile`, the `--check-*` builds), as in l2c's; not under `--check-rstack`
  (the return checks the return stack) or `--leak-check`. gdb's backtrace of a
  recursion no longer shows one frame more than l2c's build.
- l2s: a label of `ct-label-new` keeps l2c's number; where one of l2s's own
  labels has the same name (l2s numbers its labels by its own count), that one
  is written with a suffix, `L_begin_155_b`. A library or C-ABI build of a
  program mixing the built-in and stdlib/control.sl's loops no longer fails with
  a label defined twice (`--artifact shared --c-abi` of
  tests/general/custom_control_structures.sl).
- `--debug` and `--crash-handler` builds of l2c and l2s carry the frame table
  `--profile` builds had (now `__l2_frames`), and both compilers write it as DWARF call
  frame information in `.debug_frame` (not loaded: the program's code and memory are
  the same): the CFA is rsp plus the distance plus 8, the return address at CFA - 8,
  the registers a word pushes first (-O3's rbx, r14) at their slots, the CFA in the
  register that kept rsp around a C call, and the return address undefined where the
  distance is not known and in `_start`. gdb's `bt`, `up` and `finish` and perf's
  `--call-graph dwarf` (libdw) unwind through the words at -O0 to -O3 (valgrind reads
  `.debug_frame` too).
  nasm writes it as data, the own assemblers as a section of the executable or of
  the object (with its relocations); the table's labels are kept out of nasm's
  objects with objcopy. The table is made from the assembly after l2c's pass over it
  (its labels had stopped some of that pass's rules under `--profile`). The crash
  handler walks it instead of scanning the stack for return addresses, up to 16 words,
  scanning only where a frame is not known (a C function). `l2-bt` in tools/gdb/l2.py
  follows gdb's frames, then the table; it names -O3's register bodies (`wr_`) as
  their words. l2s's crash handler names them too (it named the word before them).
  `tools/test_debug_frame.py` checks l2c's and l2s's CFI, gdb, libdw and the sections.
- -O3: a loop whose way back moves values makes the moves before its conditional
  jump (moves keep the flags) when the way out reads nothing they write: the
  loop ends in `jne head`, not a jump out and a jump round (150 fewer jumps in
  l2s).
- -O3: a byte sign-extended by shifts and compared equal or not with a constant
  in its range, or with another such byte, compares the bytes themselves (l2s's
  character compares: 124 shift pairs down to 39).
- -O3: an address `p + q * 2^n` read by both a load and a store (a cell read and
  written back, `dup @ ... !`) goes into each as base + index * scale, so the
  cell's update is one instruction (`add qword [rsi + rdi * 8], 1`) instead of a
  shift, an add and the update.
- l2s's translated SSA form lays out the form's own structs (values, blocks,
  edges, states, keys) as C does: 32-bit ints in 4 bytes (read by ci32@ / cu32@,
  written by ci32!, which -O3 makes single movsxd / mov / 32-bit stores), bools
  in 1. A value is 120 bytes instead of 176; l2s compiling itself peaks at
  756 MB instead of 869 MB, its time about the same, its output the same. c2l2
  refuses a pointer to such a field where an int * or bool * is wanted.
- An L2-only build of l2s's library: `make libl2s-l2` (or
  `tools/build_libl2s.sh --l2-only`) makes `build/libl2s-l2.a` without the C API
  (`-D L2S_NO_CAPI` leaves out libs/l2.h's SysV entry points), for L2 programs
  using stdlib/eval.sl; `L2S_LIB=build/libl2s-l2.a` makes l2s link it.
- memeq and memcmp take a length of 0 or less as equal (prefix=, startswith and
  strcmp read nothing for one: they returned 1 before memeq, then read until
  they faulted); -O3's mask test reads its constant unsigned (no signed
  overflow at INT64_MAX).
- -O3: the dominators are kept with the edges they were made from, and a pass
  asking again while the edges have not changed shares them (counted, not made
  again). 63% of the computations compiling l2s.sl were of unchanged edges; l2c and
  l2s about 1% faster, their output the same.
- l2c: fewer calls to strcmp. StrMap compares keys in line (a probe's other key
  differs in its first bytes); the own assembler's encoder, its directive tests
  and the parser's keyword tests compare the first letter before calling it; the
  `with` scan for the `end`s that follow looks a line's file up once per span,
  not per token. l2c compiles l2s.sl 3% faster (6.5 to 6.33 s), its output the same.
- -O3: a word whose inlined copies make the SSA form start a word's build again
  (a join in the copy needing its stack in memory or more cells, as a call on one
  way of an `if` does) is called instead of inlined after the second such copy,
  the word's ops flattened again. Each copy cost a build of the whole word. l2c
  compiles l2s.sl from before the commit above 19% faster (8.6 to 7.0 s, l2s 20%
  smaller), the current one 2% faster; the runtime benchmarks are unchanged.
- l2s: `ct-alloc`, `cpush`, `ecap-end`, `fill-bytes` and `s=` are `noinline`. Each
  has a call on one way of an `if`; inlined, every copy made the SSA form build the
  word inlining it again (about 10,000 builds thrown away while compiling l2s.sl).
  l2c compiles l2s.sl 24% faster (8.6 to 6.55 s) and l2s compiles itself 25% faster
  (6.1 to 4.6 s); l2s is 19% smaller (8.4 to 6.8 MB), its output the same and as
  fast to make.
- The C translation l2s runs for its SSA pass (selfhost/l2s_ssa_c.sl) gives each
  word its effect comment, from the C signature. Before this, the SSA form guessed
  the cells a word takes and leaves: one more build for each word, and for a word
  that calls itself, a build for each shape tried (up to 20). l2s compiles itself
  11% faster (7.0 to 6.25 s), and l2c compiles l2s.sl 6% faster (9.15 to 8.6 s).
  What l2s emits is unchanged; its own binary is 10 KB smaller.
- `memcpy` copies under 64 bytes by cells (the last one ending at the end; under 8,
  two overlapping words or bytes) instead of `rep movsb`, slow to start: 1.7 times
  as fast on 5 bytes, 1.5 on 16; `memmove`'s cell copy stops at 64 bytes too
  (`rep movsb` is as fast from there, and faster from about 128: 200-byte moves are
  1.5 times as fast). The strbuild benchmark is 12% faster.
- `memeq` and `memcmp` compare a cell at a time (the last cell ending at the end;
  bytes under 8) instead of `repe cmpsb`: 2.5 times as fast on 6 bytes, 5 to 7
  times from 16. `prefix=` (and so `streq`, `startswith`) is `memeq`, and `strcmp`
  `memcmp` over the shorter length: `streq` on 16 bytes is about 4 times as fast,
  on 40 about 9 times (on 3 a little slower). l2s compiles itself about 3% faster.
- -O3 knows a value sign-extended from its low bits (shifted left and back right
  arithmetically): masked within those bits it is the value masked, and when the
  value fits them (a byte loaded, a flag, a mask, a right shift) compared with 0
  or branched on it is the value; a value masked by bits it fits in is the value
  (`c@ 255 band` is `c@`). l2s's translation of l2c's C casts its bytes and
  ints by shifts, not `:asm` reading the cell (code -O3 could not keep in
  registers): its string hash loop no longer goes through memory, and l2s
  compiles itself about 2% faster.
- l2c uses less memory: the peephole pass, the constant folding and their rounds
  free the bodies they replace (each pass made a new one and kept the old; the
  definition's own body, which may be shared, is still left), and a register body
  kept from the planning until its word is emitted lets its values' spare room go
  (a word's build kept for its stack body too). On l2s.sl l2c peaks at 870 MB
  instead of 1.5 GB and is about 0.3 s faster; the same output. The dominators'
  memo of nonzero parameters is made when first asked, not with each computation.
- `memset_bytes` (and `memset`, `memzero`) fills under 256 bytes with cell stores
  of the byte repeated, four at a time from 32 bytes, instead of `rep stosb`, slow
  to start: about 1.8 times as fast on fills of a few dozen bytes, 1.25 times on
  120 bytes, as fast from 176.
- Faster -O3 compiles: a large word's IR values start with room for more of them per
  operation (up to sixteen: large words make up to a dozen), and grow to that room
  when made before it was known; a block's state, a copy of one and an edge's
  arguments get their room at once (they grew from 8, copied at each doubling); the
  dominators' predecessor lists are one allocation; threading known branches keeps
  its use counts from round to round (a threaded way's arguments and the blocks
  left unreached updated) instead of counting them again. l2s compiles itself about
  1 s faster, l2c l2s.sl about 0.4 s; the same output.
- l2s's assembly pass finds a label's line through a hash table (it searched the
  labels from the first for each jump it followed), and the dead-code pass finds the
  names in the code with an `:asm` scan returning only those it may take (a w or an L
  and three bytes or more; it read the code a byte at a time). l2s compiles itself
  about 0.2 s faster; the same output.
- -O3's liveness sets hold only the values read outside the block making them (the
  others are live into and out of no block), not every value of the word: smaller
  sets, the same intervals.
- The parameters every way in passes the same value leave a block in one pass (they
  and their arguments were shifted out one at a time): l2s compiles itself in 7.05 s
  instead of 7.25 s; the same output.
- Planning register calls builds a word checked by shape (no effect comment) once:
  the register words it calls and the effects its build read are kept, and it is
  built again only when one of those has changed since (every such word was built
  twice). l2s compiles itself in 7.2 s instead of 7.4 s; the same output.
- Faster -O3 compiles: a word's IR values start with room for twice its operations
  (they grew from 8, copied at each doubling), blocks are merged in one walk through
  the order with the merged blocks' parameters replaced in one pass (one merge and one
  pass over the word each time before), and l2s's `vec-room` tests for room before
  making its frame. l2s compiles itself in 7.4 s instead of 8.5 s, l2c l2s.sl about
  0.3 s faster; the same output.
- Faster -O3 compiles: threading a branch past a join rewrites the join's parameters
  only in the blocks the join dominated (it looked at every instruction of the word
  for each one), and l2c's assembler remembers which names are registers. l2c
  compiles l2s.sl about 0.5 s faster (the same output), l2s a little faster too.
- l2c's assembly pass after code generation looks again only at lines that changed in
  its no-op pass, and parses a line for unreachable code only past a terminator or at
  one: 1.23 s instead of 1.42 s on l2s.sl, the same output.
- -O3 keeps in the frame only the `with` locals whose addresses a word passes on (to a
  call, through a join, as a value), up to eight, not all of them once one is: the
  others stay in registers. A fix for a miscompile this showed: an operation that reads
  a value from its save slot after a call (`add rax, [rsp + n]`, the call's result in
  rax) could have that value read back into rax over the result first, when the same
  value was such an operand after another call too (the mark that it is not read back
  was kept by the value, for one call only; now by the call).
- libl2 (`build/libl2.a` and `build/libl2.so`, and the `libl2eval` links to them) is
  l2s's library by default: `make` and `tools/build_l2_lib.sh` build
  `selfhost/libl2s.sl` with `selfhost/l2s` (building that with l2c first when it is
  missing) and copy it to `build/libl2.*`; `L2_LIB_FROM=main.c` makes it main.c's,
  which both always build as `build/libl2c.a` and `build/libl2c.so`, and `make install`
  installs the one chosen (`tools/build_libl2s.sh` takes `L2S_ROOT`, the tree eval'd
  code imports the stdlib from). `test.py` links the tests that use eval with l2s's
  library (`--libl2 l2c`: main.c's, built by make); `tools/l2test.sl` follows it, the
  tools' tests check main.c's as `build/libl2c.*` with l2c, and the matrix runs l2c's
  suite once more with main.c's. Every one of the 39 tests that use eval passes with
  either library and each compiler (the Python compiler, l2c, l2s), in the plain,
  `--ct-run-main`, `--script` and `--leak-check` modes. The Python compiler's
  `--ct-vm c` needs main.c's library at `build/libl2.so`.
- l2c's `--leak-check` leaves out the system calls of l2s's library linked into the
  program (between its labels `l2s_lib_text_lo` and `_hi`), as l2s's does: its arenas,
  kept for the process's life, were reported as leaks. The Python compiler's (which
  counts every call of the executable's code) is given `libl2s.so` by `test.py`
  instead. The leak report's names read an escape in a label only where the compiler
  writes one (`h_region_add` was `h_region` and a byte 0xad), and `test.py` takes bytes
  that are not UTF-8 in a compile's output.
- `tools/test_eval_leaks.py` links the target's library (it linked `build/libl2.so`
  whatever the target, so main.c's): l2s's keeps about 1.2 KB an eval (each eval's
  words and records stay in the session), above its bound of 1 KB.
- l2s's translated SSA code no longer copies a value or a table entry with `memmove`
  where it can write or test it in place, keeps the largest freed array of values for the
  next word instead of growing each from 8, and seeds a function's locals with literal
  zeros (stored in their frame slots by -O3) instead of a loop. Liveness no longer masks
  a target's parameters out of what flows into a block (its live-in never holds them).
  l2s compiles itself about 8% faster; l2c's output is the same.
- The jump-sizing passes of both compilers' assemblers skip a block of entries that a pass
  reaches moved by a multiple of its largest align, when every label its jumps read moved
  by as much: a jump grown across a large align moves all of .text after it, so most of a
  large program is skipped in most passes (the same sizes and pass count: a label's
  address is its block's base plus its offset). For selfhost/l2s.sl's 1,156 passes, l2c
  takes 0.21 s instead of 0.79 s, and l2s 0.19 s instead of 1.13 s.
- -O3 reads and writes a `with` local kept in the frame as `[rsp + n]`, not through its
  address made in a register first (l2s's -O3 assembly is 35,000 lines shorter). l2s's
  jump-sizing passes go over 16-byte entries in an assembly loop with the labels'
  addresses in one array, and `has-text?` scans for the first byte before comparing.
  l2c's passes skip a block of entries reached at the same address as in the last pass
  whose jumps read no label that changed. l2s compiles itself in 10.0 s instead of 11.2 s.
- The stdlib's `memmove` copies up to 32 bytes with a few loads and stores, and up to 256
  bytes that a forward copy may make in cells, instead of `rep movsb` (slow to start on
  CPUs without fast short `rep movsb`). l2s's heap for its translated C keeps freed blocks
  over 1008 bytes in power-of-two classes instead of handing them to the stdlib's
  first-fit allocator, and hashes the assembly's two FNV chains in one loop (the same
  hash). l2s compiles itself in 11.2 s instead of 12.4 s.
- `--profile` records call chains in l2c's and l2s's builds: each sample is the
  address the program ran at and the return addresses of the words it is in, up to 64
  deep. The compiler reads the assembly it wrote and emits `__l2_prof_frames`, a
  table of how far rsp is from the return address at each point of the code (pushes,
  pops, constant changes of rsp, jumps and a match's jump table carry it; `mov REG,
  rsp` ... `mov rsp, REG` around a C call brings it back); where that is not known
  (a C function, a coroutine's switch, the stdlib's `sort`) the walk stops instead of
  guessing. l2prof.out starts with a header (`L2PROF\0\2`, where the program loaded,
  the depth), then each sample's count of addresses and why its chain ends, then the
  addresses; the Python compiler's builds still write the addresses alone, which
  `tools/l2prof.py` reads as before. l2prof.py reports each word's total time (in it
  or its callees) beside its own, and `--callers WORD`, `--callees WORD`, `--chains`
  (the busiest words' commonest caller chains), `--tree` (the call tree from
  `_start`) and `--collapsed FILE` (collapsed stacks for flame graph tools). l2c and
  l2s make the table the same way (`tools/test_profiler.py` checks an `:asm` word's
  distances from both). l2s.sl compiled by l2c with `-O3 --profile` gets the whole
  chain for 99.8% of its samples; it compiles itself about as fast as without
  `--profile` (within 2%), and the build is 0.35 MB larger. A `--profile` build is assembled by l2c in one part,
  not in parallel ones, as the table follows the code's order.
- Faster -O3 compiles: l2c compiles selfhost/l2s.sl at -O3 in 11.5 s instead of 19.9 s
  (the same output). Its own assembler looks `equ` constants up by name instead of
  reading the list (assembly took 11.3 s, 6.0 s with this), and its jump-sizing passes
  (1,150 for l2s.sl) go over short entries and start where the last pass's changes
  reach (3.0 s). The SSA form skips rounds that can change nothing, and a word's build
  on the stack that the register planning made is emitted where the effects it read
  are the same still. l2s, carrying the same SSA code, compiles itself in 10.9 s
  instead of 11.3 s.
- The own assembler of l2c and l2s encodes every x86-64 instruction nasm 2.16 takes in
  64-bit mode (SSE through AVX-512 with masks, broadcasts and rounding, x87, MMX, system
  and segment registers, VSIB, the prefixes): what the hand-written encoder does not
  cover is matched and encoded from nasm's own instruction table as nasm matches and
  encodes it. `tools/gen_x86_table.py` turns nasm's `insns.dat` into the table main.c
  carries; l2s carries the encoder translated from main.c by `tools/gen_l2s_ssa.py`.
  `tools/test_x86_encoder.py` encodes every template of the table (about 71,000
  instructions with register, memory, immediate and EVEX operands, and 15,000 random
  ones of the kinds the compilers write) with the compiler and with nasm and requires
  the same bytes; both compilers give them.
- The own assembler is l2c's default backend, as it is l2s's: `--backend nasm` (or
  `L2_BACKEND=nasm`) asks for nasm and ld, `--debug` builds still use them, and the
  `[info] backend native: ...; using nasm` line is printed only when a backend was asked
  for. A native build is up to date when its assembly is unchanged, as a nasm build is.
  A `global` that is never defined is left out of an object, as nasm leaves it.
- `selfhost/`: compilers of subsets of L2 written in those subsets, which compile
  themselves to the same text (`tools/test_selfhost.py`). `l2s_min.sl` is the smallest
  (definitions, `:asm` words, `if`/`else`, `while`, integers, strings, comments; no
  standard library). `l2s.sl` adds `import`, `const`, `inline` words, `for`,
  `begin`/`again`, `break`/`continue`/`ret`, `label`/`goto`, `with` locals, word
  pointers, forward references, characters, escapes, hex/binary/octal integers and
  errors with file and line. It compiles the stdlib's `stdlib.sl` (macros of a quotation,
  else-if chains, the built-in `syscall`), with a copy of the stdlib in
  `selfhost/stdlib` for `selfhost/hello.sl`.
- `selfhost/l2s.sl` takes more of the language: `extern` C functions (l2c's calling
  sequence; programs linked with libc), `struct`/`cstruct`/`cunion`, runtime `match`,
  `[ ... ]` and `{ ... }` lists, `ifdef`/`ifndef`/`elsedef`/`endif`/`define` and
  `flags`, `here`, `CT`, priorities and redefinitions as in l2c (a definition seen
  from its end on), words named as forms, l2c's `end` rules for else-if chains,
  `;` comments in `:asm` bodies, quoted import paths and imports from its own
  directory; its dictionary is a hash table. 147 test programs compile with it.
- `selfhost/l2s.sl` takes float literals (correctly rounded with its own big-integer
  arithmetic), structs passed to and returned from C functions by value (their SysV
  classes as l2c's), `callback`, and `import ... as`; an integer literal past 64 bits
  is an error, as in l2c.
- `selfhost/l2s.sl` takes `cimport` (the C preprocessor run by `sh`, then the header
  read as l2c reads it: the same declarations for the system headers tried) and `-I`
  and `-D` on its command line; tools/test_selfhost.py also runs the test programs
  that need only libc and their C fixture: 157 of them compile with l2s.
- `selfhost/l2s.sl` reads literals and splits tokens as l2c does: a decimal with a
  leading zero and a character literal of more than one character are errors, `_`
  only between digits, and a word ends at a quote or a backtick.
- `selfhost/l2s.sl` has a compile-time VM: `immediate` and `compile-only` words, macros
  whose bodies are code, `$( )` in quotations and `compile-time` run in it (bodies
  compiled to operations on first use; integers, strings, lists, tokens, Syntax and
  source cursors; about 90 of l2c's built-ins, chosen over a word of the same name as
  l2c chooses). It takes `gvars.sl` (`global`, `sized_global`) and the stdlib's
  data-reserving words, so every stdlib file but `control.sl` compiles with it; an
  `:asm` body that compile-time code emitted is put on lines from its tokens, as in
  l2c. 221 test programs compile with l2s.
- `selfhost/l2s.sl`'s compile-time VM has maps, more of l2c's list and string words
  (`list-insert`, `list-find`, `list-slice`, `string-replace`, `string-strip`, ...),
  `ct-parser-current`/`-inject`/`-error`, token columns, and `match` over the input
  that follows (bindings with constraints, ranges, alternatives, guards, `[_]`,
  repetition groups) with `$( ... )*` repetition in quotations: 226 test programs
  compile with l2s.
- `selfhost/l2s.sl` takes definitions and macros as values in compile-time code
  (`ct-definition-exists?`, `-list-names`, `-asm-by-name`, `-body-by-name`,
  `-set-body-by-name`, `-prefer-l2-by-name`, `ct-macro-get-by-name`, `-set-by-name`);
  a quotation in Syntax is its backticks and its tokens, as in l2c, and a word that
  uses a compile-only word is compile-only itself: 232 test programs compile with
  l2s.
- `selfhost/l2s.sl` runs compile-time code's control frames: `ct-control-*`,
  `ct-label-new` and `ct-op-emit` in a word's body and in compile-time code (labels
  placed when the code is compiled), `end` placing a frame's close ops with l2c's
  rules for fewer `end`s, `break` and `continue` of such loops, and control overrides,
  so `stdlib/control.sl` works; `exit` in compile-time code returns from the word:
  235 test programs compile with l2s.
- `selfhost/l2s.sl` has reader and grammar rewrites (`ct-rewrite-*`: rules with
  captures, constraints, repetition and negation, priorities, pipelines, guards,
  scopes, the step budget, `run-on-list` and `dry-run`), `ct-parser-remaining`,
  `ct-parser-peek`'s offset, `ct-definition-unregister-by-name` and the expansion
  depth limit's words; what compile-time code emits when `compile-time` runs it is
  read before the input it reads, and a word that uses a compile-time built-in is
  compile-only: `meta.sl` works, 236 test programs compile with l2s.
- `selfhost/l2s.sl` has language packs (`ct-lang-*`: their token hooks by priority,
  words and macros seen only while the pack is active, rewrites, metadata, resource
  priorities, removal) and `ct-parser-set-token-hook`; `"word" NAME ct-op-emit` emits a call
  even where NAME is a macro or a compile-time word, as in l2c, so `macro_switch.sl`
  works: 237 test programs compile with l2s.
- `selfhost/l2s.sl` compiles a compile-time word's or macro's body as it is defined,
  as l2c does (a word not defined yet is looked up when the code runs), and rejects
  more of what l2c rejects: compile-time recursion past 1000 calls, a `goto` without
  its `label`, an unknown `:asm` effect, an `import` target on the next line or an
  unquoted one inside a line, `end` inside an unclosed `[`, a reserved or repeated
  `with` name, a word named like a control word, an operator at compile time
  without its definition, and a repetition binding spliced outside `$( )*`; it adds
  `syntax-get`, `syntax-slice`, `ct-parser-collect-until`, `-collect-balanced`,
  `-expected`, the `ct-output-*` words that set and clear the data, bss and text
  preamble, and the `word_ptr` op; an inline word's labels are its own in each
  expansion: 243 test programs compile with l2s.
- `selfhost/l2s.sl` runs `:asm` words and `syscall` at compile time, as l2c does:
  `nasm` assembles a body into memory of l2s's own, where the labels of the output's
  data and bss and of the runtime keep their values between calls; `@` and `!` at
  compile time take an integer address, and a memory fault in compile-time code is
  an error. Its programs export the runtime's stacks, as l2c's do, so programs
  calling libl2 (`eval_program`, `eval_env`, `l2_compile`) work linked with it, and
  `tools/test_selfhost.py` links them so and runs the tests whose options only steer
  l2c's optimizer or cache. It has l2c's events (`on-event`, `ct-event-*`,
  `event-*`, the `word.compile.begin` and `compile` events) and `repr`: 289 test
  programs compile with l2s.
- `selfhost/l2s.sl` has `ct-definition-clone-by-name`, `-rename-by-name` and
  `-predeclare-all`, `ct-parser-get-pos` and `-set-pos` (to the input's end, where
  `ct-parser-inject` puts text compiled after the input, and back), so `lambda.sl`
  works, and `ct-rng-seed`, `-int` and `-range` with l2c's numbers: 293 test
  programs compile with l2s.
- `selfhost/l2s.sl` calls C functions at compile time, as l2c does: its memory is a
  memfd that a helper process linked with libc and libm maps at the same addresses,
  finding each function with `dlsym` and running the call l2s assembles: 297 test
  programs compile with l2s.
- `selfhost/l2s.sl` recovers from an unknown word, in compile-time code or called
  by a definition, as l2c does: `compiler.error` is published with the
  diagnostic, restore points and the attempt, and a handler can register
  definitions with `ct-definition-register-source` and resume (`ct-recovery-*`,
  `diagnostic-*`), up to the retry limit: 303 test programs compile with l2s.
- `selfhost/l2s.sl` has every compile-time built-in of l2c: raising diagnostics
  (`ct-diagnostic-*`, `diagnostic-new`), source origins (`token-origin`,
  `token-from-origin`, `token-slice`, `source-origin-*`, `source-cursor-span`),
  `i`, the `ct-definition-*` words that take a handle and `-get`, `-source`,
  `-candidates`, `-set-priority`, `-set-flags`, `-set-asm` and the effects,
  parser checkpoints, sessions, `ct-parser-slice` and `-tail`, `ct-macro-context`
  and the tokenizer's separators (`ct-tokenizer-*`), with the same output as
  l2c's: 304 test programs compile with l2s.
- `selfhost/l2s.sl` takes l2c's `--check-rstack`, `--check-dstack` (the inputs of
  a word's stack-effect comment), `--stack-guard`, `--crash-handler`,
  `--word-table` and `--source-embed`, writing l2c's checks, routines and tables;
  `tools/test_selfhost.py` runs the test programs with these options, their
  libraries and keystone, and checks their exit codes and output patterns: 321 of
  the 322 test programs that run compile with l2s and behave as l2c's builds.
- `selfhost/l2s.sl` builds libraries as l2c does: `--artifact` (a kind other than
  `exe` has no `_start` and needs no `main`) and `--c-abi`, l2c's SysV wrappers
  `l2_NAME(argc, ...)` of the words it exports and their C header (written beside
  the output, which `-o FILE` names). It takes `--ct-run-main` (the program built
  and run, its exit status l2s's), `--no-artifact`, `--emit-asm`, and l2c's options
  in a `flags` pragma; `--check-rstack` checks words run at compile time, and a
  compile-time `for` loop holds one cell of the return stack, as in l2c. Every
  test program that runs compiles with l2s and behaves as l2c's build (322).
- `selfhost/l2s.sl` takes `--leak-check`: the program built and run under `ptrace`,
  the regions its own code leaves mapped and the descriptors it leaves open reported
  with their call sites as l2c reports them (the same report for the 250 test
  programs compared). With `--leak-check` or `--no-artifact`, what compile-time code
  and the program write to stdout stays on stdout.
- `selfhost/l2s.sl` builds the program as l2c does, running `nasm` and `ld` (`a.out`
  unless `-o` names it; `--artifact shared`, `static` and `obj` with `ld -shared`, `ar`
  and `nasm`; `-l`, `-L`, `-Wl,` and object and library files for the linker); `--run`
  runs it with the arguments after `--`, `--emit-asm` writes the assembly instead (to
  stdout with `-o -`), and `-h`/`--help` lists the options.
- `selfhost/l2s.sl` names labels as l2c does, and builds the programs of `extra_tests/`
  and `examples/` and the documentation examples as l2c does: an import never finds
  the importing file itself, `identifier?` takes a token, `ct-definition-list-names`
  lists the compile-time built-ins, a language pack's macro is not taken for a word
  used before its definition, and `emit-event NAME` publishes an event. It rejects
  what l2c rejects among the cases under `tools/`: `]` with no open `[`, a block
  continued or closed across a list literal, invalid, reserved or repeated macro
  parameters, `compile-time` of a compile-only word in a definition, `runtime` after
  `compile-only` or `immediate` (and the reverse), an empty `match` range, an inline
  `:asm` body that returns before its end, and handles in a macro's metadata.
- `selfhost/l2s.sl` reports errors, lints and stack effects as l2c does: compile errors
  in l2c's words, places and notes; `--diagnostics-format json` and `sarif`; `-W NAME`,
  `-W all`, `--lint` and `--Werror`; every definition's data stack effect followed on
  its ops and checked against its comment; and `--explain`, generated from l2c's texts
  by `tools/gen_diag_codes.py`.
- `selfhost/l2s.sl` takes the rest of l2c's options: `--check`, `--error-limit`, the
  stack sizes, `--strip`, `--small`, `--version`, `--emit-tokens`, `--script`,
  `--ct-argv`, `--annotate-asm`, `--check-integrity`, `--clean`, `--pie`, `--libc`,
  `--debug` and `--dbg`, `--docs`, `--coverage`, `--profile`, `--watch`,
  `--macro-preview`, `--macro-profile` and `--preview`. Its event stream is l2c's:
  `--events-stream`, `--events-filter`, and every event with l2c's payloads
  (`import.*`, `macro.expansion`, `ct.execute.*`, `word.compile.*`, candidates and
  selections, errors and restore points). On every program of the repository its
  compile-time events are l2c's, and so are its parser positions and slices.
- `selfhost/l2s.sl` is written with the standard library (`prims.sl` removed) and
  keeps nothing at a fixed address. Its tables live in one region at the address the
  kernel gives.
- `selfhost/l2s.sl` has its own x86-64 assembler and ELF writer, a port of l2c's, and
  uses it by default (`--backend native`). A static program is built with no `nasm`
  or `ld`. What the assembler cannot encode (`--debug`, a missing instruction) goes
  to `nasm`. Compile-time `:asm` words are assembled by the own assembler first, then
  keystone, then `nasm`, in l2c and l2s alike.
- keystone can be a static library: `tools/build_keystone_static.sh` builds
  `tools/vendor/libkeystone.a`, which is ignored by git because keystone is GPLv2.
  `make` links it into l2c when it is there, and l2s links it into its C-call helper.
- `selfhost/l2s.sl` compiles through l2c's ops and optimizer:
  - each definition becomes l2c's op list;
  - l2c's op passes run with its limits: loop unrolling, the peephole, folding,
    copies of small words, tail calls, `--hot-words`;
  - l2c's pass over the written assembly runs;
  - a plain build's code goes through l2c's stack cache, so it is l2c's code.
  `--emit-ir` prints what l2c's prints for each of the 436 programs of `tests/`,
  `extra_tests/`, `examples/` and `docs/`.
- `selfhost/l2s.sl` leaves out dead code as l2c does, in every build. `--library-dce`
  (l2s's own) builds a library with only the words its `preserve` words reach.
- `selfhost/l2s.sl`'s `-O3` runs l2c's SSA form on each definition, as l2c does.
  `selfhost/l2s_ssa_c.sl` is main.c's SSA section translated into L2 by
  `tools/gen_l2s_ssa.py`. `selfhost/l2s_ssa.sl` gives it l2c's structures, made from
  l2s's dictionary and ops: the code l2s writes as text is read back as l2c's ops
  (lists, `{ }` lists, word addresses, C calls, labels and `goto`), and a `match` from
  a record of its clauses. On the repository's programs, each definition l2c's form
  compiles has l2c's code. The json, sort, fib, sieve and hashmap benchmarks run within
  2% of l2c's `-O3` builds. `--ir-report`, `--dump-ir` and l2c's `L2_IR_*` switches are taken.
- `selfhost/l2s` compiles itself in about 4 s (l2c builds it too), and two rounds of
  self-compiling give the same binary, plain and with `-O3`.
- `selfhost/libl2s.sl` is l2s as a library with libl2's C API (`libs/l2.h`), built
  by `tools/build_libl2s.sh` (`build/libl2s.a`, `build/libl2s.so`). An eval is
  compiled by l2s in a session kept for the process, optimized as a program is,
  assembled into memory by the own assembler and run on the caller's stacks.
  `test.py --libl2 l2s` links the tests that use eval with it.
- stdlib:
  - `regex.sl` gives regular expressions in Python's `re` syntax on bytes, matched as
    Python matches them.
  - `test.sl` is a unit-test framework: tests, tables of inputs, properties with
    shrinking, suites and fixtures, the `@skip`/`@xfail`/`@todo`/`@only`/`@timeout`/
    `@runs` marks, and checks that report the failing source with both values and a
    diff. It also has `assert-not-contains`.
  - `hash.sl` has SHA-1.
  - `process.sl` has `cmd_capture`, which runs a command with its stdout and stderr
    captured.
- `docs/tutorials/testing.md` teaches `test.sl`.
- `tools/l2test.sl` is the test corpus's runner written in L2. It runs what `test.py`
  runs, many cases at a time, with the same reports.
- `tools/l2tests` holds suites written with `test.sl`: ports of the event, lint and
  return-stack Python suites.
- The own assemblers (l2c's, l2s's and the Python compiler's) start `.text` at a 64-byte
  boundary (0x400100, was 0x4000f0). The code sits on the cache lines as in `ld`'s
  page-aligned `.text`: the sort benchmark built natively took 91 ms against 37 ms
  through `ld`, and now takes 37 ms.
- l2c's own assembler lays out programs of any size, as l2s's does: it takes up to
  20,000 passes to settle the jumps (was 200), and each pass goes over runs of
  bytes between labels and jumps instead of over every instruction. `selfhost/l2s.sl`,
  which needs about 220 passes, was handed to `nasm`, and l2c took about 13.5 minutes
  to build it. l2c now builds it with its own assembler in about 15 seconds, most of
  that its front end.
- l2s's programs start the data and return stacks at 64-byte boundaries. Where the
  stack tops fell in a cache line used to depend on the program's data, and that moved
  the hashmap benchmark by up to 7% (294 ms, now 277 ms; l2c's build takes 282 ms).
- l2c's `--source-embed` and `ct-definition-source` give no source for a definition whose
  first and last tokens come from different files, as the Python compiler gives none.
  `test.sl`'s test bodies (a template's `word` with the user's `end`) embedded the
  100 KB of text between the two.
- The three compilers declare C functions as `extern name` instead of `extern $name`.
  NASM 3 refuses a `$` followed by a letter in that directive: with `$`-prefixed hex
  numbers on, its default, it reads one there. Every program that called C failed
  to assemble with it. Calls keep the escape (`call $name`), which NASM 3 still accepts.
- l2s's `--source-embed` catalog lists the same definitions with the same source text as
  l2c's, in every test and example both compilers build (348 programs; none differed).
  Before, l2s listed every macro, left out `:asm`, `extern` and `callback` words, and
  gave no source for definitions that compile-time code emitted. It now does what l2c
  does: it drops unused macros and lists a `const` only once it is used. A definition
  read from a macro's expansion gets no source. A definition read from text given to
  `ct-definition-register-source` gets that text. A definition keeps its source when its
  body is set, or when it is cloned or renamed. The built-in `syscall` gets the source
  of a cimported `syscall` declaration.
- l2s writes the assembly for `--emit-asm` even with `--no-artifact`, as l2c and the
  Python compiler do. With `--ct-run-main` it prints its `wrote` line after the program's
  output.
- l2c's native backend (`L2_BACKEND=native`) writes the `.asm` file next to the object,
  as the `nasm` backend and the Python compiler do. Before, 5 tests failed because the
  file was missing.
- l2s's `ct-parser-set-pos`, `ct-parser-restore` and session rollback go to any
  position, as l2c's. Before, they reached only positions kept by `ct-parser-get-pos`,
  a checkpoint or a session. l2s keeps the reader's state at every token, 48 bytes each
  (the self-compile reads about 403,000 tokens and now peaks at 110 MB, up from 90 MB).
  Going back into an import the parse has finished and reading past its end still ends
  the input there, because l2s reads an import as a nested compile.
- l2s's `token-expansion-chain` gives l2c's frames: each macro's, rewrite's and token
  hook's, outermost first, and the frontend's for a token a frontend gave. Before, it
  was empty.
- l2s's compile-time control errors are l2c's: an `if`, `while` or `begin` left open or
  closed by the wrong word, and an `:asm` word without its `{`, give l2c's messages at
  l2c's places.
- l2s checks the stack effects of immediate and compile-only words as l2c does. It
  checks each body against its comment, warns when a word returns with different
  effects, and warns about calls that take more values than the stack holds. A word
  that is compile-only only because it calls a compile-time built-in is still checked
  as a runtime word, as in l2c. The call-site checks read the ops the optimizer left
  (`drop drop` is `2drop` from `-O1` on). Warnings on stdout now come before the ones
  on stderr, as with l2c, which holds stderr back until its emission ends.
- l2s's compile-time `+ - * / %` and `< > <= >= ==` take a string as its two cells at run
  time (address, then length), as l2c does. An operand of another kind is l2c's error,
  which names the operands. Division by zero and `INT64_MIN -1 /` are l2c's error;
  before, l2s itself would trap on the overflow. `emit` runs with no frame of its own,
  so its errors name the word that ran it, as in l2c.
- l2s's `--profile` and other non-plain builds of large programs no longer lose code
  where a word starts with a `with` block. When a word's code was moved into place, a
  stale record of the last push could take back text that was not a push, and
  `selfhost/l2s.sl` itself failed to assemble with `--profile`.
- Three words in `selfhost/l2s.sl` no longer leave their `for` counter on the return
  stack when they return from inside the loop: the tokenizer's separator test, the
  check for `ct.execute` subscribers and the assembler's jump-mnemonic test. In an `-O3`
  build of l2s, a caller's code has no frame to reset the return stack, so a stray cell
  could reach it. `--check-rstack` now finds nothing in `selfhost/l2s.sl`.
- l2s records a constant's file with its line above bit 47 instead of bit 40, so the
  file's address keeps all its bits. Before, in libl2s, a file name allocated from
  `mmap` lost its top bits, and the constant's diagnostics read the wrong address.
- l2s's `ct-definition-register-source` takes what l2c takes: `word` and `:asm`
  definitions with their modifiers, and anything else is l2c's
  `definition-source-invalid` error. Each definition it registers has its text, so
  `ct-definition-source` returns it instead of nil.
- l2s reports an operation it cannot emit, as l2c does, with
  `emission-op-unsupported` where a word the program reaches uses it. Before, the
  compile stopped where the operation was read.
- l2s's `runtime-only` flag is l2c's: set by `ct-definition-set-flags` too, read by
  `runtime-only?`, and checked when compile-time code calls the word, runs it as a
  token hook or expands the macro (`ct-runtime-only-target`). Handles compare by
  identity with `==` and `!=`, as in l2c. tests/ct/ct_runtime_only_flag.sl checks
  these.
- l2s checks match patterns as l2c does (`match-pattern-invalid`): `$*X` outside a
  rewrite, `!X`, a quantifier with nothing before it, a binding that is no
  identifier or is a keyword, and the removed `[_] => _` default. A quotation with an
  escape other than `\$name`, `` \` `` and `\\` is l2c's `syntax-escape-invalid`.
- l2s's token hooks run the definition of the name that is complete: a hook whose
  body is still being compiled leaves the earlier definition in place, as in l2c.
- An error inside an event handler is recovered at the handler, as in l2c: the
  publish goes on with the next handler and the compile reports the error. Before,
  l2s unwound the whole publish. `ct-event-subscribe` takes an owner definition, as
  l2c's does, and the subscription lasts only while the owner is selected.
- l2s's rewrite guard payload has l2c's `start` and `end`.
- l2s freezes a definition's body before a rewrite changes its source, when the
  body cannot be read again, as l2c does; events and `--macro-preview` lines are not
  given again while it does.
- l2s's shared libraries have l2c's words: an immediate word is a runtime word too,
  and a word that was compile-only only because it called compile-time words whose
  names a runtime definition took over later (a `cimport`'s accessors before
  `import stdlib.sl`) is read again as a runtime word. A call bound early to a name
  that a compile-only definition takes over later is l2c's
  `emission-compile-only-word` error. The library-mode asm parity check now finds no
  differences in 466 programs.
- The Python compiler's daemon is keyed by the virtual environment as well as the
  interpreter. A venv's `python` has the system interpreter as its real path, so a
  daemon started by the system `python3` served the venv's compiles without keystone,
  and every compile-time `:asm` word failed.
- l2c takes `-oFILE`, `-vN` and `--verbose=N` as the Python compiler does, and l2s
  takes `-vN`. In both, a level that is not an integer is the Python compiler's
  error (`argument -v/--verbose: invalid int value`, status 2). Before, l2c reported
  an unknown option and l2s read only the first digit.
- `--ct-run-main` (and `--script` and `--leak-check`, which run `main` the same way)
  refuses a `runtime-only` word that `main` calls, in all three compilers. The call
  is the `ct-runtime-only-target` error, reported where the program is emitted, as
  for a compile-only word, and `main` does not run. That covers a call through
  other words, through an inline word's body, and a word that compile-time code
  flagged after the call. Before, the Python compiler and l2s ran the word, and l2c
  stopped in the middle of the run with a bare message. An eval'd program still
  runs runtime-only words, because it runs inside the program.
- An error in an inline word's body names the word as "NAME (inline)" in its
  "while emitting" note, as the Python compiler does, in l2c and l2s. l2s no longer
  rejects a compile-only word in the body of an inline word that the program does
  not use.
- l2c no longer emits the body of a word that a C function of its name took over:
  at `-O3` its callers called the word's register body instead of the function,
  and a library exported the word.
- tools/test_selfhost.py builds stage 0 with l2c's own assembler and l2s's stage 1
  with stage 0's, instead of nasm, which took more than ten minutes on `l2s.sl`'s
  assembly at `-O0`. The three slowest tests now take 4 minutes, down from over 40.
  The library's check counts words against l2s's instead of comparing file sizes,
  which the library's dynamic symbol table inflates. tools/test_coverage.py compares coverage maps with each compiler's
  stdlib directory left out, because l2s reads its copy in `selfhost/stdlib`.
- l2s takes the address of an immediate word (`&f`) as l2c does: the word is
  compiled again as a runtime word after the input. Before, l2s reported that a
  macro or compile-time word has no address.
- `ct-control-pop` takes off a block the compiler opened (an `if`, `for`, `while` or
  `begin`), in l2s as in l2c, and `ct-control-push` of the frame it gave puts the
  block back with its labels. Before, l2s refused the pop, and l2c pushed back a
  frame without its labels, so the block's `end` jumped to a label that did not
  exist.
- l2s's grammar rewrites see a quotation as its backticks and the tokens between
  them, as l2c's do. Before, l2s refused a rule that would match across one.
- A quotation in a runtime word the program emits is `syntax-quotation-runtime`
  in l2s too, with the Python compiler's message in both.
- In a text macro, a `$` with no name after it is kept as text, and an `as` on the
  line after a `cimport` or `import` is an ordinary token, in l2s as in l2c.
- A frame's bad close op is l2c's `parser-control-frame-invalid` error in l2s,
  naming the frame and the op's index. `else`, `do` or `again` inside a block that
  compile-time code opened is l2c's `parser-control-mismatch`. A `break` in a loop
  frame without labels and the unquote of a map give l2c's messages.
- l2c reports a `$( expr )` inside a `$( ... )*` repetition at its `$`, with the
  `syntax-splice-invalid` code, as the Python compiler does. Before, the message
  ended with an internal line number. l2s gives the same error.
- `ct-definition-clone` and `ct-definition-rename` (and their `-by-name` forms)
  refuse a new name that a definition could not declare (not one token, or a
  number), with the Python compiler's `definition-argument-invalid` error, in l2c
  and l2s. A clone onto an existing name no longer prints l2c's redefinition
  warning, as in the Python compiler.
- A compile-time call of an `:asm` word on a stack shorter than its code reads is
  l2c's `ct-stack-underflow` error in l2s, which counts the cells as l2c does.
  Before, l2s ran the word on whatever lay below the stack. `pick` and `rpick` past
  the stack and `rswap` without two return stack cells are l2c's errors too.
- Compile-time data that names a label compile-time memory does not have (a word's
  code) reads it as 0 in l2s, as in l2c, and no longer fails to assemble.
- l2s's absolute paths in diagnostics and origins drop `.` and `..` parts, as l2c's
  and the Python compiler's do (`../dir/prog.sl` from `dir` is `dir/prog.sl`).
- tools/test_c_frontend.py also builds frontend programs with the compiler under test,
  not only through the eval library, and checks the frame of a frontend's token.
- The `ct-parser-set-token-hook` hook runs in one chain with the language packs' hooks,
  ordered by priority and registration, before keywords and grammar rewrites, as in the
  Python compiler. l2c ran it only on tokens its parser did not handle itself, so it never
  saw `word`, `end` or a quotation's backticks. l2s ran it after the grammar rewrites.
- In l2s, a token hook can take a quotation's backticks, as in the Python compiler: the
  quotation's text is read as tokens after them. Before, l2s refused such a hook.
- In l2s, a body compiled ahead of a change to the token hooks no longer repeats the
  notes and warnings its compile-time code gave when it was first read.
- The event of a definition error raised by compile-time code (`ct-definition-clone-by-name`
  with a bad name) is located at the call, as in the Python compiler. l2c placed it at the
  `compile-time` line, and l2s at the call with offsets.
- The global token hook (`ct-parser-set-token-hook`) is bound to the definition that was
  selected when it was set, in l2c and l2s as in the Python compiler. A redefinition of
  the hook's name that is still being read does not run as the hook.
- `ct-diagnostic-error` prints its `ct-diagnostic-raised` code and its notes in l2c, and
  `ct-diagnostic-error-at` places the error at the given line and column, as
  `ct-parser-error-at` does.
- The compile-time built-ins give the Python compiler's error when an argument has the
  wrong kind or value, in l2c and l2s. A sweep of the 298 built-ins, each given strings,
  `-1`s, lists, maps or nothing, now finds no difference between l2c and l2s. l2c differs
  from the Python compiler only in the five return stack words and in token positions:
  - The message names the argument ("`ct-control-get: key must be a string, got
    integer`", "`list-get expects an integer index, got string`") and carries the
    Python compiler's code (`definition-argument-type`, `language-pack-invalid`,
    `rewrite-mutation-invalid`, `ct-map-key-invalid`, `ct-collection-empty`, ...).
    l2s's messages had no code, a generic one, or none of the value.
  - A value shown in a message is the Python repr (`got 'x'`, `got [1, 'a']`,
    `got {'a': 1}`), quoted as Python quotes it (`"it's"`).
  - Arguments are checked in the Python compiler's order: a pack before a name in the
    pack, a map before its key, a cursor before its offsets, a priority before the
    pack's resource.
  - An empty compile-time stack is "`compile-time stack underflow`", and a stack
    word or an `:asm` word on a short stack is "`stack underflow in 'swap': needs 2
    value(s), has 1`". l2c named the enclosing word instead, and skipped the check
    for a compile-only word whose body is one built-in call (`dup` on an empty stack
    went on).
  - `r>` and `rdrop` with an empty return stack are the Python compiler's
    `ct-asm-failed` error. Before, l2c and l2s went on with nil.
  - An operation compile-time code emitted that no code is made of names its data
    (`unsupported operation 'zz' (data 'x')`).
- `==` and `!=` at compile time compare a list or a map by identity, as the Python
  compiler does: two empty lists are not equal, and a list is equal to itself. Before,
  l2c found any two lists or maps equal, and l2s failed on a map.
- A control frame that compile-time code pushed outside a definition is closed by the
  next `end` in l2s, as in l2c and the Python compiler. Before, l2s reported an
  unexpected `end`. When a definition starts while the frame is open, its first `end`
  closes the frame and the definition goes on to the next `end`.
- `ct-tokenizer-set-config`'s errors are the Python compiler's, with the
  `tokenizer-config-invalid` code, in l2c and l2s.
- A compile-time value that should be an integer and is not (a `for` count, an
  index) gives the Python compiler's message in l2c and l2s, with its Python type and
  repr: "`expected integer on compile-time stack, got str: 'x'`". A `for` count of
  another kind is reported at the call of the word that runs the loop, as in the
  Python compiler. l2c no longer reads a string of digits as an integer there.
- l2s's `ct-definition-body` and `ct-definition-body-by-name` give a body with
  control flow, `with` blocks, constants, lists or `match` as l2c's ops, with l2c's
  label names (`L_if_false_N`, a `for_begin` map of `loop` and `end`, `__wl_D_K`
  cells). Before, l2s refused such a body. l2s reads them from the log of ops the
  lints use, which now always keeps the label names and literal texts that only
  `--preview` kept (about 6 MB more for the self-compile), and logs compile-time words
  with `--preview` and `--emit-ir` too. tests/ct/ct_definition_body_control.sl checks
  this.
- l2s's `--emit-ir` writes a compile-time word's lists with l2c's labels
  (`list_begin L_list_N`) and its strings escaped as l2c escapes them (`"x\ty"`).
- A `$( )` value that cannot be unquoted gives the Python compiler's error in l2c and
  l2s, with the `syntax-splice-invalid` code, at the call of the word that builds the
  quotation: "`cannot unquote a map; use a Token, Syntax, string, integer, or a list
  of them`", "`an unquoted string must be one non-empty word, got 'a b'`", and
  "`'x$(...)y' pastes text onto the unquoted value, which needs exactly one token, got
  2`". Before, l2s unquoted nil, an empty string and a string of several words, or
  several tokens with text pasted on, without an error, and l2c's messages had no code
  and were placed at the quotation.
- A `$( expr )` inside a `$( ... )*` repetition in a macro's quotation is reported by
  l2s with l2c's notes (the definition, the macro and the block it is in). l2s now
  finds it while it reads the macro, not when it builds the macro at its `;`.
- A word that compile-time code emits into a compile-time word's body with
  `ct-op-emit`, and that does not exist, is an error only when the body runs, in l2s
  as in l2c. Before, l2s refused it while reading the body. The error is reported at
  the call of the running word in l2c too, as in the Python compiler.
- l2s builds a program again when another source file is built to the same output.
  Its link record did not name what was linked, and its temporary files are named
  after the source, so after `l2s a.sl -o prog`, `l2s b.sl -o prog` reported `prog is
  up to date` and left a.sl's program. The record now holds the object's path, as
  l2c's does. tools/test_selfhost.py's PIE test met this.
- tools/test_selfhost.py checks the three programs l2s used to refuse (a block the
  compiler opened popped by compile-time code, a rewrite across a quotation, the
  address of an immediate word) against l2c's errors.
- Defining `syscall` gives no notice in l2s, as in l2c and the Python compiler.
  Before, l2s warned about a redefinition, or noted that an `extern` took priority
  over the built-in.
- tools/c_asm_parity.py runs a program again, up to twice, before it counts a
  difference in its output. A program of processes that wait on each other can meet
  a timing limit under load.
- l2c calls a C function that took over an inline word of its name (an `extern`
  declared after it) as the Python compiler does, and writes the cached cells back
  before the call.
- `-O3` no longer turns a word's last call into a jump when the word keeps locals in
  its frame (their addresses taken): the callee read a freed frame. A `ret` inside a
  `for` loop in a `with` block leaves `r13` where the frame began, as at `-O2`.
- l2c `--ct-run-main` gives `main` the real stderr when it builds the program too:
  what `main` wrote to stderr was lost.
- A program without the standard library is not rewritten into words it does not define
  (`1 +` into `inc`, `drop drop` into `2drop`, `0 ==` into `not`, `16 *` into `shl`):
  the peephole leaves such pairs as they are, in both compilers.
- `-O3` takes the words it left to `-O2` before: calls of words whose effect is not known
  (`call` of an address, `pick` at a depth not known: the stacks in memory for them, the
  code after them working where they left `r12`), variadic C functions (their count a
  constant) and `match` on strings (the length, then the bytes eight at a time).
- `-O3` also takes shifts by counts not known, loops that leave cells each round (the
  stack in memory at their head), `jmp` (a tail jump), `r>`/`r@`/`rpick` of the
  caller's return stack cells and words that leave cells there, `rpick` at a depth not
  known, `match` guards of any code but a return (words called, strings, control
  flow), string patterns longer than 256 bytes, `with` locals whose addresses are
  taken (kept in the frame) and `CT` (0 at run time). `tools/test_ir.py` generates all
  of them, and counts a program that crashes as a failure.
- A word named only inside a `match` guard is compiled into the program (the Python
  compiler left it out: the link failed).
- Compile-time code that reads or writes memory it may not (a bad pointer, a native stack
  overflow) is a compile error, `ct-memory-fault`, in both compilers, not a crash.
- The two compilers report the same for more malformed programs: an import line after a
  definition keyword, `inline` or `preserve`; a stray word in a `flags` pragma (a library);
  `eval_program` without its `extern`; an error inside a definition (the word stays as it
  was: the Python compiler makes a word at its `end`); a word named as a macro (the macro
  until the word's `end`); recovery after `const`, `macro` and `with` errors.
- The Python compiler (`main.py`) is deprecated: `l2c` is the compiler. The Python one
  stays as the reference the tests compare `l2c` with and gets no new features; it
  says so on a terminal (`L2_NO_DEPRECATION=1` silences it). The `l2` command runs
  `l2c` (`--python` or `L2_COMPILER=python` for `main.py`, which it also falls back to
  without an `l2c`), and `l2 build --release` (`run`, ...) builds with `-O3`.
- No version numbers: `--version` prints the commit a build comes from (both compilers,
  `-dirty` with uncommitted changes; an install records it in `share/l2/COMMIT`), as do
  the man pages, `libl2.pc` and the language server.
- CI runs on Forgejo Actions (`.forgejo/workflows/test.yml`, containers on a `docker`
  runner), with a job for `make warnings` added.
- An `align` in code pads with long nops (at most two for 16 bytes), the same bytes
  from NASM (run with smartalign, `alignmode p6`) and from the own assemblers, not up
  to 15 one-byte nops that code falling into an aligned label ran one by one.
- `N pick` with a constant N is a copy of the value N cells down, read where the stack
  cache has it (a register or the stack's cell), not a call through an index.
- A flag made by `c1 if c2 else 0 end` and branched on at once (a `while` condition, an
  `if`) is two tests that branch out themselves (optimizer rule `and-branch`).
- A `with` local read again is the register its last read or store left it in, until a
  store that may change it, a call or a label.
- `-O3` (l2c only): words go through an SSA form, their stack values, return-stack values
  and `with` locals in registers (linear scan); a call (of a word whose effect comment
  gives its cells, or of a C function not variadic) writes the stacks back to memory for
  it; a word whose effect is known (its comment, or for a word without a comment the first
  shape its code bears out) and whose code keeps within its own cells gets a register body
  that callers in -O3 code call with the arguments and results in registers (rdi rsi rdx
  rcx r8 r9 / rax rdx rcx rsi, rbx and r14 kept), its usual entry moving the cells in and
  out (such a body may itself call words on the stack, keeping rbx and r14 around each
  such call when it does not use them, and calls in tail position are jumps); value
  numbering, if-conversion to cmov, loop rotation, loops aligned, bounds checks of one
  value fused, tests settled by the tests above them dropped, a way into a join whose test
  it settles goes past the join, a branch on `a and b` or `a or b` of tests split into a
  compare and a jump per test, a global's cells addressed as `[rel label + offset]`, and
  a cell loaded, changed and stored back changed in place (`add qword [mem], 1`), and
  data stack cells nothing reads after them not written;
  `--dump-ir` prints the form,
  `--ir-report` says which words took it or why not. `test.py --flags` passes compiler
  flags to every test.
- `-O3` goes further: loop-invariant code motion; closed forms for counted loops of sums
  (the loop gone) and `rep stos`/`rep movs` for loops filling or copying cells or
  bytes; code hoisting of products and divisions made on several ways; loads known on
  every way into a join taken as its parameter; dead stores dropped; shrink-wrapping
  (a base case or fast path returns before the frame is made); facts from branches
  (a value's sign, a value known nonzero) dropping the rounding of divisions by
  constants and tests they settle; a remainder and quotient of the same operands from
  one division; `:asm` words that keep to their cells read as code on registers (put
  in place) or called with only the registers they name changed; `rswap` of the word's
  own cells in registers; loads read from memory by the operation using them
  (`add rax, [m]`, `imul r, [m], k`, `cmp qword [m], 0`); loop rotation; register
  allocation hinting call arguments and results into their registers. Words are inlined
  automatically up to 2048 operations a word. A word without an effect comment gets a
  register body when its returns agree on one. `--ir-report` says why a word is not
  called with its arguments in registers. `L2_IR_REGS=n` (testing) limits the registers
  values may take.
- stdlib: hma's first region (up to 1 MiB) is static storage in `.bss` and an emptied
  region is kept as a spare for the next growth (a heap emptied and used again maps
  nothing); hashmap's arrays are one mapping, a resize moves the entries in one pass,
  and a map full of tombstones is rebuilt at its size; `strbuf_append_digits` writes
  the digits at once; pool chunks double in size up to 1 MiB; `fput`/`fputln` (float.sl)
  print printf's `%f` in L2 itself, byte-identical to glibc, so float programs link
  statically.
- examples: game_of_life and snake write each frame at once (bw_stdout), not a write per
  cell.
- Tools: the CI job o3-bench (each runtime benchmark built by l2c with `-O3` against
  `-O2`, a program more than 10% slower fails); `tools/bench_runtime.py --vs-flags` and
  `--compiler`; `tools/bench/runtime/json.sl`; `tools/test_diff_fuzz.py` fuzzes random
  nests of blocks with `break`/`continue`; `test.py` builds the l2 library under a lock
  (runs side by side).

- l2c reads a file with many `with` blocks in linear time: each `with` puts the code
  filling its frame in front of the tokens still to come, and l2c moved all of them
  (the whole rest of the input, which the command line reads at once) for each; it now
  keeps a gap at the place of the last such insertion. Compiling `selfhost/l2s.sl`
  (4,700 `with`s, 430,000 tokens) takes 2.2 s instead of 13.3 s; the output is the same.
- `tools/build_libl2s.sh` builds l2s's library at `-O3`, and selfhost/README.md shows
  the `-O3` build of l2s, which reaches a fixed point and compiles about three times
  faster (itself in 1.6 s instead of 4.7 s).
- l2s's `-O3` takes a `match` of any size: its record of a match had room for 64
  clauses of 16 tests each, and a larger one left its word on the stack. Five words of
  `selfhost/l2s.sl` (`ct-builtin` among them) now go through the SSA form as in l2c,
  whose `--ir-report` lines for them l2s's now equal; 1,833 of l2s.sl's 1,841 words are
  the same code from both compilers at `-O3`.
- l2c assembles a large executable in parallel parts, as the Python compiler does (the
  same parts, so the same object): whole word definitions that cannot fall through go to
  up to four nasm processes, labels used across parts get hidden aliases, and `ld -r`
  joins them. Before, l2c ran one nasm on the whole file, and nasm needs a pass for
  each link of a chain of jumps over each other: `selfhost/l2s.sl` assembled in 8.5
  minutes (some 500 passes), and now in 43 s. `L2_NASM_PARALLEL=0` turns it off and
  `=force` splits a file of any size, as for the Python compiler.
- `-O3` multiplies by a constant in two one-cycle steps where it can, as GCC does:
  `x * 13` is `lea t, [x + x*2]` then `lea t, [x + t*4]`, and `x * 6` is `lea` then
  `shl`, not `imul`'s three cycles. A remainder by such a constant (`% 13`) makes its
  quotient times the divisor the same way. `tools/bench/runtime/arith.sl` runs in
  0.179 s instead of 0.194 s (GCC -O2: 0.170 s). `L2_IR_OFF=ir_mul_steps` turns it off.
- l2s fills memory with `rep stosb` (its `fill-bytes` set one byte per loop): its
  `-O3` compile of itself takes 21 s instead of 28 s.

### Fixes

- The error for a compile-only word (a loop's `i`) in a quotation `q( ... )` was shown at some other line; it is at the word.
- evloop.sl: `ev_sched_run` ended the program with a signal when a waiting task was freed by
  another one and a new task took its place at once.
- async.sl: `task_free` (and `sched_free`) of a waiting task ended the program with a signal
  when the task caught what one of its own defers threw and its word then returned.
- libl2: `eval_program` gives the program's exit status, as documented: main's value or
  `exit`'s (it gave 0), 70 after an uncaught error, 128 and the signal's number when a signal
  ended it (it gave 1), and -1, not 4294967295, without a text. The program
  no longer has the host's signal handlers. `l2.h` declares it (`l2_eval_program`).
- libl2: an eval that failed kept its memory (0.7 to 5.7 KB each time, 1.9 MB when it imported
  str.sl); it gives everything back. What is left of one whose code ran is what the host may
  hold an address in: a global it made, or its code when it took a word's address (about 100
  bytes; of a module it imported, the module's code).
- libl2: after an eval that defined a word again and then failed while it ran, later texts
  called the failed definition. Forms, effects, documentation and rewrite rules a failed eval
  had set, and a pack it had begun, no longer reach the next text.
- libl2: a `match` could take the value of a failed eval's word for that of a later word of one
  literal; the kinds and modifiers a failed eval defined stayed defined.
- libl2: an `:asm` word run by compile-time code could run the code of one that a failed eval
  before it defined.
- libl2: after an eval that failed with a `let`, loop or `defer` block open, the locals of that
  block were still seen: a later definition could read one in place of a word of that name and
  give a wrong value; and after 65536 such evals no definition with a block could be read.
- regex: a pattern of some thousand bytes (lev's `*` on a very long word) overran the return
  stack; now only nesting counts, and over 200 deep it is refused with an error. A turn of a
  bounded repetition (`{,2}`) that matched nothing is the last one, as in Python.
- lev: `.` crashed the editor when the change it repeats had a `.` among its keys.
- lev, text.sl: Ctrl-R after `u` goes back the way `u` came, also when another branch of the
  undo tree is newer (it took the newest one).
- libl2: without address space for its session (`ulimit -v`) an eval fails with an error; it
  crashed.
- lev: `J` in visual mode joined the file's first lines, not the selected ones; a count before
  `r`, `m` or `q` stayed for the next command (`2rx` then `d$` took a line too many); a count
  before `o` or `O` repeats all the lines typed, not the last; a command on lines past the last
  one (`:2,5d` in three lines) is an error, not one on the last line.
- libl2: a compile-time word defined after an eval of top-level code only (`1 2 +`) failed
  with "a bad operation": its record was made in memory given back that was not zeros.
- An error in a thread that compile-time code started ends the compile (in libl2, the
  eval fails): the thread ended alone, and the word that joined it waited for ever or the
  compile went on. A thread still running at the end no longer keeps the compiler running.
- libl2: an eval that ends with an error no `try` catches fails (`L2_EVAL_STATUS_ERROR`), as
  l2.h says: in a C host it gave the result 70.
- libl2: a failing eval of broken control flow (`word q if end`) keeps 0.7 KB, not 2.8.
- A suffix modifier (`immediate`, `compile-only`, `noinline`, `pure`, ...) after an `extern`,
  `const`, `global`, `struct`, `enum`, `bits`, `variant`, `callback`, `macro` or `import` is an
  error at its place: it did nothing, or changed the word above. `pure`, `must-use`,
  `noreturn`, `returns-twice` and `takes-format` still go with an `extern`.
- Every program's stacks have a guard page (`--stack-guard`'s): recursion without an end
  stops with `error: return stack overflow (...)`, or `data stack` or `native stack`, and
  ends by SIGSEGV as before. It wrote over the data stack, and could go on with wrong
  values. The same on threads, in generators and tasks, and for `--crash-handler`, which
  could not name the stack of a generator. It adds some 7 us to a program's start.
- `regex_find_all` and `regex_split` find what Python's do after a match of nothing:
  another way to match at the same place counts (`[a-c]??` in `bb.` gives "", "b", "",
  "b", "", "", and gave only empty ones).
- An `arena-scope` in a `defer` of a block given to a macro builds when a `ret` in
  another expansion (a `range` loop's body) runs the defer.
- `f>str_g` gives all of up to 40 digits of a number below 1 (it cut the last three).
- `-O3`: a loop's value could be wrong after a branch in it when many values were in use;
  and a word with a `get_addr` (`setjmp`) and a `jmp` lost its frame at the `jmp`: it is
  compiled as at `-O2`.
- l2s runs without `/proc` (it ended in a memory fault).
- The functions `l2_compile` and `l2_jit_from_asm` return stay when an `l2_ctx` used
  before is freed: they were made in the context used last, not in the default one, and
  went with it.
- An eval that fails or ends by `exit` inside a `try`, a `finally` or an `arena-scope`
  closes them: the next `throw` went on in the ended eval's code (often without end).
- A bad memory access in an eval's compile-time code ends that eval, not the host, and
  evals whose compile-time code failed no longer count towards `--ct-max-depth` (after a
  thousand of them every compile-time word was refused).
- l2s's nasm (`--backend nasm`, or where its own assembler declines) pads an `align` in
  code with long nops, as l2c's: it ran without smartalign (`alignmode p6`), so the code
  of an `-O3` program had runs of one-byte nops where l2c's has one long one.
- `tools/gen_l2s_ssa.py` translates main.c's SSA form again: l2c's refusal of a
  runtime-only word under `--ct-run-main` read a setting the translator's C world
  lacked. l2s now sets it and marks its words runtime-only for the form, as l2c does.
- A program `eval_program` runs (in a child process) ends when the process that called
  it ends. Before, killing the caller left the child running: three timed-out
  `tools/eval_parity.py` runs left six of them spinning for hours. eval_parity.py also
  kills the eval host's whole process group when a test times out.
- The short type names `f32` and `f64` are `float` and `double` everywhere in a C
  signature: l2c read an extern's result, a callback's arguments and result and a
  compile-time C call's result as integers (and did not link libm for them), the
  Python compiler a callback's.
- l2c: a cimport'd `syscall` (`unistd.h`'s, priority -1) no longer takes the built-in
  `syscall`'s place, so the stdlib's `syscallN` words keep calling the kernel, as in the
  Python compiler. As there, the header's `syscall` is still the selected candidate (its
  `extern` declared, `selected?` in its record) while calls stay the built-in's.
- `-O3`: a register body calling a word that reaches past the return stack cells the
  body put there (`rswap` or `r>` of its caller's cells) is compiled on the stack (its
  cells were left unswapped); code hoisting no longer leaves a division by -1 where it
  traps, nor reads a product before it is made; a branch on `x ^ 0` reads its own flags;
  a loop's closed form keeps the constants read after it.
- The assembly pass's jump threading no longer follows a `jmp` to a register (a `jne` to
  such a label became `jne rcx`), both compilers.
- l2c read a file imported by two paths (`stdlib.sl` and `../stdlib/stdlib.sl`) twice,
  its words redefined: imports are keyed by their real paths.
- `.bss` with an `alignb` above 16 (`--coverage`'s counters) is laid out as nasm and ld
  lay it out by the own assembler's ELF writer; l2c's compile-time memory for a data or
  bss label keeps an `align` before it.
- hashmap: an insert or a missing key's lookup in a map filled with tombstones never
  ended. hma: `hinit` with a heap in use gave the new heap the static region over the
  old heap's blocks; `hrealloc` shrinking in place left the rest unmerged beside a free
  block.
- A `with` block holding an else-chain split into blocks inside `begin ... again`, or
  an `if` closed without an `end` of its own, is scanned for its `end` as the parser
  reads it (both compilers).
- `break`/`continue` out of a `match` clause leaves the clause's bindings at compile
  time in l2c too.
- An inline `main` is emitted, and the address of an inline word (`&name`) has a symbol
  (nasm failed, both compilers).
- The Python compile-time VM runs every test program (`--script`, `--ct-run-main` with
  `L2_CT_RUN_VM=1`): the labels of `ct-output-append-bss` have addresses, among others.
- l2c's native stacks (an `:asm` word run at compile time) have a page of zeros above
  their top: code reading past it faulted the compiler at times.
- l2c reads float literals as the Python compiler does (`1e-310`, `1e400`, `_` between
  digits; no hex floats), and the Python compiler keeps `-0.0` and `0.0` apart.
- A `goto` naming no label of its definition is `parser-label-invalid` in both
  compilers.
- `--docs-html` lists the compile-time words again (the page had none since `syscall`
  became one: it had no example), and says so on stderr when it leaves them out.
- A program's own definition of an operator or stack word (`word pick ... end`) is what
  compile-time code calls in l2c too, not l2c's built-in for the name.
- `--dump-ir` and `--ir-report` print on a cached build too (they printed nothing).
- The two compilers report the same errors, at the same places, with the same
  compile-time events, for malformed programs found by mutation fuzzing: modifiers
  (`inline`, `preserve`) not followed by a definition (an import line too), imports
  and flags directives, unclosed definitions, `with` blocks and quotations, `$( ... )`
  splices, `match` outside a definition, `set-body` and `register-source` errors,
  failing or unfit event handlers (reported once, with their subscription), rewrite
  rules, effect clauses of `:asm` words and compile-time recursion limits.

- hma.sl: a block whose size with its 16 bytes is a whole number of pages (`2097136
  halloc`) gets a region big enough for it (halloc returned 0); a region's list node is
  in the region itself (one mapping per region, not two) and a block freed whole is
  known for its region's only block without a walk of the region list (a JSON parse and
  free in a loop a third faster).
- Builds at once of sources with one name (`a/prog.sl`, `b/prog.sl`) from one directory
  wait for each other (a lock, `<temp>/<stem>.lock`): they shared `build/prog.asm` and
  `build/prog.o` and could link each other's code, or a broken executable (both
  compilers).
- A library (`--artifact shared`, `static`, `obj`, `module`) built with `--check-dstack`
  or `--debug` links: the routine its checks call was left out. `--coverage` needs an
  executable and says so.
- `--crash-handler` in a thread (threads.sl): the thread has an alternate signal stack of
  its own, so a fault there (a native stack overflow too) is reported; the data stack
  depth and the data and return stack overflows are the thread's, not the main
  thread's; and the native stack's callers are read no further than its top.
- `--profile` writes each sample from the interrupted thread's own stack, not one cell
  that threads shared.
- `--align` aligns a word whose code follows another word's `ret`: the pass over the
  assembly took an `align` after a `ret` or `jmp` out as code never reached (both
  compilers).
- An `else ... if` on one line that one `end` per block turns into nested blocks
  (`if a else b if c else d end e end`): an `else` of an inner block jumped to the
  outermost block's `end`, past the code between the `end`s (`e`). It now jumps
  to its own block's `end`, in both compilers.
- `global` and `sized_global` (`stdlib/gvars.sl`) take any word name: the data
  label is made from the name as word labels are (`line-no` is
  `line_2dno_global`). A hyphen or other punctuation used to go into the label
  unchanged and break the build.
- The Python compiler makes a non-ASCII word name into a label byte by byte, as
  l2c does (`café` is `w_caf_c3_a9`, its `--c-abi` wrapper `l2_caf__`). It kept
  the letters, so the two compilers' labels differed and a word that was called
  rather than inlined could lose its definition.
- l2c's compile-time VM leaves the values below an `:asm` word's operands as
  they were (`"s" 1 2 and` keeps `"s"` a string), as the Python compiler does;
  it read every string on the stack back as two integer cells.
- Deep recursion in code that the compile-time VM of l2c and libl2 runs (`main`
  under `--ct-run-main` and `--script`, `eval`, compile-time words under a raised
  `--ct-max-depth`) no longer ends in a segmentation fault a few thousand calls
  deep: the VM runs on a stack of its own, mapped as it is used, and takes less
  of it per call, so over two million nested calls fit. Past that, it stops with
  a `ct-recursion-limit` error.
- l2c's compile-time VM frees the label map and loop stacks of a word body it
  ran (one with labels: if/else, loops, match) when the body returns. Each call
  kept them, so a loop calling such a word a million times under `--ct-run-main`
  took 2.1 GB of memory.
- A program that uses threads (`threads.sl`) no longer hangs when built with
  `--check-dstack` or `--debug`. The data stack check measured every word
  against the main thread's stack, so it failed in each thread, which ended
  alone while the rest of the program waited for it. The check now bounds only
  the main thread's data stack: the words a thread runs on its own stack (and
  those a generator or an async task runs) are not checked.
- A failing `--check-dstack` or `--check-rstack` check ends the whole program
  with exit status 134, not only the thread it fails in.
- `test.py` stops a test's program after 300 seconds by default
  (`--runtime-timeout`, or the test's `runtime_timeout`): a program that hangs
  fails its test instead of stopping the suite.

## Up to f7029d114386 (2026-12-01)

What L2 had at that commit, by area.

### Language

- A stack language of 64-bit cells for Linux x86-64: a data stack (`r12`) for
  arguments and results and a return stack (`r13`) for `>r`/`r>`, `for` counters
  and `with` frames; programs start at `main`, whose top cell is the exit status.
- Definitions: `word ... end`; `:asm` words in NASM syntax; `inline`, `preserve`
  and `noinline`; `immediate`, `compile-only`, `runtime-only` and `compile-time`;
  definition candidates, where a redefinition keeps the earlier one and `priority`
  decides which is used.
- Literals: integers in decimal, hex, binary and octal with `_` separators,
  range-checked to 64 bits; doubles; characters with escapes; strings with escapes
  and a trailing NUL; list literals on the heap (`[ ... ]`) and in `.bss`
  (`{ ... }`, `{ ... }:N`).
- Control: `if`/`else` with else-if chains, `for`, `while ... do`, `begin ...
  again`, `break` and `continue`, `label`/`goto`, `ret`, word pointers (`&name`)
  with `call` and `jmp`; `with` locals, a frame per run of the block (recursion and
  tasks see their own); `match` in runtime code on integers, characters, constants,
  strings, ranges and alternatives, with `when` guards and jump tables for dense
  cases.
- Data layout: `struct`, `cstruct` with C's layout and alignment, `cunion`, array
  fields; `global` and `sized_global` (`stdlib/gvars.sl`).
- C: `extern` in raw and C form (integers, pointers, doubles, structs by value,
  struct results, stack arguments, variadic functions; results extended and
  `float`s converted by their declared types), `callback` to let C call an L2 word, `cimport` of C headers (functions, structs, unions, enum constants and
  `#define`s), libc and libm linked when the program calls C functions.
- Modules: `import` (each file once; the importer's directory, `.`, `-I` paths and
  the compiler's own directory searched), `import ... as P` and `cimport ... as P`
  prefixes, the `flags` pragma, `define`/`ifdef`/`ifndef`/`elsedef`/`endif`, custom
  frontends written in L2.
- Compile-time programming: a compile-time VM running L2; macros with parameters
  and backtick quotations (`$name`, `$( ... )` splices, repetition, escapes for
  nested quotations), `gensym`, lazy `const`; compile-time `match` over the input
  tokens with typed bindings, repetition groups, alternatives, ranges and guards;
  token hooks, rewrite rules and language packs; the compile-time API (lists, maps,
  strings, tokens, the parser and tokenizer, definitions and their candidates,
  diagnostics); compiler events (`on-event`, `emit-event`) and error recovery
  through `compile.error` handlers.
- Stack effect comments, checked by default for every word and every call, in
  cells for runtime words and in values for compile-time words; `stack-effect` for
  generated code.

### Compilers

- Two compilers of the same language that write byte-identical assembly: the
  Python compiler (`main.py`) and `l2c`, written in C (`main.c`), about ten times
  faster; the same options, diagnostics, events and build cache.
- Optimizations: constant folding (signed and unsigned), peephole rules, unrolling
  of short constant loops, a stack cache keeping values in registers within a word
  and across loop back-edges, inlining of small `:asm` words and small words,
  division by constants without `idiv`, tail calls, dead-code elimination and a pass
  over the assembly (jump threading, branch inversion, unreachable code, forwarding
  of reloaded stack cells and their dead stores); `-O0`, `-O1` (the default), `-O2`
  and `--fast-build`;
  profile-guided inlining (`--hot-words`); `--align`.
- Output: executables, shared and static libraries, objects, separately compiled
  modules (`--artifact module` with a `.l2i` interface), C ABI wrappers and a header
  (`--c-abi`), `--pie`, `--libc`, `--strip`, `--small`; nasm and ld by default, or
  an own x86-64 assembler and ELF writer (`--backend native`, `--backend keystone`).
- Diagnostics with codes, places, notes and help, going on after errors (up to
  `--error-limit`); lints (`-W NAME`, `--lint`), `--Werror`, `--explain CODE`,
  `--diagnostics-format json|sarif` with fix-its, did-you-mean help.
- Checks: the stack-effect checker, `--check-rstack` (also `L2_CHECK_RSTACK=1`),
  `--check-dstack`, `--stack-guard`, `--crash-handler` (all three with `--debug`),
  and `--leak-check`, which traces a run's memory mappings and file descriptors.
- Running and inspecting: `--run`, `--script`, `--ct-run-main`, `--dbg`, `--watch`,
  `--repl`, `--emit-asm`, `--emit-ir`, `--emit-tokens`, `--annotate-asm`,
  `--dump-cfg`, `--preview`, `--macro-preview`, `--macro-profile`, `--ct-profile`,
  `--ct-break`; limits for compile-time code (`--ct-time-limit`,
  `--ct-memory-limit`, `--ct-max-depth`, `--max-expansions`,
  `--macro-expansion-limit`).
- A build cache in both compilers (`L2_CACHE_DIR`, `L2_CACHE_MAX_MB`) and
  reproducible executables; a cache of assembled compile-time code; parallel nasm
  for large programs; JSON Lines event streams (`--events-stream`).
- The compile daemon of `main.py`: one per checkout, workers added on demand, a
  pre-parsed stdlib, reload on compiler changes, and its management commands
  (`--daemon-status`, `--daemon-stop`, ...); `--ct-vm c` runs `main.py`'s front end
  in libl2.

### Runtime

- Programs run without libc unless they call C: their own `_start`, Linux system
  calls through `syscall` and `stdlib/linux.sl`, 64 KiB stacks (`--stack-size`,
  `--rstack-size`).
- libl2 (`libs/l2.h`): `l2_eval_ex` and the older `l2_eval`, contexts with their
  own definitions that threads may share (`l2_ctx_*`) and a sandbox, `eval_env`
  and `eval_file` for L2 programs, a program mode, runtime compilation
  (`l2_compile`) and a keystone JIT (`l2_jit_from_asm`); Python bindings in
  `libs/l2.py`.
- Coverage (`--coverage`) and sampling profiles (`--profile`) recorded by the
  program itself.

### Standard library

- `stdlib.sl`: `core.sl` (stack, arithmetic, unsigned arithmetic, logic, bits,
  memory, return stack, system words), `mem.sl` (`alloc`, `free`, `memcpy`,
  `memmove`, `memcmp`, ...), `io.sl` and `utils.sl` (strings and conversions).
- Text: `str.sl` (search, split, join, replace, case, number parsing and printing,
  UTF-8), `strbuf.sl`, `fmt.sl` (printf-style formatting), `json.sl`, `intern.sl`.
- Data structures: `arr.sl`, `dyn_arr.sl`, `deque.sl`, `hashmap.sl`, `set.sl`,
  `sortedmap.sl`, `pq.sl`; allocators `arena.sl`, `pool.sl`, `hma.sl`, `sma.sl`.
- System: `fs.sl`, `process.sl` (processes, commands, pipes, signals), `bufio.sl`,
  `time.sl`, `term.sl`, `termios.sl`, `argparse.sl`.
- Networking: `net.sl` (TCP and UDP sockets over IPv4 and IPv6), `dns.sl` (a stub
  resolver for A and AAAA records: /etc/hosts, UDP, TCP for truncated answers), `tls.sl` (TLS connections through OpenSSL 3).
- Numbers: `math.sl`, `float.sl`, `rand.sl` (xorshift64*, PCG32), `hash.sl`
  (FNV-1a, CRC-32, SHA-256, SipHash-2-4).
- Concurrency: `threads.sl` (OS threads, mutexes, condition variables, semaphores
  and atomics), `async.sl` (cooperative tasks with non-blocking I/O) and `gen.sl`
  (generators).
- Programming aids: `test.sl` (assertions with a tally), `debug.sl`, `defer.sl`,
  `gvars.sl`, `lambda.sl`.
- Compile-time libraries: `meta.sl`, `ct_store.sl`, `macro_variadic.sl`,
  `macro_switch.sl`, `rewrite_trace.sl`, `control.sl`.
- `libs/`: `fn.sl` (a C-like function syntax), `http.sl` and `http_async.sl` (an
  HTTP/1.1 server toolkit), `nob.sl`.

### Tools

- The `l2` command: `build`, `run`, `debug`, `cov`, `prof`, `check`, `lint`, `asm`,
  `ir`, `tokens`, `test`, `new`, `fmt`, `stack`, `lsp`, `docs`, `repl`, `explain`,
  `clean`, `version`, with projects described by a `project.sl`.
- The documentation explorer (`--docs`, `--docs-serve`, `--docs-html`), a formatter
  (`tools/l2fmt.py`), a language server (`tools/l2lsp.py`), gdb commands
  (`tools/gdb/l2.py`), coverage and profile reports (`tools/l2cov.py`,
  `tools/l2prof.py`), `tools/event_tail.py`.
- A Makefile with installation, `pkg-config` file and man pages.
- Testing: `test.py` with its modes, `run_test_matrix.py`, the parity tools that
  compare the two compilers, golden assembly tests, mutation testing of the
  optimizer, a property test of constant folding, differential fuzzing, a
  sanitizer sweep, compile and runtime benchmarks.
- Documentation: the README, a language reference (`docs/reference.md`) and
  tutorials (`docs/tutorials/`), whose examples the tests compile and run, and
  `CONTRIBUTING.md`.

### Editors

- A tree-sitter grammar (Neovim, Helix, Zed and other tree-sitter editors), a VS
  Code extension with the language server, Vim and Neovim runtime files, and an
  Emacs mode; all indent as `l2 fmt` does (`tools/test_editors.py`).
