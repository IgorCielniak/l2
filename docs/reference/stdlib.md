# Standard library modules

What each module of `stdlib/` is for. (Part of the [language reference](README.md).)

The other modules are imported by name (`import json.sl`); each imports what it
needs. Each module's header comment shows its use, and each word has its stack
effect comment.

| Module | What it has |
|---|---|
| `str.sl`, `strbuf.sl`, `fmt.sl` | string utilities: searching, splitting (`split_ws`, `str_cut`), `strip_prefix`, case-blind comparison, `edit_distance`, padding, `indent`/`dedent`, C escapes, UTF-8 offsets, `digit_value`; string lists (`strlist_sort`, `strlist_index_of`, ...); a growable string buffer with number, binary and editing words (`strbuf_append_uint`, `_hex`, `_fixed`, `_le`, `_be`, `strbuf_insert`, ...); printf-style formatting (`printf`, `sprintf`, `bprintf` into a buffer, `dief` to stop with a formatted error) |
| `unicode.sl` | beyond ASCII: `uc_width` and `str_width` (terminal columns), grapheme clusters (`grapheme_len`, `grapheme_next`, `grapheme_count`, `grapheme_width`, UAX #29), `uc_props`, `uc_gcb`, `uc_emoji?`, the simple case mappings `uc_upper`, `uc_lower`, `uc_fold` and on strings `utf8_upper`, `utf8_lower`, `utf8_fold`, `utf8_eq_ci`; tables from the Unicode Character Database, written by `tools/gen_unicode.sl` |
| `encoding.sl` | hexadecimal (`to_hex`, `from_hex`, `hex_encode`), base64 and base64url, percent-encoding (`url_encode`), LEB128 |
| `float.sl`, `math.sl` | doubles: arithmetic and comparisons (`f+`, `f<=`, `fnan?`), the math words (`fsqrt`, `ffloor`, `fround`, `fmod`, `fsin`, `fatan2`, `fexp`, `flog`, `fpow`, ...), writing them (`f>str_f` fixed, `f>str_e` with an exponent, `f>str_g` the shorter, all correctly rounded; `f>str_short`, the shortest text that reads back the same; `fputln`) and reading them (`str>float`); integer powers, gcd, square roots, rounding to multiples (`align_up`), floor and rounded division (also of doubles: `ffloordiv`, `ffloormod`, `ffloordivmod`, as Python's `//` and `%`), `cmp`, `mix64`, saturating and checked arithmetic, bit counts |
| `simd.sl` | vectors of 128 bits (SSE2), each a value of two cells of a kind of its own: `v2f` (2 doubles), `v4f` (4 floats), `v2i` and `v4i` (integers of 64 and 32 bits), `v16b` (16 bytes); loads and stores (`v4f@`, `v4f!`, `v4f_aligned@`), `v4f_splat`, `v4f_make`, lanes (`v4f_0`, `v4f_lane`, `v4f_set`), arithmetic (`v4f+`, `v4f_min`, `v4f_sqrt`; `v16b_adds` saturates), comparisons to masks with `v4f_select` and `v4f_mask`, bits, shifts, shuffles (`v4f_reverse`, `v4f_zip_lo`), `v4f_sum`, conversions (`v4i>v4f`); at `-O3` they stay in xmm registers; see [tutorials/performance.md](../tutorials/performance.md#several-numbers-at-once) |
| `arr.sl`, `dyn_arr.sl` | words on `[ ... ]` and `{ ... }` lists (`foreach`, sorting, ...); `da_foreach` and `strlist_foreach`, the same loop over a `dyn_arr` and a string list (`da da_foreach i in ... end` names the index); the counted loops `upto` and `range`; `sort_by` (stable, by a comparator) on cells and `sort_records` on records of any size; `lower_bound`, `upper_bound`; growable arrays of cells, with edits at an index (`da_insert`, `da_remove`, `da_swap_remove`), `da_extend`, `da_find`, `da_reverse`, `da_each`, `da_sort_by`; new arrays from one: `da_slice`, `da_map`, `da_filter`; `da_get_or`, a lookup that is never outside the array |
| `blk.sl` | the memory of the containers: `blk_alloc`, `blk_alloc0`, `blk_free`, `blk_realloc` (each given the block's size): hma's `halloc` up to `BLK_BIG` (256 KiB) bytes, a mapping of its own above, grown with `mremap` |
| `blk.sl` (allocators) | an allocator is a record of three quotations, alloc `[* \| size] -> [* \| ptr]`, free `[*, ptr \| size] -> [*]` and realloc `[*, ptr, old \| new] -> [* \| ptr']`: `allocator_new`, `allocator_hma`, `arena_allocator`, `pool_allocator`, `slab_allocator`, `allocator_free`; the containers' `da_new_in`, `hm_new_in`, `pq_new_in`, `dq_new_in` and `strbuf_new_in` (allocator last) keep it for their growth and free (`da_allocator`, `hm_allocator`, `pq_allocator`, `dq_allocator`, `strbuf_allocator` read it; 0 is the default, blk.sl's) |
| `hashmap.sl`, `smap.sl`, `set.sl`, `sortedmap.sl`, `deque.sl`, `pq.sl`, `intern.sl` | hash maps keyed by cells; maps keyed by strings (copies of the keys, or the caller's); sets of integers and of strings, an ordered map, a double-ended queue, a priority queue (`pq_pop` leaves the queue on the stack, as `da_pop` does), string interning; dyn_arr, hashmap, pq, deque and strbuf take their blocks from blk.sl |
| `errno.sl` | the errno constants (`ENOENT`, `EAGAIN`, ...), `errno_name` and `strerror` (either sign) |
| `hma.sl`, `arena.sl`, `pool.sl`, `sma.sl`, `slab.sl` | a heap allocator (`halloc`, `hfree`, `hrealloc`); arenas freed all at once (and `arena-scope`'s: `arena_current`, `arena_redirect`, `arena_owns?`, `arena_quot`); pools of fixed-size objects; a small simple allocator; size classes for many small blocks (`slab_alloc`, `slab_free`, `slab_reset` to give it all back) |
| `gvars.sl` | `global` and `sized_global` (see [Globals](types.md#globals)) |
| `enum.sl` | `enum` (see [Enums](types.md#enums-enumsl)), with a check of the matches on one, `bits` (see [Bit sets](types.md#bit-sets-bits-enumsl)) and `variant` (see [Variants](types.md#variants-variant-enumsl)) |
| `modifiers.sl`, `modifiers_builtin.sl` | modifiers of your own made easy: `tag`, `hot`, `traced`, `timed`, `leaf`, `nosys`, `flags-modifier`, `wrap-modifier`, `check-modifier` (see [modifiers.sl](modifiers.md#modifierssl)); the built-in modifiers written with the API (opt-in) |
| `fs.sl`, `bufio.sl`, `process.sl`, `time.sl`, `tz.sl` | paths (`path_normalize`, `path_relative`, `realpath`, `getcwd`), files and directories (`open_file` with open(2) flags, `copy_file`, `chmod`, `walk`, `rm_tree`, `mkdtemp`, `temp_file`, `file_write_atomic`), reading a descriptor to its end (`fd_read_all`, `read_stdin`); buffered reads and writes; the environment, `which`, child processes (with environment changes, a working directory, stdin text and a time limit; `shell_quote`), signals and their names; clocks, sleeping and calendar dates, `strftime`-style formatting (`strbuf_append_time`, `time_format`), RFC 3339 text written and read (`rfc3339`, `iso8601>unix`); time zones from TZif files and POSIX TZ strings (`tz_load`, `tz_parse`, `tz_offset`), the local time (`unix>local`) |
| `net.sl`, `dns.sl`, `tls.sl`, `poll.sl`, `url.sl`, `http.sl`, `http_async.sl` | TCP and UDP sockets over IPv4 and IPv6, Unix sockets (`unix_listen`, `unix_connect`, `socketpair`), `sock_set_timeout`, `tcp_nodelay`, `sock_shutdown`, with whole sends and reads (`sock_send_all`, `sock_recv_exact`); a DNS resolver; TLS through OpenSSL; epoll sets (`poller_new`, `poller_wait`), timerfd and eventfd, `wait_fd`; URLs and query strings (`url_parse`, `query_get`); an HTTP/1.1 server toolkit (requests read with their headers and bodies, responses written) and a client (`http_get`, `http_fetch`: chunked bodies, no TLS), the server words also for `async.sl`'s tasks |
| `fault.sl` | stack overflows a program can handle: `stack_guard`, `signal_handle_fault`, `fault_stack` (see [Cells and stacks](machine.md#cells-and-stacks)) |
| `pty.sl` | pseudo-terminals: `pty_open` (master and slave), `pty_spawn` (a process.sl command on a new one of a size, in a session of its own), `pty_resize`, `pty_size`, `pty_read_all` (the program's output until it ends) |
| `evloop.sl`, `signalfd.sl`, `inotify.sl` | an event loop running a quotation per event: `ev_on_fd`, `ev_timer` (one-shot or repeating), `ev_signal`, `ev_watch` (inotify), `ev_child` (pidfd), `ev_cancel`, `ev_run`, `ev_run_once`, `ev_stop`, `ev_count`, `ev_free`, `ev_sched_run` (async.sl's tasks on the loop); signals as descriptors (`sig_block`, `sig_unblock`, `sig_blocked?`, `signalfd_new`, `signalfd_read`); file change events (`inotify_new`, `inotify_add`, `inotify_remove`, `inotify_read`, `inotify_next`, `inev_mask`, `inev_name`, the `IN_` bits); see [tutorials/systems.md](../tutorials/systems.md#an-event-loop) |
| `async.sl`, `gen.sl`, `threads.sl` | cooperative tasks with non-blocking I/O and `async_sleep_ms`; generators; OS threads (the stdlib's state is each thread's own, and its heaps take a lock once a thread runs), mutexes, condition variables, semaphores, atomics, bounded channels (`chan_put`, `chan_get`), wait groups, `once` and read-write locks |
| `taskgroup.sl` | groups of `async.sl`'s tasks that start and end together: `task-group ... end`, `task-group-ms`, `task_start`, `task_call` and `task_result`, `task_group_cancel` (see [Task groups](#task-groups-taskgroupsl)) |
| `json.sl`, `regex.sl`, `hash.sl`, `rand.sl` | JSON parsing, querying and writing (compact or indented, `json_emit_pretty`), with doubles (`json_new_float`, `json_float`); regular expressions in Python's `re` syntax, on bytes, with `regex_escape`, `regex_split` and `regex_find_all` as Python's, and `regex_search_pieces` and `regex_search_chunks` for text held in pieces (searched without joining them); FNV-1a, CRC-32, Adler-32, SHA-1, SHA-256, HMAC-SHA-256, SipHash; xorshift64* and PCG32 generators |
| `mt.sl`, `bigint.sl`, `bitset.sl`, `uuid.sl` | the Mersenne Twister, giving Python's `random` numbers for a seed; integers of any size with Python's arithmetic (`big_add`, `big_mul`, floored `big_divmod`, `big_pow`, decimal text); fixed-size bit sets; random UUIDs, UUID text |
| `csv.sl`, `ini.sl`, `diff.sl`, `compress.sl`, `log.sl` | CSV read and written (quoted fields, another separator); INI files; line diffs (`diff_lines`, `diff_write`, `diff_text`); DEFLATE decoding (`inflate`, `zlib_decompress`, `gunzip`); leveled log messages (`log_info`, `logf`, `L2_LOG`) |
| `term.sl`, `termios.sl` | ANSI terminal sequences, colours and styles (`term_sgr`, `SGR_RED`, ...), the terminal's size and whether to use colour (`term_size`, `term_color?`); raw terminal input and `isatty` |
| `linedit.sl` | reading a line from a terminal, edited in place (`le_new`, `le_read`): the usual Emacs keys, a history kept in a file (`le_history_file`, `le_history_save`) and Tab completion from a word the program gives (`le_set_completer`); a plain read when not on a terminal |
| `live.sl`, `live_client.sl` | `--live` (a program that takes new definitions while it runs): the program's side, which `--live` imports itself, and the client's: `live_send` sends a text to the program of a PID, `live_connect` and `live_answer` do so without waiting |
| `build.sl` | build scripts: compilations run by l2s in child processes (`compilation-new`, `compilation-add-file`, `compilation-run`) with their results as records (the status, the artifact, `Diagnostic`s, the times), `compilation-run-all` (at once, printed in a fixed order), `build-glob`, `build-stale?`, `build-copy` and a target table (`target-add`, `target-compile`, `targets-main`); `l2 build` runs a `build.sl` (see [tutorials/build.md](../tutorials/build.md)) |
| `argparse.sl`, `test.sl`, `debug.sl` | command line options (every value of a repeated one with `ap_get_all`); unit tests (see [tutorials/testing.md](../tutorials/testing.md)); `dump` and other debugging aids (`catch_runtime_error`, `try_call`: a word run in a child process) |
| `quot.sl` | quotations: `q( ... )` (static), `q( a b | ... )` (copies of the locals: `with`, `let` or a loop's index; `a @` in the body), `curry`, `compose`, `quot` (`&word`), `qcall`, `qfree`, boxes (`box_new`, `box@`, `box!`); see [tutorials/data.md](../tutorials/data.md#code-as-a-value-quotations) |
| `except.sl` | `try ... catch ... end` and `try ... finally ... end`, `throw` from any depth (the stacks put back, the defers of the scopes left run), `rethrow`; errors as codes or records (`err_new`, `throw_msg`, `err_code`, `err_msg`); a throw nothing catches is reported on stderr (`uncaught error: ...`, and under `--debug` `  thrown in word NAME`) with exit status 70; compile-time code throws and catches too, an error it does not catch being a diagnostic (`ct-uncaught-throw`) at the call that threw it; see [tutorials/errors.md](../tutorials/errors.md#throwing) |
| `eval.sl` | L2 source compiled and run while the program runs, by l2s's library |
| `l2build.sl` | programs compiled while the program runs, from texts in memory or files (`l2_build_new`, `l2_build_source`, `l2_build_option`, `l2_build_run`), with their diagnostics as structs (`l2_build_diag`, `BuildDiag`); needs l2s's shared library (see [embedding](../tutorials/embedding.md)) |
| `linux.sl` | the system call numbers and constants (open, fcntl, `AT_*`, `CLOCK_*`, poll and epoll, `MSG_*`), and a macro for each call (`syscall.read`, ...) |
| `lambda.sl`, `meta.sl`, `ct_store.sl`, `metaprogram.sl`, `macro_switch.sl`, `macro_variadic.sl`, `rewrite_trace.sl`, `control.sl`, `scopes_builtin.sl` | compile-time helpers: lambdas, macro and rewrite tools, a compile-time key/value store, macros switched off, variadic macro arguments, rewrite tracing, the control words written in L2 |
| `derive.sl`, `derive_json.sl` | a type's text, equality, hash and JSON words made from its fields (see [Words made for a type](types.md#words-made-for-a-type-derivesl)) |
| `template.sl` | `template` and `make`: words and types written once and made for each type (see [Templates](types.md#templates-templatesl)); `int.eq`, `int.less`, `int.hash`, `ptr.eq`, `ptr.hash` |
| `containers.sl` | containers of one type, as templates over the modules above at the same cost: `make Points Vec(Point)`, `Queue(T)`, `Map(K V)` (needs `K.hash` and `K.eq`), `StrMap(V)`, `Set(T)`, `PriorityQueue(T)` (needs `T.less`); a wrong kind put in one is a warning |
| `tree.sl` | the trees `ct-def-tree` gives, walked (see [Bodies as trees, and new bodies](compilation.md#bodies-as-trees-and-new-bodies)) |
| `plugins/lint/*.sl` | the lints of `-W NAME` (see [Lints](compilation.md#lints)) |
| `plugins/test.sl`, `plugins/registry.sl` | the test plugin, and a table of commands made from the words themselves (see [Plugins](compilation.md#plugins)) |

## Task groups: `taskgroup.sl`

```
task-group BODY end
MS task-group-ms BODY end
```

A group is left only when all the tasks started in it have ended. No task outlives its
group, and no error of a task is lost.

```l2
import stdlib.sl
import taskgroup.sl

#price [* | n] -> [* | price]
# As if a server was asked for it.
word price dup async_sleep_ms 100 * end

word main
    task-group
        q( 20 price ) task_call
        q( 10 price ) task_call
        task_result swap task_result +
    end
    puti cr

    try
        50 task-group-ms
            q( defer "closed" puts end 60000 async_sleep_ms ) task_start
        end
    catch err_msg puts end
    0
end
```

```output
3000
closed
Connection timed out
```

| Word | Effect | What it does |
|---|---|---|
| `task_start` | `[* \| q] -> [*]` | starts a task that runs the quotation |
| `task_call` | `[* \| q] -> [* \| call]` | the same for a quotation that leaves a result |
| `task_result` | `[* \| call] -> [* \| value]` | waits for the result; throws `-ECANCELED` when the task ended without one |
| `task_done?` | `[* \| call] -> [* \| flag]` | 1 when its task has ended |
| `task_cancel` | `[* \| call] -> [*]` | cancels this task alone |
| `task_group_current` | `[*] -> [* \| group]` | the innermost group here, 0 for none: hand it to other code |
| `task_group_start` | `[*, group \| q] -> [*]` | `task_start` in that group |
| `task_group_cancel` | `[* \| group] -> [*]` | cancels its tasks, and its BODY |
| `task_group_count` | `[* \| group] -> [* \| n]` | how many of its tasks have not ended |

**Quotations.** `q( fd | fd @ client ) task_start` gives the task a copy of `fd`. The group
frees the quotation. A new task first runs when the code that started it waits.

**Without a scheduler.** In `main`, or anywhere outside a task, a group brings its own
scheduler, and its BODY may wait as a task does. In a task (of `sched_run`, `ev_sched_run`
or another group) it uses that task's scheduler.

**Errors.** When a task throws an error it does not catch, or BODY does, the other tasks are
cancelled. When all have ended, the error is thrown at the group's `end`. Only the first
error counts. `task-group-ms` throws `-ETIMEDOUT` when the time is up. In a server, put a
`try` in each connection's task, or one bad connection ends them all.

**Cancelling.** A cancelled task is thrown out of what it waits for: `yield`, `await_fd`,
`async_read`, `async_write_all`, `async_accept`, `async_sleep_ms`, `task_result`,
`task_park` or the end of a group. Its open `defer`s, `finally` parts and `arena-scope`s
run. Its `catch` parts do not, so a loop that catches every error ends too.

- A task that does not wait is not stopped: it goes on until it waits or returns, and the
  group waits for it. Give a long computation a `yield` now and then.
- A task cancelled before it first ran still starts, and ends where it first waits. So what
  it was given (a socket) is closed by its `defer`.
- Clean-up code may wait, and is not cancelled again. Use `task-group-ms` around what might
  wait for ever.
- When a `defer` throws an error while the task ends, and a `catch` of the task takes it, the
  task goes on from there.
- The words of `threads.sl` (`chan_get`, `mutex_lock`) stop the whole thread, not one task:
  no cancelling reaches them.

`task_group_cancel` is no error: the code after `end` goes on. It is for the first answer
of several, or for a server that stops. Only when BODY itself was cut off does `end` throw
`-ECANCELED`.

**What tasks share.** A `defer` or `let` in BODY ends with BODY, before the group waits.
Make what the tasks use before the group, and free it after.

`ret` and `break` out of BODY wait for the tasks too. Groups nest: an inner one ends before
the outer one goes on. A group is not for compile-time code.

`task_park` and `task_wake` (`async.sl`) make a task wait for another one: queues and locks
between tasks can be made of them. Test the condition in a loop around `task_park`.

## The larger libraries: `libs/`

Import them with their directory: `import libs/tui.sl`.

| Library | What it has |
|---|---|
| `fn.sl` | functions with parameters, infix expressions and `return`, made with compile-time code |
| `tui.sl`, `tui_ev.sl` | terminal interfaces: keys, mouse, a screen drawn where it changed, lists, text views, a line editor, tabs, popups; its keys from an `evloop.sl` loop |
| `text.sl` | the text of an editor: lines, marks that follow edits, undo, search, saving |
| `vt.sl` | the screen of a terminal emulator, for a program inside a program |
| `lsp.sl` | language servers: the protocol, the open documents, positions in UTF-16 |
| `nob.sl` | shell commands from a program (for builds, `build.sl` has more) |
| `elf.sl` | an ELF program's symbols and lines, for debuggers and profilers |
| `l2fmt.sl`, `l2lsp.sl`, `l2cov.sl`, `l2prof.sl`, `l2editor.sl` | the code of the tools |
| `l2.h`, `l2.py` | the compiler's library for C and for Python (see [tutorials/embedding.md](../tutorials/embedding.md)) |
