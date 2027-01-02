# Standard library modules

What each module of `stdlib/` is for. (Part of the [language reference](README.md).)

A module is imported by its path below `stdlib/`: `import json.sl`, `import lang/enum.sl`; each
imports what it needs. The folders say what a module is for:

| Folder | What is in it |
|---|---|
| `core/` | the base: what `import stdlib.sl` gives, and the words that open and close blocks, which are there without an import |
| `lang/` | what adds to the language: enums, patterns, quotations, generics, compile-time tools |
| `sqlite/` | the database |
| `tui/` | terminal interfaces |
| `web/` | servers, clients, pages and components |
| `bpf/` | programs in the kernel |

What many programs use (`str.sl`, `fs.sl`, `json.sl`, ...) is in none of them. Old names, from before
the folders (`import enum.sl`, `import libs/html.sl`), are changed by `l2 migrate`.

The tables below go by what one wants to do, not by folder. The comment at the top of each
module shows its use, and each of its words has its effect above it. [`l2 docs`](../tools.md)
searches them all, and [`l2 find`](find.md) finds a word by an example of what it does.

More about some of them, further down:

- Tasks and processes: [task groups](#task-groups-taskgroupsl),
  [tasks on io_uring](#tasks-on-io_uring-async_uringsl),
  [programs beside tasks](#programs-beside-tasks-async_processsl),
  [programs locked in](#programs-locked-in-sandboxsl), [tests of tasks](#tests-of-tasks-async_testsl),
  [telling `--check-threads`](#telling---check-threads-what-orders-what)
- The system: [programs in the kernel](#programs-in-the-kernel-bpfbpfsl),
  [files larger than the memory](#files-larger-than-the-memory-file_linessl),
  [git repositories](#git-repositories-gitsl)
- Words and memory: [hooks](#hooks-langhooksl), [stacks of your own](#stacks-of-your-own-stacksl),
  [structs of arrays](#structs-of-arrays-soasl), [relative pointers](#relative-pointers-relptrsl)
- Data: [types from data files](#types-from-data-files-import_datasl),
  [parsers from a grammar](#parsers-from-a-grammar-pegsl), [SQLite files](#sqlite-files-sqlitesqlitesl),
  [patterns as words](#patterns-as-words-regex_wordssl), [decimals](#decimals-decimalsl),
  [binary formats](#binary-formats-formatsl), [searching a help text](#searching-a-help-text-searchsl)
- Logging in: [secrets](#secrets-secretsl), [passwords and codes](#logging-in-passwordsl-totpsl)
- The terminal and numbers: [tables](#tables-in-the-terminal-tuitablesl),
  [charts](#charts-in-the-terminal-chartsl), [metrics](#metrics-metricssl)
- The web: [a server](#a-web-server-webserversl), [pages and routes](#pages-and-routes-webhtmlsl-webroutessl),
  [pages that change in place](#pages-that-change-in-place-weblive_pagessl),
  [components](#components-webcomponentsl), [ready-made parts](#ready-made-parts-webpartssl),
  [accounts](#logging-in-webloginsl), [Markdown](#markdown-webmarkdownsl),
  [source code as HTML](#source-code-as-html-webhighlightsl)

## All modules

### Texts, numbers, common formats

| Module | What it has |
|---|---|
| `str.sl`, `strbuf.sl`, `fmt.sl` | string utilities: searching, splitting (`split_ws`, `str_cut`), `strip_prefix`, case-blind comparison, `edit_distance`, `nearest_in` and `did_you_mean` (for messages about a mistyped name), padding, `indent`/`dedent`, C escapes, UTF-8 offsets, `digit_value`; string lists (`strlist_sort`, `strlist_index_of`, ...); a growable string buffer with number, binary and editing words (`strbuf_append_uint`, `_hex`, `_fixed`, `_le`, `_be`, `strbuf_insert`, ...); printf-style formatting (`printf`, `sprintf`, `bprintf` into a buffer, `dief` to stop with a formatted error) |
| `strs.sl` | a string list that owns its strings: `strs_push_copy`, `strs_push_own`, `strs_own` (makes the list of a `split` its own), `strs_set_copy`, `strs_remove_at`, `strs_take_at`, `strs_reset`, `strs_free`; read with the `strlist_` words; also in an allocator (`strs_new_in`) |
| `scan.sl` | a text taken apart from its front, without copies: `scan_word`, `scan_int`, `scan_skip`, `scan_space`, `scan_line`, `scan_until` |
| `unicode.sl` | beyond ASCII: `uc_width` and `str_width` (terminal columns), grapheme clusters (`grapheme_len`, `grapheme_next`, `grapheme_count`, `grapheme_width`, UAX #29), `uc_props`, `uc_gcb`, `uc_emoji?`, the simple case mappings `uc_upper`, `uc_lower`, `uc_fold` and on strings `utf8_upper`, `utf8_lower`, `utf8_fold`, `utf8_eq_ci`; tables from the Unicode Character Database, written by `tools/gen/unicode.sl` |
| `encoding.sl` | hexadecimal (`to_hex`, `from_hex`, `hex_encode`), base64 and base64url, percent-encoding (`url_encode`), LEB128 |
| `float.sl`, `math.sl` | doubles: arithmetic and comparisons (`f+`, `f<=`, `fnan?`), the math words (`fsqrt`, `ffloor`, `fround`, `fmod`, `fsin`, `fatan2`, `fexp`, `flog`, `fpow`, ...), writing them (`f>str_f` fixed, `f>str_e` with an exponent, `f>str_g` the shorter, all correctly rounded; `f>str_short`, the shortest text that reads back the same; `fputln`) and reading them (`str>float`); integer powers, gcd, square roots, rounding to multiples (`align_up`), floor and rounded division (also of doubles: `ffloordiv`, `ffloormod`, `ffloordivmod`, as Python's `//` and `%`), `cmp`, `mix64`, saturating and checked arithmetic, bit counts |
| `simd.sl` | vectors of 128 bits (SSE2), each a value of two cells of a kind of its own: `v2f` (2 doubles), `v4f` (4 floats), `v2i` and `v4i` (integers of 64 and 32 bits), `v16b` (16 bytes); loads and stores (`v4f@`, `v4f!`, `v4f_aligned@`), `v4f_splat`, `v4f_make`, lanes (`v4f_0`, `v4f_lane`, `v4f_set_lane`), arithmetic (`v4f+`, `v4f_min`, `v4f_sqrt`; `v16b_adds` saturates), comparisons to masks with `v4f_select` and `v4f_mask`, bits, shifts, shuffles (`v4f_reverse`, `v4f_zip_lo`), `v4f_sum`, conversions (`v4i>v4f`); at `-O3` they stay in xmm registers; see [tutorials/performance.md](../tutorials/performance.md#several-numbers-at-once) |
| `fuzzy.sl` | what was typed found in names, its letters in order with others between them (`fuzzy_order` gives the best first, `fuzzy_marks` the letters to show in bold) |
| `json.sl`, `regex.sl`, `hash.sl`, `rand.sl` | JSON parsing, querying and writing (compact or indented, `json_emit_pretty`), with doubles (`json_new_float`, `json_float`); regular expressions in Python's `re` syntax, on bytes, with `regex_escape`, `regex_split` and `regex_find_all` as Python's, and `regex_search_pieces` and `regex_search_chunks` for text held in pieces (searched without joining them); FNV-1a, CRC-32, Adler-32, SHA-1, SHA-256, HMAC-SHA-256, SipHash; xorshift64* and PCG32 generators |
| `regex_words.sl` | `regex Date "(?P<year>\\d{4})-..."`: a pattern known when the program is compiled becomes words with code of its own, its groups the fields of a struct (see [Patterns as words](#patterns-as-words-regex_wordssl)) |
| `mt.sl`, `bigint.sl`, `bitset.sl`, `uuid.sl` | the Mersenne Twister, giving Python's `random` numbers for a seed; integers of any size with Python's arithmetic (`big_add`, `big_mul`, floored `big_divmod`, `big_pow`, decimal text); fixed-size bit sets; random UUIDs, UUID text |
| `csv.sl`, `ini.sl`, `toml.sl`, `diff.sl`, `compress.sl`, `log.sl` | CSV read and written (quoted fields, another separator); INI files; TOML 1.1 files read into json.sl's tree (`toml_parse`, `toml_error`, `toml_date?`); line diffs (`diff_lines`, `diff_write`, `diff_text`; `diff_unified` as `diff -u`); DEFLATE data read (`inflate`, `zlib_decompress`, `gunzip`, and `gunzip_most` with a limit for data of strangers) and written (`deflate`, `zlib_compress`, `gzip`); leveled log messages (`log_info`, `logf`, `L2_LOG`) |
| `decimal.sl` | exact decimal numbers, for amounts: `dec_parse`, `dec_to_str`, `dec_add`, `dec_sub`, `dec_mul`, `dec_cmp`, and `dec_div` and `dec_round` to a number of digits by a rounding mode (see [Decimals](#decimals-decimalsl)) |

### Lists, maps and memory

| Module | What it has |
|---|---|
| `arr.sl`, `dyn_arr.sl` | words on `[ ... ]` and `{ ... }` lists (sorting, ...); [`foreach`](control.md#foreach), the one loop over these and every other container, and the counted loop `range` (lang/foreach.sl); `sort_by` (stable, by a comparator) on cells and `sort_records` on records of any size; `lower_bound`, `upper_bound`; growable arrays of cells, with edits at an index (`da_insert`, `da_remove`, `da_swap_remove`), `da_extend`, `da_find`, `da_reverse`, `da_sort_by`; new arrays from one: `da_slice`, `da_map`, `da_filter`; `da_get_or`, a lookup that is never outside the array |
| `blk.sl` | the memory of the containers: `blk_alloc`, `blk_alloc0`, `blk_free`, `blk_realloc` (each given the block's size): hma's `halloc` up to `BLK_BIG` (256 KiB) bytes, a mapping of its own above, grown with `mremap` |
| `blk.sl` (allocators) | an allocator is a record of three quotations, alloc `[* \| size:int] -> [* \| ptr]`, free `[*, ptr \| size:int] -> [*]` and realloc `[*, ptr, old:int \| new:int] -> [* \| ptr:ptr]`: `allocator_new`, `allocator_hma`, `arena_allocator`, `pool_allocator`, `slab_allocator`, `allocator_free`; the containers' `da_new_in`, `hm_new_in`, `pq_new_in`, `dq_new_in` and `strbuf_new_in` (allocator last) keep it for their growth and free (`da_allocator`, `hm_allocator`, `pq_allocator`, `dq_allocator`, `strbuf_allocator` read it; 0 is the default, blk.sl's) |
| `hashmap.sl`, `smap.sl`, `set.sl`, `sortedmap.sl`, `deque.sl`, `pq.sl`, `intern.sl` | hash maps keyed by cells; maps keyed by strings (copies of the keys, or the caller's); sets of integers and of strings, an ordered map, a double-ended queue, a priority queue (`pq_pop` leaves the queue on the stack, as `da_pop` does), string interning; dyn_arr, hashmap, pq, deque and strbuf take their blocks from blk.sl |
| `lru.sl` | a cache with a size limit (`lru_new`, `lru_put`, `lru_find`): what was not used for the longest time goes first, each value to the word that frees it |
| `ring.sl` | the last N cells of a series (`ring_add`, `ring_last`: in one piece, for a chart or an average), nothing allocated after `ring_new` |
| `hma.sl`, `arena.sl`, `pool.sl`, `sma.sl`, `slab.sl` | a heap allocator (`halloc`, `hfree`, `hrealloc`); arenas freed all at once (and `arena-scope`'s: `arena_current`, `arena_redirect`, `arena_owns?`, `arena_quot`); pools of fixed-size objects; a small simple allocator; size classes for many small blocks (`slab_alloc`, `slab_free`, `slab_reset` to give it all back) |
| `stack.sl` | `stack points 64`: stacks of the program's own (see [Stacks of your own](#stacks-of-your-own-stacksl)) |
| `containers.sl` | containers of one type, as templates over the modules above at the same cost: `make Points Vec(Point)`, `Queue(T)`, `Map(K V)` (needs `K.hash` and `K.eq`), `StrMap(V)`, `Set(T)`, `PriorityQueue(T)` (needs `T.less`); a wrong type put in one is an error |
| `soa.sl` | `make Points Soa(Point)`: an array of structs kept a field at a time, for loops over few fields and for `simd.sl` (see [Structs of arrays](#structs-of-arrays-soasl)) |
| `relptr.sl` | `relative struct`: pointers kept as distances, so that a tree or a table is saved as it is and mapped from a file without loading (see [Relative pointers](#relative-pointers-relptrsl)) |

### Files, programs, time

| Module | What it has |
|---|---|
| `errno.sl` | the errno constants (`ENOENT`, `EAGAIN`, ...), `errno_name` and `strerror`, which make text of an `Err` (either sign) |
| `fs.sl`, `bufio.sl`, `process.sl`, `time.sl`, `tz.sl` | paths (`path_join`, which always joins; `path_from` for a path that may be absolute, as an argument or an import, and is then taken as it is; `path_normalize`, `path_relative`, `realpath`, `getcwd`), files and directories (`open_file` with open(2) flags, `copy_file`, `chmod`, `walk`, `rm_tree`, `mkdtemp`, `temp_file`, `file_write_atomic`), as many files open at once as the system allows (`raise_open_files`), reading a descriptor to its end (`fd_read_all`, `read_stdin`); buffered reads and writes; the environment, `which`, child processes (with environment changes, a working directory, stdin text and a time limit; `shell_quote`), signals and their names; clocks (tens of nanoseconds a reading, without a system call where the kernel has a vDSO; `clock_read` for any of them), sleeping and calendar dates, `strftime`-style formatting (`strbuf_append_time`, `time_format`), RFC 3339 text written and read (`rfc3339`, `iso8601>unix`); time zones from TZif files and POSIX TZ strings (`tz_load`, `tz_parse`, `tz_offset`), the local time (`unix>local`) |
| `users.sl` | names of users and groups by number and back (`user_name`, `group_name`, `user_id`, `group_id`; `id_name` in a text read once) |
| `fault.sl` | stack overflows a program can handle: `stack_guard`, `signal_handle_fault`, `fault_stack` (see [Cells and stacks](machine.md#cells-and-stacks)) |
| `pty.sl` | pseudo-terminals: `pty_open` (master and slave), `pty_spawn` (a process.sl command on a new one of a size, in a session of its own), `pty_resize`, `pty_size`, `pty_read_all` (the program's output until it ends) |
| `core/linux.sl` | the system call numbers and constants (open, fcntl, `AT_*`, `CLOCK_*`, poll and epoll, `MSG_*`), and a macro for each call (`syscall.read`, ...) |
| `proc.sl` | what Linux tells in `/proc`: processor, memory, disks, network, mounts and processes, read and parsed |
| `bpf/bpf.sl` | small programs that the kernel runs (eBPF), written in L2, with their maps (see [Programs in the kernel](#programs-in-the-kernel-bpfbpfsl)) |
| `bpf/packets.sl` | how many bytes each program sends and receives, counted that way |
| `search.sl` | finding a place in a program's help by a few words (see [Searching a help text](#searching-a-help-text-searchsl)) |
| `text.sl` | the text of an editor: lines, marks that follow edits, undo, search, saving; also of a file larger than the memory (see [Files larger than the memory](#files-larger-than-the-memory-file_linessl)) |
| `file_lines.sl` | the lines of a file of any size, found where one looks (see the same place) |
| `map_guard.sl` | a mapped file that another program cuts shorter gives zeros and no crash |
| `nob.sl` | shell commands from a program (for builds, `build.sl` has more) |
| `elf.sl` | an ELF program's symbols and lines, for debuggers and profilers |
| `git.sl` | git repositories read without the git program: branches and tags, commits, folders and files, the history of a path, what two commits have different (see [Git repositories](#git-repositories-gitsl)) |

### The network

| Module | What it has |
|---|---|
| `net.sl`, `dns.sl`, `tls.sl`, `poll.sl`, `url.sl` | TCP and UDP sockets over IPv4 and IPv6, Unix sockets (`unix_listen`, `unix_connect`, `socketpair`), `sock_set_timeout`, `tcp_nodelay`, `sock_shutdown`, with whole sends and reads (`sock_send_all`, `sock_recv_exact`); a DNS resolver; TLS through OpenSSL; epoll sets (`poller_new`, `poller_wait`), timerfd and eventfd, `wait_fd`; URLs and query strings (`url_parse`, `query_get`) |

### Several things at once

| Module | What it has |
|---|---|
| `evloop.sl`, `signalfd.sl`, `inotify.sl` | an event loop running a quotation per event: `ev_on_fd` (`ev_events`: other events for it), `ev_timer` (one-shot or repeating), `ev_signal`, `ev_watch` (inotify), `ev_child` (pidfd), `ev_cancel`, `ev_run`, `ev_run_once`, `ev_stop`, `ev_count`, `ev_free`, `ev_sched_run` (async.sl's tasks on the loop); signals as descriptors (`sig_block`, `sig_unblock`, `sig_blocked?`, `signalfd_new`, `signalfd_read`); file change events (`inotify_new`, `inotify_add`, `inotify_remove`, `inotify_read`, `inotify_next`, `inev_mask`, `inev_name`, the `IN_` bits); see [tutorials/systems.md](../tutorials/systems.md#an-event-loop) |
| `async.sl`, `gen.sl`, `threads.sl` | cooperative tasks with non-blocking I/O and `async_sleep_ms`; generators; OS threads (the stdlib's state is each thread's own, and its heaps take a lock once a thread runs), mutexes, condition variables, semaphores, atomics, bounded channels (`chan_put`, `chan_get`), wait groups, `once` and read-write locks |
| `atomic.sl` | one cell that several threads use: `atomic_load`, `atomic_store`, `atomic_add`, `atomic_cas`, `atomic_xchg` (`threads.sl` has them too) |
| `parallel.sl` | `xs parallel foreach let x in ... end end` and `lo hi parallel range i in ... end`: a loop's rounds on all cores (see [`parallel`](control.md#parallel)) |
| `async_uring.sl`, `uring.sl` | the tasks of `async.sl` on the kernel's io_uring, by one `import`, and files that do not hold the other tasks up: `async_file_read`, `async_open`, `async_read_at`, `async_fsync`, `async_stat` (see [Tasks on io_uring](#tasks-on-io_uring-async_uringsl)); io_uring's two queues themselves |
| `taskgroup.sl` | groups of `async.sl`'s tasks that start and end together: `task-group ... end`, `task-group-ms`, `task_start`, `task_call` and `task_result`, `task_group_cancel` (see [Task groups](#task-groups-taskgroupsl)) |
| `async_process.sl` | programs that run beside the tasks of `async.sl`: `async_output`, or a `Process` to write to and read from (see [Programs beside tasks](#programs-beside-tasks-async_processsl)) |
| `sandbox.sl` | programs run locked in, without root: only the files they are shown, no network, limits, nothing left behind: `sandbox_new`, `sandbox_system`, `cmd_sandbox` (see [Programs locked in](#programs-locked-in-sandboxsl)) |

### Data and databases

| Module | What it has |
|---|---|
| `import_data.sl` | `import-json "config.json" as Config`: struct types made from a JSON, CSV or INI file while compiling, and the words that read such files and write them (see [Types from data files](#types-from-data-files-import_datasl)) |
| `peg.sl` | `grammar NAME ... end`: parsers made from a grammar in the source, with values or a tree, operator precedence and errors that say what was expected (see [Parsers from a grammar](#parsers-from-a-grammar-pegsl)) |
| `sqlite/sqlite.sl`, `sqlite/sql.sl` | SQLite database files, read without SQLite: `"users" sq_rows sq-each name:str age:int in ... end`, rows found by rowid or by an index, WAL files, locks (see [SQLite files](#sqlite-files-sqlitesqlitesl)) |
| `sqlite/write.sl` | the same files written: tables, indexes, rows (`db "users" sq-insert name:str age:int in "Ann" 30 end`), transactions that a crash leaves whole (see [Writing](#writing-sqlitewritesl)) |
| `sqlite/select.sl` | `SELECT` on such a file, with joins, groups and `?` for values (see [SELECT](#select-sqliteselectsl)) |
| `sqlite/tables.sl` | tables made from structs, and queries checked while compiling: `table repos of Repo`, `query repos-of(owner:UserId) -> List(Repo)` (see [Tables from structs](#tables-from-structs-sqlitetablessl)) |
| `format.sl` | `format Header ... end`: a binary format described once (byte order, bit fields, lengths, optional parts, check sums), and the words that read, check, write and show it (see [Binary formats](#binary-formats-formatsl)) |
| `formats.sl` | ELF, PNG, gzip, ZIP and DNS described with `format.sl` |

### Passwords and secrets

| Module | What it has |
|---|---|
| `secret.sl` | `secret_eq?`: two byte strings compared in a time that does not show where they differ; `secret_wipe`: memory set to 0, never left out; `secret_text`, `secret_bytes`: random keys (see [Secrets](#secrets-secretsl)) |
| `password.sl`, `totp.sl` | passwords kept with Argon2id: `password_hash`, `password_check`, `password_old?`; the codes of a login app: `totp_check` (see [Logging in](#logging-in-passwordsl-totpsl)) |

### The web

| Module | What it has |
|---|---|
| `web/server.sl`, `web/http2.sl`, `web/http3.sl`, `web/http_head.sl`, `web/http_fields.sl`, `web/hpack.sl`, `web/qpack.sl`, `web/server_tls.sl`, `web/acme.sl`, `web/websocket.sl`, `web/workers.sl` | an HTTP/1.1, HTTP/2 and HTTP/3 server for the internet: requests read strictly, limits for size, time and connections, answers in pieces and files, HTTPS (`web/acme.sl` gets and renews the certificate), several processes and new versions without a lost request (see [A web server](#a-web-server-webserversl)) |
| `web/html.sl`, `web/routes.sl` | web applications: pages of HTML with L2 in them, checked while compiling, and which word answers which address, forms and cookies (see [Pages and routes](#pages-and-routes-webhtmlsl-webroutessl)) |
| `web/live_pages.sl` | pages that change in place, answer as one types and follow what changes on the server, with no script to write (see [Pages that change in place](#pages-that-change-in-place-weblive_pagessl)) |
| `web/component.sl` | parts of a page with a state of their own and words that change it, forms that say what is wrong, all without a script to write (see [Components](#components-webcomponentsl)) |
| `web/parts.sl` | tabs, long lists in pieces, a search as one types, dialogs and short messages for pages (see [Ready-made parts](#ready-made-parts-webpartssl)) |
| `web/login.sl` | who is asking: people log in to a site and stay so, in a SQLite file (see [Logging in](#logging-in-webloginsl)) |
| `web/multipart.sl` | forms with files (`multipart/form-data`), read piece by piece: `multipart_open`, `multipart_next`, `multipart_read`, `multipart_text` |
| `web/client_tls.sl` | requests to `https://` and `http://` addresses, with headers of your own: `https_ask [*, method:str, url:str, headers:str, body:str \| ms:int] -> [*, own resp:ptr\|0 \| err:Err]` |
| `web/websocket_client.sl`, `web/websocket_client_tls.sl` | the client's end of a WebSocket at `ws://` (`ws_connect`) and `wss://` (`wss_connect`) addresses (see [A WebSocket client](#a-websocket-client)) |
| `web/client.sl`, `web/client_async.sl` | the small HTTP toolkit: requests read with their headers and bodies, responses written, and a client (`http_get`, `http_fetch`: chunked bodies, no TLS; `http_only_to` says which addresses may be called); the server words also for `async.sl`'s tasks |
| `web/metrics_page.sl` | a server's `/metrics`, from `metrics.sl` (see [Metrics](#metrics-metricssl)) |
| `web/markdown.sl` | Markdown to HTML that is safe to show, whoever wrote it (see [Markdown](#markdown-webmarkdownsl)) |
| `web/highlight.sl` | source code as HTML with its keywords, strings, comments and more in spans, for 31 languages and those a program adds in some lines; which language a file is in (see [Source code as HTML](#source-code-as-html-webhighlightsl)) |
| `web/debug_pages.sl` | what `l2 run --debug` adds to an application: its pages as their files are now (see [the tools](../tools.md#a-web-application-l2-run---debug)) |

### The terminal

| Module | What it has |
|---|---|
| `term.sl`, `termios.sl` | ANSI terminal sequences, colours and styles (`term_sgr`, `SGR_RED`, ...), the terminal's size and whether to use colour (`term_size`, `term_color?`); raw terminal input and `isatty` |
| `chart.sl` | charts made of text: bars, columns, lines, histograms, heat maps, a small line of bars inside a text (see [Charts in the terminal](#charts-in-the-terminal-chartsl)) |
| `linedit.sl` | reading a line from a terminal, edited in place (`le_new`, `le_read`): the usual Emacs keys, a history kept in a file (`le_history_file`, `le_history_save`) and Tab completion from a word the program gives (`le_set_completer`); a plain read when not on a terminal |
| `tui/tui.sl`, `tui/events.sl` | terminal interfaces: keys, mouse, a screen drawn where it changed, lists, text views, a line editor, tabs, popups; its keys from an `evloop.sl` loop |
| `tui/table.sl` | a table for `tui/tui.sl`'s programs, sorted and filtered (see [Tables in the terminal](#tables-in-the-terminal-tuitablesl)) |
| `tui/charts.sl` | charts of `chart.sl`, and other text with colour sequences, on a `tui/tui.sl` screen (see [Charts in the terminal](#charts-in-the-terminal-chartsl)) |
| `tui/vt.sl` | the screen of a terminal emulator, for a program inside a program: xterm's sequences, a history, lines wrapped again at another size |

### Building, testing, looking

| Module | What it has |
|---|---|
| `metrics.sl` | what a program does in numbers: counters, gauges, histograms with percentiles, timers, labels; for Prometheus, for a terminal (see [Metrics](#metrics-metricssl)) |
| `live.sl`, `live_client.sl` | `--live` (a program that takes new definitions while it runs): the program's side, which `--live` imports itself, and the client's: `live_send` sends a text to the program of a PID, `live_connect` and `live_answer` do so without waiting |
| `build.sl` | build scripts: compilations run by l2s in child processes (`compilation-new`, `compilation-add-file`, `compilation-run`) with their results as records (the status, the artifact, `Diagnostic`s, the times), `compilation-run-all` (at once, printed in a fixed order), `build-glob`, `build-stale?`, `build-copy` and a target table (`target-add`, `target-compile`, `targets-main`); `l2 build` runs a `build.sl` (see [tutorials/build.md](../tutorials/build.md)) |
| `argparse.sl`, `test.sl`, `debug.sl` | command line options (every value of a repeated one with `ap_get_all`); unit tests (see [tutorials/testing.md](../tutorials/testing.md)); `dump` and other debugging aids (`catch_runtime_error`, `try_call`: a word run in a child process) |
| `async_test.sl` | tests of programs with tasks: `test-async` runs its body in many orders, on a clock that jumps to the next timer (see [Tests of tasks](#tests-of-tasks-async_testsl)) |
| `lang/values.sl`, `fuzz.sl`, `fuzz_state.sl`, `fuzz_grow.sl`, `fuzz_program.sl`, `plugins/fuzz.sl` | values of the kinds, made at random, changed, made smaller and written as source (`values ( n:int s:str p:Point )`), and what `l2 fuzz`, `l2 compare` and `l2 prof --grow` put into the program they run (see [Fuzzing](fuzz.md)) |
| `find.sl`, `find_all.sl`, `plugins/find.sl` | what `l2 find` puts into the program it runs: the search for words by an example, and the modules it looks in (see [Finding a word by an example](find.md)) |
| `eval.sl` | L2 source compiled and run while the program runs, by l2s's library |
| `l2build.sl` | programs compiled while the program runs, from texts in memory or files (`l2_build_new`, `l2_build_source`, `l2_build_option`, `l2_build_run`), with their diagnostics as structs (`l2_build_diag`, `BuildDiag`); needs l2s's shared library (see [embedding](../tutorials/embedding.md)) |
| `errors.sl` | `exit_if_error`: what a `load` or `parse` of `import_data.sl` and `peg.sl` leaves, printed, and the end of the program (they import it) |
| `lsp.sl` | language servers: the protocol, the open documents, positions in UTF-16 |
| `bindings/l2.h`, `bindings/l2.py` | the compiler's library for C and for Python (see [tutorials/embedding.md](../tutorials/embedding.md)) |

### What adds to the language

| Module | What it has |
|---|---|
| `lang/gvars.sl` | `global` and `sized_global` (see [Globals](types.md#globals)) |
| `lang/enum.sl` | `enum` (see [Enums](types.md#enums-langenumsl)), with a check of the matches on one, `bits` (see [Bit sets](types.md#bit-sets-bits-langenumsl)) and `variant` (see [Variants](types.md#variants-variant-langenumsl)) |
| `lang/modifiers.sl` | modifiers of your own made easy: `tag`, `hot`, `traced`, `timed`, `leaf`, `nosys`, `wrap-modifier`, `check-modifier` (see [lang/modifiers.sl](modifiers.md#langmodifierssl)) |
| `lang/never.sl` | promises about what a word calls, checked at compile time: `no-alloc`, `never WORD`, `never syscall`, and `trust` for what cannot be followed (see [Promises](modifiers.md#promises-langneversl)) |
| `lang/max_stack.sl`, `lang/stackdepth.sl` | promises about how much of the stacks a word takes: `max-stack N`, and `stack-need WORD` for a thread with stacks of that size (see [Promises about the stacks](modifiers.md#promises-about-the-stacks-langmax_stacksl)); what proves them, a reader of the assembly the compiler makes (`sd_new`, `sd_need`), for tools |
| `lang/lock_guards.sl` | which lock protects which data, said once (`lock-guards jobs_lock jobs`): a use without the lock is a warning; `needs-lock` for a word whose caller holds it (see [Data that belongs to a lock](modifiers.md#data-that-belongs-to-a-lock-langlock_guardssl)) |
| `lang/law.sl`, `lang/str_laws.sl` | rewrite rules that test themselves: `law $x 0 + => $x` is used in the program's code and tested by `l2 test` and `l2 fuzz --laws`; laws for the words of texts, opt-in (see [Laws](laws.md)) |
| `lang/quot.sl` | quotations: `q( ... )` (static), `q( a b | ... )` (copies of the locals `a` and `b` as they are now), `q( &a | ... )` (the local `a` itself: `a x da_push a!` in it changes the one outside), `curry`, `compose`, `quot` (`&word`), `qcall`, `qfree`, boxes (`box_new`, `box@`, `box!`); a quotation's kind is `Quot` ([kinds](kinds.md)); see [tutorials/data.md](../tutorials/data.md#code-as-a-value-quotations) |
| `except.sl` | `try ... catch ... end` and `try ... finally ... end`, `throw` from any depth (the stacks put back, the defers of the scopes left run), `rethrow`; errors as codes or records (`err_new`, `err_copy` for a text made at run time, `throw_msg`, `err_code`, `err_msg`); a throw nothing catches is reported on stderr (`uncaught error: ...`, and under `--debug` `  thrown in word NAME`) with exit status 70; compile-time code throws and catches too, an error it does not catch being a diagnostic (`ct-uncaught-throw`) at the call that threw it; see [tutorials/errors.md](../tutorials/errors.md#throwing) |
| `lang/prepared.sl` | `word make-table ... end prepared`: what the word does is done while compiling, and the memory it made is saved in the program (see [A start that is already finished](modifiers.md#a-start-that-is-already-finished-langpreparedsl)) |
| `lang/during.sl` | [`16 base during ... end`](control.md#during): a global with another value while a block runs |
| `lang/on_failure.sl` | `defer on-failure ... end`: cleaning up only when a throw, or an error that `?ret` or `fail-ret` hands on, leaves the scope (see [Only when the scope fails](locals.md#only-when-the-scope-fails-defer-on-failure)) |
| `lang/lambda.sl`, `lang/meta.sl`, `lang/ct_store.sl`, `lang/metaprogram.sl`, `lang/macro_switch.sl`, `lang/macro_variadic.sl`, `lang/rewrite_trace.sl`, `core/control.sl`, `core/blocks.sl`, `core/marks.sl`, `lang/scope_words.sl` | compile-time helpers: lambdas, macro and rewrite tools, a compile-time key/value store, macros switched off, variadic macro arguments, rewrite tracing, block words of your own, the language's own block words, and what a `let` or a `defer` of your own reads |
| `lang/derive.sl`, `lang/derive_json.sl` | a type's text, equality, hash and JSON words made from its fields (see [Words made for a type](types.md#words-made-for-a-type-langderivesl)) |
| `lang/typeinfo.sl`, `lang/typetable.sl` | the types a program asks for as data in it: `type-info`, `type-of`, `print_any`, a struct's fields and an enum's names read while it runs (see [Types while the program runs](types.md#types-while-the-program-runs-langtypeinfosl)); the table's format, for tools |
| `lang/hook.sl` | `hook` and `is`: words whose meaning is set while the program runs (see [Hooks](#hooks-langhooksl)) |
| `lang/match_name.sl` | `match` clauses that name the value: `['0'..'9' c] => c '0' -`, `[* n] when n 900 >= =>` (see [Control words](control.md#naming-the-value-of-a-match)) |
| `lang/match_pattern.sl` | patterns of your own for `match`: `[starts "GET "] =>`, `[re "[0-9]+"] =>`, `[above 100 \| 7] =>`, made with `match-pattern` (see [Control words](control.md#patterns-of-your-own-in-a-match)); `lang/match_clauses.sl` is the part it shares with `lang/match_name.sl` |
| `lang/is.sl` | `is?`: whether a value is one of some, `c is? [' ' \| '\t' \| '0'..'9']` (see [Control words](control.md#one-of-some-values-is)) |
| `lang/short_circuit.sl` | `and-if` and `or-if`: conditions whose second half runs only when it matters (see [Control words](control.md#and-if-and-or-if)) |
| `lang/template.sl` | `template` and `make`: words and types written once and made for each type (see [Templates](types.md#templates-langtemplatesl)); `int.eq`, `int.less`, `int.hash`, `ptr.eq`, `ptr.hash` |
| `lang/tree.sl` | the trees `ct-def-tree` gives, walked (see [Bodies as trees, and new bodies](compilation.md#bodies-as-trees-and-new-bodies)) |
| `lang/fn.sl` | functions with parameters, infix expressions and `return`, made with compile-time code |
| `lang/fill.sl` | a whole struct in one go: `Point{ x: 3 y: 4 }`, fixed data `const NAME T{ ... }` and `let { x y }:Point in` (see [A whole struct at once](types.md#a-whole-struct-at-once-langfillsl)) |

### What the tools are made of

| Module | What it has |
|---|---|
| `plugins/audit.sl` | what the words of some files can reach outside of the program, and what runs while it is compiled: what [`l2 audit`](../tools.md#what-a-dependency-can-do) asks the compiler with |
| `plugins/python.sl` | a Python module out of a library: [`l2 python`](c.md#a-python-module) |
| `plugins/lint/*.sl` | the lints of `-W NAME` (see [Lints](compilation.md#lints)) |
| `plugins/trace.sl` | keeps the words of `-p trace=WORD,...` out of line and notes their effects for [`l2 trace`](../tools.md#every-call-of-a-word-l2-trace) |
| `plugins/test.sl`, `plugins/registry.sl` | the test plugin, and a table of commands made from the words themselves (see [Plugins](compilation.md#plugins)) |
| `plugins/coverage.sl`, `plugins/profile.sl`, `plugins/heap.sl`, `plugins/stack-depth.sl`, `plugins/law.sl`, `plugins/typeinfo.sl` | what `l2 cov`, `l2 prof`, `--heap-profile`, `l2 stack-depth`, `-p law=show` and `--type-info` put into a program |
| `memcheck.sl`, `threadcheck.sl`, `threadorder.sl` | the same for `--check-memory` and `--check-threads` |
| `meta/options.sl`, `meta/compiler_options.sl`, `meta/default.sl`, `meta/watch.sl`, `meta/clean.sl`, `meta/save_start.sl` | the compiler's options and what its `--watch`, `--clean` and `prepared` do, for [metaprograms](compilation.md) |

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

# As if a server was asked for it.
[* | n:int] -> [* | price:int]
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
| `task_start` | `[* \| q:( -> )] -> [*]` | starts a task that runs the quotation |
| `task_call` | `[* \| q:Quot] -> [* \| call:TaskCall]` | the same for a quotation that leaves a result |
| `task_result` | `[* \| call:TaskCall] -> [* \| value:int]` | waits for the result; throws `-ECANCELED` when the task ended without one |
| `task_done?` | `[* \| call:TaskCall] -> [* \| bool]` | 1 when its task has ended |
| `task_cancel` | `[* \| call:TaskCall] -> [*]` | cancels this task alone |
| `task_group_current` | `[*] -> [* \| group:TaskGroup\|0]` | the innermost group here, 0 for none: hand it to other code |
| `task_group_start` | `[*, group:TaskGroup \| q:Quot] -> [*]` | `task_start` in that group |
| `task_group_cancel` | `[* \| group:TaskGroup] -> [*]` | cancels its tasks, and its BODY |
| `task_group_count` | `[* \| group:TaskGroup] -> [* \| n:int]` | how many of its tasks have not ended |

**Quotations.** `q( fd | fd client ) task_start` gives the task a copy of `fd`. The group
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

## Tasks on io_uring: `async_uring.sl`

```l2
import stdlib.sl
import taskgroup.sl
import str.sl
import fs.sl
import async_uring.sl

word main
    "/tmp/l2-notes.txt" "three words here" file_write ignore
    task-group
        q( "/tmp/l2-notes.txt" async_file_read if 2drop else 2dup puts str_free end ) task_start
        "the program goes on" puts
    end
    "/tmp/l2-notes.txt" unlink ignore
    0
end
```

```output
the program goes on
three words here
```

`import async_uring.sl` is all that a program with tasks needs. Its tasks then hand their reads,
writes and waits to the kernel, which does them while other tasks run, and one system call
serves all tasks of a round. The words stay the same and do the same: `async_read`,
`async_write_all`, `async_accept`, `async_connect`, `await_fd`, `async_sleep_ms`, `task-group`, and
`ev_sched_run` of `evloop.sl`.

The program asks for it, for two reasons. One that does not has none of its code. And a task then
waits inside an operation the kernel holds, which a program should choose (see below).

**Where the kernel refuses,** the same words work as they do without it, and nothing is printed.
That is so before Linux 5.11, in many containers, and where
`/proc/sys/kernel/io_uring_disabled` says so. In a task, `async_uring?` tells whether there is a ring.
`async_uring_error` gives the error of the refusal. `async_uring_off` does without for the
schedulers that start later.

**Files.** To `poll` and `epoll` a file is always ready, so its read holds up every task until the
disk has answered. These words let only the task wait that calls them:

| Word | Effect | What it does |
|---|---|---|
| `async_file_read` | `[*, path:ptr \| len:int] -> [*, own addr:ptr, len:int \| err:Err]` | `file_read` |
| `async_file_write` | `[*, path:ptr, len:int, data:ptr \| data_len:int] -> [* \| err:Err]` | `file_write` |
| `async_open` | `[*, path:ptr, len:int, flags:int \| mode:int] -> [*, fd:Fd \| err:Err]` | `open_file` |
| `async_read_at`, `async_write_at` | `[*, fd:Fd, buf:ptr, len:int \| offset:int] -> [*, n:int \| err:Err]` | all of `len`, from that place in the file |
| `async_fsync` | `[* \| fd:Fd] -> [* \| err:Err]` | waits until the file is on the disk |
| `async_stat` | `[*, path:ptr, len:int \| st:ptr] -> [* \| err:Err]` | fills a `struct stat`, 144 bytes |

Without a ring they are ordinary calls, which hold up all tasks.

**What it saves.** Measured with an echo server at `-O3` on Linux 7.0, 64 bytes a message: the
server's processor time for each, in microseconds.

| Connections | `sched_run` | with a ring | `ev_sched_run` | with a ring | `epoll` by hand |
|---|---|---|---|---|---|
| 1 | 17.1 | 14.1 | 16.5 | 15.2 | 15.0 |
| 100 | 10.6 | 6.8 | 10.8 | 6.7 | 9.2 |
| 5000 | 11.6 | 8.8 | 10.5 | 8.7 | 11.6 |
| 5000, 50 of them busy | 12.2 | 6.4 | 12.4 | 6.2 | 8.9 |
| a new one for each message, with a time limit | 59 | 57 | 57 | 56 | |
| the same beside 5000 that wait | 66 | 54 | 66 | 61 | |

Files gain only where they come from a disk: 32 tasks read 2000 small files that were not in memory
in about half the time of one `file_read` after the other. A small file that is in memory takes about a
quarter more processor time than with `file_read`, so read those with `file_read`.

Without a ring `sched_run` asks `poll` about all descriptors in each round. When many wait and few are
ready, it goes over to `epoll` by itself, and back when many are. `epoll` is then told only of what has
changed: to start, end or cancel a task, or to give it a time limit, costs about the same beside
thousands that wait as beside none. `ev_sched_run` does the same, and waits for its loop's watchers beside
the tasks. A descriptor that is closed with
`syscall.close` while a task waits for it is then noticed some milliseconds later than with `poll`.

A task that has read all there was can say so: `fd POLLIN await_drained` waits as `await_fd` does, for
what comes from then on, and with `epoll` it takes no system call. It is right only after a read or a
write gave `-EAGAIN`, or a read of a socket gave less than it asked for. A descriptor that
`async_accept` gave is ready for this; tell of any other one, when it is new, with `fd async_fd_new`.

When several processes wait for the same listening socket, each connection wakes all of them, and all
but one find nothing. `listener await_shared`, instead of `await_readable`, wakes one. It needs
`async_epoll` in each of them, which has the tasks there told by `epoll` however few they are. A task
that does something else for long says `listener await_shared_end` first, so that the others are woken.

**What to know**

- A cancelled task's operation is taken back from the kernel, and the task ends when that is
  certain. So its `defer` may free the buffer. When the operation was done already, the task goes on
  with the result and ends at its next wait: nothing that was read is lost.
- A read of a disk cannot be broken off. Cancelling its task waits for it, and the others wait too.
- `close` ends the operations that tasks of this scheduler have on the descriptor. They give `-EBADF`.
  Do not close with `syscall.close`: the kernel would keep the connection open for them.
- A child of `fork` has no ring. Its tasks go on as they do without one.
- Each scheduler has its own ring, so threads need nothing special.
- In a `test-async` the tasks run on that test's clock, without a ring.

`uring.sl` is the layer below, for programs that want other operations: `uring_new`, `uring_sqe`,
`uring_op!`, `uring_wait`, `uring_cqe`, `uring_seen`. Its header shows a read from start to end. Do not wait for a
ring's descriptor with `epoll`: it is told some milliseconds late. Let the ring poll the `epoll`
descriptor.

## Programs beside tasks: `async_process.sl`

`process.sl` waits for the program it runs, and everything else waits with it. In a task of
`async.sl`, a server's handler for one, the other tasks go on:

```l2
import async_process.sl

word main
  task-group
    "date" cmd_new "+%Y" cmd_arg 1000 async_output let year:str code in
      code puti cr
      year str_free
    end
  end
  0
end
```

```output
0
```

- `async_output` `[*, own cmd:ptr | most:int] -> [*, own out:str | code:int]` runs the command, frees it, and
  gives what it printed and its exit code. When it prints more than `most` bytes it is ended,
  and the code is `E2BIG neg`.
- `process_start` `[* | own cmd:ptr] -> [* | own p:Process]` gives the program with its input and output in hand;
  it throws the error when it cannot be started. Always end with `process_end`, best in a `defer`:
  a program that still runs then is asked to end (SIGTERM) and waited for, and killed after
  5 seconds.
- `process_write` `[*, p:Process | s:str] -> [* | ok:bool]`: 0 when it takes no more.
  `process_no_more` ends its input.
- `process_read` `[*, p:Process, buf:ptr | n:int] -> [* | n:int]`: 0 at the end of its output.
  `process_line` `[* | p:Process] -> [*, line:str | there:bool]` gives it line by line; use one of the two.
- `process_wait` `[* | p:Process] -> [* | code:int]` waits for it: its exit code, 128 and the signal's number when
  a signal ended it.

A program that answers while it still reads (`cat`, `git`) needs both ways at once: write in a task
of its own, as `q( p text | p text process_write drop p process_no_more ) task_start`.

## Programs locked in: `sandbox.sl`

A build script can read your keys and write anywhere you can. In a sandbox it sees the files
it was shown and nothing else, without root and without a daemon: the kernel's namespaces do it
(Linux 5.12 or later).

```l2
import stdlib.sl
import process.sl
import sandbox.sl

word main
  sandbox_new sandbox_system                      # /usr, /bin, /lib and some of /etc, read-only
  "/tmp" 100000000 sandbox_tmpfs                  # empty, in memory, 100 MB at most
  "/home/ci/hello" "/src" sandbox_writable_at     # the only folder it can change
  let sb:Sandbox in
    "make" cmd_new "-j4" cmd_arg "/src" cmd_cwd 600000 cmd_timeout sb cmd_sandbox let cmd in
      cmd cmd_run let code in
        code 0 < if cmd cmd_error puts else code puti cr end
      end
      cmd cmd_free
    end
    sb sandbox_free
  end
  0
end
```

A sandbox is a description, and `cmd_sandbox` `[*, cmd:ptr | sb:Sandbox] -> [* | cmd:ptr]` gives it to a command of
`process.sl`. Then `cmd_run`, `cmd_output`, `cmd_capture`, `cmd_spawn` and the words of
`async_process.sl` run the command in it. One description is good for many commands, also at once.
`pty_spawn` and `cmd_exec` refuse such a command (`EINVAL`).

What it can see, each word leaving the sandbox:

| Word | Takes | |
|---|---|---|
| `sandbox_system` | `sb` | the system's programs and libraries, and of `/etc` what they need; no users of the host |
| `sandbox_show`, `sandbox_show_at` | `sb path`, `sb path at` | a file or folder of the host, read-only, at its own or another place |
| `sandbox_writable`, `sandbox_writable_at` | `sb path`, `sb path at` | one it may change |
| `sandbox_tmpfs` | `sb at bytes` | an empty folder in memory |
| `sandbox_text`, `sandbox_link` | `sb at text`, `sb at target` | a read-only file with a text, a symbolic link |
| `sandbox_network` | `sb` | the host's network; without it there is only a loopback of its own |
| `sandbox_user` | `sb uid` | the user's number inside, 1000 when nothing is said, never 0 |

There is always a `/proc` of its own and a small `/dev`. What is described later covers what is there
already. The environment is clean: `PATH`, `HOME` (`/tmp`), `USER`, `LOGNAME`, `SHELL`, `LANG` and what
`cmd_env` gives. `cmd_cwd` is a folder inside.

Limits for each process are `sandbox_max_open_files`, `sandbox_max_file_size` (bytes), `sandbox_max_cpu`
(seconds) and `sandbox_max_memory_each` (address space); `sandbox_max_processes` counts all in
the sandbox, 1024 when nothing is said. No core dumps are written. None of these limits
the memory of all processes together. Only a cgroup can:

- `sandbox_cgroup` `[*, sb:Sandbox, bytes:int | processes:int] -> [*, sb:Sandbox | err:Err]` limits what all commands of the
  sandbox use together (0: no limit). It fails where the program may not make
  a cgroup, and then there is no such limit. It works in a login of systemd, and in a service
  with `Delegate=yes` and `DelegateSubgroup=main`.

How it ends:

- When the command ends, all it started ends too. So it is when its time is up, when it is killed, and when
  the program that started it ends, however that happens. A `SIGTERM` goes to the program inside, and two
  seconds later all is ended.
- When a part of the lock cannot be made, the program is not run: the start leaves an error (`cmd_run` a number below 0), and
  `cmd_error` `[* | cmd:ptr] -> [*, addr:ptr | len:int]` says what it was (`cannot show /home/ci/hello: No such file or directory`).
  `process_start` throws an error with that text. A program that is not found is such an error too.
- A start takes about 2 ms more than one without a sandbox, and waits until the program runs; the
  tasks of `async.sl` wait with it.
- `sandbox_works?` `[*] -> [*, own why:str | ok:bool]` tries an empty one: some systems have no user namespaces for users,
  and root gets none (`become_user` of `users.sl` first).

What it does not do: the kernel is the host's, so a bug in it is a way out. It is for your own builds
and tools, not for programs of strangers that want to do harm; they need a virtual machine. A
socket in a shown folder can be used, read-only or not. With `sandbox_network` it reaches
all that listens on the host. Symbolic links in the path you show are followed, so do not show a path
inside a folder that a sandbox could write to.

## Tests of tasks: `async_test.sl`

```
test-async "NAME" BODY end
@runs N test-async "NAME" BODY end
```

A test for `test.sl` whose BODY runs 100 times (or N), each time in a process of its own,
with the tasks of `async.sl`, `taskgroup.sl` and `evloop.sl` in another order and on a clock
of its own:

```l2
import stdlib.sl
import taskgroup.sl
import async_test.sl

test-async "the quick answer wins"
    monotonic_ns let start in
        task-group
            task_group_current let group in
                q( 3600000 async_sleep_ms 1 0 assert= ) task_start
                q( group | 2000 async_sleep_ms group task_group_cancel ) task_start
            end
        end
        start elapsed_ms 2000 assert=
    end
end
```

- **The clock** stands still while a task can run. When none can, it goes to the next timer
  at once. `async_sleep_ms`, `task-group-ms`, `ev_timer`, the timers and time limits of
  `poll.sl` and the clocks of `time.sl` all go by it. It starts at the 1st of January 2026.
- **The order** of the tasks that can run is drawn from a seed, and so are `rand` and how
  much a stream socket gives or takes at a time. The first run has `async.sl`'s own order.
- **A failing test** shows the shortest failing run that was found, with the steps of its
  tasks and its seed. `L2_ASYNC_SEED=SEED ./tests` runs exactly that one.
- **A deadlock** fails with what each task waits for. So does a loop that yields until a time
  has come: time stands still while it runs (`N async_max_steps` in BODY allows more than
  200000 steps).

| Word | Effect | What it does |
|---|---|---|
| `mem_pair` | `[*] -> [*, a:Fd \| b:Fd]` | two connected non-blocking ends, in place of a connection |
| `mem_listener` | `[*] -> [* \| fd:Fd]` | a listener for `async_accept` and `ev_on_fd` |
| `mem_connect` | `[* \| listener:Fd] -> [* \| fd:Fd]` | a client of it |
| `async_max_steps` | `[* \| n:int] -> [*]` | fail after n steps of tasks |
| `async_fake` | `[* \| seed:int] -> [*]` | start such a clock and order outside a test |
| `async_fake_off` | `[*] -> [*]` | end it |

**Real descriptors.** What the process does itself takes no time: pipes, event counters and
Unix sockets with both ends in it. The network (also TCP and UDP to the process itself),
another program and a child process take the time they take. While a task waits for one the
clock runs as a real one, up to the next timer. Such a run is not the same each time, and the
test's message says so. After 10 seconds of waiting it fails.

Only a program that imports the file has the clock: it gives a few words of `async.sl`,
`poll.sl`, `time.sl` and `core/core.sl` new definitions. Other programs pay nothing. System calls
made directly (`syscall.poll`) stay real, and it is not for programs with threads.

## Telling `--check-threads` what orders what

[`--check-threads`](../compiler.md#data-races-and-the-order-of-locks) knows the words of
`threads.sl`, the `atomic_` words and the system calls. `:asm` code that orders threads in
its own way says so with these words of `threads.sl`. In a build without the option they do
nothing.

| Word | Effect | It says |
|---|---|---|
| `thread_note_release` | `[* \| addr:ptr] -> [*]` | what this thread did so far is before what a thread does after its `thread_note_acquire` of `addr`; written before the instruction the other waits for |
| `thread_note_acquire` | `[* \| addr:ptr] -> [*]` | this thread is after each such release; written after the wait |
| `thread_note_locked` | `[* \| lock:ptr] -> [*]` | this thread has the lock at that address now |
| `thread_note_unlocked` | `[* \| lock:ptr] -> [*]` | it is about to give it back |
| `thread_note_read` | `[*, addr:ptr \| len:int] -> [*]` | `:asm` code here reads these bytes |
| `thread_note_write` | `[*, addr:ptr \| len:int] -> [*]` | `:asm` code here writes them |
| `thread_note_races` | `[*, addr:ptr, len:int, why:ptr \| whylen:int] -> [*]` | threads use these bytes with no order, on purpose, and why that is right |

A spin lock:

```l2
import stdlib.sl
import threads.sl
global gate
global count
global lost

[* | p:any:rdi] -> [*]
:asm spin_take {
.again:
    mov eax, 1
    xchg [rdi], eax
    test eax, eax
    jz .done
    pause
    jmp .again
.done:
}
;
[* | p:any:rdi] -> [*]
:asm spin_give { mov dword [rdi], 0 } ;

[*] -> [*]
word take gate spin_take gate thread_note_locked end
[*] -> [*]
word give gate thread_note_unlocked gate spin_give end

[* | any] -> [* | int]
word work
    drop 1000 for take 1 count+! give 1 lost+! end 0
end

word main
    lost 8 "a count that may miss some" thread_note_races
    &work 0 thread_spawn ignore &work 0 thread_spawn ignore
    thread_free thread_free
    count @ puti cr     # 2000
    0
end
```

## Programs in the kernel (`bpf/bpf.sl`)

Linux runs small programs inside itself at places you name: at each system call, when a function of
the kernel is called, for each packet. They count or look, and leave what they found in a *map*, a
table that your program reads. With `bpf/bpf.sl` they are words of L2 in the same file as the rest;
no other compiler and no other library is needed.

```l2
import stdlib.sl
import bpf/bpf.sl

bpf-license "GPL"
bpf-map calls hash u32 int 4096         # name, kind, key, value, how many entries

[* | ctx:ptr] -> [* | n:int]
word on_call
    drop
    bpf_pid let pid in 1 &pid calls bpf_add_at end
    0
end bpf-program "tracepoint/raw_syscalls/sys_enter"

[*, key:ptr | value:ptr] -> [*]
word show let key value in key u32@ value @ "%d made %d calls" sprintf 2dup puts str_free end end

word main
    on_call_bpf bpf_attach if bpf_error eputs 1 ret end
    1 sleep_seconds
    calls q( show ) bpf_each
    bpf_close
    0
end
```

`bpf-program "SECTION"` after a word makes it a program of the kernel and gives it a second name,
`NAME_bpf`, for `bpf_attach`. It needs root and Linux 5.12; the tests run it on 6.12. When your
program ends, also by `kill -9`, the kernel removes its programs and maps.

To try it on your machine, save the example as `count.sl`:

```bash
l2s count.sl -o count
sudo ./count                 # the system calls of one second, by process
sudo l2 top                  # then 4: what each program sends and receives
```

If `sudo` does not find `l2`, write `sudo "$(command -v l2)" top`.

| Section | It runs | The program gets |
|---|---|---|
| `tracepoint/GROUP/NAME` | at that event | the event's record; `/sys/kernel/tracing/events/GROUP/NAME/format` lists its fields |
| `raw_tracepoint/NAME` | at that event | its arguments, 8 bytes each |
| `kprobe/FUNCTION` | when a function of the kernel is called | `bpf_arg1` to `bpf_arg5` read its arguments |
| `kretprobe/FUNCTION` | when it returns | `bpf_result` reads what it gave |
| `cgroup/ingress`, `cgroup/egress` | for each packet of a cgroup | a `struct __sk_buff`; it leaves 1 to let the packet pass. Attach it with `bpf_attach_cgroup` |

| Map | |
|---|---|
| `hash`, `lru-hash` | a table; when it is full, nothing more goes in, or the oldest goes out |
| `array` | the keys are the numbers from 0; `bpf-map NAME array VALUE ENTRIES` |
| `percpu-hash`, `percpu-array` | a value for each processor, so that none waits; `bpf_sum` adds them |
| `ring` | records one after the other; `bpf_send` writes, `bpf_receive` reads; `bpf-map NAME ring BYTES` |

| Word | |
|---|---|
| `bpf_add_at` | `[*, n:int, key:ptr \| map:BpfMap] -> [*]`: adds n to the value of the key, and makes it when there is none. No count is lost when two processors do it at once |
| `bpf_at` | `[*, key:ptr \| map:BpfMap] -> [* \| value:ptr]`: the value of the key, made of zeros when there is none; 0 when the map is full |
| `bpf_find`, `bpf_put`, `bpf_delete` | read, write and remove an entry |
| `bpf_lost` | how often `bpf_at` and `bpf_add_at` found no room in the map |
| `bpf_each` | calls a quotation with each key and value |
| `bpf_error`, `bpf_log` | why it did not work, in plain words; everything the kernel said |
| `bpf_detach`, `bpf_close` | stop one program; stop all and remove the maps |

`bpf_find`, `bpf_put` and `bpf_delete` are the same words in the kernel and in your program.
`bpf_pid`, `bpf_ns`, `bpf_cpu`, `bpf_uid_gid`, `bpf_comm`, `bpf_read_kernel` and `bpf_read_user` are for
the kernel's side.

**What such a program can use.** Numbers, `let`, `if`, loops, structs, memory, the words of `core/core.sl`
for the stack and arithmetic, `N alloc` with N known at compile time, `atomic_add`, and your own words made
of these. Not: texts, floats, globals, `match`, recursion, system calls, and words in assembly.
The compiler names the word and the line:

```output
error[bpf-not-allowed]: the BPF program 'on_call': a text or a float: a BPF program has whole numbers only
  --> count.sl:7:5
    |
  7 |     "called" puts
    |     ^^^^^^^^
```

**What the kernel asks for.** It reads the whole program before it runs, and refuses one that might
not end or might read memory that is not there. So:

- test what `bpf_find` and `bpf_at` give before you use it: `dup if ... else drop end`;
- a loop needs a limit the kernel can see: `100 for`, or `n 100 min for`;
- an index needs one too: `i 63 band`.

When it refuses, `bpf_error` says where and what to do:

```output
the kernel refuses the BPF program 'not_tested': R0 invalid mem access 'map_value_or_null'
  --> count.sl:12 (in not_tested)
  = what bpf_find or bpf_at gave is used before it is known not to be 0: `dup if ... else drop end`
  = the instruction: 6: (79) r1 = *(u64 *)(r0 +8)
```

**What differs from the same word in your program.** One thing: a number divided by 0 is 0 here, and
`x 0 %` is x; on x86 that stops a program. The rest is the same: 64 bits with a sign, `u<` and `u/` without
one, a shift counts by the low 6 bits of its count, `u32@` fills up with 0 and `i32@` with the sign. `/` and `%`
need Linux 6.6; `u/` and `u%` do not.

## Files larger than the memory (`file_lines.sl`)

`fl_open` maps a file and reads nothing. What is asked for is read then, and the kernel takes the
memory back when it needs it; what is kept is an index of 12 bytes for each 256 KB.

```l2
import stdlib.sl
import fs.sl
import errno.sl
import file_lines.sl

word main
  "/tmp/l2-doc-lines" "one\ntwo\nthree\nfour" file_write ignore
  "/tmp/l2-doc-lines" fl_open let f err in
    err if err strerror eputs 1 ret end
    f f fl_len 1 - fl_line_of puti cr                # the last line's number, from 0
    f 2 fl_true_start puti cr                        # where the third line starts
    f fl_close
  end
  "/tmp/l2-doc-lines" unlink ignore
  0
end
```

```output
3
8
```

To know a line's true number, all before it has to be read. Until then `fl_line_of` gives a number
that is in the right order but too large, `fl_true` says whether it is the true one, `fl_count`
reads on, and `fl_settle` makes the numbers smaller by what is known now. `fl_true_start` counts as
far as it has to; the word set with `fl_on_wait` is called meanwhile and can stop it. A stretch of
64 KB without a newline gets a line break that is not in the file, so a file that is one line costs
no more than another.

`text.sl` makes a text to edit of such a file, `tb_open_large`: the changes are in memory, the rest
stays in the file, and `tb_save` writes a new file beside it that takes its place. `tb_settle`,
`tb_true_line`, `tb_true_start` and `tb_count_more` are the same for its lines, `tb_soft?` says that a
line goes on from the one before, `tb_regex_find_to` and `tb_regex_find_back` search it in parts, and
`tb_save_copy` writes it to another file.

`map_guard`, called once, keeps a program alive when a file it has mapped (`map_watch`) is cut
shorter by another program: the bytes that are gone read as zeros, and `map_cut?` tells it.

## Searching a help text (`search.sl`)

An index of short texts, searched with a few words as people type them. An entry has
names (a key, a command), headings and a text.

```l2
import stdlib.sl
import search.sl

word main
  search_new let ix:SearchIndex in
    ix SEARCH_ENGLISH search_stop_words              # "how do I ..." says nothing
    ix "copy yank duplicate" search_same             # the same thing
    ix "y" "normal mode" "yank: into the register" 100 search_add drop       # entry 0
    ix "<C-w>" "normal mode" "the windows" 100 search_add drop               # entry 1
    ix ":close" "commands" "close the window" 100 search_add drop            # entry 2
    ix "how do I copy" search_find puti cr           # one hit
    ix 0 search_hit let h:SearchHit in h.entry@ puti cr end
    ix "ctrl-w" search_find drop
    ix 0 search_hit let h:SearchHit in h.entry@ puti cr end
    ix "closing windwos" search_find drop
    ix 0 search_hit let h:SearchHit in h.entry@ puti cr end
    ix.fixed@ 1 strlist_get puts                     # a typing mistake: the word used
    ix search_free
  end
  0
end
```

```output
1
0
1
2
windows
```

The query's words may be in any order; the beginning of a word and its other forms
(`closing`, `windows`) match, and so do the words `search_same` gives. The best hits come
first: a name before a heading or the text, rare words before common ones, all the words
before some of them, words close together before words far apart. `search_marks` tells what
of a text matched, to show it. `search_also` gives an entry (its number) words that people
use for it and that none of its texts has, the most usual first; `search_boost` makes an
entry count more, in percent. `ix.unknown@` has the words that nothing has, `ix.near@`
words a little like them.

## Tables in the terminal (`tui/table.sl`)

A `TuiTable` shows rows under titles, sorts them and filters them. The rows stay with the
program: the table asks for the text of a cell when it draws it, so 100,000 rows cost
nothing until they are shown.

```l2
import stdlib.sl
import arr.sl
import tui/table.sl

word main
  [ 4879 12104 12756 ] let sizes in
    q( sizes | let row col in
        col match
          [0] => row match [0] => "Mercury" [1] => "Venus" [_] => "Earth" end strbuf_append
          [_] => sizes row arr_get strbuf_append_int
        end
      end ) let cells:Quot in
      cells tui_table_new let t:TuiTable in
        t "PLANET" 8 TUI_COL_REST tui_table_column
        t "KM" 7 TUI_COL_NUMBER tui_table_column
        t 1 -1 tui_table_sort                 # by column 1, the greatest first
        t 3 tui_table_set_count
        t "e" tui_table_filter                # rows with an e in some cell
        4 20 tui_screen_new let scr in
          t scr 0 0 4 20 tui_table_draw
          scr tui_text let s:str in s write_buf s str_free end
          scr tui_screen_free
        end
        t tui_table_free
      end
      cells qfree
    end
    sizes arr_free
  end
  0
end
```

```output
PLANET           KM▼
Earth          12756
Venus          12104
Mercury         4879
```

| Word | Effect | |
|---|---|---|
| `tui_table_new`, `tui_table_free` | `[* \| cells:Quot] -> [* \| t:TuiTable]`, `[* \| t:TuiTable] -> [*]` | cells: `[*, sb:ptr, row:int \| col:int] -> [* \| sb:ptr]`, appends a cell's text |
| `tui_table_column` | `[*, t:TuiTable, title:str, width:int \| flags:int] -> [*]` | one more column |
| `tui_table_set_count` | `[*, t:TuiTable \| n:int] -> [*]` | there are n rows now: after every change of the rows |
| `tui_table_draw` | `[*, t:TuiTable, scr:ptr, row:int, col:int, height:int \| width:int] -> [*]` | |
| `tui_table_key` | `[*, t:TuiTable \| key:int] -> [* \| result:int]` | 1 when it used the key, 2 to open the row (Enter, a click on the row selected), else 0 |
| `tui_table_row`, `tui_table_sel` | `[* \| t:TuiTable] -> [* \| row:int]` | the row selected, or -1; its place on the list |
| `tui_table_select`, `tui_table_select_at` | `[*, t:TuiTable \| row:int] -> [* \| bool]`, `[*, t:TuiTable \| i:int] -> [*]` | |
| `tui_table_count`, `tui_table_row_at` | `[* \| t:TuiTable] -> [* \| n:int]`, `[*, t:TuiTable \| i:int] -> [* \| row:int]` | the rows after the filter, and which is at place i |
| `tui_table_sort` | `[*, t:TuiTable, col:int \| dir:int] -> [*]` | dir 1, or -1 for the greatest first; equal rows keep their order; col -1: unsorted |
| `tui_table_sort_turn`, `tui_table_sort_step` | `[*, t:TuiTable \| col:int] -> [*]`, `[*, t:TuiTable \| by:int] -> [*]` | as a click on the title does; by the next column (1) or the one before (-1) |
| `tui_table_filter` | `[*, t:TuiTable \| text:str] -> [*]` | only rows with each word of the text |
| `tui_table_show`, `tui_table_title` | `[*, t:TuiTable, col:int \| shown:bool] -> [*]`, `[*, t:TuiTable, col:int \| title:str] -> [*]` | hides or shows a column, another title |
| `tui_table_refresh` | `[* \| t:TuiTable] -> [*]` | filters and sorts again |

The width of a column is exact, or with a flag the least it gets. The flags are or-ed together:

| Flag | |
|---|---|
| `TUI_COL_FIT` | wider when a cell that is shown needs it |
| `TUI_COL_REST` | takes what the other columns leave |
| `TUI_COL_NUMBER` | numbers, at the right, sorted as numbers |
| `TUI_COL_RIGHT`, `TUI_COL_CENTER` | |
| `TUI_COL_DOWN` | a click on the title sorts the greatest first |
| `TUI_COL_NO_FILTER`, `TUI_COL_HIDDEN` | the filter does not look at it; not shown |

Up, Down, PgUp, PgDn, Home, End, the wheel and a click move the selection. A click on a title
sorts, and once more turns it round. When the columns do not fit, Left and Right scroll them;
`1 t.fixed!` lets the first one stay.

These fields take a quotation each, which stays the program's:

| Field | Effect | |
|---|---|---|
| `t.keys` | `[* \| row:int] -> [* \| key:any]` | a number that is the row's own, as a process's: the selection stays on it when the rows change |
| `t.values` | `[*, row:int \| col:int] -> [* \| n:int]` | what a column of numbers is sorted by; without it the number in the cell's text |
| `t.where` | `[* \| row:int] -> [* \| bool]` | 0 leaves the row out |
| `t.style` | `[*, row:int, col:int \| attr:int] -> [* \| attr:int]` | how a cell looks |
| `t.more` | `[* \| n:int] -> [*, count:int \| more:bool]` | for rows that are read as they are needed: asked to know at least n, it leaves how many it knows and whether there are more |
| `t.sorter` | `[*, col:int \| dir:int] -> [*]` | the program sorts its rows itself (a database): called when the user asks for another order |
| `t.find` | `[* \| key:any] -> [* \| row:int]` | the row with that key, or -1, in place of a look at every row |

- Sorting or filtering looks at every row. 100,000 rows take 20 ms to sort by `t.values`, 60 to
  80 ms by their text, and 12 ms to filter.
- `t.more` is asked once for each draw, for two screens more than are shown. End asks for
  `TUI_ALL_ROWS`; it may read a part and leave 1. `tui_table_loading?` tells whether more may come.

## Hooks (`lang/hook.sl`)

`hook NAME` defines a word that calls its handler, a word set while the program runs
(Forth's `DEFER`). `&WORD is NAME` sets it.

```l2
import stdlib.sl
import lang/hook.sl

# Called for each request that fails.
[*, code:int, msg:ptr | len:int] -> [*]
hook on-error

[*, code:int, msg:ptr | len:int] -> [*]
word log_error puts puti cr end
[*, code:int, msg:ptr | len:int] -> [*]
word quiet 2drop drop end

word main
  &log_error is on-error
  -2 "no such file" on-error
  on-error.handler@ let old in     # another one for a while
    &quiet is on-error
    -13 "not shown" on-error
    old is on-error
  end
  -5 "read error" on-error
  0
end
```

```output
no such file
-2
read error
-5
```

- A hook needs its effect above it.
- `hook on-error &log_error` gives it the handler it has at first. Without one, a call before the first `is` ends the program with status 1 and
  `error: the hook on-error is called and has no handler (&WORD is on-error)`.
- What `is` is given is checked against the hook's effect, as the code given to any word is
  ([kinds.md](kinds.md#code-given-to-a-word)): another number of cells is
  the error `warning-stack-effect`, a kind that does not fit `warning-kinds`.
- `NAME.handler@` leaves the handler set now, `NAME.handler!` takes one (`is` compiles to it),
  and `NAME.default` is the first one: `&on-error.default is on-error` puts it back.
- A call is a load and a jump. The handler is one for the whole program: a thread that sets
  it sets it for all.

## Stacks of your own (`stack.sl`)

`stack NAME N`, at the top level, defines a stack of N cells beside the data stack. N is a
number or a `const`. `stack NAME:TYPE N` gives its cells a type of one cell, which the program
has defined (`type Fd int`): another type put on it is an error.

```l2
import stdlib.sl
import stack.sl

stack todo 64

[* | n:int] -> [*]
word count_down for i in i >todo end end

word main
  5 count_down
  todo.depth puti cr
  todo@ puti cr                    # the top one, left there
  0 while todo.depth do todo> + end puti cr
  0
end
```

```output
5
4
10
```

| Word | Effect | |
|---|---|---|
| `>NAME` | `[* \| any] -> [*]` | puts x on it |
| `NAME>` | `[*] -> [* \| any]` | takes the top one off |
| `NAME@` | `[*] -> [* \| any]` | the top one, left there |
| `NAME.depth` | `[*] -> [* \| n:int]` | how many are on it |
| `NAME.clear` | `[*] -> [*]` | takes them all off |
| `NAME.data` | `[*] -> [* \| cells:any]` | where its cells are, the bottom one first |

- The words are a few instructions and look at no limit. A program built with `--debug`,
  `--check-dstack`, `--check-memory` or `-D L2_CHECK_STACKS` checks each: it stops (SIGABRT, status 134) with
  `error: the stack todo is full (size 64) at >todo` or
  `error: the stack todo is empty at todo>`; with `--debug` the line also names the word
  that did it.
- In a file imported `as m` the words of its stack `todo` are `>m.todo`, `m.todo>`, `m.todo@`
  and `m.todo.depth`. `import FILE only todo` brings them all.
- A stack is one for the whole program, as a `global` is. Threads that share one need a
  mutex round it, and tasks and generators find on it what the others left.

## Types from data files (`import_data.sl`)

`import-json "FILE" as NAME`, at the top level, reads FILE when the program is compiled and
makes the struct `NAME` from it, with a struct for each object inside; `import-csv` and
`import-ini` do it for the other formats. A misspelt field is then an error of the compiler. The
program is built again when FILE changes.

```l2
import stdlib.sl
import import_data.sl

# {"name": "shop", "server": {"host": "localhost", "port": 8080}, ...
#  "users": [{"id": 1}, {"id": 2, "mail": "bo@example.org"}]}
import-json "examples/typed_config.json" as Config with
    server.port u16
end

word main
    "config.json" Config.load exit_if_error let c:Config in
        c.name@ puts
        c.server.port@ puti cr
        c.users.count@ for i in
            i c.users[] let u:Config.Users in
                u.id@ puti cr
                u.mail?@ if u.mail@ puts end
            end
        end
        9000 c.server.port!
        c "config.json" Config.save ignore
        c Config.free
    end
    0
end
```

A file that does not fit is refused, with the place, the field and what was expected:

```text
error: config.json:2:47: server.port: expected an int from 0 to 65535, got 80800
error: config.json:4:3: users[1]: the field 'id' is missing: expected an int
```

| Word | Effect | |
|---|---|---|
| `NAME.load` | `[* \| path:str] -> [*, v:NAME, err:ptr \| err_len:int]` | reads a file: err is empty, or v is 0 and err (a new string) says what is wrong |
| `NAME.parse` | `[* \| text:str] -> [*, v:NAME, err:ptr \| err_len:int]` | the same for a text |
| `NAME.save` | `[*, v:NAME \| path:str] -> [* \| err:Err]` | writes it to a file |
| `NAME.text` | `[*, sb:ptr \| v:NAME] -> [* \| sb:ptr]` | appends it to a `strbuf.sl` buffer |
| `NAME.free` | `[* \| v:NAME] -> [*]` | frees it with all its strings and arrays |
| `NAME.sample` | `[*] -> [*, addr:ptr \| len:int]` | FILE's text, in the program only when it is used |
| `S.F[]`, `S.F@[]` | `[*, v:S \| i:int] -> [* \| e:any]` | the address of element i of the array F, and its value (not of structs); on a local, `i v.users[]`. No index is checked |
| `exit_if_error` | `[*, v, err:ptr \| err_len:int] -> [* \| v]` | prints err and ends the program with status 1 when there is one |

FILE is a sample, not a schema. This is made of its values:

| In the file | The field |
|---|---|
| `true`, `false` | `bool` |
| `12` | `int`, when all of them are |
| `1.5`, `1e3` | `float`, also when only some of them are |
| `"text"` | `str` |
| `{...}` | a struct inside the struct; its type is `NAME.Server` for the field `server` |
| `[...]` | `IntList`, `FloatList`, `FlagList` or `StrList` (`count` and `data`); of objects, `NAME.Users.List` of `NAME.Users`, with the fields of all elements |
| several of these, only `null`, `{}`, the elements of `[]` | `JsonNode`, a `json.sl` node (0: none) |

- A field that some of the objects do not have, or that is `null` in one, may be missing: beside
  `mail` the struct has the `bool` `mail?`.
- A file whose value is an array, and an array in an array, is a struct with one field, `items`.
- What a field's name cannot have is written `_`: `"max size"` is `max_size`, `"2nd"` is `_2nd`.
- CSV: the header names the fields; `NAME` has the array `items` of `NAME.Items`. A column is
  `int`, `float` or `bool` when all its fields are (`007` is a `str`); empty ones may be missing.
- INI: a section is a struct, the keys before the first section are NAME's own. A `bool` may also
  be `yes`, `on`, `1`, `no`, `off` or `0`, here and in CSV.

What the sample cannot say stands after it, in `with ... end`:

| Option | |
|---|---|
| `server.port u16` | another type: `i8` to `u64`, `f32`, an enum (by its names), a kind, `JsonNode`; in CSV the column's name alone |
| `server.host ?` | may be missing (`server.host str?` too) |
| `users.mail str` | must be there |
| `+server.timeout int?` | a field the sample does not have |
| `strict` | a field the type does not have is an error; else it is passed over |
| `show` | prints the structs when the program is compiled (`-D IMPORT_DATA_SHOW`: for every import) |

What `show` prints is source: put it in the program in place of the import when the types are to
be the program's own. Its last line makes the same words for any struct written by hand:
`data-words NAME json` (or `csv`, `ini`), with the options `strict`, `key S.F "text"` (the field's
name in the file), `null S.F` (written as `null` when missing) and `array S` (the struct is
written as the array it holds).

The strings and arrays belong to the struct until `NAME.free`; a field may be set to a string or
an array of the program's own. Reading takes about as long as `json_parse` or `csv_parse` alone,
without a tree. The sample is read by compile-time code, about 2 s for each MB: a few records say
as much as a million.

## Parsers from a grammar (`peg.sl`)

`grammar NAME ... end`, at the top level, makes a parser from its rules while compiling: a word
`NAME.parse` that takes a text and leaves a value, or a tree, and an error.

```l2
import stdlib.sl
import str.sl
import peg.sl

grammar Calc
    skip [' '\t\n]*
    operators expr -> int = atom
        left "+" { + } "-" { - }
        left "*" { * } "/" { / }
        prefix "-" { neg }
    rule atom "a number" -> int = "(" expr ")" / <[0-9]+> { parse_int drop }
end

[* | int] -> [* | y:int]
word neg 0 swap - end

word main
    "2 * (3 + 4) - 1" Calc.parse exit_if_error puti cr
    "2 * (3 + " Calc.parse let v err:str in err puts err str_free end
    0
end
```

```output
13
line 1:10: expected '-' or a number, got the end of the text
```

A grammar has definitions; the first rule, node or operators is the start, and the whole text has
to match it.

| Form | |
|---|---|
| `skip E` | what may stand between tokens: blanks, comments |
| `token NAME ["what"] = E` | a piece of text, nothing skipped inside |
| `rule NAME ["what"] [-> KIND] = E` | text may be skipped before each part; with a KIND it leaves a value of it |
| `node NAME ["what"] = E` | a rule that makes a node of a tree |
| `operators NAME ["what"] [-> KIND] = OPERAND LEVEL ...` | operators; the levels are `left`, `right`, `prefix` and `postfix`, the weakest first, each with `"text" { ACTION }` for its operators |

`"what"` is what an error calls it. In an expression E:

| | |
|---|---|
| `"text"`, `'c'` | these bytes |
| `[a-z0-9_]`, `[^...]`, `.` | a byte of the class, one not in it, any. `\n \t \r \\ \- \xNN` as in a string; a blank, a quote and `#` stand in quotes: `[' '\t'#']`, `["\"#"]` |
| `NAME` | a token or a rule |
| `( E )`, `E E`, `E / E` | a group; one after the other; the first that matches |
| `E*`, `E+`, `E?` | any number, one or more, one or none: always as many as there are |
| `&E`, `!E` | E follows, does not follow; nothing is taken |
| `< E >` | the text E matched, a `str` that points into the text parsed |
| `{ CODE }`, `&{ CODE }` | L2 code; code that leaves a flag, and the parser goes on when it is not 0 |
| `NAME:E`, `NAME:KIND:E` | E's value as a local of the rule, for the code after it (`x`, `x!`) |

- An action finds the values before it that have no name on the stack; what it leaves is the
  rule's value when it is the last part: `rule sum -> int = a:num ( "+" b:num { b a+! } )* { a }`.
  A rule that ends with no action has the value of its only part with one: `"(" sum ")"`.
- An action runs when the parser comes to it, also when what follows does not match and another
  way is tried. What must not happen twice belongs at the end of a rule, or after the parse, on
  a tree.
- `"a month is 1 to 12" peg peg_fail` in an action ends the parse with that error, at the token read
  last.
- `grammar Ini with t:Table` makes `Ini.parse` take one value of the program's on top of the text;
  actions use it as `t`.
- `/` takes the first way that matches: `"<" / "<="` never comes to `"<="`, which is an error of
  the compiler. So are left recursion (told with the way it goes: `a -> b -> a`), a repetition of
  what may be empty, an action in a token and a rule without its value.
- In a rule, `[0-9]+` is one token; `![a-z]` looks at the very next byte: `"if" ![a-z]` is the word
  `if`.
- Rules inside each other nest up to 1024 deep (`PEG_MAX_DEPTH`; at `-O0` and `--debug` less: 48 KB of
  the return stack), then the text is refused.

| Word | Effect | |
|---|---|---|
| `NAME.parse` | `[* \| text:str] -> [*, v:any, err:ptr \| err_len:int]` | err is empty, or v is 0 and err (a new string) says what is wrong; without a value `[*, err \| err_len]`. `exit_if_error` prints it and ends the program |
| `NAME.show` | `[*, sb:ptr \| node:PegNode] -> [* \| sb:ptr]` | a tree as text: `(sum (num "1") (num "2"))` |
| `NAME.kind_name` | `[* \| kind:any] -> [*, addr:ptr \| len:int]` | the name of a node's kind |
| `peg_free` | `[* \| root:PegNode] -> [*]` | frees a tree at once |

With `node` definitions `NAME.parse` leaves the root of a tree of `PegNode`s: `node.kind@` (a const
for each: `NAME.sum`; the root's is 0), `node.text@` (addr len), `node.first@`, the first child, and
`node.next@`, the next of its parent (0: none). A `rule` between makes none. `operators` without a
KIND make a node for each operator, its text the operator, its children the operands. The nodes of
a way that is given up are given up too, and nothing else is allocated.

`examples/grammars.sl` has arithmetic, INI and a subset of JSON. On 36 MB of JSON a grammar that makes
a tree takes 1.1 times as long as `json_parse` (which also decodes the strings), one that only checks
0.8 times; on 29 MB of CSV, with a node for each field, 0.8 times `csv_parse`. A grammar of ten rules
adds about 15 ms to a compilation, the import 30 ms.

## SQLite files (`sqlite/sqlite.sl`)

`sqlite/sqlite.sl` reads the database files of SQLite 3 itself: no `libsqlite3`, no SQL. The tutorial is
[A database file](../tutorials/database.md).

```l2
import stdlib.sl
import fs.sl
import sqlite/write.sl          # (sqlite/sqlite.sl alone when nothing is written)

# Writes the file that main reads.
[* | path:str] -> [*]
word books
    sq_create let db:Sqlite in
        defer db sq_close end
        db sq-transaction
            db "CREATE TABLE author(id INTEGER PRIMARY KEY, name TEXT, born INT)" sq_define drop
            db "CREATE TABLE book(id INTEGER PRIMARY KEY, title TEXT, author INT, year INT, price REAL)" sq_define drop
            db "CREATE INDEX book_author ON book(author, year DESC)" sq_define drop
            db "author" sq-insert name:str born:int in "Stanisław Lem" 1921 end drop
            db "author" sq-insert name:str born:int in "Olga Tokarczuk" 1962 end drop
            db "book" sq-insert title:str author:int year:int price:float in "Solaris" 1 1961 31.5 end drop
            db "book" sq-insert title:str author:int year:int price:float in "Flights" 2 2007 42.9 end drop
            db "book" sq-insert title:str author:int year:int price:float in "Fiasko" 1 1986 45.0 end drop
        end
    end
end

word main
    "/tmp/books-" temp_file ?fail "cannot make a file" close ignore let path:str in
    defer path unlink ignore path str_free end
    path books
    path sq_open let db:Sqlite in
        defer db sq_close end
        # all rows of a table, in the order of their rowids
        0 let n in
            db "book" sq_rows sq-each price:float in price 40.0 f> if 1 n+! end end
            n puti cr
        end
        # one row
        db "author" 2 sq_row sq-each name:str born:int in name puts born puti cr end
        # by an index, here on (author, year desc)
        db "book_author" 1 sq_where_int sq-each title:str in title puts end
    end
    end
    0
end
```

```output
2
Olga Tokarczuk
1962
Fiasko
Solaris
```

A walk (`SqRows`) goes over rows. These words make one:

| Word | The rows |
|---|---|
| `db "t" sq_rows` | of a table, by rowid (`WITHOUT ROWID`: by the primary key) |
| `db "i" sq_rows_by` | of an index's table, in the index's order |
| `db "t" 5 sq_row` | the one with the rowid 5, or none |
| `db "i" "Bob" sq_where_text`, `db "i" 7 sq_where_int` | whose first column in the index is this |
| `db "i" key sq_where` | with this key: values for the first columns of the index |

Where an index is named, a table `WITHOUT ROWID` can be too: it is the index of its primary
key. An index is searched with its own collation (`BINARY`, `NOCASE`, `RTRIM`), and a value
is made what the column would keep of it, so the text `"7"` finds the integer 7 in an `int`
column. A partial index has only some of the rows.

A key of several values is a `SqValues`: `sq_values_new`, `vs "pl" sq_add_text`,
`vs 5 sq_add_int` (`sq_add_real`, `sq_add_blob`, `sq_add_null`), `sq_values_free`. Before the
first row a walk can be limited: `c key sq_from` (from this key on), `c key sq_to` (up to it),
`c key sq_only`, and turned round: `c sq_reverse`. Each leaves the walk, so
`db "i" sq_rows_by key sq_from sq_reverse` is one too. `sq_count` says how many rows it has, `n sq_skip` goes n rows on without a look at them.

`sq-each NAME:KIND ... in BODY end` takes a walk and runs BODY for each row, with the columns
of these names as locals: `:str`, `:float`, and `:int` or any other kind for an integer.
`rowid:int` is the rowid. The columns are looked up once, before the first row; a column that
is not there is an error. One name without a kind is the walk itself, for what a local does
not tell: `sq-each c name:str in c 3 sq_null? ...`. The walk is freed when the loop is left,
also by `break`, `ret` or a throw. The text of a row is good until the next row:
`str_copy` it to keep it.

By hand it is `sq_next` until it leaves 0, then `sq_rows_free`. `sq_text`, `sq_int`, `sq_real`,
`sq_blob`, `sq_null?`, `sq_kind` and `sq_append` (to a string buffer) take the walk and the
number of a column, from 0; `c "name" sq_col` is the number. They convert as SQLite does: the
text of an integer is its digits, the integer of `"12 apples"` is 12, that of `NULL` 0. A text
is UTF-8 whatever the file has. `c rowid sq_find` moves the walk of a table to a row, which is
the fastest way to look up many. By an index it is one walk too: `c sq_rewind key sq_only` before each
key. Both look from the place of the last one first, so keys in their order are found sooner.
`sq_start` gives the first bytes of a value and how long all of it is: of a large text or blob
it reads no more of the file than that.

`db sq_table_count`, `db i sq_table_at` and `db "t" sq_table` give a table's `SqTable`: `name`,
`sql`, `form` (`SqForm.table`, `view` or `virtual`), its columns (`sq_column_count`,
`t i sq_column_at`, an `SqColumn` with `name`, `type`, `not_null`, `primary`,
`default_sql`, ...) and its indexes (`sq_index_count`, `sq_index_at`). `sqlite_schema` can be
walked too.

**Errors are thrown** ([except.sl](../tutorials/errors.md#throwing)), with a text such as
`shop.db: damaged: page 12: a cell is outside of it` and a code: `SQ_NOT_A_DATABASE`,
`SQ_DAMAGED`, `SQ_LOCKED`, `SQ_HOT_JOURNAL`, `SQ_UNSUPPORTED`, `SQ_NOT_FOUND`, `SQ_MISUSE`,
`SQ_CONSTRAINT` and `SQ_FULL` when writing, or one of the system's errors (`ENOENT neg`). A damaged file is noticed
where it is read; no file makes a read go outside of its pages or on without an end.

**Locks.** While a walk is open the file has SQLite's read lock, and does not change. Others
can read it. A program that writes with SQLite waits at its `COMMIT` as long as its busy
timeout says, and then gets `database is locked` (`SQLITE_BUSY`): so free a walk as soon as it
is done, and do not leave one open while a user thinks. A database in WAL mode is written on
meanwhile, and the walk goes on to show the state it began with. The other way round, a walk
waits for a writer for `db.wait` milliseconds (5000), then throws `SQ_LOCKED`. `sq_hold` keeps
one state for several walks, until `sq_release`; many short lookups are faster in it, as each
walk else takes the lock and looks whether the file has changed.

A program that was stopped while it wrote leaves a journal beside the file. The database is
half changed then, and is not read: `SQ_HOT_JOURNAL`. `sq_open_write` undoes the half change, as
does `sqlite3 FILE .tables`.

Not in the file, so not read: the rows of views and virtual tables, and columns
`GENERATED ... VIRTUAL`. An index with a collation of the program that made it can be walked,
not searched. A `Sqlite` is for one thread; two threads open the file twice.

On a table of a million rows (64 MB) reading two columns of all rows takes as long as with SQLite,
and so does finding 100,000 rows by rowid with `sq_find`. Finding 100,000 by an index of texts takes
1.2 times as long as in one SQL statement when `sq_hold` is around them. Without it each walk
takes and gives back the lock: 4 times as long, about what single statements take SQLite.

### Writing (`sqlite/write.sl`)

`sq_create` opens a file for reading and writing and makes it when it is not there;
`sq_open_write` opens one that is. All of the words above work on it.

| Word | |
|---|---|
| `db "CREATE TABLE ..." sq_define` | makes a table or an index, from SQLite's own statement; 0: `IF NOT EXISTS`, and it is there |
| `db "t" sq-insert a:int b:str in 5 "x" end` | a new row; leaves its rowid. Columns not named get their default |
| `db "t" 7 sq-update b:str in "y" end` | changes columns of the row with the rowid 7; 0: there is none |
| `db "t" 7 sq_delete` | deletes it; 0: there is none |
| `db sq-transaction ... end` | the changes in it are in the file together, or none; one in another is a part of that one |
| `db "t" sq_drop_table`, `db "i" sq_drop_index` | take one out |
| `db "copy.db" sq_backup` | copies the whole file as it is now, while the program and others use it |
| `db "t" "about TEXT NOT NULL DEFAULT ''" sq_add_column` | a new last column; the rows that are there have its default |
| `db 3 sq_set_user_version` | a number of the program's own in the file (`db.user_version@`) |

The indexes follow every change. A value is kept as its column keeps it, as SQLite does: the
text `"12"` in an `INT` column is the integer 12. `sq_insert`, `sq_update`, `sq_update_key` and
`sq_delete_key` take the values as an `SqValues` in the columns' order, for programs that
do not know the columns, for `NULL` (`sq_add_null`), and for tables `WITHOUT ROWID`, whose rows are
found by their primary key. `sq_add_keep` stands for a value that is not given.

**Transactions.** A write outside of `sq-transaction` is a transaction of its own, and waits
until the disk has it. In a transaction the changes are in memory until its `end`; walks of the
same `Sqlite` see them. When the block is left by an error, the transaction is undone; by `break`
or `ret`, it is kept. `sq_begin`, `sq_commit` and `sq_rollback` do it by hand. When a program is
killed or the power fails, the file has the state before or after the transaction, never one
between: a journal is written first, as SQLite does. `db sq_no_sync` does not wait for the disk:
many small transactions are then much faster, a killed program still leaves the file whole, but
a power cut can damage it. `db sq_full_sync` is between the two, and what SQLite does by default:
each commit waits for the disk once less, for the removal of the journal. After a power cut the
file is whole, but the last commit can be undone, though the program was told that it was done.

A walk can go over the table that is being changed: the next row is looked for in what is there
then. Take the values of a row before you change it. Do not drop a table that a walk is on.

**Locks.** From `sq_begin` on no other program can write, but others can read. The commit waits
until they are done, for `db.wait` milliseconds. Then it throws `SQ_LOCKED`, and the
transaction is still open, to try again or to roll back.

**What is refused**, with `SQ_UNSUPPORTED` and before anything is written: tables with triggers,
`CHECK`, `ON CONFLICT` or computed columns, with an index on an expression or with a `WHERE`, or
with a collation of a program's own; virtual tables; files in WAL mode or with `auto_vacuum`.
`db "users" sq_refusal` gives the reason as a text (`has triggers`), or `""` for a table that can be
written to, also for a file that is open for reading only. Of `ALTER TABLE` there is only `sq_add_column`, and there is no view. Other tables of the same file can be
written. A file never gets smaller: free pages are used again.

**Foreign keys.** `REFERENCES` are checked after `1 db.foreign_keys!`, for this `Sqlite` only. Without
it they are not, as in SQLite without `PRAGMA foreign_keys=ON`. Then a row that names a row that is
not there throws `SQ_CONSTRAINT`, and so does a change that takes a row away, or its key, while
others name it:

```
1 db.foreign_keys!
db "CREATE TABLE users(id INTEGER PRIMARY KEY, name TEXT)" sq_define drop
db "CREATE TABLE posts(author INT REFERENCES users, title TEXT)" sq_define drop
db "posts" sq-insert author:int title:str in 1 "Hello" end drop    # throws: there is no user 1
```

### SELECT (`sqlite/select.sl`)

```
db "SELECT name, count(*) FROM users GROUP BY name" sq_select let q:SqSelect in
    defer q sq_select_free end
    q SQ_SELECT_ALL sq_select_step drop
    q sq_select_rows for i in
        q i 0 sq_select_text puts
        q i 1 sq_select_int puti cr
    end
end
```

It knows expressions, `JOIN` and `LEFT JOIN`, `WHERE`, `GROUP BY`, `HAVING`, `ORDER BY`, `DISTINCT` and
`LIMIT`, and a `SELECT` inside another as a value, in `IN` and in `EXISTS`, which can use the outer
one's columns, and as a table: `FROM (SELECT ...) AS s`. It answers as SQLite does. What it does not know (`UNION`, `WITH`)
is an error, never another answer. A `?` in the statement is the next value of an `SqValues` that
`sq_select_with` takes: a text of someone else belongs there and not in the statement.
`sq_select_int`, `sq_select_real` and `sq_select_text` give a value as that type, with 0 or `""` for
`NULL`; `sq_select_value` gives it as it is.

### Tables from structs (`sqlite/tables.sl`)

`table` makes a table from a struct, and `query` a word from a statement. Both are checked while
the program is compiled.

```l2
import stdlib.sl
import arena.sl
import sqlite/tables.sl

type UserId int
type RepoId int

struct User
    field id UserId
    field name str
end

struct Repo
    field id RepoId
    field owner UserId
    field name str
    field stars
end

table users of User
    unique name
end

table repos of Repo
    unique owner name
    index stars desc
    references users owner
end

query repos-of(owner:UserId) -> List(Repo)
    SELECT * FROM repos WHERE owner = {owner} ORDER BY name
end

word main
    "site.db" sq_create let db:Sqlite in
        defer db sq_close end
        db tables_ready
        arena-scope
            users.new let ann:User in
                "Ann" ann.name!
                db ann users.add drop
                repos.new let r:Repo in
                    ann.id@ r.owner!  "l2" r.name!
                    db r repos.add drop
                end
                db ann.id@ repos-of foreach let r:Repo in r.name@ puts end end
            end
        end
    end
    0
end
```

| Word | Effect | |
|---|---|---|
| `tables_ready` | `[* \| db:Sqlite] -> [*]` | makes the tables, columns and indexes that the file does not have yet, all or none |
| `repos.new` | `[*] -> [* \| r:Repo]` | an empty struct for a row |
| `repos.add` | `[*, db:Sqlite \| r:Repo] -> [* \| id:RepoId]` | a new row. An `id` of 0 gets the next number, one that was never used |
| `repos.get` | `[*, db:Sqlite \| id:RepoId] -> [* \| r:Repo]` | the row, 0 when there is none |
| `repos.save` | `[*, db:Sqlite \| r:Repo] -> [* \| there:bool]` | changes the row with that key |
| `repos.delete` | `[*, db:Sqlite \| id:RepoId] -> [* \| there:bool]` | |

The lines of a `table`, which may all be left out:

| Line | |
|---|---|
| `key FIELD ...` | how a row is found; without it by the field `id`. With several fields, `get` and `delete` take them all |
| `unique FIELD ...` | no two rows have the same values there |
| `index FIELD [desc] ...` | rows are found, or read in order, by these |
| `nocase FIELD ...` | `a` and `A` are the same letter in it |
| `null FIELD ...` | 0 or `""` is kept as `NULL`, which `unique` and `references` do not count |
| `references TABLE FIELD ...` | it names a row of that table |

`{code}` in a query is a value, never a part of the statement, whatever is in it. What stands after
`->` says what the query gives:

| | |
|---|---|
| `List(STRUCT)` | every row. The struct need not be a table's: each result goes to the field of its name (`count(*) AS n`) |
| `STRUCT` | the first row, or 0 |
| `List(int)`, `List(RepoId)` | the numbers of one column |
| `int`, `RepoId`, `bool`, `float`, `str` | the first value; 0 or `""` without a row |
| `int`, or nothing | for `UPDATE ... SET ...` and `DELETE FROM ...`: how many rows |

These are errors while compiling (`sql-invalid`), at their place in the statement: a table or
column that does not exist, a result without a field, a field without a result, and a value of
another type than what it is compared with, so a `UserId` where a `RepoId` belongs.

Rows and texts are in the memory of the `arena-scope` around the query, and nothing of them has to be
freed. When a struct gets a field, `tables_ready` adds the column to a file from before. It never
takes anything out, and a column whose type is another one now is an error.

- Each change is looked at by itself, also for a key that is `DEFERRABLE`: insert the named row first.
- `ON DELETE CASCADE`, `SET NULL` and `SET DEFAULT` are not done (nor `ON UPDATE`): a change that they
  would follow throws `SQ_UNSUPPORTED`. Change the other rows first, by hand.
- A table that rows of another name is not dropped.
- To delete a row, all rows of the tables that can name it are read when they have no index that begins
  with that column.
- As with SQLite, a column without a type can name the text `"4"` by the number 4, and does not keep
  that row from being deleted. Give both columns the same type.

Before the first table `512 db.page_size!` sets the size of the pages (4096), and
`2 db.encoding!` UTF-16 (3: big-endian).

A table with `AUTOINCREMENT` gives no rowid twice: as with SQLite, the greatest one is kept in the
table `sqlite_sequence`, which is made with the first such table.

Walks over rows and changes take no more of the processor's time than with SQLite's own library:
`build/bench_sqlite` measures both on the same work, also joins as `l2 dbview` makes them. A join
of all rows through an index takes about as long; one whose keys are doubles, or are mostly not
there, can take up to a third more. A row in a transaction
of its own takes longer too: its commit waits for the disk once more than SQLite's (as SQLite's does with
`PRAGMA synchronous=EXTRA`), so that a power cut cannot undo it; `sq_full_sync` leaves that out.
An index made for rows that are there already is sorted first, in parts of
`db.sort_room` bytes (32 MB; set it to use less memory) that wait in a file without a name
beside the database. The index itself is in memory until the commit. A row in a transaction
of its own waits for the disk several times (7 ms where this was measured).

## Patterns as words (`regex_words.sl`)

`regex NAME "PATTERN"`, at the top level, makes words from a regular expression while
compiling, with code for this pattern alone. The syntax is that of `regex.sl` (its header has
it), and so are the matches, the groups included.

```l2
import stdlib.sl
import regex_words.sl

regex Date "(?P<year>\\d{4})-(?P<month>\\d\\d)-(?P<day>\\d\\d)"
regex Pair "(\\w+)\\s*=\\s*"             # several strings are one pattern
           "(\"[^\"]*\"|\\d+)"

word main
  "due 2026-12-24, paid" Date.search let d:Date in
    d if d.year@ puts d.all@ puts end
  end
  "a = 1, b = \"x\"" let text:str in
    Pair.size alloc let m:Pair in       # (zeros: no match yet)
      while m text Pair.next do m.g1@ puts m.g2@ puts end
      m Pair.size free
    end
  end
  "2026-12-24 and 2027-01-06" "\\3.\\2." Date.replace 2dup puts str_free
  "no date" Date.matches? puti cr
  0
end
```

```output
2026
2026-12-24
a
1
b
"x"
24.12. and 06.01.
0
```

`NAME` is a struct with what a match took, each a `str` that is a part of the text searched:

| Field | What it is |
|---|---|
| `m.all@` | the whole match |
| `m.year@` | the group `(?P<year>...)` |
| `m.g1@`, `m.g2@`, ... | a group without a name, by its number |

A group that took no part in the match is "" at address 0.

| Word | Effect | What it does |
|---|---|---|
| `NAME.matches?` | `[* \| text:str] -> [* \| bool]` | whether it matches somewhere in the text |
| `NAME.search` | `[* \| text:str] -> [* \| m:NAME]` | the first match, 0 for none; `m` is one place for the pattern, which the next `NAME.search` writes again |
| `NAME.search_from` | `[*, m:NAME, text:str \| start:int] -> [* \| bool]` | the first match from the position `start` on, into an `m` of your own |
| `NAME.next` | `[*, m:NAME \| text:str] -> [* \| bool]` | the match after the one in `m`, or the first when `m` is zeros |
| `NAME.count` | `[* \| text:str] -> [* \| n:int]` | how many matches there are |
| `NAME.find_all`, `NAME.split` | `[* \| text:str] -> [* \| sl:ptr]` | `regex_find_all`, `regex_split`: a string list |
| `NAME.replace` | `[*, text:str, new:ptr \| new_len:int] -> [*, addr:ptr \| len:int]` | `regex_replace`: a new string, with `\1` and `\g<N>` for the groups |

- Options stand in the pattern, at its start: `(?i)`, `(?m)`, `(?s)`, or together `(?im)`.
- A wrong pattern is the error `regex-invalid`, at its place in the string:

  ```text
  error[regex-invalid]: nothing to repeat
    --> log.sl:3:19
      |
    3 | regex Level "INFO|*WARN"
      |                   ^^^^^^
  ```

- Only the words that are used are in the program. There is no table and nothing of `regex.sl`
  in it. A pattern takes about 1 KB of code. A counted repetition is written out: `\w{1,300}`
  takes 70 KB.
- Compiling takes about 10 ms for the library and 3 ms for a pattern.
- Searching is about 2 to 60 times faster than with `regex.sl`, by the pattern, and takes about as
  long as a loop written by hand. A pattern that begins with bytes, or with a set of few of them, is looked for
  16 places at a time, and so is the end of `[^"]*` or `.*`.
- A search takes time in proportion to the text. A choice that can go only one way, as in
  `\w+=` or `"[^"]*"`, is not gone back to. Of the others a long search notes which failed, and
  takes none twice. With a back-reference, or a look-around that has a choice or a group in it,
  it cannot: as `regex.sl`, it finds nothing after 50 million choices and 64 for each byte.
- `NAME.search` has its one place; the other words can run in several threads at once.
- For a pattern that is known only when the program runs, and for text held in pieces, use
  `regex.sl`.

## Decimals (`decimal.sl`)

A `Dec` is an exact decimal number, a whole number and how many of its digits stand after
the point (its scale). Sums, differences and products are exact; a division and a rounding
are told how many digits to leave and how to round.

```l2
import stdlib.sl
import decimal.sl

[* | d:Dec] -> [*]
word show dup dec_to_str 2dup puts str_free dec_free end

word main
  "19.99" dec_parse drop let price:Dec in
    3 dec_from_int let n:Dec in
      price n dec_mul show
      price n 2 ROUND_HALF_EVEN dec_div show
      n dec_free
    end
    price 1 ROUND_HALF_UP dec_round show
    price dec_free
  end
  0
end
```

```output
59.97
6.66
20.0
```

| Word | Effect | |
|---|---|---|
| `dec_parse` | `[*, addr:ptr \| len:int] -> [*, own d:Dec \| ok:bool]` | `12`, `-0.50`, `.5`, `1.5e3`; `0 0` for another text |
| `dec_new` | `[*, n:int \| scale:int] -> [* \| own d:Dec]` | `1999 2` is 19.99 |
| `dec_from_int`, `dec_from_float`, `dec_from_big` | | from a cell, a double (its shortest text: 0.1 is 0.1; leaves `d ok`), a big and a scale |
| `dec_to_str` | `[* \| d:Dec] -> [*, own addr:ptr \| len:int]` | a new string, all digits: `1000.00` |
| `dec_to_int` | `[*, d:Dec \| mode:Rounding] -> [*, n:int \| ok:bool]` | rounded to a whole number; `0 0` when no cell holds it |
| `dec_to_float`, `dec_to_big` | | the nearest double; the number without its point |
| `dec_add`, `dec_sub`, `dec_mul` | `[*, a:Dec \| b:Dec] -> [* \| own d:Dec]` | the larger scale of the two; for a product the sum of both |
| `dec_div` | `[*, a:Dec, b:Dec, places:int \| mode:Rounding] -> [* \| own d:Dec]` | 0, no Dec, when b is zero |
| `dec_round` | `[*, d:Dec, places:int \| mode:Rounding] -> [* \| own d:Dec]` | exactly that many digits after the point: 2.5 to 2 is 2.50; below 0 to tens, hundreds |
| `dec_trim` | `[* \| d:Dec] -> [* \| own d:Dec]` | without the zeros at its end: 2.500 is 2.5 |
| `dec_cmp` | `[*, a:Dec \| b:Dec] -> [* \| c:int]` | -1, 0, 1; 1.0 and 1.00 are equal |
| `dec_neg`, `dec_abs`, `dec_copy`, `dec_sign`, `dec_zero?`, `dec_scale`, `dec_free` | | |

- The modes: `ROUND_HALF_EVEN`, `ROUND_HALF_UP`, `ROUND_HALF_DOWN`, `ROUND_UP` (away from
  zero), `ROUND_DOWN` (toward zero), `ROUND_CEILING`, `ROUND_FLOOR`.
- No word changes a Dec: each returns a new one, and every one is freed with `dec_free`. A
  Dec of up to 16 digits is held in the cell and allocates nothing; freeing it does nothing.

## Secrets (`secret.sl`)

`streq` stops at the first byte that differs, so the time it takes tells someone who sends
guesses how much of one is right. For passwords, tokens and keys:

```l2
import stdlib.sl
import hma.sl
import hash.sl
import secret.sl

# Whether the mac is the message's.
[*, msg:ptr, msg_len:int, mac:ptr | mac_len:int] -> [* | bool]
word signed?
  let msg:str mac:str in
    32 halloc let buf in
      "the server's key" msg buf hmac_sha256
      buf 32 mac secret_eq?
      buf 32 secret_wipe buf hfree
    end
  end
end

word main
  "hello" "no such mac" signed? puti cr
  0
end
```

```output
0
```

- `secret_eq?` `[*, a:ptr, a_len:int, b:ptr | b_len:int] -> [* | bool]` reads every byte of two strings of
  the same length and jumps on none: the time depends on the length alone. Of two lengths
  it is 0 at once, so whether the lengths are equal shows. When that must not show, compare
  digests, which all have the same.
- `secret_wipe` `[*, addr:ptr | len:int] -> [*]` sets the bytes to 0 at every optimization level,
  also when the memory is freed or left right after. Copies made before stay where they are.
- `hmac_sha256` wipes the key's copy with it.
- `secret_text` `[* | n:int] -> [* | own s:str]` gives `n` random characters of `a` to `z` and `2` to `7`,
  5 bits each: 26 of them are a key nobody can guess. `secret_bytes` `[*, addr:ptr | len:int] -> [*]` fills
  memory with random bytes. Both take them from the kernel, and end the program when it has none.

## Logging in (`password.sl`, `totp.sl`)

A password is never written down, only what Argon2id makes of it: slow and with much memory
on purpose (about 20 ms and 19 MB), so that somebody who has the file cannot try many.

```l2
import password.sl

word main
  "correct horse" password_hash let kept:str in     # $argon2id$v=19$m=19456,t=2,p=1$...
    "correct horse" kept password_check puti cr
    "wrong horse" kept password_check puti cr
    kept str_free
  end
  0
end
```

```output
1
0
```

- `password_hash` `[* | pw:str] -> [* | own kept:str]` gives the text to keep; it has its own salt and says how
  it was made, as other programs write it. Longer than 1024 bytes: `E_PASSWORD` is thrown.
- `password_check` `[*, pw:str | kept:str] -> [* | bool]`; `password_old?` `[* | kept:str] -> [* | bool]` tells that it was
  made with less than `password_hash` takes today: make it anew when its owner logs in.
- A server has to limit how often one address may try, as each check takes its time.
- The program is linked with OpenSSL's libcrypto, 3.2 or later.

`totp.sl` checks the six digits that a login app shows. The key is in base32 (`32 secret_text`), and
the app gets it by the link `otpauth://totp/NAME?secret=KEY&issuer=SITE`:

- `totp_check` `[*, key:str, code:str, now:int | last:int] -> [* | step:int]`: 0 when the code is wrong, else the step
  of 30 seconds it belongs to. Keep the step and give it as `last` the next time, then no code
  works twice. A code is taken one step early or late, as clocks differ.

## Charts in the terminal (`chart.sl`)

A `Chart` holds numbers and how they are to look. The words that draw it append to a string
buffer, so a chart can go into a page or an editor's window too; `chart_print` writes one to
stdout.

```l2
import stdlib.sl
import chart.sl

word main
  chart_new let c:Chart in
    defer c chart_free end
    60 c.width!  0 c.ascii!          # (left out: as wide as the terminal, as its locale says)
    c "requests by status" chart_title
    c "200" 9120 chart_bar
    c "304" 2210 chart_bar
    c "404" 310 chart_bar
    c q( chart_bars ) chart_print
  end
  0
end
```

```output
requests by status
200 │██████████████████████████████████████████████████ 9120
304 │████████████▏ 2210
404 │█▊ 310
```

The numbers:

| Word | Effect | |
|---|---|---|
| `chart_bar`, `chart_bar_f` | `[*, c:Chart, label:str \| value:int] -> [*]`, `[*, c:Chart, label:str \| value:float] -> [*]` | one more bar, of a whole number or a float |
| `chart_series`, `chart_series_f` | `[*, c:Chart, name:str, vals:ptr \| n:int] -> [*]` | one more series: a copy of n cells, whole numbers or floats |
| `chart_clear` | `[* \| c:Chart] -> [*]` | takes them all off |

The pictures, each `[*, sb:a | c:any] -> [* | sb:a]`:

| Word | |
|---|---|
| `chart_bars` | the bars, one a row; numbers below 0 go to the left of a line |
| `chart_columns` | the bars side by side, with an axis |
| `chart_lines` | the series as lines over an x axis, each with its name at its end |
| `chart_histogram` | how many numbers of the first series are in each range |
| `chart_heat` | a row a series, darker for more, and a key |
| `chart_spark` | `[*, sb:ptr, c:Chart, vals:ptr \| n:int] -> [* \| sb:ptr]`: n numbers as a line like `▁▂▄▇█▆▃` (`chart_spark_f`: floats) |
| `chart_gauge` | `[*, sb:ptr, c:Chart, part:int, whole:int \| width:int] -> [* \| sb:ptr]`: one bar, filled up with spaces: a column of a table |

`chart_new` looks at standard output: the terminal's width (80 when it is none), colours only
on a terminal (`term_color?`), and plain ASCII when `LC_ALL`, `LC_CTYPE` or `LANG` do not name
a UTF-8 locale. `chart_fit` does it for another descriptor. Each is a field to set:

| Field | |
|---|---|
| `width`, `height` | columns of the chart, and rows of columns and lines (10), at most |
| `ascii`, `color` | only ASCII characters; 0 (none), 8 or 256 colours |
| `cells` | what lines are made of: `CHART_BRAILLE` or `CHART_BLOCKS` |
| `unit`, `x_unit` | what the numbers are: `CHART_PLAIN`, `CHART_NS` (`1.2 ms`), `CHART_BYTES` (`20 MiB`), `CHART_PERCENT` |
| `low`, `high` | floats the axis reaches at least |
| `x_low`, `x_high` | floats: where a series' first and last number stand on the x axis |

`c "09:00" "now" chart_ends` puts two texts below the x axis instead of numbers. Axes have
round ends and steps. Long labels are cut, control characters in them are written `?`, and no
row is wider than the chart (from about 20 columns on). A float that is no number is a gap.
`strbuf_append_amount` (`[*, sb, x | unit]`) writes one float the same way: `1.18 MiB`.

`stdlib/tui/charts.sl` puts a chart on a screen of `stdlib/tui/tui.sl`:
`scr row col height width c q( chart_lines ) tui_chart`. Its `tui_put_sgr` (`tui_put_clip`'s
effect) writes any text with colour sequences in it, such as another program's output.

## Metrics (`metrics.sl`)

A counter only goes up, a gauge goes up and down, a histogram counts how often each size came.
They are made once, at the program's start, and counted from any thread.

```l2
import stdlib.sl
import metrics.sl

global jobs
global took

[* | n:int] -> [* | n:int]
word work 0 swap for i in i + end end

word main
  "jobs_total" "Jobs done." counter_new jobs!
  "job_seconds" "Time for a job." METRIC_NS histogram_new took!
  50 for i in
    i 1000 * took @ q( work drop ) timed
    jobs @ "kind" i 2 % if "odd" else "even" end counter_with counter_inc
  end
  jobs @ "kind" "odd" counter_with counter_value puti cr
  took @ 99.0 histogram_percentile 1000000 < puti cr       # 99 % took under 1 ms
  chart_new q( metrics_report ) chart_print                # all of them, for a person
  metrics_free
  0
end
```

| Word | Effect | |
|---|---|---|
| `counter_new` | `[*, name:str \| help:str] -> [* \| c:Counter]` | a counter, or the one of that name |
| `counter_inc`, `counter_add` | `[* \| c:Counter] -> [*]`, `[*, c:Counter \| n:int] -> [*]` | one more, n more |
| `gauge_new` | `[*, name:str, help:str \| unit:int] -> [* \| g:Gauge]` | |
| `gauge_set`, `gauge_add` | `[*, g:Gauge \| n:int] -> [*]` | |
| `gauge_call` | `[*, name:str, help:str, unit:int \| q:Quot] -> [*]` | a gauge whose number the quotation gives when it is read |
| `histogram_new` | `[*, name:str, help:str \| unit:int] -> [* \| h:Histogram]` | unit: `METRIC_COUNT`, `METRIC_NS`, `METRIC_BYTES` |
| `histogram_observe` | `[*, h:Histogram \| int] -> [*]` | one more number |
| `timed` | `[*, h:Histogram \| q:Quot] -> [*]` | calls the quotation and counts how long it took |
| `histogram_since` | `[*, h:Histogram \| start:int] -> [*]` | the time since `start` (a `monotonic_ns`) |
| `counter_with`, `gauge_with`, `histogram_with` | `[*, m:Counter, label:str \| value:str] -> [* \| m:Counter]`, ... | the metric with that label |
| `counter_value`, `gauge_value` | `[* \| m:Counter] -> [* \| n:int]`, `[* \| m:Gauge] -> [* \| n:int]` | |
| `histogram_count`, `histogram_sum` | `[* \| h:Histogram] -> [* \| n:int]` | |
| `histogram_percentile` | `[*, h:Histogram \| p:float] -> [* \| int]` | the number p percent are not above (a float; 100.0: the greatest) |
| `histogram_range` | `[*, h:Histogram, low:int \| high:int] -> [*]` | the sizes Prometheus is told about |
| `metrics_text` | `[* \| sb:ptr] -> [* \| sb:ptr]` | all, in Prometheus' text format |
| `metrics_report` | `[*, sb:ptr \| chart:Chart] -> [* \| sb:ptr]` | all, for a terminal |
| `metrics_free` | `[*] -> [*]` | forgets all, at the end of the program |

- Each thread counts in memory of its own, with one add: no lock, no locked instruction, about
  2 ns, however many threads count at once (a histogram about 5 ns, `timed` about 60 ns with
  its two looks at the clock). A read adds the threads up. What a thread counted stays when it
  ends. A gauge is one cell all threads share.
- A percentile is within 3.2 % of the exact number, and exact below 32. A histogram takes
  7.7 KB for each thread that counts in it.
- `_with` is a search under a lock. Where it counts often, keep what it gives. Each label value
  is a metric of its own that stays, so never take one from a client's text. When there are
  too many (4 MiB of cells a thread, about 500 histograms) a new one counts without its label.
- Times are counted in nanoseconds and told to Prometheus in seconds.

A server answers `/metrics` with `web/metrics_page.sl`: after reading a request,
`req fd metrics_answer` (`[*, req:ptr | fd:Fd] -> [* | bool]`) answers it and gives 1, or gives 0 when
it is for another path; `metrics_answer_async` does it in a task of `web/client_async.sl`. Whoever
can ask sees every metric. `examples/serve` shows its own at `/_metrics` to its own machine only.

## A web server (`web/server.sl`)

`web/server.sl` answers HTTP/1.1 requests (and [HTTP/2](#http2) and [HTTP/3](#http3) ones) with a word of yours. Each connection is a task of
`async.sl`, so the word reads as if it waited for its client while the others are served.

```l2
import stdlib.sl
import web/server.sl

[* | x:HttpExchange] -> [*]
word answer
    let x:HttpExchange in
        x req_path "/" streq not if 404 http_refuse end
        x "text/html; charset=utf-8" resp_type
        x "<h1>Hello</h1>" resp_write
    end
end

word main
    http_server_new let s:HttpServer in
        s "127.0.0.1" 8080 &answer http_listen
        s http_run                      # until SIGTERM or SIGINT
    end
end
```

What is asked:

| Word | Effect | |
|---|---|---|
| `req_method`, `req_path`, `req_query`, `req_host` | `[* \| x:HttpExchange] -> [* \| host:str]` | as they were sent: the path is still percent-encoded |
| `req_field` | `[*, x:HttpExchange \| name:str] -> [*, value:str \| found:bool]` | a header |
| `req_body` | `[* \| x:HttpExchange] -> [* \| body:str]` | the whole body, good until the word returns |
| `req_read` | `[*, x:HttpExchange, buf:ptr \| n:int] -> [* \| n:int]` | the next bytes of a body of any size, 0 at its end |
| `req_peer`, `req_secure?` | `[* \| x:HttpExchange] -> [* \| address:str]`, `[* \| x:HttpExchange] -> [* \| bool]` | the client's address; whether it came over TLS |

The answer:

| Word | Effect | |
|---|---|---|
| `resp_status` | `[*, x:HttpExchange \| status:int] -> [*]` | 200 when it is not set |
| `resp_type`, `resp_header` | `[*, x:HttpExchange \| type:str] -> [*]`, `[*, x:HttpExchange, name:str \| value:str] -> [*]` | a value with a line's end in it is an error, not a second header |
| `resp_write` | `[*, x:HttpExchange \| text:str] -> [*]` | adds to the body |
| `resp_flush` | `[* \| x:HttpExchange] -> [*]` | sends what there is; the rest follows in chunks |
| `resp_unsent` | `[* \| x:HttpExchange] -> [* \| n:int]` | the bytes that the client has not said to have: a handler can leave out what would come too late |
| `resp_file` | `[*, x:HttpExchange, file:Fd, first:int \| count:int] -> [*]` | a part of a file is the body |
| `resp_redirect` | `[*, x:HttpExchange \| where:str] -> [*]` | 303 |
| `http_refuse` | `[* \| status:int] -> [*]` | ends the word with an error page |
| `http_done` | `[*] -> [*]` | ends the word here, with the answer as it is |

- An error that the word throws and does not catch is a 500 page, and a line on stderr. When a
  part of the answer is out already, the connection is cut, so that the client sees that
  something is missing.
- `HttpServer.on_error` is a word that makes the error pages, `HttpServer.log` one that is
  called when an answer is out.
- When a client leaves or is too slow, the task ends where it waits, and its `defer`s run.

A handler can wait for something another one does:

| Word | Effect | |
|---|---|---|
| `http_wait` | `[*, x:HttpExchange \| ms:int] -> [* \| woken:bool]` | waits until `http_wake`; 0 after that time, or when the server is to end. When the client goes, the handler ends here |
| `http_wake` | `[* \| x:HttpExchange] -> [*]` | that handler goes on. It also counts when it comes before the `http_wait` |
| `HttpServer.ready` | a field: `[*] -> [*]` | called once requests are taken, in every process; `q( ... ) task_start` in it starts what goes on beside them until the server ends |
| `http_tell` | `[* \| text:str] -> [*]` | calls `HttpServer.told` with the text, in every process of the server. A text over `HTTP_TELL_MOST` (4096) bytes throws `-EMSGSIZE` |

### Limits

They are fields of `HttpServer`, set before `http_run`:

| Field | At first | |
|---|---|---|
| `head_most`, `body_most` | 16 KB, 1 MB | a request's head; a body that `req_body` takes |
| `connections`, `per_address` | 1024, 100 | at once in a process; from one address of them |
| `per_second`, `at_once` | 0 (no limit), 200 | requests from one address over time, in a process; how many may come together before that counts. What is too much gets the status 429 |
| `head_ms` | 10 s | for a whole head, however it is sent |
| `move_ms` | 30 s | for the next piece of a body or an answer |
| `slowest` | 240 | bytes a second, for a body that comes and an answer that is taken: waiting for the client that its bytes do not make up for may add up to `move_ms`, so a byte now and then keeps no connection. What the server itself takes long for does not count. 0: no lowest speed |
| `idle_ms` | 60 s | between two requests of a connection |
| `answer_ms` | 60 s | for the word to send something (`http_allow` gives it more) |
| `stop_ms` | 30 s | for the answers under way when the server ends |
| `https_only_s` | 0 (not said) | so long, in seconds, a browser that came by https is to take no other way to this name (`Strict-Transport-Security`). Only for a site that keeps its certificate: there is no way back before |

When all connections are taken, the one that has waited longest for a next request ends, and new
ones wait in the kernel meanwhile.

`web/http_head.sl` reads the requests. Where the standard lets a server guess (a line that ends in
`\n` alone, two lengths, a blank before a colon) it refuses, since two programs that guess
differently can be made to take a part of one request for another one. It can be used alone:
`http_head_parse` needs nothing but the bytes.

### HTTP/2

```
import web/http2.sl

s http2_serve                       # before the listeners are added
```

Handlers stay as they are. Many requests of one client then go over one connection side by side:
each is a task of its own, and large answers take turns, a piece each. Browsers speak HTTP/2 only
over HTTPS, where they are told that they may; without TLS it is for clients that begin with it (a
proxy, `curl --http2-prior-knowledge`). Others get HTTP/1.1 as before.

The limits above count for each request. A connection has these beside them:

- 100 requests at once; a client that keeps giving up requests, or making mistakes in them, is
  disconnected.
- 256 KB of a request's body, and 512 KB of all bodies, wait until their handlers read them. The
  client may not send more before.
- A head in many frames, a small one that stands for a large one (`web/hpack.sl`), and frames that do
  nothing in great numbers end the connection.

When the server ends, clients are told, what they ask in the next second is still answered, and the
answers under way are finished. Server push and priorities are not used.

### HTTP/3

```
import web/http3.sl

s http3_serve                       # serves over UDP too, wherever the server has TLS
```

HTTP/3 goes over UDP: the same port has to be open for it. Browsers learn of it from the answers
they get over TCP (`Alt-Svc`) and use it the next time. For those whose network lets no UDP
through nothing changes. Handlers stay as they are, and what one request of a client loses on the
way holds up none of its others.

The certificate, the limits and what happens when the server ends are the same as with HTTP/2.
Beside that:

- A new client has to show that it is where it says (QUIC's Retry), so a flood under false
  addresses keeps no memory. Packets that begin connections have a turn each: the connections
  that are open go on beside a flood of them.
- Of the answers of a connection, 1 MB at most waits for a client that is slow to take them.
- With [several processes](#several-processes), each has a socket of its own. New ones send on
  what is still for the old ones, so a restart cuts no answer off here either.

A program with this import needs OpenSSL 3.5 or newer. A client that moves to another network has
to connect again.

### HTTPS

```
import web/server_tls.sl

s "0.0.0.0" 443 "cert.pem" "key.pem" &answer https_listen not if 1 exit end
s "0.0.0.0" 80 &http_to_https http_listen
```

The program is linked with OpenSSL then. Without the import it is not. When the files change, new
connections get the new certificate, without a restart.

A server can also get its certificate itself, from Let's Encrypt, and renew it:

```
import web/acme.sl

s "0.0.0.0" 443 "example.org www.example.org" "certs" &answer https_listen_acme
s "0.0.0.0" 80 &acme_or_https http_listen
```

The names have to lead to this machine and port 80 has to be open, since that is how the other
side sees that they are yours. The directory `certs` keeps the certificate and its key; it belongs
to the user the server runs as. Until the first certificate is there (some seconds) the server
shows one of its own. A new one is gotten when a third of the time is left. What goes wrong is said
on stderr and tried again, first after 5 minutes, then less and less often; removing `certs/failed`
makes it try at once. For trying things out use `ACME_TRY acme_server`: Let's Encrypt limits how
many real certificates a name gets in a week. By using it you agree to its terms.

Without a name of your own, a public address works too: `"203.0.113.7"` in place of `"example.org"`.
Its certificate is good for six days, and is renewed every four.

### Files and packed answers

```
import web/files.sl

embed STYLE "style.css"

[* | x:HttpExchange] -> [*]
word answer
    let x:HttpExchange in
        x req_path let path:str in
            path "/style.css" streq if x STYLE "text/css" resp_embedded ret end
            x "public" path.ptr 1 + path.len 1 - resp_from
        end
    end
end
```

| Word | Effect | What it does |
|---|---|---|
| `resp_from` | `[*, x:HttpExchange, folder:str \| path:str] -> [*]` | the file of that path in the folder; 404 when there is none |
| `resp_embedded` | `[*, x:HttpExchange, bytes:str \| type:str] -> [*]` | bytes that stay the same as long as the program runs |
| `resp_pack` | `[* \| x:HttpExchange] -> [*]` | packs what the handler has written, as its last word |
| `req_takes_gzip?` | `[* \| x:HttpExchange] -> [* \| bool]` | whether the client takes packed answers |
| `http_type_of` | `[* \| path:str] -> [* \| type:str]` | the type for a file's name |

`resp_from` and `resp_embedded` give each file a mark (`ETag`). A browser that has the file asks with
it, and is told that it is still the same (304). `resp_from` also sends a part of a file (`Range`),
so films can be wound forward and downloads go on where they stopped. Texts are packed with gzip
when they have at least 1 KB and at most 1 MB. A file `app.js.gz` that is not older than `app.js` is
taken as it is.

The 256 files asked for last stay open, and small ones and what was packed stay in memory, 16 MB in
all. A file is looked at again after a tenth of a second, so a change is seen that much later at the
most.

Nothing outside the folder can be reached, by no path and no symbolic link: the kernel sees to it
(Linux 5.6). Names that begin with a dot are not there. A folder is its `index.html`.

A browser asks again at each use. Where it need not, the handler says so first:
`x "Cache-Control" "public, max-age=86400" resp_header`.

`resp_pack` leaves alone what is no text or is packed already, so one word around all handlers can
end with it. From the length of a packed page one can guess a secret in it, when one can have it asked
for again and again with guesses in it (the BREACH attack): so nothing is packed when another site made
the browser ask (`Sec-Fetch-Site`). Browsers from before 2023 do not say that. With `SameSite` cookies, as
`resp_cookie` sets them, what another site asks for then comes without the login, unless a link is followed.

### WebSockets

```
import web/websocket.sl

[* | w:WebSocket] -> [*]
word echo
    let w:WebSocket in
        begin
            w ws_next let text:str what in
                what WsEvent.text == if w text ws_send
                elif what WsEvent.closed == if break end
            end
        again
    end
end

[* | x:HttpExchange] -> [*]
word answer &echo ws_serve end
```

In the page: `new WebSocket("wss://example.org/")`. The word runs in the task of its connection. When
it returns, the page is told that this was all. For news that only go to the page,
[pages that change in place](#pages-that-change-in-place-weblive_pagessl) need no script.

| Word | Effect | What it does |
|---|---|---|
| `ws_serve` | `[*, x:HttpExchange \| run:ptr(WebSocket -> )] -> [*]` | makes the request a WebSocket; refuses one that asks for something else (426), and a page of another site (403) |
| `ws_next` | `[* \| w:WebSocket] -> [*, text:str \| what:WsEvent]` | waits: `text`, `binary`, `woken`, `quiet`, `closed`. The text is good until the next call |
| `ws_send` | `[*, w:WebSocket \| text:str] -> [*]` | sends text, from any task of the process |
| `ws_send_bytes` | `[*, w:WebSocket \| bytes:str] -> [*]` | sends bytes |
| `ws_wake` | `[* \| w:WebSocket] -> [*]` | makes `ws_next` return with `woken` |
| `ws_close` | `[*, w:WebSocket, code:int \| reason:str] -> [*]` | ends it: 1000, or a code of the program's own from 4000 to 4999 |

What can be set in the word, before its first `ws_next`: `w.most` (bytes of a message: the server's
`body_most`), `w.quiet_ms` (`ws_next` returns `quiet` after that; 0: never), `w.ask_ms` (after 30
seconds without a word the other side is asked whether it is there; without an answer in as long
again the connection is over), `w.behind_most` (4 MB: a client that takes what other tasks send
more slowly than that is disconnected), `w.pack_from`.

Messages of `w.pack_from` bytes and more (200) are sent compressed when the browser can read that and
they get shorter (permessage-deflate); `WS_NEVER` sends none so. Each message is compressed by itself, so
a waiting connection keeps no memory for it. `w.most` holds for what a compressed message stands for.

After `closed`, `w.code` says why: 1006 stands for a client that went without a word, 1001 also for
a server that ends. Then the page should connect again. The record is freed when the word returns:
one that others know has to be taken from their lists in a `defer`.

### A WebSocket client

A program talks to a WebSocket of another server with `web/websocket_client.sl`:

```
import web/websocket_client.sl

word main
    "ws://localhost:8080/chat" "" 10000 ws_connect let c:WsClient err in
        err if err wsc_error eputs 1 exit end
        c "hello" wsc_send
        begin
            c wsc_next let text:str what in
                what WsEvent.text == if text puts
                elif what WsEvent.closed == if break end
            end
        again
        c wsc_free
    end
    0
end
```

| Word | Effect | What it does |
|---|---|---|
| `ws_connect` | `[*, address:str, headers:str \| ms:int] -> [*, own c:WsClient\|0 \| err:Err]` | connects to a `ws://` address, waiting `ms` at each step; `headers` are lines `Name: value\r\n` of your own. `wsc_error` tells what an error means |
| `wss_connect` | the same | `wss://` and `ws://` addresses (`web/websocket_client_tls.sl`, which links OpenSSL); `wss_error` |
| `wsc_next` | `[* \| c:WsClient] -> [*, text:str \| what:WsEvent]` | waits: `text`, `binary`, `quiet` (after `c.quiet_ms`), `closed`. The text is good until the next call |
| `wsc_look` | the same | what has come already, `quiet` when that is nothing: for a program that waits for `c.fd` among others |
| `wsc_send`, `wsc_send_bytes` | `[*, c:WsClient \| text:str] -> [*]` | sends a message |
| `wsc_close` | `[*, c:WsClient, code:int \| reason:str] -> [*]` | ends it with a code |
| `wsc_free` | `[* \| own c:WsClient] -> [*]` | ends it with 1000 when it is open, and frees it |

`c.most` is the longest message it takes (16 MiB), `c.ask_ms` how long the server may be quiet before it is asked
whether it is there. After `closed`, `c.code` and the text say why, as above. The words wait, so a program
with tasks gives the connection a thread.

### Several processes

A server uses one processor. `web/workers.sl` starts one for each:

```
import web/workers.sl

s "0.0.0.0" 80 &answer http_listen
"www" http_run_as               # when it was started as root, to open port 80
s 0 http_run_workers            # 0: one a processor
```

The process that you start opens the addresses and watches. The workers are the same program, run
again, so what `main` does before `http_run_workers` each does for itself, and they share no
memory.

| Signal | |
|---|---|
| SIGTERM, SIGINT | the end, after the answers under way; a second one cuts these |
| SIGHUP | new workers, from the program's file as it is now: a new version, or a new certificate. The old ones finish and go. When a new one does not start, the old ones stay |

No request is lost by a SIGHUP: a connection that nobody has taken yet waits for the next worker,
and a client that is just sending still gets its answer. A worker that crashes is started again.

New connections go to the workers that have fewer. A client that comes back over TLS goes on with its
session, whichever worker takes it.

### A log and numbers

`web/server_log.sl` writes a line for each answer, in the format that other servers use and programs
for logs read, and counts:

```
import web/server_log.sl

s "access.log" http_log_to let log in 50000000 log.most! end
s http_count
```

```
192.0.2.7 - - [01/Jan/2027:10:00:00 +0000] "GET /a HTTP/2.0" 200 5120 "-" "Mozilla/5.0" 0.002104
```

| Word | Effect | |
|---|---|---|
| `http_log_to` | `[*, s:HttpServer \| path:str] -> [* \| log:HttpLog]` | a line for each answer. Fields of the log: `most`, the bytes after which the file becomes `access.log.1` (10 MB); `kept`, how many old ones stay (5); `query`, whether what follows a `?` is written (0: it may be a secret); `address`, a word `[* \| x:HttpExchange] -> [* \| path:str]` for the path that is written, when some of yours hold a secret |
| `http_count` | `[* \| s:HttpServer] -> [*]` | counts the answers, for the two below |
| `http_numbers` | `[*] -> [* \| own n:HttpNumbers]` | of all processes together: `answers`, `sent` (bytes), `open` (connections), `longest_ns`, `by_class` (how many with a status from 200 on, from 300 on, ...). Free it with `hfree` |
| `http_took_us` | `[*, n:HttpNumbers \| percent:int] -> [* \| us:int]` | so many percent of the answers took no longer |
| `http_numbers_text` | `[* \| sb:ptr] -> [* \| sb:ptr]` | adds them as Prometheus reads them. The program decides who may see that |

What a client sends cannot make a line of its own: a byte that is no plain character is written as `\x22`.

## Pages and routes (`web/html.sl`, `web/routes.sl`)

`page NAME(VALUE:TYPE, ...)` of web/html.sl makes a word of an HTML text; `routes NAME` of web/routes.sl
makes a handler for `web/server.sl` that calls a word of yours for each address.

```l2
import stdlib.sl
import web/server.sl
import web/html.sl
import web/routes.sl

struct Note
    field id int
    field title str
end

page layout(title:str)
    <!doctype html>
    <html lang="en">
        <head><title>{title}</title></head>
        <body><h1>{title}</h1>{content}</body>
    </html>
end

page note-list(notes:List(Note))
    {"Notes" layout}
        {notes da_len 0 == if}
            <p>Nothing yet.</p>
        {else}
            <ul>
                {notes foreach let n in}
                    <li><a href="/notes/{n.id@}">{n.title@}</a></li>
                {end end}
            </ul>
        {end}
        <form method="post" action="/notes">
            <input name="title" aria-label="Title" required>
            <button>Add</button>
        </form>
    {end}
end

global notes

[* | x:HttpExchange] -> [*]
word show-notes resp_html let page:ptr in notes @ page note-list end end

[*, x:HttpExchange | id:int] -> [*]
word show-note
    let x:HttpExchange id in
        id notes @ da_len >= if 404 http_refuse end
        notes @ id da_get let n:Note in x n.title@ resp_write end
    end
end

[* | x:HttpExchange] -> [*]
word add-note
    let x:HttpExchange in
        x "title" form_field not if 400 http_refuse end
        Note.size alloc let title:str n:Note in
            notes @ da_len n.id!
            title str_copy n.title!
            notes @ n da_push notes!
        end
        x "/notes" resp_redirect
    end
end

routes site
    GET  /notes             show-notes
    POST /notes             add-note
    GET  /notes/{id:int}    show-note
end

[*] -> [* | exit_code:int]
word main
    8 da_new notes!
    http_server_new let s:HttpServer in
        s "127.0.0.1" 8080 &site http_listen
        s http_run
    end
end
```

What stands in `{ }` in a page is L2 as everywhere else. Its value is written by its type: a text so
that nothing in it can be HTML, an int, an enum's name; blocks (`if`, `foreach`, ...) go around parts
of the page. A page is used in another by its name, and one with `{content}` as a block around
others. An attribute that is there or not takes a bool: `<input checked="{on}">`. In an address a value is encoded as the part it stands in, and one like `javascript:` is
not let through. Values in a script, in `on...` attributes and outside of quotes are errors.

The HTML is looked at while the program is compiled: unknown elements and attributes, one that is
not closed or closed in the wrong order, a block that opens an element and does not close
it, a picture without an `alt`, a link in a link. The error is at the place in the page. The top of
[stdlib/web/html.sl](../../stdlib/web/html.sl) has all of it.

A line of `routes` has a method, a path and a word. `{name}` in a path is a text for the
word, `{id:int}` a number, `{id:UserId}` a number of that type, `{path...}` all that is left. The word
gets the exchange and these values, and one that takes others is an error at the
line. An address without a line is answered with 404, one with lines for other methods
with 405. A browser's request from another site that would change something is refused, so forms
need no secret against that.

`form_field`, `req_param` and `req_cookie` give the values of a form, of the address's `?...`
and of a cookie, `resp_cookie` sets one, and `resp_html` begins a page, with headers that keep scripts
out that are not the site's own. The texts are good until the handler returns; keep a copy
(`str_copy`) of what stays. `req_alloc` gives memory that lasts as long as they do, and so does
`arena_current`: the word runs in an `arena-scope`. So a query of `sqlite/tables.sl` can stand in it as
it is. The others of the process run when it waits: do all of a change (`sq_begin` to
`sq_commit`) before the first word that sends or reads.

A form that sends files (`enctype="multipart/form-data"`) is read with `web/multipart.sl`, part after part, so that a
file of any size needs no memory:

```l2
x multipart_open let m:Multipart in
    while m multipart_next do
        m.name@ "title" streq if m 1000 multipart_text title!
        elif m.is_file@ if
            begin m buf 65536 multipart_read let n in n 0 == if break end fd buf n write_all ?fail "cannot keep the file" end again
        end
    end
end
```

`m.file_name@` is what the sender says: no path is made of it before it was looked at.

The addresses of this site in the pages are checked against the lines of `routes` too: a link, form,
picture or script that no line answers is a warning (`-W no-address-unanswered`).

## Source code as HTML (`web/highlight.sl`)

`highlight_html` gives source code as HTML in which the parts of the language are marked, for a page
that shows it.

```l2
import stdlib.sl
import str.sl
import dyn_arr.sl
import web/highlight.sl

word main
  "if x < 1: # no" "python" highlight_html let html:str in html puts html str_free end

  "int a; /* one\n two */" "a.c" "" language_of highlight_lines let html:str rows in
    rows foreach let row:str in row puts end end
    rows strlist_free html str_free
  end
  0
end
```

```output
<span class="k">if</span> x &lt; <span class="n">1</span>: <span class="c"># no</span>
<span class="t">int</span> a; <span class="c">/* one</span>
<span class="c"> two */</span>
```

- `highlight_html` `[*, code:str | language:str] -> [* | own html:str]`\
  The language is a name (`python`), another name of it or a file's ending (`py`), in any case. The
  code of an unknown one is only escaped.
- `highlight_html_with` `[*, code:str, language:str | names:ptr] -> [* | own html:str]`\
  the same, and a word of the program writes the names, for links: `[*, sb:ptr, name:str | defined:bool] -> [* | written:bool]`
  appends HTML for the name and gives 1, or gives 0 and the name stays as it is.
- `highlight_lines` `[*, code:str | language:str] -> [*, own html:str | own lines:List(str)]`\
  The same and its lines, which are parts of it: for a page with line numbers. No span goes over
  a line's end, so each line is HTML of its own.
- `language_of` `[*, path:str | first_line:str] -> [* | language:str]`\
  By the file's name, its ending or its `#!` line; `""` when it is not known.

A span's class is `k` (a keyword), `t` (a built-in type), `s` (a string), `c` (a comment), `n` (a
number), `d` (a name where it is defined, a key), `m` (a directive, an attribute, a stack effect), `add` or
`del` (lines of a diff). The code may have any bytes. Nothing of it gets into the page as HTML,
and the result without its spans is the code again. In a page of `web/html.sl` it is written with
`{row raw-html}`. The time grows with the length alone, about 100 MB in a second.

Known are l2, c, cpp, python, shell, javascript, typescript, go, rust, java, csharp, zig, lua, ruby, php, sql,
json, yaml, toml, ini, html (and XML), css, make, dockerfile, nasm, diff, markdown, forth, haskell, nix and
jai. A script or style in HTML, code in Markdown and `:asm` in L2 are marked in their own
language. A program adds a language of its own, or another table for one of these:

```l2
import stdlib.sl
import str.sl
import web/highlight.sl

language recipe
    also cook
    files .recipe Recipes
    keywords take mix bake serve
    types gram litre
    defines dish
    line comment //
    quote text " " \
end

word main
  "dish Bread // easy\ntake 500 gram \"flour\"" "a.recipe" "" language_of highlight_html
  let html:str in html puts html str_free end
  0
end
```

```output
<span class="k">dish</span> <span class="d">Bread</span> <span class="c">// easy</span>
<span class="k">take</span> <span class="n">500</span> <span class="t">gram</span> <span class="s">&quot;flour&quot;</span>
```

A line says one thing of the language, with blanks between its words and no quotes. The top of
[stdlib/web/highlight.sl](../../stdlib/web/highlight.sl) has all there is: nested comments, raw strings, here-documents,
code in strings, languages in languages. The included languages below it are examples.

## Pages that change in place (`web/live_pages.sl`)

`web/live_pages.sl` makes the pages of the section above quick: a click changes what is different in the page
shown, a search answers as it is typed, and an open page follows what changes on the server. All of it
is written in the pages and on the server, in L2. The browser gets one small script of the library, and
no page needs it: links and forms work without it. Each part can be used or left out.

```l2
import web/live_pages.sl

page layout(title:str)
    <!doctype html>
    <html lang="en">
        <head><title>{title}</title>{live-script}</head>
        <body><main>{content}</main></body>
    </html>
end

page note-list(notes:List(Note), search:str)
    {"Notes" layout}
        <form action="/notes" data-live="found" data-when="input">
            <input name="q" value="{search}" aria-label="Search">
        </form>
        <ul id="found" data-on="notes">
            {notes foreach let n in}<li data-key="{n.id@}">{n.title@}</li>{end end}
        </ul>
    {end}
end

routes site
    GET  /notes      show-notes
    POST /notes      add-note           # its word says: "notes" live_changed
    GET  /live.js    live-js
    GET  /live       live-events
end
```

`{live-script}` alone makes links and forms work in place. What is typed, opened, scrolled and
focused stays when the page is the same one.

| In a page | |
|---|---|
| `data-live="ID"` | on a link or form: of its answer only the element with this id is taken over |
| `data-when="input"` | the form is sent as it is typed in (`change`: when a field is left) |
| `data-on="NAME ..."` | on an element with an id: it is fetched again when a name has changed |
| `data-key="..."` | on what a list repeats: the element is moved, not made again |
| `data-ask="Delete it?"` | on a form or button: asked before it is sent |
| `data-copy="ID"` | on a button: copies that element's text |
| `aria-keyshortcuts="n"` | on a link, button or field: the key goes there. Of two with the same key the one that stands last has it. `?` shows the keys of the page in a `<dialog class="keys">` |
| `data-walk` | on a list: `j` and `k` go from the link of one entry to that of the next |
| `data-keep` | what is in it belongs to a script of the page and is left alone |
| `data-plain` | links and forms in it load pages as without the script |

`<html>` has the attribute `data-scripts` once the script runs, so a style can hide what works only
with it: `html:not([data-scripts]) [data-copy] { display: none; }`.

- `live_changed` `[* | name:str] -> [*]`\
  What the name stands for has changed: every browser that shows an element with
  `data-on="NAME"` asks for it again, as its reader, so nobody sees more than before. With
  `web/workers.sl` the browsers of all processes are told. One that was away hears of what it missed.
- `live_part?` `[*, x:HttpExchange | id:str] -> [* | bool]`\
  Whether only the element with that id is wanted. The answer may then be that part alone; a word that
  does not ask gives its whole page, which works too.
- `live_at!` `[* | path:str] -> [*]`\
  What comes before the two addresses of the script, when a site has something else there:
  `"/-" live_at!`, and `routes` has `/-/live.js` and `/-/live`.
- `live_may!` `[* | may:ptr(HttpExchange ptr int -> bool)] -> [*]`\
  A word that says whether a browser may hear of changes of a name.

A `data-live` with an id that no page has, and a `data-on` without an id, are errors while compiling.
A page can have a script of its own (`live.on("canvas.chart", (e) => ...)` runs for each such element, also
one that comes later). The top of [stdlib/web/live_pages.sl](../../stdlib/web/live_pages.sl) has all of it, and
[examples/web/repos.sl](../../examples/web/repos.sl) is a small site made with it.

## Components (`web/component.sl`)

While an application is written, `l2 run --debug` shows in the browser at once what is saved in its files
([docs/tools.md](../tools.md#a-web-application-l2-run---debug)).
`l2 new --web NAME` makes an application to start from with all of this: accounts, a list with a search, a form
([examples/web/app](../../examples/web/app/main.sl)).

A component is a part of a page with a state of its own, and words that change it: what React does, written in
L2 and run on the server. It stands on the pages, routes and changes of the sections above.

```l2
import web/component.sl
import web/html.sl
import web/routes.sl
import web/server.sl

struct Counter
    field n int
    field step int
end

component counter(c:Counter)
    <p>{c.n@}</p>
    <label>Step <input type="number" bind="step"></label>{"step" live-wrong}
    <button do="more">+</button>
    {3 for i in}<button do="set-to {i}">{i}</button>{end}
end

[* | c:Counter] -> [*]
word more let c:Counter in c.step@ c.n+! end end

[*, c:Counter | n:int] -> [*]
word set-to let c:Counter n in n c.n! end end

page home-page(c:Counter)
    <!doctype html>
    <html lang="en">
        <head><title>Counters</title>{live-script}</head>
        <body>{c "top" counter}</body>
    </html>
end

[* | x:HttpExchange] -> [*]
word home
    counter.new let x:HttpExchange c:Counter in
        1 c.step!
        c x resp_html home-page
    end
end

routes site
    GET  /          home
    GET  /live.js   live-js
    GET  /live      live-events
    POST /live      live-acts
end
```

`component NAME(STATE:STRUCT)`, or `component NAME(x:HttpExchange, STATE:STRUCT)` for one that looks at who is asking, makes a page of web/html.sl that takes the state and an id, and `NAME.new`, an
empty state. Somebody presses a button, its word changes the state, and the component is shown as
it is then; the browser changes only what is different.

| In a component | |
|---|---|
| `do="WORD VALUES"` | on a button: calls the word with the state and the values, numbers and texts between blanks. A word that takes an `HttpExchange` first gets the request too |
| `bind="FIELD"` | on an input, a textarea or a select: shows this field of the state, and what is typed is in it before the word is called |
| `when="input"` | on a field: sent as it is typed in (`change`: when it is left), with a `do` or without |
| `data-on="NAME ..."` | shown again, with its state, when a name has changed (`live_changed`) |
| `part_id` | in its code: the id it was given |

- `live_wrong` `[*, field:str | text:str] -> [*]`\
  In a word that a `do` calls: what this field has is wrong. `{"FIELD" live-wrong}` in the component shows the
  text, and what was typed stays. `live_wrong?` says whether anything is. A number that is none
  is told of by itself, and then no word is called.
- `live_key!` `[* | key:str] -> [*]`\
  What the states are signed with. Without it each start of the program has its own, and an older page is
  fetched again when something in it is pressed.

The state is kept in the page and comes back with what was pressed, signed: the server remembers nothing, and
any of its processes can answer. Who sees the page can read it, so it is no place for secrets. It can have ints,
bools, enums, floats, texts, structs in place, and Lists. The values of a `do` and the bound fields come from a browser:
the word looks at them, and at who asks, as one that answers a form does. Only words that stand in a
`do` of the component can be called.

The Enter key in a field presses the first button of the component. When buttons that belong to a list, such as
`Remove`, stand above the field, put the list in a component of its own inside.

Without scripts every button works too: the whole page is answered, with the new state. Fields, words, the number and types
of values and the line in `routes` are checked while compiling. The top of
[stdlib/web/component.sl](../../stdlib/web/component.sl) has all of it.

## Ready-made parts (`web/parts.sl`)

What most sites need, as pages of web/html.sl. All of them work without scripts, and none has colors of its own: your style
decides (they have the classes `tab`, `pager`, `dialog` and `notice`).

| In a page | |
|---|---|
| `{x "/notes" "Notes" tab}` | a link, marked with `aria-current="page"` when it is the page shown |
| `{x 50 more pager}` | "Newer" and "Older" of a list shown in pieces of 50, as `?skip=50`; the rest of the query stays |
| `{x "found" "Search the notes" search-box}` | a search that answers as it is typed; of the answer the element `found` is taken over |
| `{"new-note" "New note" dialog} ... {end}` | a button, and what it opens. It closes when a form in it led on |
| `{x notice}` | what the answer before said with `resp_notice`, once |

- `pager_skip` `[* | x:HttpExchange] -> [* | n:int]`, `pager_cut` `[*, l:ptr | each:int] -> [* | more:bool]`\
  How many come before, for the query. Ask it for one more than is shown: `notes 50 pager_cut` takes that one away and says whether
  it was there.
- `resp_notice` `[*, x:HttpExchange | text:str] -> [*]`\
  A short message for the next page, before a `resp_redirect`: `x "Added." resp_notice`.
- `req_query_with` `[*, x:HttpExchange, name:str | value:str] -> [* | s:str]`\
  `?` and the page's query with this value: for links that sort or choose, `<a href="{x "sort" "name" req_query_with}">`.

## Logging in (`web/login.sl`)

`web/login.sl` keeps who is logged in, in the program's SQLite file. The accounts are the program's own: this knows
them by a number.

```l2
struct LoginForm
    field name str
    field to str
end

component login-form(f:LoginForm)
    <label>Name <input bind="name" autocomplete="username"></label>{"name" live-wrong}
    <label>Password <input name="password" type="password" autocomplete="current-password"></label>
    <button do="log-in">Log in</button>
end

[*, x:HttpExchange | f:LoginForm] -> [*]
word log-in
    let x:HttpExchange f:LoginForm in
        x "password" form_field drop db f.name@ person-named let password:str p:Person in
            db f.name@ password p if p.password@ else "" end x login_try match
                [LoginResult.ok] => db x p.id@ as int login_begin  x f.to@ resp_redirect
                [LoginResult.wrong] => "name" "No such name and password." live_wrong
                [LoginResult.blocked] => "name" "Too many tries. Wait 15 minutes." live_wrong
            end
        end
    end
end

[* | x:HttpExchange] -> [*]
word show-login
    login-form.new let x:HttpExchange f:LoginForm in x login_to f.to! f x resp_html login-page end
end
```

- `login_try` `[*, db:Sqlite, name:str, password:str, kept:str | x:HttpExchange] -> [* | r:LoginResult]`\
  `ok`, `wrong` or `blocked`: whether the password is the one that `kept` was made of (`password_hash`). Call it with `""` for a name
  that there is not: it takes as long. After 10 wrong ones for a name from an address, 50 for either of them, it is
  `blocked` for 15 minutes.
- `login_begin` `[*, db:Sqlite, x:HttpExchange | account:int] -> [*]`, `login_end` `[*, db:Sqlite | x:HttpExchange] -> [*]`\
  This browser is logged in, or out.
- `login_session` `[*, db:Sqlite | x:HttpExchange] -> [* | s:LoginSession|0]`\
  Who asks: `s.account@`, or 0 for somebody who is not logged in.
- `login_ask` `[*, x:HttpExchange | page:str] -> [*]`, `login_to` `[* | x:HttpExchange] -> [* | to:str]`\
  To the login page, and where that leads back to: an address of this site, whatever the link says.
- `login_sessions_of`, `login_end_others`, `login_end_all`\
  The browsers somebody is logged in with, and an end to them: after a new password, or when an account is closed.
- `login_blocked?`, `login_failed`\
  For a second step or another way to log in.

The browser has a cookie with a random key, which no script can read and forms of other sites do not send; the file has only its SHA-256.
Somebody who does not come for 30 days is logged out.

## Markdown (`web/markdown.sl`)

`markdown_html` makes HTML of Markdown, safe to show on your site whoever wrote the text:

```l2
import stdlib.sl
import str.sl
import web/markdown.sl

word main
    "# Hello\n\nSome *text* <script>x()</script>and [a link](javascript:x)" 0 markdown_html
    2dup write_buf str_free
    0
end
```

```output
<h1 id="doc-hello">Hello</h1>
<p>Some <em>text</em> and a link</p>
```

It reads CommonMark 0.31 and what GitHub adds: tables, `~~strikethrough~~`, task lists, bare
`http://`, `https://` and `www.` addresses, and footnotes. In a page of web/html.sl the result
stands as `{html raw-html}`.

The second argument is 0 or a `Markdown`, a struct of options. A field left empty says nothing:

| Field | What it says |
|---|---|
| `links str` | stands before the address of a file in the repository, in a link: `/igor/l2/blob/main/` |
| `images str` | the same for images |
| `folder str` | the folder of the text's file in the repository, `docs/en`: `guide.md` is looked for there, `/guide.md` in the first folder |
| `code` | a word's address, `[*, code:str \| language:str] -> [* \| own html:str]`: it makes the HTML in the `<pre><code>` of a fenced code block. It has to escape the code (`html_text`), and may put spans in it; what it gives is not looked at again |
| `block` | the same, but what it makes stands there in the place of the whole block: a drawing, a list. It gives an address of 0 for a block that is none of its own. That its HTML is safe is its own duty |

```text
Markdown.size alloc as Markdown let o:Markdown in
    "/igor/l2/blob/main" o.links!  "/igor/l2/raw/main" o.images!  "docs" o.folder!
    text o markdown_html        # [x](../a.md) goes to /igor/l2/blob/main/a.md
end
```

`.` and `..` in such an address are resolved, also when they are written `%2e`, and it never leaves
what stands before it. Without `links` and `images` these addresses stay as they are.

What a text of a stranger cannot do, whatever the options:

- **HTML.** Tags are never copied. These are made anew: `p div span br hr b i em strong s del ins
  sub sup kbd code pre blockquote ul ol li table thead tbody tr th td h1`-`h6 a img details summary`,
  with `align width height href src alt title open colspan rowspan` where they belong. `script` and
  `style` are left out with what is in them, and so are comments, `picture` and `source`, and a tag
  where it cannot stand. Other tags are shown as text.
- **The page around it.** Each element that is opened is closed, in its order, and an end
  tag without its start tag is left out.
- **Addresses.** They are `http`, `https`, `mailto` or without a scheme. Of a link with another one its text is
  left, of an image its alt text. Links to other sites have `rel="nofollow noopener"`.
- **Ids.** A heading's is `doc-` and its text as GitHub writes it (`doc-hello-world`, `doc-hello-world-1`
  for the second one), a link to `#hello-world` goes there, and so does one to `x.md#hello-world`. The classes are
  `language-NAME` of code and `task` of a task's `li`.
- **Time.** It grows with the text's length only, and so does the HTML. Quotes and lists, tags,
  and emphasis can each be 100 deep; what is deeper is text, or has no element.

## Structs of arrays (`soa.sl`)

`make Points Soa(Point)` keeps many `Point` with all their x together, then all their y,
and so on. A loop over one or two fields then reads only these from memory, and the words of
`simd.sl` take several at once. It is the neighbour of `make Points Vec(Point)`
(`containers.sl`), which keeps the address of each struct.

```l2
import stdlib.sl
import float.sl
import simd.sl
import soa.sl

struct Point field x f32 field y f32 field id i32 end
make Points Soa(Point)

# Adds dx to every x, four at a time.
[*, ps:Points | dx:float] -> [*]
word shift
  v4f_splat let ps d:v4f in
    ps Points.x.column let a n in
      n 3 + 4 / for i in a i 16 * + dup v4f_aligned@ d v4f+ v4f_aligned! end
    end
  end
end

word main
  4 Points.new let ps in
    3 for i in
      ps Points.add let grown k in
        grown k i int>float Points.x!  grown k 2.0 Points.y!  grown k i Points.id!
        grown ps!
      end
    end
    ps 0.5 shift
    ps Points.len for i in ps i Points.x@ ps i Points.y@ f* f>str puts end
    ps Points.free
  end
  0
end
```

```output
1.000000
3.000000
5.000000
```

A field `f` has these words, which take and leave the kinds of `Point.f@` and `Point.f!`:

| Word | Effect | |
|---|---|---|
| `Points.f@`, `Points.f!` | `[*, ps:Points \| i:int] -> [* \| v:any]`, `[*, ps:Points, i:int \| v:any] -> [*]` | the field of element i |
| `Points.f.addr` | `[*, ps:Points \| i:int] -> [* \| addr:ptr]` | its address |
| `Points.f.column` | `[* \| ps:Points] -> [*, addr:ptr \| n:int]` | the column as an array |
| `Points.f.data`, `Points.f.size` | `[* \| ps:Points] -> [* \| addr:ptr]`, `[*] -> [* \| bytes:int]` | its address, and the step from one to the next |
| `Points.f@[]`, `Points.f![]`, `Points.f[]` | `[*, ps:Points, i:int \| k:int] -> [* \| v:any]`, `[*, ps:Points, i:int, k:int \| v:any] -> [*]`, `[*, ps:Points, i:int \| k:int] -> [* \| addr:ptr]` | element k of a field that is an array |
| `Points.pos.x@`, `Points.pos.x!`, ... | as `Points.f@` | a field of a struct in the struct |

and the whole has

| Word | Effect | |
|---|---|---|
| `Points.new`, `Points.new_in` | `[* \| cap:int] -> [* \| ps:Points]`, `[*, cap:int \| al:Allocator] -> [* \| ps:Points]` | empty; `_in` with an allocator of `blk.sl` |
| `Points.push` | `[*, ps:Points \| p:Point] -> [* \| ps:Points]` | adds a copy of the struct at p |
| `Points.add` | `[* \| ps:Points] -> [*, ps:Points \| i:int]` | adds an element whose fields are not set yet |
| `Points.get`, `Points.set_at` | `[*, ps:Points, i:int \| p:Point] -> [* \| p:Point]`, `[*, ps:Points, i:int \| p:Point] -> [*]` | element i copied to the struct at p, and from it |
| `Points.pop`, `Points.remove`, `Points.swap_remove` | `[* \| ps:Points] -> [* \| ps:Points]`, `[*, ps:Points \| i:int] -> [* \| ps:Points]` | takes one out |
| `Points.resize`, `Points.reserve`, `Points.clear` | `[*, ps:Points \| n:int] -> [* \| ps:Points]` | new elements of `resize` are zero |
| `Points.extend`, `Points.extend_vec`, `Points.copy_to` | `[*, ps:Points, a:ptr \| n:int] -> [* \| ps:Points]`, `[*, ps:Points \| a:ptr] -> [*]` | from n structs in a row, from n addresses (a Vec's `data` and `len`), and to structs in a row |
| `Points.len`, `Points.cap`, `Points.empty?`, `Points.clone`, `Points.free` | | |

On a `let` name the fields are the name's words, with the same code: `i ps.x@`,
`v i ps.x!`, `i ps.pos.x@`, `i ps.x.addr`, `ps.x.column`, `i k ps.tags@[]`, and
`v i k ps.tags![]` (the value first, unlike `i v p.tags![]` of a struct).

- A word that gives `ps` back may have moved it, as with a `Vec`: use that one. No index is
  checked.
- A struct in the struct is one field. Its column holds whole structs, and `Points.pos.addr`
  is a pointer to one. For a column of each of its fields, make them fields of the struct.
- Each column starts at a multiple of 64. The memory after its last element goes on to a
  multiple of 64, so a loop over vectors of 16 bytes needs no loop for the rest; what it
  writes past the length is not seen.
- A `cunion`, and a struct with relative pointers (below), cannot be in one.

A field costs the instructions of `column i SIZE * + f32@` written by hand. Nanoseconds for
one element, of structs of 64 bytes (moving x, y and z by a speed) and 128 bytes (the sum of
one field), on an i5-8600T:

| | 1000 elements | 1000000 elements |
|---|---|---|
| move: structs in a row / `Vec` / `Soa` | 4.3 / 5.3 / 5.8 | 7.3 / 23 / 4.9 |
| move with `simd.sl`: structs in a row / `Soa` | 1.2 / 0.6 | 5.6 / 1.6 |
| sum of an i64: structs in a row / `Vec` / `Soa` / `Soa` with `simd.sl` | 0.8 / 0.9 / 0.4 / 0.3 | 5.4 / 6.4 / 0.6 / 0.5 |
| 9 fields of one element, elements in random order: structs in a row / `Soa` | 6.0 / 9.5 | 48 / 92 |

So a Soa is the slower one where the data fits the cache and a loop uses many fields one
value at a time, and takes twice the time where elements are picked in no order. For that
keep structs in a row (`S.[]`).

## Git repositories (`git.sl`)

`git.sl` reads a git repository from its files: the `git` program is not started and need not be
there. It never writes.

```l2
import stdlib.sl
import fs.sl
import process.sl
import git.sl

# A small repository to read (the library makes none: this is the git program).
[* | folder:str] -> [* | status:int]
word make-one
    let folder:str in
        "sh" cmd_new "-c" cmd_arg
        "git init -q -b main . && mkdir src
         echo hello > README && echo 1 > src/a && git add . && git commit -qm 'the start'
         echo 2 > src/a && git commit -qam 'a is two' && git tag v1
         echo bye >> README && git commit -qam 'bye'" cmd_arg
        folder cmd_cwd
        "GIT_AUTHOR_NAME" "Ann" cmd_env "GIT_AUTHOR_EMAIL" "ann@example.org" cmd_env
        "GIT_COMMITTER_NAME" "Ann" cmd_env "GIT_COMMITTER_EMAIL" "ann@example.org" cmd_env
        cmd_run
    end
end

[* | path:str] -> [* | err:Err]
word show
    git_open ?ret let g:Git in
        defer g git_close end
        g "main" git_find ?ret let main:GitId in
            # the last commits
            g main "" 10 git_log ?ret let ids:List(GitId) in
                defer ids da_free end
                ids foreach let id:GitId in
                    g id git_commit ?ret let c:GitCommit in
                        c.author.name@ write_buf ": " write_buf c git_subject puts
                        c git_commit_free
                    end
                end end
            end
            # the top folder, and which commit changed each entry last
            g main git_tree ?ret let t:GitTree in
                defer t git_tree_free end
                g main "" git_last_commits ?ret let last:List(GitId) in
                    defer last da_free end
                    t foreach i in
                        let e:GitEntry in e.kind@ GitKind.name write_buf " " write_buf e.name@ write_buf end
                        g last i da_get git_commit ?ret let c:GitCommit in
                            " - " write_buf c git_subject puts c git_commit_free
                        end
                    end
                end
            end
            # a file
            g main "README" git_file ?ret let o:GitObject in o git_data write_buf o git_object_free end
            # what came after v1
            g g "v1" git_find ?ret main 100 git_diff ?ret let changes:GitChanges in
                changes foreach let x:GitChange in x.what@ GitWhat.name write_buf " " write_buf x.path@ puts end end
                changes git_changes_free
            end
        end
    end
    0
end

word main
    "/tmp/git-" mkdtemp ignore let folder:str in
        defer folder rm_tree ignore folder str_free end
        folder make-one if "no git program here" eputs 1 ret end
        folder show let err in err 0 != if err git_error eputs end end
    end
    0
end
```

```output
Ann: bye
Ann: a is two
Ann: the start
blob README - bye
tree src - a is two
hello
bye
changed README
```

`git_open` takes the folder of a work tree (a linked one too) or a bare repository. Folders above it
are not searched. It is ended with `git_close`; what was read and is the caller's may be used and
freed after that.

An **id** is a `GitId`, the address of 20 bytes. One that `git_find`, `git_log` or `git_last_commits`
gives is good until `git_close`, one in a commit, a tree, a tag or a list as long as that.
`git_id_text` writes it out, `git_id_append` into a string buffer, `a b git_same?` compares two.

| Word | Leaves | |
|---|---|---|
| `g "main" git_find` | an id | of a branch, a tag, `origin/main`, `HEAD`, 40 characters or the first ones of an id (4 at least) |
| `g git_head` | a text | the branch that is checked out, `refs/heads/main`; `""` when it is a commit alone |
| `g "refs/heads/" git_refs` | a `GitRefs` | all refs that begin so, in order: `name`, `short` (without the prefix), `id`, `target`, `peeled` |
| `g id git_commit` | a `GitCommit` | `tree`, `author` and `committer` (`name`, `email`, `time`, `zone` in minutes), `message`, `encoding`, `parent_count`; `c i git_parent`, `c git_subject` |
| `g id git_tree` | a `GitTree` | a folder's entries: `name`, `mode`, `kind`, `id` |
| `g id "src/a" git_entry` | a `GitEntry` | what is at the path |
| `g id "src/a" git_file` | a `GitObject` | the file there: `git_data` is its bytes, `size` how many |
| `g id git_object` | a `GitObject` | any object as it is |
| `g id git_stat` | kind, size | without unpacking it: for a large file as fast as for a small one |
| `g id git_tag` | a `GitTag` | an annotated tag: `target`, `target_kind`, `name`, `tagger`, `message` |
| `g id "src" 50 git_log` | a list of ids | at most 50 commits back from that one, in the order of `git log`; with a path that is not `""` those that changed it |
| `g id "src" git_last_commits` | a list of ids | for each entry of the folder the last commit that changed it |
| `g old new 100 git_diff` | a `GitChanges` | the paths that are different: `what`, `path`, `old_mode`, `old_id`, `new_mode`, `new_id`; `more` says that there are over 100. 0 is a tree without anything, so `g 0 id n git_diff` lists all files of a commit |

Each leaves an `Err` on top. What is the caller's is freed with the word of its type's name:
`git_commit_free`, `git_refs_free`, `git_changes_free`, ...; the lists of ids with `da_free`.
Where a commit, a tree or a file is asked for, the id of a tag will do, and for a tree or a file
that of a commit.

For commits from several starts, or one at a time, there is the walk below `git_log`:
`g "src" git_walk`, then `w id git_walk_from` for each start, `w git_walk_next` until it gives 0,
`git_walk_free`. The history of a path is git's: of a merge, only the parent is followed that has
the same there, if there is one. Renames are not followed.

`g.most!` sets how large an object may be to be read (512 MB at first): a few bytes can stand for very
many.

A walk through a long history, or what two large trees have different, can take seconds. The word that
`g.pause!` sets is called after every 64 commits or folders, with `g.pause_arg@`: a server lets its other
tasks run there, and with 1 the walk ends with `GIT_STOPPED`.

| Error | |
|---|---|
| `GIT_NO_REPOSITORY` | there is none |
| `GIT_SHA256`, `GIT_UNSUPPORTED` | one with SHA-256 ids; one of a format or with an extension that is not known, such as reftable |
| `GIT_NOT_FOUND` | no such name, object or path |
| `GIT_AMBIGUOUS` | several ids begin so |
| `GIT_WRONG_KIND` | another kind of object: a folder where a file was asked for |
| `GIT_TOO_LARGE` | over `g.most`, or a difference of more than ten million folders |
| `GIT_STOPPED` | the word in `g.pause` said so |
| `GIT_DAMAGED` | a file that does not hold together |

`git_error` words them, and those of the system. A damaged file, also one made to do harm, gives an
error and never a read outside of it. As in git, that an object is whole but not the one its id says
is not noticed.

Objects are found in files of their own, in packs (also those of an older index format) and in the
repositories this one borrows from. A new pack is found while the repository is open. The `commit-graph`
file is used when there is one; the index for several packs and a `commit-graph` in several files are not
needed and passed by. Not read: the index, `refs/replace` and `info/grafts`. What git puts
behind a name (`main~2`, `v1^{}`) is not understood. A `Git` is for one thread; two threads open the
repository twice.

On this repository (3400 commits, a pack of 200 MB) the top folder with the last commit of each of its 20
entries takes 7 ms with the start of the program, 20 times `git log -1` 70 ms; the history of one
file 10 ms, `git log` 18 ms.

## Binary formats (`format.sl`)

A file's header, a network packet or a record is described once, in a block that reads like
a `struct`. The words that read, check, write and show it come from the description.

```l2
import stdlib.sl
import strbuf.sl
import hash.sl
import format.sl

format Chunk big                    # its numbers are big-endian
    field size u32
    field kind text 4
    field data bytes size           # as many bytes as size says
    field crc  u32 sum crc32 kind .. data
end

word main
    64 strbuf_new let sb in
        Chunk.new let c:Chunk in
            "tEXt" c.kind!  "Sunset" c.data!
            sb c Chunk.write 2drop            # size and crc are filled in
            c Chunk.free
        end
        sb strbuf_str Chunk.parse let c:Chunk in
            c.kind@ puts  c.data@ puts  c.size@ puti cr
            c Chunk.free
        end
        sb strbuf_data 9 + 'a' u8!            # a byte damaged, and one missing
        sb strbuf_str Chunk.parse 0 == if format_error puts end
        sb strbuf_str 5 - Chunk.parse 0 == if format_error puts end
        sb strbuf_free
    end
    0
end
```

```output
tEXt
Sunset
6
Chunk.crc at 14: the check sum is 0x6f4d7e8f, the data's 0xfa2d4fcd
Chunk.data: needs 6 bytes at 8, 5 are left
```

Everything read is checked first: a parse never looks outside of its input, whatever the
bytes say. An N is compared with the bytes left before anything is multiplied by it, and one
whose own arithmetic (`+ - * / % shl`) is over 64 bits or divides by 0 is refused. The E of `if`,
`match` and `check` is plain L2: compare before you multiply there. `format_error` says what was wrong last in the thread, in which field and where
(`PngFile.chunks[3].data: needs 1024 bytes at 97, 12 are left`), `format_error_at` where alone.

`format NAME [big|little]` sets the byte order of the numbers (little when it is not given).
The lines are

| Line | |
|---|---|
| `field NAME TYPE ...` | a value, see below |
| `pad N`, `align N` | bytes nobody reads, written as 0: N of them, or up to a multiple of N |
| `if E ... else ... end` | fields that are there when E is not 0 |
| `match E [1] => ... [2 3] => ... [_] => ... end` | the fields of the clause with E's value; E may be a text (`["IHDR"] =>`). Clauses may have a field of the same name and type |
| `check E "message"` | E must not be 0 |

| Type | |
|---|---|
| `u8` `u16` `u24` `u32` `u64`, `i8` ... `i64`, `f32`, `f64` | a number; `u16be` and `u16le` have their own byte order, `u16:Color` a kind |
| `u16 ( ack 1 kind:Color 3 count 12 )` | its bits by names, all of them (`_` for unused ones): `NAME.ack`. The first is the highest in a big-endian number and the lowest in a little-endian one, as such formats are drawn |
| `bytes N`, `text N`, `cstr`, `str8`, `str16`, `str32` | bytes; a text of N bytes that ends at its first 0; a text with a 0 after it; a text after its length |
| `FORMAT` | another format, described before |
| `TYPE N` | N numbers or formats, one after the other |

| After the type | |
|---|---|
| `= VALUE` | always this: a number, a `const`, a text, or bytes as one number in hex (`bytes 4 = 0x7f454c46`) |
| `sum WORD A .. B` | a check sum, `WORD [*, addr:ptr \| len:int] -> [* \| any]` over the bytes from the field A to B; `A ..` ends before the sum, `self` is the whole with the sum's own bytes as 0 |
| `at N` | it is N bytes from the format's start, not here |
| `within N` | it has N bytes, however many of them it uses |

N and E are a number, the name of a field before (`flags.ack` too), `rest` for all that is
left, or code in parentheses with those names: `bytes ( size 4 - )`. An N may also ask the
input: `here` is its address and `left` how many bytes there are, as in
`bytes ( here left my_length )`.

**A fixed format**, whose fields all have a constant place, is used where it is: a `T` is
the address of its bytes, and a field costs the instructions of a struct's.

| Word | Effect | |
|---|---|---|
| `T.at` | `[*, addr:ptr \| len:int] -> [* \| v:T]` | the bytes there, checked; 0 when they are none |
| `T.size`, `T.f.offset`, `T.f.addr`, `T.[]` | | as a struct's |
| `T.seal` | `[* \| v:T] -> [*]` | its sums computed, in place |

**Any other format** is read into a record. Its texts, bytes and arrays are parts of the
input, not copied, so the input must stay as long as the record is used.

| Word | Effect | |
|---|---|---|
| `T.parse` | `[*, addr:ptr \| len:int] -> [* \| v:T]` | 0 when they are none |
| `T.used` | `[* \| v:T] -> [* \| bytes:int]` | how many bytes it took |
| `T.free` | `[* \| v:T] -> [*]` | what `T.parse` or `T.new` made |

Both have

| Word | Effect | |
|---|---|---|
| `T.new` | `[*] -> [* \| v:T]` | all 0 but for the `=` fields |
| `T.f@`, `T.f!`, `T.f.ack@`, `T.f.ack!` | `[* \| v:T] -> [* \| x:any]`, `[*, v:T \| x:any] -> [*]` | a field and a part of one; a text or bytes are an address and a length |
| `T.f@`, `T.f.len`, `T.f[]`, `T.f@[]` | | an array: its address and count, the count, element i's address and its value |
| `T.write` | `[*, sb:ptr \| v:T] -> [*, sb:ptr \| ok:bool]` | appended to a strbuf: lengths, counts, offsets and sums are filled in; 0 when a length does not fit its field |
| `T.len` | `[* \| v:T] -> [* \| bytes:int]` | how many bytes that is |
| `T.show` | `[*, sb:ptr \| v:T] -> [* \| sb:ptr]` | `Chunk(size: 6, kind: "tEXt", ...)` |
| `T.fields` | `[*, addr:ptr, len:int, fn:ptr \| ctx:any] -> [* \| ok:bool]` | calls `fn [* \| f:FormatField] -> [* \| in:any]` for each field, of damaged bytes too as far as they can be read; 0 from fn skips what is in the field |

On a `let v:T` they are the name's: `v.f@`, `x v.f!`, `i v.f[]`. A field that is not there (in an
`if`) is 0. No index is checked.

- A length that another field gives is set from the value when it is written; `size 4 -` is
  turned around for that. Code that cannot be is computed from the fields, and must agree.
- Arrays of formats that are not fixed are records too, each with its place in the input.
- With `at`, elements may point at the same bytes, so hostile input can make a parse larger
  than itself. Give the count a `check` where that matters.
- Reading the 45 bytes of a DNS answer into its record takes 0.4 microseconds, a PNG chunk
  as above 120 ns; by hand the chunk takes 12 ns, without a record.

`stdlib/formats.sl` has ELF files, PNG, gzip's header, ZIP and DNS messages, and lev shows a file
by any format ([`:hex`](../tools.md)).

## Relative pointers (`relptr.sl`)

A relative pointer is kept as the distance from its own place. A block of memory with a tree,
a list or a table in it then means the same at any address: it can be written to a file as it
is, and mapped and used without reading or building anything.

```l2
import stdlib.sl
import fs.sl
import relptr.sl

relative struct Node
  field key i64
  field name rel str
  field left rel Node
  field right rel Node
end

[*, n:Node | key:int] -> [* | n:Node]
word find
  let n:Node key in
    while n do
      n.key@ key == if break end
      key n.key@ < if n.left@ else n.right@ end n!
    end
    n
  end
end

word main
  1 20 shl rel_new let b in                      # a block of at most 1 MiB
    b Node.new_in b Node.new_in let root:Node n:Node in
      5 root.key!  b "five" rel_str root.name!
      3 n.key!  b "three" rel_str n.name!
      n root.left!
      # 1: the version of the program's data
      b root 1 "/tmp/nodes.rel" Node.save if "cannot save the nodes" die end
    end
    b rel_free
  end
  "/tmp/nodes.rel" 1 Node.open let m err in
    err if err rel_error eputs 1 ret end
    m Node.root 3 find Node.name@ puts
    m rel_close
  end
  "/tmp/nodes.rel" 2 Node.open nip rel_error puts
  "/tmp/nodes.rel" unlink ignore
  0
end
```

```output
three
a file of another version
```

In a `relative struct` a field may have a type of `struct`, or

| Type | Bytes | `S.f@` leaves |
|---|---|---|
| `rel T` | 4 | a T's address, or 0; the two are less than 2 GiB apart |
| `rel64 T` | 8 | the same, at any distance |
| `rels T` | 16 | the address of T one after the other, and how many |
| `rel str` | 16 | a string, address and length |

T is a relative struct (the same one, or one defined later), a struct defined before that has
no addresses in it, or a type of numbers (`i8` ... `f64`). `field kids rel Node 4` is an array of
four: `S.kids@[]`, `S.kids![]`. `S.f@` and `S.f!` take and leave addresses and kinds, as those
of a field `Node*` do, also through a `let` name (`n.left@`); 0 is nil, and so is memory of
zeros. A field that is an address itself (`ptr`, `Node*`) is an error. `rel@`, `rel!`, `rel64@`
and `rel64!` read and write one relative pointer at an address.

| Word | Effect | |
|---|---|---|
| `rel_new`, `rel_free` | `[* \| max:int] -> [* \| own b:RelBlock]`, `[* \| b:RelBlock] -> [*]` | a block that grows to at most max bytes and never moves; only what is used takes memory |
| `rel_alloc`, `rel_str` | `[*, b:RelBlock \| n:int] -> [* \| p:ptr]`, `[*, b:RelBlock \| s:str] -> [* \| copy:str]` | zeroed bytes in it, a copy of a string in it |
| `S.new_in`, `S.array_in` | `[* \| b:RelBlock] -> [* \| s:S]`, `[*, b:RelBlock \| n:int] -> [* \| s:S]` | a zeroed S in the block, n of them |
| `S.save` | `[*, b:RelBlock, root:S, version:int \| path:str] -> [* \| err:Err]` | writes the file, whole or not at all |
| `S.seal` | `[*, b:RelBlock, root:S \| version:int] -> [*, addr:ptr \| len:int]` | the same bytes, in place |
| `S.open` | `[*, path:str \| version:int] -> [*, m:RelFile \| err:Err]` | the file mapped to read; the error is the system's or one of `REL_...` |
| `S.open_checked` | the same | with the checksum and every pointer checked |
| `S.at` | `[*, addr:ptr, len:int \| version:int] -> [*, m:RelFile \| err:Err]` | the same for bytes in memory (an `embed`), not to be closed |
| `S.root`, `S.verify` | `[* \| m:RelFile] -> [* \| s:S]`, `[* \| m:RelFile] -> [* \| bool]` | the root; whether every pointer stays inside |
| `rel_sum_ok?`, `rel_error`, `rel_close` | | the checksum is right; an error in words; the file given back |
| `S.layout` | `[*] -> [* \| hash:int]` | what the file's structs are compared by |

- The file starts with 64 bytes: a magic number, the version given, a hash of the layout, the
  size, the root and a checksum. The hash is of the names, types and places of all fields of S
  and of the structs its pointers lead to. When one of these changes, `S.open` refuses the older
  files (`REL_LAYOUT`). It does not see what a number means: give another version when that
  changes.
- `S.open` reads these 64 bytes and no more. It is for the program's own files. For a file that
  may be damaged, or made to do harm, use `S.open_checked`: no pointer, array or string that
  can be reached from the root leads out of the file then. The time grows with the file,
  whatever is in it. The check says nothing about circles in a list or about other fields,
  and nothing about changes made to the file while it is mapped.
- A relative pointer is good only where it was written. Do not copy a struct that has one with
  `memcpy`; the block as a whole may be anywhere.
- Reading one takes four more instructions than an address: a search in a tree takes 10 to
  20 % longer.

[`examples/mapped_dict.sl`](../../examples/mapped_dict.sl) saves a tree of 100000 words. Opening the
file and finding a word takes 0.05 ms; reading the same words from text and building the tree
takes 24 ms, checking every pointer of the file 9 ms.
